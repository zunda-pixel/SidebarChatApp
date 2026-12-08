import Foundation
import UIKit
import Testing
import XCUIAutomation

@Suite(.serialized, UITestDeviceTrait())
@MainActor
final class ComposerMaterialUITests: SnapshotUITestSupport {
    @Test
    func testComposerBlursBackdropText() async throws {
        app.terminate()
        app.launchEnvironment["COMPOSER_MATERIAL_FIXTURE"] = "1"
        app.launch()
        defer { app.terminate() }
        let composer = app.textViews["Message"]
        try #require(composer.waitForExistence(timeout: timeout))
        try await waitForTransition()
        let frame = composer.frame
        let image = screenshot()
        let cgImage = try #require(image.cgImage)
        let stripe = try #require(cgImage.cropping(to: CGRect(
            x: (frame.midX * image.scale).rounded(.down),
            y: (frame.midY * image.scale).rounded(.down),
            width: 96 * image.scale, height: 1
        )))
        var pixels = [UInt8](repeating: 0, count: stripe.width * 4)
        try pixels.withUnsafeMutableBytes { storage in
            let context = try #require(CGContext(data: storage.baseAddress, width: stripe.width, height: 1,
                                                bitsPerComponent: 8, bytesPerRow: stripe.width * 4,
                                                space: CGColorSpaceCreateDeviceRGB(),
                                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(stripe, in: CGRect(x: 0, y: 0, width: stripe.width, height: 1))
        }
        let reds = stride(from: 0, to: pixels.count, by: 4).map { Int(pixels[$0]) }
        let minimum = try #require(reds.min())
        let maximum = try #require(reds.max())
        Attachment.record(app.screenshot().pngRepresentation, named: "composer-material.png")
        Attachment.record(Data("red range: \(minimum)...\(maximum), contrast: \(maximum - minimum)".utf8),
                          named: "composer-material-contrast.txt")
        try #require(maximum - minimum <= 40, "Blur text-sized backdrop strokes instead of showing sharp text")
        let neutral = color(at: CGPoint(x: frame.minX + frame.width * 0.25, y: frame.midY))
        Attachment.record(Data("\(neutral)".utf8), named: "composer-neutral-color.txt")
        try #require(abs(neutral.red - (isDark ? 31 : 253)) <= 10,
                "Keep the neutral surface close to Messages while blurring the backdrop")

        app.terminate()
        app.launchEnvironment.removeValue(forKey: "COMPOSER_MATERIAL_FIXTURE")
        app.launch()
        try await openConversation("Alex Morgan")
        let realComposer = app.textViews["Message"]
        try tap(realComposer)
        realComposer.typeText("Composer material input check")
        try tap(app.buttons["Send"])
        let sent = try element("Composer material input check")
        #expect(sent.exists)
        #expect(!app.buttons["Send"].exists, "Clear the draft after sending")
    }
}
