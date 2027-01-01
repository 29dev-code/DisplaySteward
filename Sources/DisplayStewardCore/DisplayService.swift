import CoreGraphics
import Foundation

/// Core display operations. All methods are synchronous and intended to be
/// called from the main thread.
///
/// The public surface is split across focused extensions:
/// - `DisplayService+Query` — snapshots and mode catalogues
/// - `DisplayService+Power` — enabling / disabling (soft disconnect) and restoring
/// - `DisplayService+Modes` — resolution / refresh-rate switching
/// - `DisplayService+Layout` — main display, side-by-side arrangement and scene presets
/// - `DisplayService+Support` — shared transaction and state-recording helpers
public final class DisplayService {
    public let stateStore: StateStore

    let api: DisplayPrivateAPI
    let system = DisplaySystem()
    let apiUnavailableMessage = "当前系统不支持断开显示器的私有接口（CGSConfigureDisplayEnabled 不可用）"

    public init(stateStore: StateStore = StateStore()) {
        self.stateStore = stateStore
        self.api = DisplayPrivateAPI()
    }

    public var canSoftDisconnect: Bool {
        api.isAvailable
    }
}
