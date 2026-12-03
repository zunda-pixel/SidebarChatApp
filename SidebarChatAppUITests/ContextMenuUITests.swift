import SnapshotTesting
import UIKit
import XCTest

/// Long-press menus on message bubbles and conversation rows, driven with real touches.
///
/// The same tests run on the iPhone Duo simulator and on a physical iPhone Duo, in the orientation
/// the device is in: portrait with bottom tabs, or landscape with the sidebar. XCUIDevice does not
/// rotate the iPhone Duo simulator, so rotate it beforehand with `sim-use ios rotate`. Snapshots
/// are compared only on the simulator, where the test can read and write the reference images
/// next to this file. On a device, each screenshot is attached to the test result instead.
@MainActor
final class ContextMenuUITests: XCTestCase {
    private let app = XCUIApplication()
    private let timeout: TimeInterval = 10

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app.launch()
    }

    // MARK: - Message bubbles

    /// The menu opens below a bubble low on the screen, lists Copy above Delete, and lifts the
    /// bubble in its resting color in light appearance and one step lighter in dark appearance.
    func testMessageMenuOpensBelowTheBubble() throws {
        openConversation("Taylor Reed")
        let bubble = element("A guide to walking trails around the city.")
        let resting = color(at: paddingPoint(beside: bubble))

        bubble.press(forDuration: 0.8)
        let copy = app.buttons["Copy"]
        let delete = app.buttons["Delete"]
        XCTAssertTrue(copy.waitForExistence(timeout: timeout), "Show Copy in the bubble menu")
        XCTAssertTrue(delete.exists, "Show Delete in the bubble menu")
        waitForMenuToSettle()

        XCTAssertLessThan(copy.frame.minY, delete.frame.minY, "List Copy above Delete")
        let lifted = bubble.frame
        XCTAssertGreaterThanOrEqual(copy.frame.minY, lifted.maxY - 1, "Open the menu below the bubble")
        let liftedColor = color(at: paddingPoint(beside: bubble))
        if isDark {
            XCTAssertTrue(
                liftedColor.isLighter(than: resting, by: 8),
                "Lighten the lifted bubble in dark appearance, got \(liftedColor) from \(resting)"
            )
        } else {
            XCTAssertTrue(
                resting.isClose(to: liftedColor, tolerance: 8),
                "Keep the lifted bubble's resting color, got \(liftedColor) from \(resting)"
            )
        }
        // The lifted copy of the bubble can sit a few points off its label, so keep the full width.
        let band = lifted.union(delete.frame).insetBy(dx: 0, dy: -24)
        let width = app.windows.firstMatch.frame.width
        assertScreenshot(of: CGRect(x: 0, y: band.minY, width: width, height: band.height), named: "message-menu")
    }

    /// Copy places the bubble text on the pasteboard, checked by pasting it into the composer.
    func testCopyPutsTheBubbleTextOnThePasteboard() throws {
        let text = "Will do. See you Saturday!"
        openConversation("Taylor Reed")
        element(text).press(forDuration: 0.8)
        tap(app.buttons["Copy"])

        let composer = app.textViews["Message"]
        tap(composer)
        // Holding the focused, empty composer shows the edit menu.
        composer.press(forDuration: 1)
        let menuItem = app.menuItems["Paste"]
        tap(menuItem.waitForExistence(timeout: 2) ? menuItem : app.buttons["Paste"])
        XCTAssertEqual(composer.value as? String, text, "Paste the copied bubble text")
    }

    /// Delete removes the latest bubble, closes the gap above the composer and updates the
    /// conversation row's preview.
    func testDeleteRemovesTheBubbleAndUpdatesThePreview() throws {
        let latest = "See you at two!"
        let previous = "Will do. See you Saturday!"
        openConversation("Taylor Reed")
        element(latest).press(forDuration: 0.8)
        tap(app.buttons["Delete"])

        XCTAssertTrue(
            app.staticTexts.matching(
                NSPredicate(format: "label == %@ AND value == 'Sent'", latest)
            ).firstMatch.waitForNonExistence(timeout: timeout),
            "Remove the deleted bubble"
        )
        let remaining = element(previous)
        let composer = app.textViews["Message"]
        let gap = composer.frame.minY - remaining.frame.maxY
        XCTAssertTrue((0...60).contains(gap), "Close the gap above the composer, got \(gap) pt")

        // With bottom tabs the conversation covers the list.
        let back = app.navigationBars.buttons["Back"]
        if back.exists { back.tap() }
        let row = conversationRow("Taylor Reed")
        XCTAssertTrue(row.waitForExistence(timeout: timeout))
        XCTAssertEqual(row.value as? String, previous, "Show the remaining latest message in the row")
    }

    // MARK: - Conversation rows

    /// Delete in a row's menu confirms in a dialog and removes only that conversation, without
    /// entering selection mode.
    func testRowMenuDeletesOnlyThatConversation() throws {
        tap(chatTab)
        let row = conversationRow("Jamie Chen")
        XCTAssertTrue(row.waitForExistence(timeout: timeout))
        waitForTransition()
        row.press(forDuration: 0.8)
        let delete = app.buttons["Delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: timeout), "Show Delete in the row menu")
        waitForMenuToSettle()
        assertScreenshot(of: row.frame.union(delete.frame).insetBy(dx: -12, dy: -12), named: "row-menu")
        delete.tap()

        XCTAssertTrue(
            app.staticTexts["Delete Conversation?"].waitForExistence(timeout: timeout),
            "Confirm the deletion in a dialog"
        )
        // An action sheet with bottom tabs, a popover anchored to the row with the sidebar.
        let confirm = app.sheets.buttons["Delete"].exists ? app.sheets.buttons["Delete"] : app.buttons["Delete"]
        tap(confirm)

        XCTAssertTrue(row.waitForNonExistence(timeout: timeout), "Remove the deleted conversation")
        XCTAssertTrue(conversationRow("Sam Rivera").exists, "Keep the other conversations")
        XCTAssertFalse(app.buttons["Done"].exists, "Stay out of selection mode")
    }

    // MARK: - Steps

    /// The tab bar in portrait, the sidebar in landscape.
    private var chatTab: XCUIElement {
        let tab = app.tabBars.buttons["Chat"]
        return tab.waitForExistence(timeout: 2) ? tab : app.cells["Chat"]
    }

    private func conversationRow(_ name: String) -> XCUIElement {
        // Each row is one accessibility element labelled with the name, its value the preview.
        app.collectionViews.staticTexts[name].firstMatch
    }

    private func openConversation(_ name: String) {
        tap(chatTab)
        tap(conversationRow(name))
        XCTAssertTrue(app.textViews["Message"].waitForExistence(timeout: timeout), "Open \(name)")
        // A long press during the push is not recognized.
        waitForTransition()
    }

    /// A message bubble's text, or another static text such as a dialog title.
    private func element(_ label: String) -> XCUIElement {
        // With the sidebar, row previews show the same text as the latest bubble.
        let bubble = NSPredicate(format: "label == %@ AND (value == 'Sent' OR value == 'Received')", label)
        let bubbles = app.staticTexts.matching(bubble)
        let element = bubbles.count > 0 ? bubbles.firstMatch : app.staticTexts[label]
        XCTAssertTrue(element.waitForExistence(timeout: timeout), "Show \(label)")
        return element
    }

    private func tap(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: timeout), "Show \(element)")
        element.tap()
    }

    /// The lift and the menu use a spring of about half a second.
    private func waitForMenuToSettle() {
        _ = XCTWaiter.wait(for: [XCTestExpectation(description: "menu settles")], timeout: 1)
    }

    /// Pushes, tab changes and the tiled sidebar take up to 0.4 s.
    private func waitForTransition() {
        _ = XCTWaiter.wait(for: [XCTestExpectation(description: "transition settles")], timeout: 1)
    }

    // MARK: - Screenshots

    /// The screen in the interface's orientation, so element frames index its pixels.
    private func screenshot() -> UIImage {
        let image = XCUIScreen.main.screenshot().image
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        return UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.draw(at: .zero)
        }
    }

    /// A point in a bubble's 14 pt side padding, clear of its text.
    private func paddingPoint(beside label: XCUIElement) -> CGPoint {
        CGPoint(x: label.frame.minX - 7, y: label.frame.midY)
    }

    private func color(at point: CGPoint) -> RGB {
        let image = screenshot()
        guard let cgImage = image.cgImage else { return RGB(red: 0, green: 0, blue: 0) }
        let x = Int((point.x * image.scale).rounded(.down))
        let y = Int((point.y * image.scale).rounded(.down))
        var pixel = [UInt8](repeating: 0, count: 4)
        let space = CGColorSpaceCreateDeviceRGB()
        pixel.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return }
            context.draw(
                cgImage,
                in: CGRect(x: -x, y: y + 1 - cgImage.height, width: cgImage.width, height: cgImage.height)
            )
        }
        return RGB(red: Int(pixel[0]), green: Int(pixel[1]), blue: Int(pixel[2]))
    }

    /// Compares a region of the screen with its reference image on the simulator and attaches it
    /// to the result everywhere. References are kept per device, appearance and text size.
    private func assertScreenshot(of region: CGRect, named name: String) {
        let image = screenshot()
        let bounds = CGRect(origin: .zero, size: image.size)
        let crop = region.intersection(bounds)
        let scaled = CGRect(
            x: crop.minX * image.scale, y: crop.minY * image.scale,
            width: crop.width * image.scale, height: crop.height * image.scale
        ).integral
        guard let cgImage = image.cgImage?.cropping(to: scaled) else {
            return XCTFail("Could not crop the \(name) screenshot to \(region)")
        }
        let cropped = UIImage(cgImage: cgImage, scale: image.scale, orientation: .up)
        let attachment = XCTAttachment(image: cropped)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        #if targetEnvironment(simulator)
        assertSnapshot(
            of: cropped, as: .image(precision: 0.99, perceptualPrecision: 0.98),
            named: "\(name)-\(environmentName)"
        )
        #endif
    }

    private var isDark: Bool { UITraitCollection.current.userInterfaceStyle == .dark }

    private var environmentName: String {
        let traits = UITraitCollection.current
        let appearance = isDark ? "dark" : "light"
        let model = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? "device"
        let window = app.windows.firstMatch.frame
        let orientation = window.width > window.height ? "landscape" : "portrait"
        return "\(model)-\(orientation)-\(appearance)-\(traits.preferredContentSizeCategory.rawValue)"
    }
}

private struct RGB: CustomStringConvertible {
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
