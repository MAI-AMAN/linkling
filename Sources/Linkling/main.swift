import AppKit

MainActor.assumeIsolated {
    Theme.registerFont()
    let arguments = CommandLine.arguments
    let app = NSApplication.shared
    if arguments.contains("--check") {
        app.setActivationPolicy(.prohibited)
        runSlurpChecks()
        Task { await Checks.run(); exit(Checks.failures == 0 ? 0 : 1) }
        app.run()
    } else {
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}
