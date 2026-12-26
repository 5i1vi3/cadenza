import AppKit
import CadenzaCore
import Carbon.HIToolbox

/// Listens for key presses in every app and reports only what kind each was and when.
///
/// The tap is listen-only: it cannot change, delay or block a key. macOS itself hides
/// password fields from it. The key code is looked at once, in `kind(of:)`, and dropped.
@MainActor
final class Keyboard {
    var onStroke: ((Stroke, Double) -> Void)?
    private var tap: CFMachPort?

    static var isAllowed: Bool { CGPreflightListenEventAccess() }

    /// Seconds since startup, on the clock that key events are stamped with.
    nonisolated static var now: Double { Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e9 }

    func start() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true); return }
        let callback: CGEventTapCallBack = { _, type, event, info in
            if let info {
                let keyboard = Unmanaged<Keyboard>.fromOpaque(info).takeUnretainedValue()
                MainActor.assumeIsolated { keyboard.receive(type, event) }
            }
            return Unmanaged.passUnretained(event)
        }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
            eventsOfInterest: CGEventMask(1 << CGEventType.keyDown.rawValue),
            callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        self.tap = tap
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
    }

    private func receive(_ type: CGEventType, _ event: CGEvent) {
        if type == .tapDisabledByTimeout {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }
        guard type == .keyDown else { return }
        onStroke?(Self.kind(of: event), Self.time(of: event))
    }

    private static func kind(of event: CGEvent) -> Stroke {
        let flags = event.flags
        guard !flags.contains(.maskCommand), !flags.contains(.maskControl),
              event.getIntegerValueField(.keyboardEventAutorepeat) == 0 else { return .boundary }
        let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
        if code == kVK_Delete { return flags.contains(.maskAlternate) ? .boundary : .deletion }
        return notText.contains(code) ? .boundary : .text
    }

    private static let notText: Set<Int> = [
        kVK_Tab, kVK_Escape, kVK_ForwardDelete, kVK_Help, kVK_Home, kVK_End, kVK_PageUp, kVK_PageDown,
        kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow, kVK_ANSI_KeypadClear,
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
        kVK_VolumeUp, kVK_VolumeDown, kVK_Mute,
    ]

    /// The event's own timestamp, so a busy moment on this side can't distort a gap.
    /// It is documented as nanoseconds, but some systems stamp it in Mach ticks, so the
    /// unit is whichever puts it closer to the present.
    private static func time(of event: CGEvent) -> Double {
        let stamp = Double(event.timestamp)
        let asNanoseconds = stamp / 1e9
        let asTicks = stamp * secondsPerTick
        let present = now
        let best = abs(present - asNanoseconds) <= abs(present - asTicks) ? asNanoseconds : asTicks
        return abs(present - best) < 5 ? best : present
    }

    private static let secondsPerTick: Double = {
        var base = mach_timebase_info_data_t()
        mach_timebase_info(&base)
        return Double(base.numer) / Double(base.denom) / 1e9
    }()

    /// The language of the current input source: "en", "de", "zh-Hant".
    static var language: String {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(source, kTISPropertyInputSourceLanguages) else { return "en" }
        let languages = Unmanaged<CFArray>.fromOpaque(pointer).takeUnretainedValue() as? [String]
        guard let first = languages?.first, !first.isEmpty else { return "en" }
        return first.hasPrefix("zh") ? "zh-Hant" : String(first.prefix { $0 != "-" })
    }

    static let languageChanged = Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String)
}
