import CoreGraphics
import Darwin

/// Wrapper around the private CoreGraphics symbol `CGSConfigureDisplayEnabled`.
///
/// There is no public API to soft-disconnect a display. The symbol is resolved at
/// runtime with `dlsym` (rather than linked with `@_silgen_name`) so the app fails
/// gracefully if a future macOS release removes or renames it.
final class DisplayPrivateAPI {
    typealias SetEnabledFunction = @convention(c) (CGDisplayConfigRef?, CGDirectDisplayID, Bool) -> CGError

    private let setEnabledFunction: SetEnabledFunction?

    init() {
        guard let handle = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY) else {
            setEnabledFunction = nil
            return
        }
        if let symbol = dlsym(handle, "CGSConfigureDisplayEnabled") {
            setEnabledFunction = unsafeBitCast(symbol, to: SetEnabledFunction.self)
        } else {
            setEnabledFunction = nil
        }
    }

    var isAvailable: Bool {
        setEnabledFunction != nil
    }

    /// Returns `nil` when the private symbol is not available on this system.
    func setEnabled(config: CGDisplayConfigRef?, display: CGDirectDisplayID, enabled: Bool) -> CGError? {
        guard let setEnabledFunction else { return nil }
        return setEnabledFunction(config, display, enabled)
    }
}
