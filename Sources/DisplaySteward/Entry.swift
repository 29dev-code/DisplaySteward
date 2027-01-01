import AppKit
import DisplayStewardCore
import Foundation

/// Process entry point.
///
/// The app bundle ships a single executable with two modes:
/// - normal launch → run the single-window AppKit app (`AppDelegate`);
/// - `--watchdog <token>` → act as the crash-recovery watchdog for the parent
///   app without touching AppKit (see `Watchdog`).
@main
enum DisplayStewardEntry {
    /// `NSApplication.delegate` is weak; keep our delegate alive for the whole run.
    private static var delegate: AppDelegate?

    static func main() {
        if let token = Watchdog.requestedToken(in: CommandLine.arguments) {
            Watchdog.run(token: token)
        }
        let application = NSApplication.shared
        let appDelegate = AppDelegate()
        delegate = appDelegate
        application.delegate = appDelegate
        application.run()
    }
}
