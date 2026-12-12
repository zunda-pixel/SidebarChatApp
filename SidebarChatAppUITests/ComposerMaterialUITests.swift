import Foundation
import UIKit
import Testing
import XCUIAutomation

@Suite(.serialized, UITestDeviceTrait())
@MainActor
final class ComposerMaterialUITests: SnapshotUITestSupport {
    @Test
    func testComposerMatchesMessagesMaterial() async throws {
        app.terminate()
        app.launchEnvironment["COMPOSER_MATERIAL_FIXTURE"] = "1"
        app.launch()
        defer { app.terminate() }
        let composer = app.textViews["Message"]
        try #require(composer.waitForExistence(timeout: timeout))
        try await waitForTransition()
        let frame = composer.frame
        let image = screenshot()
        Attachment.record(Data(environmentName.utf8), named: "material-environment.txt")
        let cgImage = try #require(image.cgImage)
        let stripe = try #require(cgImage.cropping(to: CGRect(
            x: (frame.midX * image.scale).rounded(.down),
            y: (frame.midY * image.scale).rounded(.down),
            width: 96 * image.scale,
            height: 1
        )))
        let pixels = try pixelRow(stripe)
        let reds = stride(from: 0, to: pixels.count, by: 4).map { Int(pixels[$0]) }
        let minimum = try #require(reds.min())
        let maximum = try #require(reds.max())
        Attachment.record(app.screenshot().pngRepresentation, named: "composer-material.png")
        Attachment.record(
            Data("red range: \(minimum)...\(maximum), contrast: \(maximum - minimum)".utf8),
            named: "composer-material-contrast.txt"
        )
        let scale = image.scale
        let markerRow = try #require(cgImage.cropping(to: CGRect(
            x: 0,
            y: ((app.windows.firstMatch.frame.maxY - 79) * scale).rounded(.down),
            width: CGFloat(cgImage.width),
            height: 1
        )))
        let markerPixels = try pixelRow(markerRow)
        let markerIndices = stride(from: 0, to: markerPixels.count, by: 4)
        let firstBlueIndex = markerIndices.first { index in
            let red = markerPixels[index]
            let green = markerPixels[index + 1]
            let blue = markerPixels[index + 2]
            return red < 32 && green > 80 && green < 190 && blue > 220
        }
        let firstBluePixel = try #require(firstBlueIndex) / 4
        let materialRegion = CGRect(
            x: CGFloat(firstBluePixel) / scale + 2,
            y: ((app.windows.firstMatch.frame.maxY - 70.5) * scale).rounded(.down) / scale,
            width: 96,
            height: 44
        )
        // Align with the shared backdrop marker, independently of text-view pixel rounding.
        // Captured from ChatKit's entryViewStatic in the separate runtime experiment.
        // Compare the interior and both rims at the existing snapshot precision.
        try assertScreenshot(of: materialRegion, named: "messages-input-material")
        let neutral = color(at: CGPoint(x: frame.minX + frame.width * 0.25, y: frame.midY))
        Attachment.record(Data("\(neutral)".utf8), named: "composer-neutral-color.txt")
        try #require(
            abs(neutral.red - (isDark ? 31 : 253)) <= 10,
            "Keep the neutral surface close to Messages while blurring the backdrop"
        )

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
    private func pixelRow(_ image: CGImage) throws -> [UInt8] {
        var pixels = [UInt8](repeating: 0, count: image.width * 4)
        try pixels.withUnsafeMutableBytes { storage in
            let context = try #require(CGContext(
                data: storage.baseAddress,
                width: image.width,
                height: 1,
                bitsPerComponent: 8,
                bytesPerRow: image.width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: 1))
        }
        return pixels
    }

}
