import AppKit

// The main thread is the main actor; older compilers need telling at the top level.
MainActor.assumeIsolated {
    let controller = AppController()
    NSApplication.shared.delegate = controller
    // `delegate` is weak, so the controller has to outlive the run loop.
    withExtendedLifetime(controller) { NSApplication.shared.run() }
}
