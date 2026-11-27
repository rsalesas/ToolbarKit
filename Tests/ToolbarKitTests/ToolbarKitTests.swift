import AppKit
import SwiftUI
import Testing
@testable import ToolbarKit

@Test func versionIsSet() {
    #expect(!ToolbarKit.version.isEmpty)
}

@Test(arguments: [
    ("Maximize", false, DoubleClickAction.zoom),
    ("Fill", false, .zoom),
    ("Minimize", false, .minimize),
    ("None", false, .none),
    (nil, false, .zoom),
    (nil, true, .minimize),
    ("Maximize", true, .zoom),
] as [(String?, Bool, DoubleClickAction)])
func doubleClickFollowsSystemSetting(value: String?, legacy: Bool, expected: DoubleClickAction) {
    #expect(DoubleClickAction(defaultsValue: value, legacyMinimize: legacy) == expected)
}

@Test func sizesBorrowTheSystemToolbarStyles() {
    #expect(TitlebarSize.small.toolbarStyle == .unifiedCompact)
    #expect(TitlebarSize.large.toolbarStyle == .unified)
    #expect(TitlebarSize.small.titlePointSize < TitlebarSize.large.titlePointSize)
}

@Test func barStartsAfterTheZoomButton() {
    #expect(TitlebarMetrics.leadingInset(zoomButtonMaxX: 74) == 74 + TitlebarMetrics.gapAfterWindowButtons)
    #expect(TitlebarMetrics.leadingInset(zoomButtonMaxX: nil) == TitlebarMetrics.gapAfterWindowButtons)
}

/// A titlebar view hosted in a window with no titlebar — how tests and snapshots
/// usually host a view — must lay out rather than throw. AppKit raises
/// NSInternalInconsistencyException for a titlebar accessory on a borderless window,
/// which took down every test run of an app that used `.titlebar`.
@MainActor
@Test func aBorderlessWindowIsLeftAlone() {
    let host = NSHostingView(rootView: Text("Content").titlebar { Text("Bar") })
    host.frame = NSRect(x: 0, y: 0, width: 400, height: 300)
    let window = NSWindow(contentRect: host.frame, styleMask: [.borderless],
                          backing: .buffered, defer: false)
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(0.1))
    // Not `titlebarAccessoryViewControllers`: on a borderless window even reading it
    // throws. Untouched is what matters — no toolbar, no style changes.
    #expect(window.toolbar == nil)
    #expect(window.styleMask == [.borderless])
}

/// What the bar's content saw last: SwiftUI's colour scheme, and the appearance
/// AppKit views in the bar (a TextField is one) draw with.
@MainActor private final class AppearanceProbe {
    static var scheme: ColorScheme?
    static var viewAppearance: NSAppearance.Name?
}

private struct SchemeProbe: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Text("Bar")
            .onAppear { AppearanceProbe.scheme = scheme }
            .onChange(of: scheme) { AppearanceProbe.scheme = scheme }
            .background(ViewAppearanceProbe())
    }
}

private struct ViewAppearanceProbe: NSViewRepresentable {
    final class Probe: NSView {
        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            AppearanceProbe.viewAppearance = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua])
        }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            AppearanceProbe.viewAppearance = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua])
        }
    }
    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) {}
}

/// Both change the app-wide appearance and share the probe, so one at a time.
@Suite(.serialized) struct AppearanceTests {
    /// Switching light/dark while the window is open must repaint the bar: its
    /// content once kept the colours it launched with (white text on a light bar).
    /// Flipped several times, because the failure depended on timing.
    @MainActor
    @Test func theBarFollowsALightDarkSwitch() {
        let host = NSHostingView(rootView: Text("Content").titlebar { SchemeProbe() })
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400),
                              styleMask: [.titled, .closable, .resizable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFront(nil)
        defer { window.close(); NSApp.appearance = nil }
        func settle() { RunLoop.current.run(until: Date().addingTimeInterval(0.3)) }

        for dark in [true, false, true, false] {
            NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            settle()
            #expect(AppearanceProbe.scheme == (dark ? .dark : .light), "SwiftUI colour scheme in the bar, dark=\(dark)")
            #expect(AppearanceProbe.viewAppearance == (dark ? .darkAqua : .aqua), "AppKit appearance in the bar, dark=\(dark)")
        }
    }

    /// The bar takes light/dark from the window it is in, not from the copy of the
    /// content's environment it is handed: that copy can be stale, and it used to
    /// win, because the environment closest to a view takes precedence.
    @MainActor
    @Test func theBarTakesItsColourSchemeFromTheWindow() {
        let host = NSHostingView(rootView: Text("Content")
            .titlebar { SchemeProbe() }
            .environment(\.colorScheme, .dark))   // a content environment that disagrees with the window
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400),
                              styleMask: [.titled, .closable, .resizable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }
        AppearanceProbe.scheme = nil
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        #expect(AppearanceProbe.scheme == .light)
    }
}
