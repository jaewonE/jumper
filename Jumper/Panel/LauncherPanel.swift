import AppKit
import SwiftUI

/// The launcher window: a floating, non-activating panel. It takes key
/// input without bringing Jumper to the front, so the app the user was in
/// stays frontmost when the panel goes away.
@MainActor
final class LauncherPanel: NSPanel {
    let controller: LauncherController
    /// The rounded layer the animation scales; the SwiftUI view sits in it.
    private let surface = NSView()
    private(set) var animator: PanelAnimator!
    private let editor = QueryFieldEditor()
    private var monitors: [Any] = []
    private let mediaF3 = MediaKeyF3()
    /// The panel keeps its top edge where it is while its height changes.
    private var topEdge: CGFloat?

    init(controller: LauncherController) {
        self.controller = controller
        super.init(contentRect: NSRect(x: 0, y: 0, width: Metrics.panelWidth, height: 120),
                   styleMask: [.nonactivatingPanel], backing: .buffered, defer: false)
        configureWindow()
        buildContent()
        wireEditor()
        controller.isPanelVisible = { [weak self] in self?.isShown ?? false }
        controller.closePanel = { [weak self] in self?.hidePanel() }
        controller.refocusQuery = { [weak self] in self?.focusQuery(selectingAll: false) }
        controller.panelDidChangeContent = { [weak self] in
            // During and after `make`, stay above whatever the new action opened.
            guard let self, self.isShown, self.controller.keepsWindowOpen else { return }
            self.orderFrontRegardless()
        }
        mediaF3.onPress = { [weak self] in self?.controller.openSettings() }
    }

    private func configureWindow() {
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = true
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        // The system animation draws the unmasked rectangle's shadow rim
        // over the rounded corners. PanelAnimator animates instead.
        animationBehavior = .none
        alphaValue = 0
        delegate = self
    }

    private func buildContent() {
        let root = NSView()
        root.wantsLayer = true
        contentView = root
        let host = NSHostingView(rootView: LauncherView(controller: controller))
        for (child, parent) in [(surface, root), (host as NSView, surface)] {
            child.translatesAutoresizingMaskIntoConstraints = false
            parent.addSubview(child)
            NSLayoutConstraint.activate([
                child.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
                child.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
                child.topAnchor.constraint(equalTo: parent.topAnchor),
                child.bottomAnchor.constraint(equalTo: parent.bottomAnchor),
            ])
        }
        surface.wantsLayer = true
        PanelOutline.apply(to: surface, corner: Metrics.panelCorner)
        animator = PanelAnimator(window: self, scaledView: surface)
    }

    private func wireEditor() {
        editor.isFieldEditor = true
        editor.isLocked = { [weak controller] in controller?.state.isFieldReadOnly ?? false }
        editor.isCursorHidden = { [weak controller] in controller?.state.isCursorHidden ?? false }
        editor.onCompositionChange = { [weak controller] text in
            controller?.textChanged(QueryText.value(text))
        }
    }

    /// Visible, or fading in.
    var isShown: Bool { isVisible && !animator.isClosing }

    /// A borderless panel must say it can take the keys.
    override var canBecomeKey: Bool { true }

    // MARK: - Open and close

    func showPanel() {
        if isShown {
            makeKeyAndOrderFront(nil)
            focusQuery(selectingAll: false)
            return
        }
        // Keep the window where it is when reversing an in-progress close.
        let resumingClose = isVisible && animator.isClosing
        controller.willShow()
        if !resumingClose { placePanel() }
        updateContentHeightLimit()
        makeKeyAndOrderFront(nil)
        animator.open()
        focusQuery(selectingAll: true)
        controller.didShow()
    }

    func hidePanel() {
        guard isVisible, !animator.isClosing else { return }
        rememberPosition()
        animator.close { [weak self] in
            guard let self else { return }
            self.orderOut(nil)
            self.controller.didHide()
        }
    }

    func toggle() {
        switch (isShown, isKeyWindow) {
        case (true, true): hidePanel()
        case (true, false):
            makeKeyAndOrderFront(nil)
            focusQuery(selectingAll: false)
        default: showPanel()
        }
    }

    /// Saves the current position when it changed, in either placement mode.
    func rememberPosition() {
        guard topEdge != nil || isVisible else { return }
        let position = PanelPosition(
            x: Double(frame.minX.rounded()),
            top: Double((topEdge ?? frame.maxY).rounded())
        )
        controller.updateConfig { $0.lastPanelPosition = position }
    }

