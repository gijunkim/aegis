import Foundation

/// Share the frontmost-game cadence between the Live Client and the overlay timer.
enum MayhemCadence {
    static let livePollNanoseconds: UInt64 = 750_000_000
    static let backgroundPollNanoseconds: UInt64 = 1_000_000_000
    static let overlayInterval = TimeInterval(livePollNanoseconds) / 1_000_000_000

    static let idleCaptureMilliseconds = 900
    static let pickerCaptureMilliseconds = 200
    static let idleCaptureNanoseconds = UInt64(idleCaptureMilliseconds) * 1_000_000

    static func captureDelay(pickerVisible: Bool) -> Duration {
        .milliseconds(pickerVisible ? pickerCaptureMilliseconds : idleCaptureMilliseconds)
    }
}
