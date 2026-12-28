import Foundation

struct LyricWord: Identifiable, Hashable, Sendable {
    let id: Int
    let time: TimeInterval
    let endTime: TimeInterval
    let text: String
}

struct LyricLine: Identifiable, Hashable, Sendable {
    let id: Int
    let time: TimeInterval?
    let text: String
    let words: [LyricWord]

    init(id: Int, time: TimeInterval?, text: String, words: [LyricWord] = []) {
        self.id = id
        self.time = time
        self.text = text
        self.words = words
    }
}

struct LyricsResult: Sendable {
    let lines: [LyricLine]
    let isSynced: Bool
    let source: String

    var firstLineTime: TimeInterval? {
        lines.compactMap(\.time).first
    }

    var lastLineTime: TimeInterval? {
        lines.compactMap(\.time).max()
    }

    var hasWordTiming: Bool {
        lines.contains { !$0.words.isEmpty }
    }

    func durationMismatch(for trackDuration: TimeInterval) -> TimeInterval? {
        guard trackDuration > 0, let last = lastLineTime else { return nil }
        return last - trackDuration
    }
}

/// Fetches time-synced LRC and plain lyrics from LRCLIB with parallel lookup and inflight deduplication.
actor LyricsService {
    static let shared = LyricsService()

    private var cache: [String: LyricsResult] = [:]
    private var translationCache: [String: [Int: String]] = [:]
    private var inflight: [String: Task<LyricsResult?, Never>] = [:]

    func clearCache() {
        cache.removeAll()
        translationCache.removeAll()
    }

    func fetchLyrics(title: String, artist: String, duration: TimeInterval) async -> LyricsResult? {
        let cleanTitle = cleanQuery(title)
        let cleanArtist = primaryArtist(cleanQuery(artist))
        let cacheKey = "\(cleanTitle.lowercased())::\(cleanArtist.lowercased())"

        if let cached = cache[cacheKey] {
            return cached
        }

        if let existingTask = inflight[cacheKey] {
            return await existingTask.value
        }

        let task = Task<LyricsResult?, Never> {
            async let lastWaveTask = fetchLastWaveLyrics(title: cleanTitle, artist: cleanArtist, duration: duration)
            async let exactTask = fetchExact(title: cleanTitle, artist: cleanArtist, duration: duration)
            async let searchTask = fetchSearch(query: "\(cleanTitle) \(cleanArtist)")
            async let lyricsPlusTask = fetchLyricsPlus(title: cleanTitle, artist: cleanArtist, duration: duration)
            async let netEaseTask = fetchNetEase(title: cleanTitle, artist: cleanArtist)

            let (lastWave, exact, searched, lyricsPlus, netEase) = await (lastWaveTask, exactTask, searchTask, lyricsPlusTask, netEaseTask)

            // Compare LastWave vs LRCLIB synced candidates for drift / duration fit
            let syncedCandidates = [lastWave, lyricsPlus, exact, searched, netEase].compactMap { $0 }.filter(\.isSynced)
            if let lw = lastWave, lw.isSynced, let lrc = [exact, searched].compactMap({ $0 }).first(where: \.isSynced) {
                let lwFirst = lw.firstLineTime ?? -1
                let lrcFirst = lrc.firstLineTime ?? -1
                let lwLast = lw.lastLineTime ?? -1
                let lrcLast = lrc.lastLineTime ?? -1
                print(String(format: "[LyricsTiming] Compare '%@' (dur=%.1fs): LastWave[lines=%d, first=%.2fs, last=%.2fs] vs %@[lines=%d, first=%.2fs, last=%.2fs] (deltaFirst=%.2fs, deltaLast=%.2fs)",
                             cleanTitle, duration, lw.lines.count, lwFirst, lwLast, lrc.source, lrc.lines.count, lrcFirst, lrcLast, lwFirst - lrcFirst, lwLast - lrcLast))
            }

            if !syncedCandidates.isEmpty {
                let best = syncedCandidates.max { a, b in
                    scoreSyncedResult(a, trackDuration: duration) < scoreSyncedResult(b, trackDuration: duration)
                }
                if let best {
                    return best
                }
            }

            if let lastWave { return lastWave }
            if let lyricsPlus { return lyricsPlus }
            if let exact { return exact }
            if let searched { return searched }
            if let netEase { return netEase }

            // Title-only fallback if all lookups missed
            return await fetchSearch(query: cleanTitle)
        }

        inflight[cacheKey] = task
        let result = await task.value
        inflight.removeValue(forKey: cacheKey)

        if let result {
            let first = result.firstLineTime.map { String(format: "%.2fs", $0) } ?? "n/a"
            let mismatch = result.durationMismatch(for: duration).map { String(format: "%+.2fs", $0) } ?? "n/a"
            print("[LyricsTiming] Selected source='\(result.source)' synced=\(result.isSynced) lines=\(result.lines.count) firstLine=\(first) durMismatch=\(mismatch) for '\(cleanTitle)'")
            cache[cacheKey] = result
        }
        return result
    }

    private func scoreSyncedResult(_ candidate: LyricsResult, trackDuration: TimeInterval) -> Double {
        var score = 0.0
        if candidate.hasWordTiming { score += 15 }
        if candidate.source.contains("Exact") { score += 12 }
        if candidate.source.contains("LastWave") { score += 10 }
        score += min(10.0, Double(candidate.lines.count) * 0.25)

        if trackDuration > 0, let last = candidate.lastLineTime {
            let diff = abs(last - trackDuration)
            if last > trackDuration + 15 || (trackDuration > 40 && last < trackDuration * 0.45) {
                score -= 60 // Heavy penalty for major duration mismatch (wrong edit/intro)
            } else {
                score -= min(25.0, diff * 0.8)
            }
        }
        return score
    }

    private func fetchLyricsPlus(title: String, artist: String, duration: TimeInterval) async -> LyricsResult? {
        var comps = URLComponents(string: "https://lyricsplus.binimum.org/v2/lyrics/get")
        var items = [
            URLQueryItem(name: "title", value: title),
            URLQueryItem(name: "artist", value: artist)
        ]
        if duration > 0 {
            items.append(URLQueryItem(name: "duration", value: "\(Int(duration.rounded()))"))
        }
        comps?.queryItems = items
        guard let url = comps?.url else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 4.5
        req.setValue("SurMusic/1.4 (LyricsPlus)", forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawLines = json["lyrics"] as? [[String: Any]] else {
            return nil
        }

        var parsed: [LyricLine] = []
        for (idx, item) in rawLines.enumerated() {
            let lineText = (item["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !lineText.isEmpty else { continue }
            let startMs = (item["time"] as? Double) ?? (item["time"] as? Int).map(Double.init)
            let lineTime = startMs.map { $0 / 1000.0 }

            var words: [LyricWord] = []
            if let syllabus = item["syllabus"] as? [[String: Any]] {
                for (wIdx, syl) in syllabus.enumerated() {
                    let wText = (syl["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !wText.isEmpty else { continue }
                    let wStartMs = (syl["time"] as? Double) ?? (syl["time"] as? Int).map(Double.init) ?? (startMs ?? 0)
                    let wDurMs = (syl["duration"] as? Double) ?? (syl["duration"] as? Int).map(Double.init) ?? 350
                    words.append(LyricWord(id: wIdx, time: wStartMs / 1000.0, endTime: (wStartMs + max(80, wDurMs)) / 1000.0, text: wText))
                }
            }
            parsed.append(LyricLine(id: idx, time: lineTime, text: lineText, words: words))
        }
        guard !parsed.isEmpty else { return nil }
        let synced = parsed.contains { $0.time != nil }
        return LyricsResult(lines: parsed, isSynced: synced, source: "LyricsPlus")
    }

    private func fetchNetEase(title: String, artist: String) async -> LyricsResult? {
        var searchComps = URLComponents(string: "https://music.163.com/api/search/get")
        searchComps?.queryItems = [
            URLQueryItem(name: "s", value: "\(title) \(artist)"),
            URLQueryItem(name: "type", value: "1"),
            URLQueryItem(name: "limit", value: "3")
        ]
        guard let searchURL = searchComps?.url else { return nil }
        var searchReq = URLRequest(url: searchURL)
        searchReq.timeoutInterval = 4.0
        searchReq.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")

        guard let (searchData, searchResp) = try? await URLSession.shared.data(for: searchReq),
              let searchHTTP = searchResp as? HTTPURLResponse,
              (200..<300).contains(searchHTTP.statusCode),
              let searchJSON = try? JSONSerialization.jsonObject(with: searchData) as? [String: Any],
              let result = searchJSON["result"] as? [String: Any],
              let songs = result["songs"] as? [[String: Any]],
              let firstSong = songs.first,
              let songID = firstSong["id"] as? Int else {
            return nil
        }

        var lrcComps = URLComponents(string: "https://music.163.com/api/song/lyric")
        lrcComps?.queryItems = [
            URLQueryItem(name: "id", value: "\(songID)"),
            URLQueryItem(name: "lv", value: "1"),
            URLQueryItem(name: "yv", value: "1")
        ]
        guard let lrcURL = lrcComps?.url else { return nil }
        var lrcReq = URLRequest(url: lrcURL)
        lrcReq.timeoutInterval = 4.0
        lrcReq.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")

        guard let (lrcData, lrcResp) = try? await URLSession.shared.data(for: lrcReq),
              let lrcHTTP = lrcResp as? HTTPURLResponse,
              (200..<300).contains(lrcHTTP.statusCode),
              let lrcJSON = try? JSONSerialization.jsonObject(with: lrcData) as? [String: Any],
              let lrcObj = lrcJSON["lrc"] as? [String: Any],
              let rawLRC = lrcObj["lyric"] as? String,
              !rawLRC.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        let lines = parseLRC(rawLRC)
        guard !lines.isEmpty else { return nil }
        return LyricsResult(lines: lines, isSynced: lines.contains { $0.time != nil }, source: "NetEase")
    }

    private func fetchLastWaveLyrics(title: String, artist: String, duration: TimeInterval) async -> LyricsResult? {
        var comps = URLComponents(string: "https://clashgram.org/v1/lyrics")
        var items = [
            URLQueryItem(name: "title", value: title),
            URLQueryItem(name: "artist", value: artist)
        ]
        if duration > 0 {
            items.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded()))))
        }
        comps?.queryItems = items
        guard let url = comps?.url else { return nil }

        var req = URLRequest(url: url)
        req.timeoutInterval = 7
        req.setValue("SurMusic/1.2.0 (https://github.com/aneesh-1999/sur-music)", forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawLines = json["lines"] as? [[String: Any]],
              !rawLines.isEmpty
        else { return nil }

        let syncType = (json["syncType"] as? String ?? "").lowercased()
        let isSynced = syncType == "word" || syncType == "line" || rawLines.contains { $0["start"] != nil }

        var parsedLines: [LyricLine] = []
        for (idx, item) in rawLines.enumerated() {
            let text = (item["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            let startMs = (item["start"] as? Double) ?? (item["start"] as? Int).map(Double.init)
            let endMs = (item["end"] as? Double) ?? (item["end"] as? Int).map(Double.init)
            let lineTime = startMs.map { $0 / 1000.0 }
            let lineEnd = endMs.map { $0 / 1000.0 }

            var words: [LyricWord] = []
            if let rawWords = item["words"] as? [[String: Any]], !rawWords.isEmpty {
                for (wIdx, w) in rawWords.enumerated() {
                    let wText = (w["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !wText.isEmpty else { continue }
                    let wStartMs = (w["start"] as? Double) ?? (w["start"] as? Int).map(Double.init) ?? startMs ?? 0
                    let nextStartMs: Double? = (wIdx + 1 < rawWords.count)
                        ? ((rawWords[wIdx + 1]["start"] as? Double) ?? (rawWords[wIdx + 1]["start"] as? Int).map(Double.init))
                        : endMs
                    let wEndMs = (w["end"] as? Double) ?? (w["end"] as? Int).map(Double.init) ?? nextStartMs ?? (wStartMs + 400)
                    words.append(LyricWord(
                        id: wIdx,
                        time: wStartMs / 1000.0,
                        endTime: max((wStartMs + 50) / 1000.0, wEndMs / 1000.0),
                        text: wText
                    ))
                }
            } else if let lineTime {
                let dur = max(0.8, (lineEnd ?? (lineTime + 3.0)) - lineTime)
                words = buildInterpolatedWords(text: text, start: lineTime, duration: dur)
            }

            parsedLines.append(LyricLine(id: idx, time: lineTime, text: text, words: words))
        }

        guard !parsedLines.isEmpty else { return nil }
        return LyricsResult(lines: parsedLines, isSynced: isSynced, source: "LastWave Lyrics")
    }

    private func fetchExact(title: String, artist: String, duration: TimeInterval) async -> LyricsResult? {
        var comps = URLComponents(string: "https://lrclib.net/api/get")
        var items = [
            URLQueryItem(name: "track_name", value: title),
            URLQueryItem(name: "artist_name", value: artist)
        ]
        if duration > 0 {
            items.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded()))))
        }
        comps?.queryItems = items
        guard let url = comps?.url else { return nil }

        var req = URLRequest(url: url)
        req.timeoutInterval = 6
        req.setValue("SurMusic/1.0 (macOS)", forHTTPHeaderField: "User-Agent")

        guard let (data, response) = try? await URLSession.shared.data(for: req),
              let http = response as? HTTPURLResponse,
              http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        return parseLRCLibItem(json)
    }

    private func fetchSearch(query: String) async -> LyricsResult? {
        var comps = URLComponents(string: "https://lrclib.net/api/search")
        comps?.queryItems = [
            URLQueryItem(name: "q", value: query)
        ]
        guard let url = comps?.url else { return nil }

        var req = URLRequest(url: url)
        req.timeoutInterval = 6
        req.setValue("SurMusic/1.0 (macOS)", forHTTPHeaderField: "User-Agent")

        guard let (data, response) = try? await URLSession.shared.data(for: req),
              let http = response as? HTTPURLResponse,
              http.statusCode == 200,
              let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return nil
        }

        for item in list {
            if let parsed = parseLRCLibItem(item), parsed.isSynced {
                return parsed
            }
        }
        for item in list {
            if let parsed = parseLRCLibItem(item) {
                return parsed
            }
        }
        return nil
    }

    private func parseLRCLibItem(_ json: [String: Any]) -> LyricsResult? {
        if let synced = json["syncedLyrics"] as? String, !synced.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let lines = parseLRC(synced)
            if !lines.isEmpty {
                return LyricsResult(lines: lines, isSynced: true, source: "LRCLIB")
            }
        }

        if let plain = json["plainLyrics"] as? String, !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let rawLines = plain.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            let lines = rawLines.enumerated().map { LyricLine(id: $0.offset, time: nil, text: $0.element) }
            if !lines.isEmpty {
                return LyricsResult(lines: lines, isSynced: false, source: "LRCLIB")
            }
        }

        return nil
    }

    private func parseLRC(_ lrc: String) -> [LyricLine] {
        let pattern = #"^\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]\s*(.*)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }

        var parsed: [LyricLine] = []
        let rawLines = lrc.components(separatedBy: .newlines)

        for (index, line) in rawLines.enumerated() {
            let nsLine = line as NSString
            let range = NSRange(location: 0, length: nsLine.length)
            guard let match = regex.firstMatch(in: line, range: range),
                  match.numberOfRanges >= 5 else {
                continue
            }

            let mins = Double(nsLine.substring(with: match.range(at: 1))) ?? 0
            let secs = Double(nsLine.substring(with: match.range(at: 2))) ?? 0
            var frac: Double = 0
            if match.range(at: 3).location != NSNotFound {
                let fracStr = nsLine.substring(with: match.range(at: 3))
                let denom = pow(10.0, Double(fracStr.count))
                frac = (Double(fracStr) ?? 0) / denom
            }
            let rawText = nsLine.substring(with: match.range(at: 4)).trimmingCharacters(in: .whitespacesAndNewlines)
            if rawText.isEmpty { continue }

            let lineTime = mins * 60 + secs + frac
            let (cleanText, explicitWords) = parseEnhancedWordTags(in: rawText, lineStart: lineTime)
            if cleanText.isEmpty { continue }

            parsed.append(LyricLine(id: index, time: lineTime, text: cleanText, words: explicitWords))
        }

        parsed.sort { ($0.time ?? 0) < ($1.time ?? 0) }

        // Interpolate word-by-word timings for standard LRCLIB line-synced lyrics
        return parsed.enumerated().map { idx, line in
            guard line.words.isEmpty, let start = line.time else {
                return line
            }
            let nextStart = (idx + 1 < parsed.count) ? parsed[idx + 1].time : nil
            let lineDuration = max(0.8, min(8.0, (nextStart.map { $0 - start } ?? 4.0)))
            let words = buildInterpolatedWords(text: line.text, start: start, duration: lineDuration)
            return LyricLine(id: line.id, time: line.time, text: line.text, words: words)
        }
    }

    private func parseEnhancedWordTags(in raw: String, lineStart: TimeInterval) -> (String, [LyricWord]) {
        let tagPattern = #"<(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?>"#
        guard raw.contains("<"),
              let regex = try? NSRegularExpression(pattern: tagPattern) else {
            return (raw, [])
        }
        let ns = raw as NSString
        let matches = regex.matches(in: raw, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return (raw, []) }

        var rawWords: [(time: TimeInterval, text: String)] = []
        for i in 0..<matches.count {
            let m = matches[i]
            let mins = Double(ns.substring(with: m.range(at: 1))) ?? 0
            let secs = Double(ns.substring(with: m.range(at: 2))) ?? 0
            var frac: Double = 0
            if m.range(at: 3).location != NSNotFound {
                let f = ns.substring(with: m.range(at: 3))
                frac = (Double(f) ?? 0) / pow(10.0, Double(f.count))
            }
            let t = mins * 60 + secs + frac
            let textStart = m.range.location + m.range.length
            let textEnd = (i + 1 < matches.count) ? matches[i + 1].range.location : ns.length
            let piece = ns.substring(with: NSRange(location: textStart, length: max(0, textEnd - textStart)))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !piece.isEmpty {
                rawWords.append((t, piece))
            }
        }
        guard !rawWords.isEmpty else {
            let stripped = regex.stringByReplacingMatches(in: raw, range: NSRange(location: 0, length: ns.length), withTemplate: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return (stripped, [])
        }

        let words: [LyricWord] = rawWords.enumerated().map { idx, item in
            let nextT = (idx + 1 < rawWords.count) ? rawWords[idx + 1].time : (item.time + 0.45)
            return LyricWord(id: idx, time: max(lineStart, item.time), endTime: max(item.time + 0.12, nextT), text: item.text)
        }
        let joined = words.map(\.text).joined(separator: " ")
        return (joined, words)
    }

    private func buildInterpolatedWords(text: String, start: TimeInterval, duration: TimeInterval) -> [LyricWord] {
        let tokens = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !tokens.isEmpty else { return [] }
        // Leave a tiny natural breathing gap at the end of a line
        let activeSpan = max(0.5, duration * 0.90)
        let weights = tokens.map { Double(max(1, $0.count)) }
        let totalWeight = max(1.0, weights.reduce(0, +))

        var cursor = start
        return tokens.enumerated().map { idx, token in
            let slice = activeSpan * (weights[idx] / totalWeight)
            let word = LyricWord(id: idx, time: cursor, endTime: cursor + slice, text: token)
            cursor += slice
            return word
        }
    }

    private func primaryArtist(_ artist: String) -> String {
        let separators = [",", "&", "•", "feat.", "ft.", " x "]
        var current = artist
        for sep in separators {
            if let range = current.range(of: sep, options: .caseInsensitive) {
                let prefix = String(current[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !prefix.isEmpty {
                    current = prefix
                }
            }
        }
        return current
    }

    private func cleanQuery(_ input: String) -> String {
        var s = input
        let patterns = [
            #"\s*-\s*Topic$"#,
            #"\s*\([^)]*(?:official|video|audio|remaster|feat|ft\.?|featuring|lyrics?|hd|4k|visualizer|live)[^)]*\)"#,
            #"\s*\[[^\]]*(?:official|video|audio|remaster|feat|ft\.?|featuring|lyrics?|hd|4k|visualizer|live)[^\]]*\]"#,
            #"\s*[-–—|]\s*(?:official|video|audio|lyrics?|visualizer|hd|4k).*$"#
        ]
        for p in patterns {
            s = s.replacingOccurrences(of: p, with: "", options: [.regularExpression, .caseInsensitive])
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Romanization & Translation

    /// Offline native romanization (Japanese, Korean, Chinese, Hindi/Devanagari, Cyrillic, Arabic, etc.)
    nonisolated static func romanize(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed.unicodeScalars.contains(where: { $0.value > 0x024F })
        else { return nil }

        guard let latin = trimmed.applyingTransform(.toLatin, reverse: false)?
            .applyingTransform(.stripCombiningMarks, reverse: false)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !latin.isEmpty,
              latin.caseInsensitiveCompare(trimmed) != .orderedSame
        else { return nil }

        return latin
    }

    func translate(lines: [LyricLine], targetLanguage: String) async -> [Int: String] {
        let lang = targetLanguage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !lang.isEmpty, !lines.isEmpty else { return [:] }

        let keyText = lines.map(\.text).joined(separator: "\n")
        let cacheKey = "\(lang)::\(keyText.hashValue)"
        if let cached = translationCache[cacheKey] {
            return cached
        }

        let nonEmpty = lines.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        var output: [Int: String] = [:]

        let chunkSize = 20
        var start = 0
        while start < nonEmpty.count {
            let end = min(start + chunkSize, nonEmpty.count)
            let chunk = Array(nonEmpty[start..<end])
            let joined = chunk.map(\.text).joined(separator: "\n")
            if let translatedText = await requestTranslation(text: joined, targetLanguage: lang) {
                let parts = translatedText.components(separatedBy: "\n")
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                if parts.count == chunk.count {
                    for (idx, line) in chunk.enumerated() {
                        let t = parts[idx]
                        if t.caseInsensitiveCompare(line.text) != .orderedSame {
                            output[line.id] = t
                        }
                    }
                } else {
                    // Line-count mismatch: translate lines individually in parallel for exact alignment
                    await withTaskGroup(of: (Int, String?).self) { group in
                        for line in chunk {
                            group.addTask {
                                let t = await self.requestTranslation(text: line.text, targetLanguage: lang)?
                                    .trimmingCharacters(in: .whitespacesAndNewlines)
                                return (line.id, t)
                            }
                        }
                        for await (lineID, translated) in group {
                            if let t = translated, !t.isEmpty,
                               let orig = chunk.first(where: { $0.id == lineID })?.text,
                               t.caseInsensitiveCompare(orig) != .orderedSame {
                                output[lineID] = t
                            }
                        }
                    }
                }
            }
            start = end
        }

        if !output.isEmpty {
            translationCache[cacheKey] = output
        }
        return output
    }

    private func requestTranslation(text: String, targetLanguage: String) async -> String? {
        if let primary = await requestGoogleTranslateSingle(text: text, targetLanguage: targetLanguage) {
            return primary
        }
        return await requestGoogleTranslateClients5(text: text, targetLanguage: targetLanguage)
    }

    private func requestGoogleTranslateSingle(text: String, targetLanguage: String) async -> String? {
        var comps = URLComponents(string: "https://translate.googleapis.com/translate_a/single")
        comps?.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: "auto"),
            URLQueryItem(name: "tl", value: targetLanguage),
            URLQueryItem(name: "dt", value: "t"),
            URLQueryItem(name: "q", value: text)
        ]
        guard let url = comps?.url else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 10
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let root = try? JSONSerialization.jsonObject(with: data) as? [Any],
              let sentences = root.first as? [Any]
        else { return nil }

        var combined = ""
        for item in sentences {
            if let pair = item as? [Any], let segment = pair.first as? String {
                combined += segment
            }
        }
        return combined.isEmpty ? nil : combined
    }

    private func requestGoogleTranslateClients5(text: String, targetLanguage: String) async -> String? {
        var comps = URLComponents(string: "https://clients5.google.com/translate_a/t")
        comps?.queryItems = [
            URLQueryItem(name: "client", value: "dict-chrome-ex"),
            URLQueryItem(name: "sl", value: "auto"),
            URLQueryItem(name: "tl", value: targetLanguage),
            URLQueryItem(name: "q", value: text)
        ]
        guard let url = comps?.url else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 10
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let root = try? JSONSerialization.jsonObject(with: data) as? [Any]
        else { return nil }

        if let firstArr = root.first as? [Any], let translated = firstArr.first as? String, !translated.isEmpty {
            return translated
        }
        if let direct = root.first as? String, !direct.isEmpty {
            return direct
        }
        return nil
    }
}
