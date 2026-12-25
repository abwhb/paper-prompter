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
            if args.contains("excerpt") {
                items = ["Start with the outcome, then explain how you got there."]
            } else if args.contains("xpost") {
                items = ["Look at the opening line. https://x.com/studio/status/12345?s=20&t=share"]
            } else if args.contains("tiktok") {
                items = [file, "Match the cut to the beat. https://vm.tiktok.com/ZDemo/?_r=1&_t=demo"]
            } else if args.contains("web") {
                items = [URL(string: "https://example.org/research?page=2#methods")!, "Check the methodology."]
            } else if args.contains("video") {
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
