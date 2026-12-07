import SwiftUI
import Observation

/// Direct SwiftUI port of LastWave-native's `ScrollCollapseTracker` + `ChromeCollapseState` (`ChromeCollapse.kt`),
/// adapted for iOS rubber-band overscroll so releasing your finger never snaps the docked bar back.
@MainActor
@Observable
final class ScrollCollapseModel {
    var isCollapsed: Bool = false
    var collapseProgress: CGFloat = 0

    private let collapseThreshold: CGFloat = 20
    private let expandThreshold: CGFloat = 46
    private var lastClampedOffsetY: CGFloat = 0
    private var hasInitialSample = false
    private var travel: CGFloat = 0

    /// `clampedOffsetY` is already clamped to `[0, maxScrollableOffset]` so iOS rubber-band
    /// bounce on finger release never produces a fake upward scroll delta.
    func onScrollSample(clampedOffsetY: CGFloat, maxOffsetY: CGFloat) {
        if !hasInitialSample {
            hasInitialSample = true
            lastClampedOffsetY = clampedOffsetY
            return
        }

        // Only auto-expand at the very top when the list actually scrolled back to the top
        if clampedOffsetY <= 6 {
            lastClampedOffsetY = clampedOffsetY
            travel = 0
            setCollapsed(false)
            return
        }

        let delta = clampedOffsetY - lastClampedOffsetY // > 0 scrolling down, < 0 scrolling up
        lastClampedOffsetY = clampedOffsetY
        guard abs(delta) > 0.5 else { return }

        // Ignore tiny upward recoil right at the bottom edge unless user scrolls up past expandThreshold
        if travel * delta < 0 {
            travel = 0
        }
        travel += delta

        if !isCollapsed && travel >= collapseThreshold {
            travel = 0
            setCollapsed(true)
        } else if isCollapsed && travel <= -expandThreshold {
            // Only expand when genuinely scrolling up (and not pinned in bottom 4pt recoil zone)
            if maxOffsetY <= 0 || clampedOffsetY < (maxOffsetY - 4) || abs(travel) >= expandThreshold {
                travel = 0
                setCollapsed(false)
            }
        }
    }

    func resetSample() {
        hasInitialSample = false
        travel = 0
    }

    func expand() {
        travel = 0
        setCollapsed(false)
    }

    private func setCollapsed(_ collapsed: Bool) {
        guard isCollapsed != collapsed || collapseProgress != (collapsed ? 1.0 : 0.0) else { return }
        isCollapsed = collapsed
        withAnimation(.spring(response: 0.36, dampingFraction: 0.96)) {
            collapseProgress = collapsed ? 1.0 : 0.0
        }
    }
}

private struct ScrollSample: Equatable {
    let clampedY: CGFloat
    let maxY: CGFloat
}

private struct NonLazyScrollOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

private struct ScrollCollapseEnvironmentKey: EnvironmentKey {
    static let defaultValue: ScrollCollapseModel? = nil
}

extension EnvironmentValues {
    var scrollCollapse: ScrollCollapseModel? {
        get { self[ScrollCollapseEnvironmentKey.self] }
        set { self[ScrollCollapseEnvironmentKey.self] = newValue }
    }
}

private struct ChromeScrollModifier: ViewModifier {
    let coordinateSpaceName: String
    var explicitModel: ScrollCollapseModel?
    @Environment(\.scrollCollapse) private var envModel

    private var activeModel: ScrollCollapseModel? {
        explicitModel ?? envModel
    }

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content
                .onAppear {
                    activeModel?.resetSample()
                }
                .onScrollGeometryChange(for: ScrollSample.self) { geo in
                    let rawY = geo.contentOffset.y + geo.contentInsets.top
                    let maxY = max(0, geo.contentSize.height - geo.containerSize.height + geo.contentInsets.top + geo.contentInsets.bottom)
                    let clampedY = maxY > 0 ? min(max(0, rawY), maxY) : max(0, rawY)
                    return ScrollSample(clampedY: clampedY, maxY: maxY)
                } action: { _, sample in
                    activeModel?.onScrollSample(clampedOffsetY: sample.clampedY, maxOffsetY: sample.maxY)
                }
        } else {
            content
                .coordinateSpace(name: coordinateSpaceName)
                .onAppear {
                    activeModel?.resetSample()
                }
        }
    }
}

extension View {
    /// Tracks clamped (non-rubber-band) scroll offset across the entire scroll range so releasing
    /// a scroll never triggers a false upward bounce undock.
    func trackChromeScroll(coordinateSpaceName: String, model: ScrollCollapseModel? = nil) -> some View {
        modifier(ChromeScrollModifier(coordinateSpaceName: coordinateSpaceName, explicitModel: model))
    }
}

/// Non-lazy top sensor fallback for iOS 17.
struct NonLazyScrollSensor: View {
    let coordinateSpaceName: String
    var model: ScrollCollapseModel?

    var body: some View {
        if #available(iOS 18.0, *) {
            EmptyView()
        } else {
            GeometryReader { geo in
                Color.clear.preference(
                    key: NonLazyScrollOffsetKey.self,
                    value: max(0, -geo.frame(in: .named(coordinateSpaceName)).minY)
                )
            }
            .frame(height: 0)
            .onPreferenceChange(NonLazyScrollOffsetKey.self) { clampedY in
                model?.onScrollSample(clampedOffsetY: clampedY, maxOffsetY: .greatestFiniteMagnitude)
            }
        }
    }
}
