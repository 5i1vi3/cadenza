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
        guard let value = UInt32(settings.ground.dropFirst(), radix: 16) else { return }
        let parts = [value >> 16 & 255, value >> 8 & 255, value & 255].map { CGFloat($0) / 255 }
        window.backgroundColor = NSColor(srgbRed: parts[0], green: parts[1], blue: parts[2], alpha: 1)
        // "auto" follows the system, so the window must not override it.
        let light = 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2] > 0.55
        window.appearance = settings.theme == "auto" ? nil : NSAppearance(named: light ? .aqua : .darkAqua)
    }

    private func call(_ script: String, with value: Any) {
        page.callAsyncJavaScript(script, arguments: ["value": value], in: nil, in: .page, completionHandler: nil)
    }

    // MARK: Toolbar

    private static let ranges = ["today", "month", "year"]
    private static let looks: [(name: String, title: String, colors: [NSColor])] = [
        ("facade", "Facade", [NSColor(hex: 0xefe7da), NSColor(hex: 0x8a5a2b)]),
        ("office", "Office", [NSColor(hex: 0x2b2e33), NSColor(hex: 0xc9d3dc)]),
        ("signature", "Signature", [NSColor(hex: 0x070725), NSColor(hex: 0xbee9e9)]),
    ]

    private lazy var rangeItem: NSToolbarItemGroup = {
        let titles = ["Today", "30 days", "Year"]
        let group = NSToolbarItemGroup(itemIdentifier: .range, titles: titles, selectionMode: .selectOne,
                                       labels: titles, target: self, action: #selector(pickRange))
        group.selectedIndex = 0
        return group
    }()

    private lazy var lookItem: NSToolbarItemGroup = {
        let group = NSToolbarItemGroup(itemIdentifier: .look, images: Self.looks.map { Self.swatch($0.colors, $0.title) },
                                       selectionMode: .selectOne, labels: Self.looks.map(\.title),
                                       target: self, action: #selector(pickLook))
        for (item, look) in zip(group.subitems, Self.looks) { item.toolTip = look.title }
        return group
    }()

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

    private static func swatch(_ colors: [NSColor], _ title: String) -> NSImage {
        let image = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
            let circle = NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1))
            NSGraphicsContext.saveGraphicsState()
            circle.addClip()
            colors[0].setFill()
            rect.fill()
            let half = NSBezierPath()
            half.move(to: NSPoint(x: 0, y: 0)); half.line(to: NSPoint(x: 16, y: 16)); half.line(to: NSPoint(x: 16, y: 0))
            half.close()
            colors[1].setFill()
            half.fill()
            NSGraphicsContext.restoreGraphicsState()
            NSColor.gray.setStroke()
            circle.lineWidth = 0.75
            circle.stroke()
            return true
        }
        image.accessibilityDescription = title
        return image
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace, .range, .flexibleSpace, .look, .test, .run, .settings]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        switch id {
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

    @objc private func pickLook() {
        guard Self.looks.indices.contains(lookItem.selectedIndex) else { return }
        call("cadenza.look(value)", with: Self.looks[lookItem.selectedIndex].name)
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
        let look = Self.looks.firstIndex { $0.name == message["look"] as? String }
        for index in Self.looks.indices { lookItem.setSelected(index == look, at: index) }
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
    static let range = Self("range")
    static let look = Self("look")
    static let run = Self("run")
    static let test = Self("test")
    static let settings = Self("settings")
}

private extension NSColor {
    convenience init(hex: Int) {
        self.init(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                  blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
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
