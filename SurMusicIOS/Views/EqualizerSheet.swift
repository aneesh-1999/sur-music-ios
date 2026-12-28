import SwiftUI

struct EqualizerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var eq = EqualizerEngine.shared
    @State private var showImportAlert = false
    @State private var importName = ""
    @State private var importText = ""
    @State private var headphoneSearch = ""

    private var filteredHeadphonePresets: [EQPreset] {
        let q = headphoneSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return EqualizerEngine.headphonePresets }
        return EqualizerEngine.headphonePresets.filter {
            $0.name.lowercased().contains(q) || $0.subtitle.lowercased().contains(q)
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(
                colors: [
                    Color.surAccent.opacity(0.24),
                    Color.indigo.opacity(0.10),
                    .clear
                ],
                startPoint: .top,
                endPoint: .center
            )
            .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    // Top Bar
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Equalizer")
                                .font(.title2.weight(.bold))
                            Text(activePresetName)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()

                        Button {
                            Haptics.light()
                            showImportAlert = true
                        } label: {
                            Text("Import")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .liquidGlassCapsule(interactive: true)
                        }
                        .buttonStyle(SurPressScaleButtonStyle())

                        Button {
                            Haptics.selection()
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
                                eq.reset()
                            }
                        } label: {
                            Text("Reset")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .liquidGlassCapsule(interactive: true)
                        }
                        .buttonStyle(SurPressScaleButtonStyle())

                        Button {
                            Haptics.light()
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.primary)
                                .frame(width: 34, height: 34)
                                .liquidGlassCircle(interactive: true)
                        }
                        .buttonStyle(SurPressScaleButtonStyle(pressedScale: 0.9))
                    }
                    .padding(.top, 10)

                    // Master Enable Toggle Card
                    HStack(spacing: 12) {
                        Image(systemName: "waveform.badge.magnifyingglass")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .background(
                                LinearGradient(
                                    colors: [Color.surAccent, .indigo],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                            )

                        VStack(alignment: .leading, spacing: 2) {
                            Text("15-Band Equalizer")
                                .font(.subheadline.weight(.semibold))
                            Text(eq.isEnabled ? "Active audio shaping" : "Bypassed")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Toggle("", isOn: $eq.isEnabled)
                            .labelsHidden()
                            .tint(Color.surAccent)
                    }
                    .padding(14)
                    .liquidGlass(cornerRadius: 20)

                    // Pro-Audio Interactive 10-Band Curve + Vertical Faders
                    VStack(spacing: 12) {
                        HStack {
                            Text("+12 dB")
                            Spacer()
                            Text("0 dB")
                            Spacer()
                            Text("-12 dB")
                        }
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)

                        // Smooth Frequency Curve + 10 Vertical Fader Channels
                        ZStack {
                            // Horizontal reference gridlines
                            VStack {
                                Divider().opacity(0.35)
                                Spacer()
                                Divider().opacity(0.6)
                                Spacer()
                                Divider().opacity(0.35)
                            }
                            .padding(.vertical, 24)

                            // Smooth Bezier Curve across the 10 bands
                            GeometryReader { geo in
                                let gains = eq.bandGains
                                let count = max(1, gains.count)
                                let stepX = geo.size.width / CGFloat(count)
                                let topPad: CGFloat = 24
                                let usableH = max(40, geo.size.height - topPad * 2)

                                let points: [CGPoint] = gains.enumerated().map { idx, gain in
                                    let norm = CGFloat((12.0 - Double(gain)) / 24.0) // +12 -> 0, -12 -> 1
                                    let x = stepX * (CGFloat(idx) + 0.5)
                                    let y = topPad + (norm * usableH)
                                    return CGPoint(x: x, y: y)
                                }

                                let curvePath = smoothCurvePath(points: points)
                                let fillPath: Path = {
                                    var p = curvePath
                                    if let last = points.last, let first = points.first {
                                        p.addLine(to: CGPoint(x: last.x, y: geo.size.height - topPad))
                                        p.addLine(to: CGPoint(x: first.x, y: geo.size.height - topPad))
                                        p.closeSubpath()
                                    }
                                    return p
                                }()

                                ZStack {
                                    fillPath
                                        .fill(
                                            LinearGradient(
                                                colors: [
                                                    (eq.isEnabled ? Color.surAccent : Color.gray).opacity(0.28),
                                                    .clear
                                                ],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            )
                                        )

                                    curvePath
                                        .stroke(
                                            LinearGradient(
                                                colors: eq.isEnabled ? [Color.surAccent, .cyan, .indigo] : [.gray.opacity(0.5), .gray.opacity(0.3)],
                                                startPoint: .leading,
                                                endPoint: .trailing
                                            ),
                                            style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)
                                        )
                                }
                                .allowsHitTesting(false)
                            }

                            // 15 Interactive Vertical Faders
                            HStack(spacing: 2) {
                                ForEach(0..<EqualizerEngine.frequencies.count, id: \.self) { idx in
                                    verticalBandFader(index: idx)
                                }
                            }
                        }
                        .frame(height: 220)
                    }
                    .padding(16)
                    .liquidGlass(cornerRadius: 22)
                    .opacity(eq.isEnabled ? 1.0 : 0.65)

                    // Sound Presets
                    presetSection(
                        title: "Sound Presets",
                        presets: EqualizerEngine.soundPresets
                    )

                    // Headphone Profiles (Searchable AutoEQ Catalog)
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            TextField("Search headphones (AirPods, Sony, Sennheiser...)", text: $headphoneSearch)
                                .font(.subheadline)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            if !headphoneSearch.isEmpty {
                                Button {
                                    headphoneSearch = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                        presetSection(
                            title: "Headphone AutoEQ (\(filteredHeadphonePresets.count))",
                            presets: filteredHeadphonePresets
                        )
                    }

                    if !eq.customPresets.isEmpty {
                        presetSection(
                            title: "Imported Presets",
                            presets: eq.customPresets
                        )
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
        }
        .background(Color.surSurfaceBackground)
        .alert("Import EQ Preset", isPresented: $showImportAlert) {
            TextField("Preset name (optional)", text: $importName)
            TextField("Paste AutoEQ GraphicEQ, JSON, or 15 numbers", text: $importText)
            Button("Import") {
                if eq.importPreset(from: importText, customName: importName) != nil {
                    Haptics.light()
                }
                importName = ""
                importText = ""
            }
            Button("Cancel", role: .cancel) {
                importName = ""
                importText = ""
            }
        } message: {
            Text("Supports AutoEQ GraphicEQ, EqualizerAPO, JSON, or 15 gain values (-12 to +12 dB).")
        }
    }

    private var activePresetName: String {
        let all = EqualizerEngine.soundPresets + EqualizerEngine.headphonePresets + eq.customPresets
        return all.first(where: { $0.id == eq.selectedPresetID })?.name ?? "Custom"
    }

    private func verticalBandFader(index idx: Int) -> some View {
        let gain = eq.bandGains[idx]
        let freq = EqualizerEngine.frequencies[idx]

        return GeometryReader { geo in
            let trackTop: CGFloat = 24
            let trackBottom: CGFloat = geo.size.height - 24
            let trackH = max(40, trackBottom - trackTop)
            let midY = trackTop + trackH / 2
            let norm = CGFloat((12.0 - Double(gain)) / 24.0)
            let knobY = trackTop + norm * trackH

            ZStack {
                // Vertical track rail
                Capsule()
                    .fill(Color.primary.opacity(0.10))
                    .frame(width: 4, height: trackH)
                    .position(x: geo.size.width / 2, y: midY)

                // Active gain bar from center 0 dB line
                Capsule()
                    .fill(eq.isEnabled ? Color.surAccent : Color.gray.opacity(0.5))
                    .frame(width: 4, height: max(2, abs(knobY - midY)))
                    .position(x: geo.size.width / 2, y: (knobY + midY) / 2)

                // Draggable Glass Knob
                Circle()
                    .fill(eq.isEnabled ? Color.white : Color.gray)
                    .frame(width: 16, height: 16)
                    .overlay(
                        Circle()
                            .strokeBorder(eq.isEnabled ? Color.surAccent : .clear, lineWidth: 2.5)
                    )
                    .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
                    .position(x: geo.size.width / 2, y: knobY)

                // Gain dB readout at top
                Text(String(format: "%+.0f", gain))
                    .font(.system(size: 9, weight: .bold).monospacedDigit())
                    .foregroundStyle(abs(gain) > 0.4 && eq.isEnabled ? Color.surAccent : .secondary)
                    .position(x: geo.size.width / 2, y: 9)

                // Frequency label at bottom
                Text(shortFreq(freq))
                    .font(.system(size: 9, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .position(x: geo.size.width / 2, y: geo.size.height - 9)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard eq.isEnabled else { return }
                        let clampedY = min(trackBottom, max(trackTop, value.location.y))
                        let pct = (clampedY - trackTop) / trackH
                        let rawGain = 12.0 - (Double(pct) * 24.0)
                        let snapped = (rawGain * 2.0).rounded() / 2.0
                        eq.setBandGain(index: idx, gain: Float(min(12, max(-12, snapped))))
                    }
            )
        }
        .frame(maxWidth: .infinity)
    }

    private func presetSection(title: String, presets: [EQPreset]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased())
                .font(.caption.weight(.bold))
                .tracking(0.6)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(presets) { preset in
                        let selected = eq.selectedPresetID == preset.id
                        Button {
                            Haptics.light()
                            showImportAlert = true
                        } label: {
                            Text("Import")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .liquidGlassCapsule(interactive: true)
                        }
                        .buttonStyle(SurPressScaleButtonStyle())

                        Button {
                            Haptics.selection()
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                eq.applyPreset(preset)
                            }
                        } label: {
                            Text(preset.name)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .background(
                                    selected ? Color.surAccent : Color.primary.opacity(0.08),
                                    in: Capsule()
                                )
                                .foregroundStyle(selected ? .white : .primary)
                        }
                        .buttonStyle(SurPressScaleButtonStyle())
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .liquidGlass(cornerRadius: 20)
        }
    }

    private func smoothCurvePath(points: [CGPoint]) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        for i in 1..<points.count {
            let prev = points[i - 1]
            let curr = points[i]
            let midX = (prev.x + curr.x) / 2
            path.addCurve(
                to: curr,
                control1: CGPoint(x: midX, y: prev.y),
                control2: CGPoint(x: midX, y: curr.y)
            )
        }
        return path
    }

    private func shortFreq(_ hz: Float) -> String {
        hz >= 1000 ? "\(Int(hz / 1000))K" : "\(Int(hz))"
    }
}
