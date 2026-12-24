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
            let file = Bundle.main.url(forResource: "sample", withExtension: "mp4")!
            let items: [Any]
            if CommandLine.arguments.contains("video") {
                items = [file]
            } else if CommandLine.arguments.contains("both") {
                items = [file, example]
            } else if CommandLine.arguments.contains("photos") {
                items = [URL(string: "https://www.instagram.com/reel/DEMO/?igsh=demo")!]
            } else {
                items = [example]
            }
            vc.present(
                UIActivityViewController(activityItems: items, applicationActivities: nil), animated: true)
        }
        return true
    }
}
