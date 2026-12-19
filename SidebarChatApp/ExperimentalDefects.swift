import UIKit

#if ANIMATION_TESTING_DEFECTS
/// Experimental defects for validating the checks. Compiled only with the
/// `ANIMATION_TESTING_DEFECTS` condition and selected with `ANIMATION_TESTING_DEFECT`.
@MainActor
enum ExperimentalDefects {
    static let active = ProcessInfo.processInfo.environment["ANIMATION_TESTING_DEFECT"]
    private static var paneHistory: [CGFloat] = []

    /// `title-lag`: aligns the title with where the pane was two frames earlier.
    static func titlePaneX(_ x: CGFloat) -> CGFloat {
        guard active == "title-lag" else { return x }
        paneHistory.append(x)
        if paneHistory.count > 3 { paneHistory.removeFirst() }
        return paneHistory.first ?? x
    }

    static func didBeginOpening(messages: ChatMessagesViewController) {
        paneHistory = []
        switch active {
        case "message-jump":
            // Shift the message layers 24 pt down for 50 ms in the middle of the slide.
            Task {
                try? await Task.sleep(for: .seconds(0.12))
                messages.view.layer.sublayerTransform = CATransform3DMakeTranslation(0, 24, 0)
                try? await Task.sleep(for: .seconds(0.05))
                messages.view.layer.sublayerTransform = CATransform3DIdentity
            }
        case "main-thread-delay":
            Task {
                try? await Task.sleep(for: .seconds(0.1))
                blockMainThread(for: 0.12)
            }
        default:
            break
        }
    }

    /// Blocks the main thread on purpose, outside any asynchronous context.
    private static func blockMainThread(for seconds: TimeInterval) {
        Thread.sleep(forTimeInterval: seconds)
    }

    static func didFinishOpening(messages: ChatMessagesViewController, reselect: () -> Void) {
        switch active {
        case "duplicate-sizing":
            messages.discardMeasurementsForTesting()
            messages.collectionView.collectionViewLayout.invalidateLayout()
            messages.collectionView.layoutIfNeeded()
        case "stale-completion":
            reselect()
        default:
            break
        }
    }
}
#endif
