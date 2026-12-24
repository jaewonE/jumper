import AppKit
import QuartzCore

/// Opens and closes the panel (DESIGN 8): fade in and grow from 96% over
/// 120 ms, easing out; fade out and shrink to 98% over 80 ms. Driven frame
/// by frame so a close can turn back into an open from wherever it is.
///
/// The window fades as a whole. Only the panel's content layer is scaled,
/// and the shadow is retraced each frame so it follows the smaller shape.
@MainActor
final class PanelAnimator {
    private weak var window: NSWindow?
    private weak var scaledView: NSView?

    /// 0 hidden … 1 shown, before easing.
    private(set) var progress: Double = 0
    private var target: Double = 0
    private var timer: Timer?
    private var lastTick: CFTimeInterval = 0
    private var completion: (() -> Void)?

    static var openDuration: Double = 0.12
    static var closeDuration: Double = 0.08
    /// Slows everything down, for checking frames by eye.
    static var slowMotion: Double = {
        Double(ProcessInfo.processInfo.environment["JUMPER_ANIMATION_SLOWMO"] ?? "") ?? 1
    }()

    var isClosing: Bool { target == 0 && timer != nil }
    var isOpening: Bool { target == 1 && timer != nil }

    init(window: NSWindow, scaledView: NSView) {
        self.window = window
        self.scaledView = scaledView
    }

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    func open() {
        target = 1
        completion = nil
        start()
    }

    func close(completion: @escaping () -> Void) {
        target = 0
        self.completion = completion
        start()
    }

    /// Jumps to hidden without animating.
    func reset() {
        timer?.invalidate()
        timer = nil
        progress = 0
        target = 0
        apply()
    }

    private func start() {
        lastTick = CACurrentMediaTime()
        if timer == nil {
            let t = Timer(timeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
        tick()
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let dt = now - lastTick
        lastTick = now
        let duration = (target > progress ? Self.openDuration : Self.closeDuration) * Self.slowMotion
        let step = duration > 0 ? dt / duration : 1
        if target > progress {
            progress = min(target, progress + step)
        } else {
            progress = max(target, progress - step)
        }
        apply()
        if progress == target {
            timer?.invalidate()
            timer = nil
            let done = completion
            completion = nil
            done?()
        }
    }

    private func apply() {
        guard let window else { return }
        let opening = target == 1
        // Ease out on the way in, ease in on the way out: either way, the
        // fast part is near the hidden end.
        let eased = opening ? 1 - pow(1 - progress, 3) : progress * progress * (3 - 2 * progress)
        window.alphaValue = CGFloat(eased)

        guard let view = scaledView, let layer = view.layer else { return }
        let from: Double = opening ? 0.96 : 0.98
        let scale = reduceMotion ? 1 : from + (1 - from) * eased
        let b = view.bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        var t = CATransform3DMakeTranslation(b.width / 2 * (1 - scale), b.height / 2 * (1 - scale), 0)
        t = CATransform3DScale(t, scale, scale, 1)
        layer.transform = scale == 1 ? CATransform3DIdentity : t
        CATransaction.commit()
        window.invalidateShadow()
    }
}
