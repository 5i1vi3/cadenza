import AppKit
import CadenzaCore
import WebKit

/// The window. It exists only while it is open: closing it also ends WebKit's processes,
/// so in the background Cadenza is just the event tap and a few counters.
///
/// The controls are a real toolbar, so macOS 26 and later draw them in Liquid Glass.
@MainActor
final class Panel: NSObject, NSWindowDelegate, WKNavigationDelegate, NSToolbarDelegate {
    var onMessage: (([String: Any]) -> Void)?
    var onToggle: (() -> Void)?
    var onClose: (() -> Void)?

    private let window: NSWindow
    private let page: WKWebView
    private let home = Bundle.main.url(forResource: "index", withExtension: "html")

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        // Key sounds in the typing test follow key presses, which WebKit doesn't always count as a click.
        configuration.mediaTypesRequiringUserActionForPlayback = []
        page = WKWebView(frame: .zero, configuration: configuration)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 780, height: 760),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: true)
        super.init()

        page.configuration.userContentController.add(Relay(self), name: "cadenza")
        page.navigationDelegate = self
        page.setValue(false, forKey: "drawsBackground")

        window.title = "Cadenza"
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 680, height: 480)
        window.delegate = self
        window.contentView = page

        let toolbar = NSToolbar(identifier: "Cadenza")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        toolbar.centeredItemIdentifiers = [.range]
        window.toolbar = toolbar
        window.toolbarStyle = .unified

        if let screen = NSScreen.main?.visibleFrame, screen.height < window.frame.height {
            window.setFrame(NSRect(x: 0, y: 0, width: window.frame.width, height: screen.height - 16), display: false)
        }
        window.center()
        window.setFrameAutosaveName("Cadenza")
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(matchTransparency),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        if let home { page.loadFileURL(home, allowingReadAccessTo: home.deletingLastPathComponent()) }
    }

    func present() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func show(_ state: [String: Any]) {
        var state = state
        // The page runs under the toolbar, so the glass has something to refract.
        state["top"] = Double(page.bounds.height - window.contentLayoutRect.height)
        call("window.cadenza && cadenza.receive(value)", with: state)
        if let now = state["now"] as? [String: Any] { setRunning(now["running"] as? Bool ?? true) }
    }

    /// Colors the window behind the page, and sets the toolbar light or dark to suit.
    func match(_ settings: Settings) {
        guard let ground = NSColor(hex: settings.ground) else { return }
        window.backgroundColor = ground
        // "auto" follows the system, so the window must not override it.
        let light = 0.2126 * ground.redComponent + 0.7152 * ground.greenComponent + 0.0722 * ground.blueComponent > 0.55
        window.appearance = settings.theme == "auto" ? nil : NSAppearance(named: light ? .aqua : .darkAqua)
    }

    /// WebKit reports Reduce Motion and Increase Contrast to pages, but not Reduce Transparency.
    @objc private func matchTransparency() {
        guard isReady else { return }
        call("cadenza.solid(value)", with: NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency)
    }

    private func call(_ script: String, with value: Any) {
        page.callAsyncJavaScript(script, arguments: ["value": value], in: nil, in: .page, completionHandler: nil)
    }

    // MARK: Toolbar

    private static let ranges = ["today", "month", "year"]
    private static let looks = ["facade", "office", "signature"]

    private lazy var rangeItem: NSToolbarItemGroup = {
        let titles = ["Today", "30 days", "Year"]
        let group = NSToolbarItemGroup(itemIdentifier: .range, titles: titles, selectionMode: .selectOne,
                                       labels: titles, target: self, action: #selector(pickRange))
        group.selectedIndex = 0
        return group
    }()

    private lazy var lookSwitch: LookSwitch = {
        let control = LookSwitch([("sun.max.fill", "Facade, light"), ("sun.horizon.fill", "Office, dusk"),
                                  ("moon.fill", "Signature, midnight")])
        control.onPick = { [weak self] index in self?.call("cadenza.look(value)", with: Self.looks[index]) }
        return control
    }()

    private lazy var lookItem: NSToolbarItem = {
        let item = NSToolbarItem(itemIdentifier: .look)
        item.label = "Theme"
        item.view = lookSwitch
        // The switch is its own glass. Without this, macOS would put a second pane behind it.
        item.isBordered = false
        return item
    }()

    /// Beside the title: a downbeat while counting, a caesura when paused, a swing during a test.
    private let markView = NSImageView(frame: NSRect(x: 0, y: 0, width: 22, height: 22))
    private lazy var markItem: NSToolbarItem = {
        let item = NSToolbarItem(itemIdentifier: .mark)
        item.label = "Status"
        item.view = markView
        item.isBordered = false
        item.isNavigational = true
        markView.wantsLayer = true
        markView.widthAnchor.constraint(equalToConstant: 22).isActive = true
        markView.heightAnchor.constraint(equalToConstant: 22).isActive = true
        return item
    }()
    private var marked = ""

    private func mark(_ name: String, lead: String, rest: String) {
        guard marked != name + lead + rest, let mark = Mark(rawValue: name) else { return }
        marked = name + lead + rest
        let fade = CATransition()
        fade.duration = 0.3
        markView.layer?.add(fade, forKey: nil)
        markView.image = mark.image(size: 20, lead: NSColor(hex: lead), rest: NSColor(hex: rest))
        let meaning = ["downbeat": "Counting", "caesura": "Paused", "swing": "Typing test"][name]
        markView.toolTip = meaning
        markView.setAccessibilityLabel(meaning)
    }

    /// The page is not on a Mac's own drawing system, so it gets Apple's symbols from here, as masks it can tint.
    private static let symbols: [String: String] = [
        "chevron": "chevron.up.chevron.down", "options": "slider.horizontal.3",
        "new": "arrow.clockwise", "sound": "speaker.wave.2.fill",
    ].compactMapValues { name in
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 44, weight: .medium)),
              let data = symbol.tiffRepresentation, let bitmap = NSBitmapImageRep(data: data),
              let png = bitmap.representation(using: .png, properties: [:]) else { return nil }
        return "data:image/png;base64," + png.base64EncodedString()
    }

    private lazy var runItem = button(.run, "pause", "Pause counting", #selector(toggle))
    private lazy var testItem = button(.test, "timer", "Typing test", #selector(startTest))
    private lazy var settingsItem = button(.settings, "gearshape", "Settings", #selector(toggleSettings))

    private func button(_ id: NSToolbarItem.Identifier, _ symbol: String, _ label: String, _ action: Selector) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: id)
        item.isBordered = true
        item.target = self
        item.action = action
        dress(item, symbol, label)
        return item
    }

    private func dress(_ item: NSToolbarItem, _ symbol: String, _ label: String) {
        guard item.label != label else { return }
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        item.label = label
        item.toolTip = label
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.mark, .flexibleSpace, .range, .flexibleSpace, .look, .test, .run, .settings]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        switch id {
        case .mark: return markItem
        case .range: return rangeItem
        case .look: return lookItem
        case .run: return runItem
        case .settings: return settingsItem
        case .test: return testItem
        default: return nil
        }
    }

    @objc private func pickRange() {
        guard Self.ranges.indices.contains(rangeItem.selectedIndex) else { return }
        call("cadenza.range(value)", with: Self.ranges[rangeItem.selectedIndex])
    }

    @objc private func toggle() { onToggle?() }
    private var isReady = false
    private var wantsTest = false

    /// Opens the test, or notes that it was asked for while the page is still loading.
    @objc func startTest() {
        if isReady { call("cadenza.test()", with: true) } else { wantsTest = true }
    }

    func pageIsReady() {
        isReady = true
        matchTransparency()
        call("cadenza.symbols(value)", with: Self.symbols)
        if wantsTest { wantsTest = false; startTest() }
    }

    @objc private func toggleSettings() { call("cadenza.settings()", with: true) }

    private func setRunning(_ on: Bool) {
        dress(runItem, on ? "pause" : "play", on ? "Pause counting" : "Count my typing")
    }

    /// The page says what it is showing, and the toolbar follows.
    fileprivate func receive(_ message: [String: Any]) {
        guard message["do"] as? String == "view" else { onMessage?(message); return }
        rangeItem.selectedIndex = Self.ranges.firstIndex(of: message["range"] as? String ?? "") ?? -1
        lookSwitch.select(Self.looks.firstIndex(of: message["look"] as? String ?? ""))
        if let name = message["mark"] as? String, let lead = message["lead"] as? String, let rest = message["rest"] as? String {
            mark(name, lead: lead, rest: rest)
        }
        let isHome = message["view"] as? String == "home"
        dress(settingsItem, isHome ? "gearshape" : "checkmark", isHome ? "Settings" : "Done")
    }

    // MARK: Window and page

    func windowWillClose(_ notification: Notification) {
        page.configuration.userContentController.removeScriptMessageHandler(forName: "cadenza")
        window.toolbar = nil
        window.contentView = nil
        onClose?()
    }

    /// The page is one local file. It goes nowhere else.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        decisionHandler(action.request.url == home ? .allow : .cancel)
    }
}

private extension NSToolbarItem.Identifier {
    static let mark = Self("mark")
    static let range = Self("range")
    static let look = Self("look")
    static let run = Self("run")
    static let test = Self("test")
    static let settings = Self("settings")
}

/// WebKit holds its message handler strongly; this keeps that from holding the panel.
@MainActor
private final class Relay: NSObject, WKScriptMessageHandler {
    weak var panel: Panel?
    init(_ panel: Panel) { self.panel = panel }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        if let body = message.body as? [String: Any] { panel?.receive(body) }
    }
}
