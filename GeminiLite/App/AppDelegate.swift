import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {

    var window: UIWindow?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        let mainWindow = UIWindow(frame: UIScreen.main.bounds)
        mainWindow.backgroundColor = .systemBackground

        let chatVC = ChatViewController()
        let navController = UINavigationController(rootViewController: chatVC)
        configureNavigationBarAppearance(for: navController.navigationBar)

        mainWindow.rootViewController = navController
        mainWindow.makeKeyAndVisible()
        self.window = mainWindow
        return true
    }

    private func configureNavigationBarAppearance(for navigationBar: UINavigationBar) {
        let appearance = UINavigationBarAppearance()
        appearance.configureWithDefaultBackground()
        navigationBar.standardAppearance = appearance
        navigationBar.scrollEdgeAppearance = appearance
        navigationBar.compactAppearance = appearance
        navigationBar.tintColor = .systemBlue
    }
}
