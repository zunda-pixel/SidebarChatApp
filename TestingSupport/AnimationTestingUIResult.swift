import AnimationTesting
import Foundation

/// Test-only transport for the production probe and its actual check suite.
enum AnimationTestingUIResult: Codable {
    case completed(trace: AnimationTrace, suite: CheckSuite)
    case failed(String)

    static let identifier = "animation-testing-result"
    static let readyLabel = "Animation Testing complete"

    func accessibilityValue() throws -> String {
        let data = try JSONEncoder().encode(self)
        let compressed = try (data as NSData).compressed(using: .zlib) as Data
        return compressed.base64EncodedString()
    }

    static func decode(_ value: String) throws -> Self {
        guard let compressed = Data(base64Encoded: value) else {
            throw TraceError.malformed("Invalid UI test result encoding: \(value.prefix(200))")
        }
        let data = try (compressed as NSData).decompressed(using: .zlib) as Data
        return try JSONDecoder().decode(Self.self, from: data)
    }
}
