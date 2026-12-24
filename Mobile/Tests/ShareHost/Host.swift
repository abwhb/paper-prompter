import UIKit

@main final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(
        _ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        let w = UIWindow(frame: UIScreen.main.bounds)
        let vc = UIViewController()
        vc.view.backgroundColor = .white
        w.rootViewController = vc
        self.window = w
        w.makeKeyAndVisible()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            let example = "Example framing https://www.instagram.com/reel/DEMO/?igsh=demo"
            vc.present(
                UIActivityViewController(activityItems: [example], applicationActivities: nil), animated: true)
        }
        return true
    }
}
