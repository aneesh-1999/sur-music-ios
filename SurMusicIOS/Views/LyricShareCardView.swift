import SwiftUI
import UIKit

/// 1-4 line Shareable Lyric Quote Card with 3x PNG export via native iOS ShareLink.
struct LyricShareCardView: View {
    @Environment(\.dismiss) private var dismiss
    let track: Track
    let lyrics: LyricsResult

    @State private var selectedLines: [String] = []
    @State private var renderedImage: UIImage?

    private var allLines: [String] {
        lyrics.lines
            .map { $0.text.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    quoteCardPreview
                        .padding(.horizontal)

                    if let renderedImage {
                        ShareLink(
                            item: Image(uiImage: renderedImage),
                            preview: SharePreview("\(track.title) — Lyric Card", image: Image(uiImage: renderedImage))
                        ) {
                            Label("Share Lyric Card", systemImage: "square.and.arrow.up")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(Color.surAccent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Tap 1 to 4 lines")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal)

                        ForEach(Array(allLines.prefix(60).enumerated()), id: \.offset) { _, line in
                            let isSelected = selectedLines.contains(line)
                            Button {
                                Haptics.selection()
                                toggleLine(line)
                            } label: {
                                HStack {
                                    Text(line)
                                        .font(.subheadline)
                                        .foregroundStyle(isSelected ? .white : .primary)
                                        .multilineTextAlignment(.leading)
                                    Spacer()
                                    if isSelected {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(.white)
                                    }
                                }
                                .padding(12)
                                .background(
                                    isSelected ? Color.surAccent : Color.primary.opacity(0.06),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                )
                            }
                            .buttonStyle(.plain)
                            .padding(.horizontal)
                        }
                    }
                }
                .padding(.vertical)
            }
            .navigationTitle("Share Lyric Card")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                if selectedLines.isEmpty {
                    selectedLines = Array(allLines.prefix(2))
                }
                renderCard()
            }
            .onChange(of: selectedLines) { _, _ in
                renderCard()
            }
        }
    }

    private var quoteCardPreview: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                ArtworkView(track: track, cornerRadius: 10)
                    .frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(track.artist)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.75))
                        .lineLimit(1)
                }
                Spacer()
            }

            VStack(alignment: .leading, spacing: 8) {
                ForEach(selectedLines, id: \.self) { line in
                    Text(line)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white)
                }
            }
            .padding(.vertical, 6)

            HStack {
                Text("SUR MUSIC")
                    .font(.caption2.weight(.bold))
                    .tracking(1.6)
                    .foregroundStyle(.white.opacity(0.65))
                Spacer()
            }
        }
        .padding(22)
        .background(
            LinearGradient(
                colors: [Color.surAccent.opacity(0.88), Color(red: 0.08, green: 0.08, blue: 0.14)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 24, style: .continuous)
        )
    }

    private func toggleLine(_ line: String) {
        if let idx = selectedLines.firstIndex(of: line) {
            if selectedLines.count > 1 {
                selectedLines.remove(at: idx)
            }
        } else if selectedLines.count < 4 {
            selectedLines.append(line)
        }
    }

    @MainActor
    private func renderCard() {
        let renderer = ImageRenderer(content: quoteCardPreview.frame(width: 360))
        renderer.scale = 3.0
        renderedImage = renderer.uiImage
    }
}
