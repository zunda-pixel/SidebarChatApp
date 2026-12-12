import XCUIAutomation

@MainActor
enum UITestAppConfiguration {
    static func application() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = launchArguments()
        return app
    }

    static func launchArguments(listFraction: Double = 0.42) -> [String] {
        // Launch arguments take precedence over the simulator's stored defaults.
        // Screen references and animation geometry use the 42% list width.
        [
            "-AppleLanguages",
            "(en-US)",
            "-AppleLocale",
            "en_US",
            "-ChatListWidthFraction",
            String(listFraction)
        ]
    }
}