    /// Places the panel according to `panelPlacement` on the screen under the mouse
    /// (or at the saved position if its query bar fits on a connected screen).
    private func placePanel() {
        let mouse = NSEvent.mouseLocation
        let screens = NSScreen.screens
        guard let activeScreen = screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }
        let position = PanelPosition.resolve(
            placement: controller.config.panelPlacement,
            saved: controller.config.lastPanelPosition,
            activeVisibleFrame: activeScreen.visibleFrame,
            visibleFrames: screens.map(\.visibleFrame),
            panelWidth: frame.width,
            panelHeight: firstScreenHeight,
            barHeight: Metrics.barHeight
        )
        topEdge = CGFloat(position.top)
        setFrameOrigin(NSPoint(x: CGFloat(position.x), y: CGFloat(position.top) - frame.height))
    }

    private var firstScreenHeight: CGFloat {
        let screen = controller.state.firstScreen
        return Metrics.firstScreenHeight(hasActions: !screen.actions.isEmpty, showsGrid: screen.showsAppGrid)
    }

    private func screenForPanel() -> NSScreen? {
        if let topEdge {
            let anchor = NSPoint(x: frame.midX, y: topEdge - Metrics.barHeight / 2)
            if let screen = NSScreen.screens.first(where: { $0.frame.contains(anchor) }) {
                return screen
            }
        }
        if let screen = self.screen { return screen }
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main
    }

    /// Shrinks the grid and output height caps when the screen below `topEdge` is short.
    private func updateContentHeightLimit() {
        guard let area = screenForPanel()?.visibleFrame else { return }
        let top = topEdge ?? CGFloat(PanelPosition.topCenter(in: area, panelWidth: frame.width, panelHeight: firstScreenHeight).top)
        // Reserve room for the query bar, hairline, footer and a bottom margin.
        let reserved: CGFloat = Metrics.barHeight + 60
        let available = max(0, top - area.minY - reserved)
        if abs(controller.availableBodyHeight - available) > 0.5 {
            controller.availableBodyHeight = available
        }
    }

    /// Puts the caret in the query field, retrying briefly while SwiftUI
    /// is still creating it.
    func focusQuery(selectingAll: Bool, attempts: Int = 10) {
        guard let field = controller.queryField, field.window === self else {
            guard attempts > 0 else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak self] in
                self?.focusQuery(selectingAll: selectingAll, attempts: attempts - 1)
            }
            return
        }
        if firstResponder !== field.currentEditor() { makeFirstResponder(field) }
        guard let text = field.currentEditor() else { return }
        let end = (field.stringValue as NSString).length
        text.selectedRange = selectingAll ? NSRange(location: 0, length: end) : NSRange(location: end, length: 0)
    }

    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        var rect = frameRect
        if let topEdge { rect.origin.y = topEdge - rect.height }
        super.setFrame(rect, display: flag)
    }

    // MARK: - Focus

    override func resignKey() {
        super.resignKey()
        // `make` keeps the panel up while it works and after, so the answer
        // stays readable over what the new action opened.
        if !controller.keepsWindowOpen { hidePanel() }
    }

    override func makeKeyAndOrderFront(_ sender: Any?) {
        super.makeKeyAndOrderFront(sender)
        startWatching()
    }

    override func orderOut(_ sender: Any?) {
        stopWatching()
        super.orderOut(sender)
    }

    // MARK: - Keys and clicks the field does not handle

    private func startWatching() {
        guard monitors.isEmpty else { return }
        if let keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            guard let self, event.window === self else { return event }
            return self.handleKey(event) ? nil : event
        }) { monitors.append(keys) }
        // A click in another app closes a panel that stayed up after `make`.
        if let clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.outsideClick() }
        }) { monitors.append(clicks) }
        mediaF3.start()
    }

    private func stopWatching() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        mediaF3.stop()
    }

    private func outsideClick() {
        guard isShown, !isKeyWindow, !controller.state.isBusy else { return }
        hidePanel()
    }

    /// F3, and the ⌘ shortcuts. A non-activating panel has no Edit menu,
    /// so the editing commands are sent along by hand.
    private func handleKey(_ event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let text = firstResponder as? NSTextView
        if event.keyCode == KeyCode.f3 && mods.subtracting([.function, .numericPad]).isEmpty {
            controller.openSettings()
            return true
        }
        guard mods.contains(.command), text?.hasMarkedText() != true else { return false }
        let shift = mods.contains(.shift)
        func send(_ action: Selector) { NSApp.sendAction(action, to: nil, from: nil) }

        switch event.keyCode {
        case KeyCode.returnKey, KeyCode.enter: controller.send(.commandEnter)
        case KeyCode.c where shift: controller.send(.copyAll)
        case KeyCode.delete: send(#selector(NSTextView.deleteToBeginningOfLine(_:)))
        case KeyCode.z: send(Selector(shift ? "redo:" : "undo:"))
        case KeyCode.a: send(#selector(NSText.selectAll(_:)))
        case KeyCode.x: send(#selector(NSText.cut(_:)))
        case KeyCode.c:
            let nothingSelected = (text?.selectedRange().length ?? 0) == 0
            if controller.state.phase == .output, let line = controller.state.outputSelection, nothingSelected {
                controller.copyOutputLine(line)
            } else {
                send(#selector(NSText.copy(_:)))
            }
        case KeyCode.v: send(#selector(NSText.paste(_:)))
        case KeyCode.comma: controller.openSettings()
        default: return false
        }
        return true
    }
}

extension LauncherPanel: NSWindowDelegate {
    func windowDidMove(_ notification: Notification) {
        topEdge = frame.maxY
        updateContentHeightLimit()
    }

    func windowDidChangeScreen(_ notification: Notification) {
        updateContentHeightLimit()
    }

    func windowWillReturnFieldEditor(_ sender: NSWindow, to client: Any?) -> Any? {
        client is QueryTextField ? editor : nil
    }
}

/// Virtual key codes used here (ANSI layout).
enum KeyCode {
    static let a: UInt16 = 0, c: UInt16 = 8, v: UInt16 = 9, x: UInt16 = 7, z: UInt16 = 6
    static let returnKey: UInt16 = 36, enter: UInt16 = 76, delete: UInt16 = 51, comma: UInt16 = 43
    static let tab: UInt16 = 48, escape: UInt16 = 53
    static let f3: UInt16 = 99
    /// What the F3 key sends as its Mission Control media key.
    static let missionControl: UInt16 = 160
}
