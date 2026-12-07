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
}

/// Fetches time-synced LRC and plain lyrics from LRCLIB with parallel lookup and inflight deduplication.
actor LyricsService {
    static let shared = LyricsService()

    private var cache: [String: LyricsResult] = [:]
    private var inflight: [String: Task<LyricsResult?, Never>] = [:]

    func clearCache() {
        cache.removeAll()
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
            async let exactTask = fetchExact(title: cleanTitle, artist: cleanArtist, duration: duration)
            async let searchTask = fetchSearch(query: "\(cleanTitle) \(cleanArtist)")

            let (exact, searched) = await (exactTask, searchTask)

            if let exact, exact.isSynced { return exact }
            if let searched, searched.isSynced { return searched }
            if let exact { return exact }
            if let searched { return searched }

            // Title-only fallback if both title+artist lookups missed
            return await fetchSearch(query: cleanTitle)
        }

        inflight[cacheKey] = task
        let result = await task.value
        inflight.removeValue(forKey: cacheKey)

        if let result {
            cache[cacheKey] = result
        }
        return result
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
}
