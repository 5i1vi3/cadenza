import AppKit
import WebKit

/// The window. It exists only while it is open: closing it also ends WebKit's processes,
/// so in the background Cadenza is just the event tap and a few counters.
@MainActor
final class Panel: NSObject, NSWindowDelegate, WKNavigationDelegate {
    var onMessage: (([String: Any]) -> Void)?
    var onClose: (() -> Void)?

    private let window: NSWindow
    private let page: WKWebView
    private let home = Bundle.main.url(forResource: "index", withExtension: "html")

    /// The page's background as "#rrggbb"; it also fills the title bar.
    var ground = "" {
        didSet {
            guard ground != oldValue, let value = UInt32(ground.dropFirst(), radix: 16) else { return }
            window.backgroundColor = NSColor(
                srgbRed: CGFloat(value >> 16 & 255) / 255, green: CGFloat(value >> 8 & 255) / 255,
                blue: CGFloat(value & 255) / 255, alpha: 1)
        }
    }

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        page = WKWebView(frame: .zero, configuration: configuration)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 800),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: true)
        super.init()

        page.configuration.userContentController.add(Relay(self), name: "cadenza")
        page.navigationDelegate = self
        page.setValue(false, forKey: "drawsBackground")

        window.title = "Cadenza"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 420, height: 480)
        window.delegate = self

        // The page starts below the title bar; the window's color fills in behind it.
        let content = NSView()
        page.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(page)
        window.contentView = content
        if let guide = window.contentLayoutGuide as? NSLayoutGuide {
            NSLayoutConstraint.activate([
                page.topAnchor.constraint(equalTo: guide.topAnchor),
                page.bottomAnchor.constraint(equalTo: content.bottomAnchor),
                page.leadingAnchor.constraint(equalTo: content.leadingAnchor),
                page.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            ])
        }
        if let screen = NSScreen.main?.visibleFrame, screen.height < window.frame.height {
            window.setContentSize(NSSize(width: 760, height: screen.height - 28))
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
        page.callAsyncJavaScript("window.cadenza && cadenza.receive(state)", arguments: ["state": state],
                                 in: nil, in: .page, completionHandler: nil)
    }

    func windowWillClose(_ notification: Notification) {
        page.configuration.userContentController.removeScriptMessageHandler(forName: "cadenza")
        window.contentView = nil
        onClose?()
    }

    /// The page is one local file. It goes nowhere else.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        decisionHandler(action.request.url == home ? .allow : .cancel)
    }
}

/// WebKit holds its message handler strongly; this keeps that from holding the panel.
@MainActor
private final class Relay: NSObject, WKScriptMessageHandler {
    weak var panel: Panel?
    init(_ panel: Panel) { self.panel = panel }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        if let body = message.body as? [String: Any] { panel?.onMessage?(body) }
    }
}
