import SnapshotTesting
import UIKit
import Testing
import XCUIAutomation

/// Launches the app and provides the steps and screenshot helpers shared by the UI tests.
///
/// The tests run in the orientation the device is in: portrait with bottom tabs or landscape with the sidebar on the open inner display. XCUIDevice does not rotate the iPhone Duo simulator, so rotate it beforehand with
/// `sim-use ios rotate`, or use `tests/ui_snapshots.py`. Snapshots are compared only on the
/// simulator, where the test can read and write the reference images next to the test file. On a
/// device, each screenshot is attached to the test result instead.
@MainActor
class SnapshotUITestSupport {
    let app = UITestAppConfiguration.application()
    let timeout: TimeInterval = 10

    init() throws {
        try #require(
            UITestDeviceContext.ownsDevice,
            "Acquire the UI test device before launching the app"
        )
        app.launch()
    }

    var isLandscape: Bool {
        let window = app.windows.firstMatch.frame
        return window.width > window.height
    }

    // MARK: - Steps

    /// The tab bar in portrait, otherwise the sidebar or compact vertical tabs.
    var chatTab: XCUIElement {
        let tab = app.tabBars.buttons["Chat"]
        if tab.waitForExistence(timeout: 2) { return tab }
        let verticalTab = app.buttons["Chat"]
        if verticalTab.exists { return verticalTab }
        let chat = app.cells["Chat"]
        if !chat.exists, app.buttons["Toggle sidebar"].exists {
            app.buttons["Toggle sidebar"].tap()
        }
        return chat
    }

    func conversationRow(_ name: String) -> XCUIElement {
        // Each row is one accessibility element labelled with the name, its value the preview.
        app.collectionViews.staticTexts[name].firstMatch
    }

    func openConversation(_ name: String) async throws {
        try tap(chatTab)
        try tap(conversationRow(name))
        try #require(app.textViews["Message"].waitForExistence(timeout: timeout), "Open \(name)")
        // A long press during the push is not recognized.
        try await waitForTransition()
    }

    /// A message bubble's text, or another static text such as a dialog title.
    func element(_ label: String) throws -> XCUIElement {
        // With the sidebar, row previews show the same text as the latest bubble.
        let bubble = NSPredicate(
            format: "label == %@ AND (value == 'Sent' OR value == 'Received')",
            label
        )
        let bubbles = app.staticTexts.matching(bubble)
        let element = bubbles.count > 0 ? bubbles.firstMatch : app.staticTexts[label]
        try #require(element.waitForExistence(timeout: timeout), "Show \(label)")
        return element
    }

    func tap(_ element: XCUIElement) throws {
        try #require(element.waitForExistence(timeout: timeout), "Show \(element)")
        element.tap()
    }

    /// The lift and the menu use a spring of about half a second.
    func waitForMenuToSettle() async throws {
        try await Task.sleep(for: .seconds(1))
    }

    /// Pushes, tab changes and the tiled sidebar take up to 0.4 s.
    func waitForTransition() async throws {
        try await Task.sleep(for: .seconds(1))
    }

    // MARK: - Screenshots

    /// The screen in the interface's orientation, so element frames index its pixels.
    func screenshot() -> UIImage {
        let image = XCUIScreen.main.screenshot().image
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        return UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.draw(at: .zero)
        }
    }

    /// A point in a bubble's 14 pt side padding, clear of its text.
    func paddingPoint(beside label: XCUIElement) -> CGPoint {
        CGPoint(x: label.frame.minX - 7, y: label.frame.midY)
    }

    func color(at point: CGPoint, in image: UIImage? = nil) -> RGB {
        let image = image ?? screenshot()
        guard let cgImage = image.cgImage else { return RGB(red: 0, green: 0, blue: 0) }
        let x = Int((point.x * image.scale).rounded(.down))
        let y = Int((point.y * image.scale).rounded(.down))
        var pixel = [UInt8](repeating: 0, count: 4)
        let space = CGColorSpaceCreateDeviceRGB()
        pixel.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: 1,
                height: 1,
                bitsPerComponent: 8,
                bytesPerRow: 4,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return }
            context.draw(
                cgImage,
                in: CGRect(
                    x: -x,
                    y: y + 1 - cgImage.height,
                    width: cgImage.width,
                    height: cgImage.height
                )
            )
        }
        return RGB(red: Int(pixel[0]), green: Int(pixel[1]), blue: Int(pixel[2]))
    }

    /// Compares a region of the screen with its reference image on the simulator and attaches it
    /// to the result everywhere. References are kept per model, orientation, appearance and text
    /// size, in `__Snapshots__/<test file>/` next to the calling test.
    func assertScreenshot(
        of region: CGRect,
        named name: String,
        fileID: StaticString = #fileID,
        file: StaticString = #filePath,
        testName: String = #function,
        line: UInt = #line,
        column: UInt = #column
    ) throws {
        let location = SourceLocation(
            fileID: String(describing: fileID),
            filePath: String(describing: file),
            line: Int(line),
            column: Int(column)
        )
        let image = screenshot()
        let bounds = CGRect(origin: .zero, size: image.size)
        let crop = region.intersection(bounds)
        let scaled = CGRect(
            x: crop.minX * image.scale,
            y: crop.minY * image.scale,
            width: crop.width * image.scale,
            height: crop.height * image.scale
        ).integral
        let cgImage = try #require(
            image.cgImage?.cropping(to: scaled),
            "Could not crop the \(name) screenshot to \(region)",
            sourceLocation: location
        )
        let cropped = UIImage(cgImage: cgImage, scale: image.scale, orientation: .up)
        let png = try #require(
            cropped.pngData(),
            "Encode the \(name) screenshot",
            sourceLocation: location
        )
        Attachment.record(png, named: "\(name).png", sourceLocation: location)
        #if targetEnvironment(simulator)
        let failure = verifySnapshot(
            of: cropped,
            as: .image(precision: 0.99, perceptualPrecision: 0.98),
            named: "\(name)-\(environmentName)",
            fileID: fileID,
            file: file,
            testName: testName,
            line: line,
            column: column
        )
        try #require(
            failure == nil,
            Comment(rawValue: failure ?? "Snapshot comparison failed"),
            sourceLocation: location
        )
        #endif
    }

    var isDark: Bool { UITraitCollection.current.userInterfaceStyle == .dark }

    var environmentName: String {
        let traits = UITraitCollection.current
        let appearance = isDark ? "dark" : "light"
        let model = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? "device"
        let orientation = isLandscape ? "landscape" : "portrait"
        let window = app.windows.firstMatch.frame
        let placement = min(window.width, window.height) < 600 ? "-compact" : ""
        return "\(model)\(placement)-\(orientation)-\(appearance)-\(traits.preferredContentSizeCategory.rawValue)"
    }
}

struct RGB: CustomStringConvertible {
    let red: Int
    let green: Int
    let blue: Int

    func isClose(to other: RGB, tolerance: Int) -> Bool {
        abs(red - other.red) <= tolerance && abs(green - other.green) <= tolerance
            && abs(blue - other.blue) <= tolerance
    }

    func isLighter(than other: RGB, by amount: Int) -> Bool {
        red - other.red >= amount && green - other.green >= amount && blue - other.blue >= amount
    }

    var description: String { "(\(red), \(green), \(blue))" }
}
