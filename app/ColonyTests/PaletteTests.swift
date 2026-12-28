import AppKit
import SwiftUI
import Testing
@testable import Colony

@MainActor @Test(arguments: [false, true]) func escClosesThePaletteWhereverFocusIs(clickedTerminal: Bool) async throws {
    let store = Store()
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 600), styleMask: .titled, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    let content = NSHostingView(rootView: ContentView(store: store))
    window.contentView = content
    window.makeKeyAndOrderFront(nil)  // SwiftUI hands out key presses only in a window that was made key.
    defer { window.close() }
    func paletteIsOpen() -> Bool { hasField(content) }

    try await wait { window.firstResponder is NSTextInputClient }  // The terminal takes focus once the window is drawn.
    store.paletteRequest += 1
    try await wait { paletteIsOpen() && window.firstResponder is NSTextView }
    if clickedTerminal {
        // Sent to the view itself: a window drops clicks while the app is in the background, as it is in a test.
        let point = NSPoint(x: 500, y: 100)
        let click = NSEvent.mouseEvent(
            with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
        content.superview?.hitTest(point)?.mouseDown(with: try #require(click))
        try #require(!(window.firstResponder is NSTextView))
    }
    let esc = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
        context: nil, characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53)
    NSApp.sendEvent(try #require(esc))
    try await wait { !paletteIsOpen() }
}

/// The palette's is the only text field in the window.
@MainActor private func hasField(_ view: NSView) -> Bool {
    (view as? NSTextField)?.isEditable == true || view.subviews.contains(where: hasField)
}

@MainActor private func wait(at line: SourceLocation = #_sourceLocation, until done: () -> Bool) async throws {
    for _ in 0..<40 where !done() { try await Task.sleep(for: .milliseconds(50)) }
    try #require(done(), sourceLocation: line)
}
