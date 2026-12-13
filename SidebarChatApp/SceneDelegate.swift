import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var restoreHiddenChatSidebar = false

    func sceneWillResignActive(_ scene: UIScene) {
        guard let tabs = window?.rootViewController as? ConversationTabBarController else { return }
        restoreHiddenChatSidebar =
            (tabs.selectedViewController as? ChatTabViewController)?.hasSelectedSplitConversation == true
                && tabs.sidebar.preferredPlacement == .sidebar
                && tabs.sidebar.isHidden
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        guard restoreHiddenChatSidebar else { return }
        restoreHiddenChatSidebar = false
        guard let tabs = window?.rootViewController as? ConversationTabBarController,
              let chat = tabs.selectedViewController as? ChatTabViewController,
              chat.hasSelectedSplitConversation,
              tabs.sidebar.preferredPlacement == .sidebar else { return }
        tabs.sidebar.preferredLayout = chat.splitChat.conversationSidebarLayout
        tabs.sidebar.isHidden = true
    }

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }

        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = ConversationTabBarController.makeDefault()
        #if DEBUG
        if ProcessInfo.processInfo.environment["COMPOSER_MATERIAL_FIXTURE"] == "1" {
            window.rootViewController = ComposerMaterialFixture()
        }
        #endif
        self.window = window
        window.makeKeyAndVisible()
        AnimationTestingSupport.startIfRequested(in: window)
    }
}
