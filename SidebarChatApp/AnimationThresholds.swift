import Foundation

/// Thresholds derived from normal runs and defect injection. See `tests/animation/README.md`.
enum AnimationThresholds {
    /// Settled title offset from the divider.
    static let titleOffset = 20.0
    /// Strict following; the current app exceeds it (see the README).
    static let titleStrictTolerance = 3.0
    /// Normal runs span −7.1 to +38.3 pt; the envelope adds about 6 pt on each side.
    static let titleEnvelopeCenter = 15.5
    static let titleEnvelopeHalfWidth = 29.0
    /// Normal runs move messages 0 pt vertically during the open.
    static let messageVerticalSpeed = 60.0
    static let messageVerticalAllowance = 1.0
    /// Normal runs peak at 28 ms between display-link callbacks inside the open (simulator, Debug).
    static let callbackInterval = 0.05
    /// Normal runs take 363–391 ms with Slow Animations disabled.
    static let openDuration = 0.5
    /// Selection work delays the first sample after the open begins: 58–84 ms in the Debug
    /// simulator and 31–35 ms on device in Release. Interior gaps keep the 50 ms default;
    /// normal runs peak at 29 ms, and the main-thread-delay defect leaves 125–153 ms.
    static let leadingSampleDelay = 0.1
    /// Deselecting blocks the main thread for 116–164 ms as the sidebar starts to move (Debug simulator).
    static let sidebarLeadingSampleDelay = 0.25
    /// Resizing the detail leaves up to 85 ms without a sample as each resize starts.
    static let resizeSampleGap = 0.12
    /// Distance from the composer's top edge up to the bottom of the row scrolled to in history.
    static let readingRowAboveComposer = -10.0
    /// Distance from the detail title's bottom edge to the oldest bubble when scrolled to it.
    static let oldestMessageBelowTitle = 39.7
    /// Space between a bubble's side edges and its text.
    static let bubbleTextInset = 14.0
    /// Rows move 22 pt with the 0.3 s resize, about 140 pt/s at its fastest. A 22 pt step in one
    /// sample still exceeds this.
    static let resizeVerticalSpeed = 400.0
    /// Messages in the sample Alex Morgan conversation.
    static let sampleMessageCount = 28
    /// Bubbles rise by one row during the 0.5 s send spring, at up to 390 pt/s in normal runs. A late
    /// sample doubles the apparent speed; an insertion jump of a 46 pt row still exceeds this.
    static let sendVerticalSpeed = 1200.0
    /// Total hitch time Instruments may report inside the open on device.
    static let hitchTimeDuringOpen = 0.0
    /// Hang time inside the open on device. The selection hang starts about 45 ms before the
    /// open and overlaps its first 30–33 ms in normal runs; the main-thread-delay defect adds a
    /// 121 ms hang, for 152–156 ms in total.
    static let hangTimeDuringOpen = 0.08
}
