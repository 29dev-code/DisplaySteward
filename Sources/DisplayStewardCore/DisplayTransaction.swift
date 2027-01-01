import CoreGraphics

/// Outcome of a single `.forSession` display configuration transaction.
enum DisplayTransactionOutcome: Equatable {
    case committed
    /// `CGBeginDisplayConfiguration` itself failed.
    case beginFailed(CGError)
    /// The configuration block failed; the pending configuration was cancelled.
    case configureFailed(CGError)
    /// `CGCompleteDisplayConfiguration` failed after the block succeeded.
    case commitFailed(CGError)

    /// `CGError` view where `.success` is equivalent to `.committed`.
    var error: CGError {
        switch self {
        case .committed: return .success
        case .beginFailed(let error), .configureFailed(let error), .commitFailed(let error): return error
        }
    }
}

/// Runs one CoreGraphics display configuration transaction: begin, apply,
/// then either complete or cancel on failure.
enum DisplayTransaction {
    static func run(_ configure: (CGDisplayConfigRef) -> CGError) -> DisplayTransactionOutcome {
        var config: CGDisplayConfigRef?
        let begin = CGBeginDisplayConfiguration(&config)
        guard begin == .success, let config else {
            return .beginFailed(begin)
        }

        let configureError = configure(config)
        guard configureError == .success else {
            CGCancelDisplayConfiguration(config)
            return .configureFailed(configureError)
        }

        let complete = CGCompleteDisplayConfiguration(config, .forSession)
        guard complete == .success else {
            return .commitFailed(complete)
        }
        return .committed
    }
}
