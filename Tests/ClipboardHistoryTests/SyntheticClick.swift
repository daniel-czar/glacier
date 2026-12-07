import AppKit

extension NSButton {
    /// Clicks like `performClick(_:)` (enabled check, next state, action) without
    /// its highlight pause. That pause runs a nested AppKit event loop, which
    /// starts AppKit's event thread; from then on every window-server event stops
    /// the main run loop. In the SwiftPM test worker that loop is Swift's async
    /// main, so a stop between tests exits with status 0 before Swift Testing
    /// prints its total. Tests use this, never `performClick(_:)`.
    @MainActor func clickWithoutEventLoop() {
        guard isEnabled else { return }
        setNextState()
        sendAction(action, to: target)
    }
}
