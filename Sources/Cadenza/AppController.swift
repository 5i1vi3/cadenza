import AppKit
import CadenzaCore
import ServiceManagement

/// Ties the keyboard, the engine, the menu bar and the window together.
///
/// Nothing here repeats on a timer. A key press schedules at most one tick, and a tick
/// schedules another only while there is typing left to settle or save.
@MainActor
final class AppController: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var record = Store.load()
    private var engine = Engine()
    private let keyboard = Keyboard()
    private var language = "en"
    private var running = true
    private var recent: [Segment] = []

    private var tick: Timer?
    private var unsaved = false
    private var savedAt = Keyboard.now
    private var relaunching = false

    private var statusItem: NSStatusItem?
    private var panel: Panel?

    // MARK: Life

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = Self.mainMenu()
        updateLanguage()
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(inputSourceChanged), name: Keyboard.languageChanged, object: nil)
        keyboard.onStroke = { [weak self] stroke, time in self?.receive(stroke, at: time) }
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(willSleep), name: NSWorkspace.willSleepNotification, object: nil)
        if Keyboard.isAllowed { keyboard.start() }
        applySettings()
        if !Self.openedAtLogin || !Keyboard.isAllowed { openWindow() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openWindow()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        guard !relaunching else { return }
        keep(engine.close())
        Store.save(record)
    }

    private static var openedAtLogin: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent else { return false }
        return event.eventID == AEEventID(kAEOpenApplication)
            && event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue
                == OSType(keyAELaunchedAsLogInItem)
    }

    // MARK: Counting

    private func receive(_ stroke: Stroke, at time: Double) {
        guard running else { return }
        let result = engine.press(stroke, at: time)
        if let gap = result.gap {
            record.learn(gap, language: language)
            unsaved = true
        }
        keep(result.ended)
        schedule(after: 1)
    }

    private func keep(_ segment: Segment?) {
        guard let segment else { return }
        let time = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: Date())
        record.add(segment, language: language, day: Self.key(time),
                   slot: (time.hour ?? 0) * 2 + ((time.minute ?? 0) >= 30 ? 1 : 0))
        unsaved = true
        engine.limit = record.limit(for: language)

        guard segment.seconds >= record.settings.minimum else { return }
        recent.append(segment)
        // Pace covers the last half minute of counted typing.
        while recent.count > 1, recent.dropFirst().reduce(0, { $0 + $1.seconds }) >= 30 { recent.removeFirst() }
    }

    private static func key(_ c: DateComponents) -> String {
        String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    private static var today: String {
        key(Calendar.current.dateComponents([.year, .month, .day], from: Date()))
    }

    private func schedule(after delay: Double) {
        if let tick {
            // A save may be waiting minutes away. Anything sooner takes its place.
            guard tick.fireDate.timeIntervalSinceNow > delay else { return }
            tick.invalidate()
        }
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.settle() }
        }
        timer.tolerance = delay / 2
        RunLoop.main.add(timer, forMode: .common)
        tick = timer
    }

    private func settle() {
        tick = nil
        keep(engine.settle(at: Keyboard.now))
        updateMenuBar()
        panel?.show(state)

        let wait = 20 - (Keyboard.now - savedAt)
        if unsaved, wait <= 0 { save() }
        if engine.isOpen { schedule(after: 1) } else if unsaved { schedule(after: max(1, wait)) }
    }

    private func save() {
        Store.save(record)
        unsaved = false
        savedAt = Keyboard.now
    }

    @objc private func willSleep() {
        keep(engine.close())
        save()
    }

    @objc private func inputSourceChanged() { updateLanguage() }

    private func updateLanguage() {
        let choice = record.settings.language
        let next = choice == "auto" ? Keyboard.language : choice
        if next != language {
            keep(engine.close())
            recent = []
            language = next
        }
        engine.limit = record.limit(for: language)
        updateMenuBar()
        panel?.show(state)
    }

    private func setRunning(_ on: Bool) {
        guard on != running else { return }
        running = on
        if on, Keyboard.isAllowed { keyboard.start() } else { keep(engine.close()); keyboard.stop() }
        updateMenuBar()
        panel?.show(state)
    }

    // MARK: Menu bar

    private var todayWPM: Double? {
        record.languages[language]?.days[Self.today]?.total.wpm(atLeast: record.settings.minimum)
    }

    private var paceWPM: Double? {
        let time = recent.reduce(0) { $0 + $1.seconds }
        guard time >= 2 else { return nil }
        return Double(recent.reduce(0) { $0 + $1.characters }) / 5 / (time / 60)
    }

    private func applySettings() {
        let wanted: NSApplication.ActivationPolicy = record.settings.dock ? .regular : .accessory
        if NSApp.activationPolicy() != wanted {
            NSApp.setActivationPolicy(wanted)
            if panel != nil { NSApp.activate(ignoringOtherApps: true) }
        }
        if record.settings.menuBar, statusItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.button?.setAccessibilityLabel("Cadenza")
            let menu = NSMenu()
            menu.delegate = self
            item.menu = menu
            statusItem = item
        } else if !record.settings.menuBar, let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
        updateMenuBar()
    }

    private static let systemFont = NSFont.monospacedDigitSystemFont(ofSize: 0, weight: .regular)

    /// The italic from the window. It is loaded from the app itself, not installed on the Mac.
    private static let serifFont: NSFont = {
        guard let url = Bundle.main.url(forResource: "NotoSerif_Condensed-Italic", withExtension: "ttf", subdirectory: "Fonts"),
              let all = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
              let descriptor = all.first else { return systemFont }
        return CTFontCreateWithFontDescriptor(descriptor, 15.5, nil) as NSFont
    }()

    private func updateMenuBar() {
        guard let button = statusItem?.button else { return }
        let speed: Double?
        switch record.settings.menuShows {
        case "icon": speed = nil
        case "today": speed = todayWPM
        default: speed = paceWPM ?? todayWPM
        }
        let title = running ? speed.map { String(Int($0.rounded())) } ?? "" : ""
        let font = record.settings.menuFont == "system" ? Self.systemFont : Self.serifFont
        if button.font !== font { button.font = font }
        if button.title != title { button.title = title }
        let image = title.isEmpty ? Self.glyph : nil
        if button.image !== image { button.image = image }
        button.appearsDisabled = !running || !Keyboard.isAllowed
    }

    /// A rising line with a pause in it.
    private static let glyph: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            let path = NSBezierPath()
            path.move(to: NSPoint(x: 2, y: 5)); path.line(to: NSPoint(x: 7, y: 7.5))
            path.move(to: NSPoint(x: 11, y: 9.5)); path.line(to: NSPoint(x: 16, y: 13))
            path.lineWidth = 1.8
            path.lineCapStyle = .round
            path.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }()

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let speed = todayWPM.map { "\(Int($0.rounded())) raw wpm today" } ?? "Nothing typed yet today"
        menu.addItem(withTitle: Keyboard.isAllowed ? speed : "Needs Input Monitoring", action: nil, keyEquivalent: "")
        menu.addItem(.separator())
        let count = menu.addItem(withTitle: "Count My Typing", action: #selector(toggleRunning), keyEquivalent: "")
        count.state = running ? .on : .off
        menu.addItem(withTitle: "Open Cadenza", action: #selector(openWindow), keyEquivalent: "")
        menu.addItem(withTitle: "Take a Typing Test", action: #selector(openTest), keyEquivalent: "")
        menu.addItem(withTitle: "Hide from Menu Bar", action: #selector(hideMenuBar), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Cadenza", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        for item in menu.items where item.action != nil && item.action != #selector(NSApplication.terminate(_:)) {
            item.target = self
        }
    }

    @objc private func toggleRunning() { setRunning(!running) }

    @objc private func hideMenuBar() {
        record.settings.menuBar = false
        save()
        // Let the menu finish closing before its item goes away.
        DispatchQueue.main.async { self.applySettings(); self.panel?.show(self.state) }
    }

    // MARK: Window

    @objc private func openTest() {
        openWindow()
        panel?.startTest()
    }

    @objc private func openWindow() {
        if panel == nil {
            let panel = Panel()
            panel.onMessage = { [weak self] in self?.handle($0) }
            panel.onToggle = { [weak self] in self?.toggleRunning() }
            panel.onClose = { [weak self] in self?.panel = nil }
            self.panel = panel
        }
        panel?.match(record.settings)
        panel?.present()
    }

    private var state: [String: Any] {
        [
            "record": (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(record))) ?? [:],
            "now": [
                "language": language, "running": running, "permission": Keyboard.isAllowed,
                "login": SMAppService.mainApp.status == .enabled,
            ] as [String: Any],
        ]
    }

    private func handle(_ message: [String: Any]) {
        switch message["do"] as? String {
        case "ready":
            keep(engine.settle(at: Keyboard.now))
            panel?.show(state)
            panel?.pageIsReady()
            return
        case "settings":
            guard let raw = message["settings"], let data = try? JSONSerialization.data(withJSONObject: raw),
                  let settings = try? JSONDecoder().decode(Settings.self, from: data) else { return }
            record.settings = settings
            save()
            applySettings()
            panel?.match(settings)
            updateLanguage()
            return
        case "baseline":
            guard let code = message["language"] as? String, let wpm = message["wpm"] as? Double else { return }
            record.languages[code, default: Language()].baseline = wpm > 0
                ? Baseline(wpm: min(300, wpm), date: Self.today, source: message["source"] as? String ?? "entered") : nil
            save()
        case "running":
            setRunning(message["on"] as? Bool ?? true)
            return
        case "login":
            do {
                if message["on"] as? Bool == true { try SMAppService.mainApp.register() }
                else { try SMAppService.mainApp.unregister() }
            } catch { NSSound.beep() }
        case "permission":
            CGRequestListenEventAccess()
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
                NSWorkspace.shared.open(url)
            }
        case "relaunch":
            relaunch()
            return
        case "reveal":
            save()
            NSWorkspace.shared.activateFileViewerSelecting([Store.file])
        case "erase":
            let settings = record.settings
            _ = engine.close()
            recent = []
            record = Record()
            record.settings = settings
            save()
            updateLanguage()
        default:
            return
        }
        panel?.show(state)
    }

    /// macOS applies a new Input Monitoring grant only to a fresh process.
    private func relaunch() {
        save()
        relaunching = true
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "sleep 0.6; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        try? process.run()
        NSApp.terminate(nil)
    }

    /// Never seen while the app is menu-bar-only, but it is what makes ⌘C, ⌘V, ⌘W and ⌘Q work.
    private static func mainMenu() -> NSMenu {
        let main = NSMenu()
        func add(_ title: String, _ items: [(String, Selector, String)]) {
            let menu = NSMenu(title: title)
            for (name, action, key) in items { menu.addItem(withTitle: name, action: action, keyEquivalent: key) }
            main.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = menu
        }
        add("Cadenza", [("Hide Cadenza", #selector(NSApplication.hide(_:)), "h"),
                        ("Quit Cadenza", #selector(NSApplication.terminate(_:)), "q")])
        add("Edit", [("Undo", Selector(("undo:")), "z"), ("Cut", #selector(NSText.cut(_:)), "x"),
                     ("Copy", #selector(NSText.copy(_:)), "c"), ("Paste", #selector(NSText.paste(_:)), "v"),
                     ("Select All", #selector(NSText.selectAll(_:)), "a")])
        add("Test", [("Take a Typing Test", #selector(openTest), "t")])
        add("Window", [("Close", #selector(NSWindow.performClose(_:)), "w"),
                       ("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")])
        return main
    }
}
