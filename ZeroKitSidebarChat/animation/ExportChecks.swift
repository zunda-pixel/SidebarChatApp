import AnimationTesting
import Foundation

let args = CommandLine.arguments
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
if args.count == 3 && args[1] == "export" {
    let directory = URL(fileURLWithPath: args[2])
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    for scenario in AnimationScenario.allCases {
        try encoder.encode(scenario.suite)
            .write(to: directory.appendingPathComponent(scenario.rawValue + ".suite.json"))
    }
} else if args.count == 5 && args[1] == "resolve" {
    let suite = try JSONDecoder().decode(
        CheckSuite.self, from: Data(contentsOf: URL(fileURLWithPath: args[2]))
    )
    let trace = try AnimationTrace.read(from: URL(fileURLWithPath: args[3]))
    try encoder.encode(MessageContinuityScopes.resolve(suite, on: trace))
        .write(to: URL(fileURLWithPath: args[4]))
} else {
    fatalError("usage: Export export <directory> | resolve <suite> <trace> <output>")
}
