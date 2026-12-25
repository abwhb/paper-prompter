import UIKit
import UniformTypeIdentifiers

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
            let args = CommandLine.arguments
            let link = URL(string: "https://www.instagram.com/reel/DEMO/?igsh=demo")!
            if !Set(args).isDisjoint(with: ["combined", "broken", "file-url", "alternate", "invalid"]) {
                let attachment = NSItemProvider()
                if args.contains("file-url") {
                    attachment.registerObject(file as NSURL, visibility: .all)
                } else if args.contains("broken") || args.contains("alternate") {
                    attachment.registerFileRepresentation(
                        forTypeIdentifier: UTType.mpeg4Movie.identifier, fileOptions: [], visibility: .all
                    ) { done in
                        done(nil, false, CocoaError(.fileReadCorruptFile))
                        return nil
                    }
                    if args.contains("alternate") {
                        attachment.registerObject(file as NSURL, visibility: .all)
                    }
                } else {
                    attachment.registerDataRepresentation(
                        forTypeIdentifier: UTType.mpeg4Movie.identifier, visibility: .all
                    ) { done in
                        if args.contains("invalid") {
                            done(Data("<html>Only a preview</html>".utf8), nil)
                            return nil
                        }
                        do { done(try Data(contentsOf: file), nil) }
                        catch { done(nil, error) }
                        return nil
                    }
                }
                // A single attachment can expose a permalink alongside its file.
                attachment.registerObject(example as NSString, visibility: .all)
                let inputs = UIActivityItemsConfiguration(itemProviders: [attachment])
                vc.present(UIActivityViewController(activityItemsConfiguration: inputs), animated: true)
                return
            }
            let items: [Any]
            if CommandLine.arguments.contains("video") {
                items = [file]
            } else if CommandLine.arguments.contains("both") {
                items = [file, example]
            } else if args.contains("photos") || args.contains("url") {
                items = [link]
            } else {
                items = [example]
            }
            vc.present(
                UIActivityViewController(activityItems: items, applicationActivities: nil), animated: true)
        }
        return true
    }
}
