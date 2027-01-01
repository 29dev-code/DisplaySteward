import DisplayStewardCore
import Foundation

/// Process entry point.
///
/// The app bundle ships a single executable with two modes:
/// - normal launch → run the SwiftUI menu bar app (`DisplayStewardApp`);
/// - `--watchdog <token>` → act as the crash-recovery watchdog for the parent
///   app without touching AppKit/SwiftUI (see `Watchdog`).
@main
enum DisplayStewardEntry {
    static func main() {
        if let token = Watchdog.requestedToken(in: CommandLine.arguments) {
            Watchdog.run(token: token)
        }
        DisplayStewardApp.main()
    }
}
