import AppKit

enum Update {
    static let repo = "abwhb/paper-prompter"
    static let release = URL(string: "https://github.com/\(repo)/releases/latest")!
    static var busy = false
    static func version(_ tag: String) -> [Int]? {
        let parts = (tag.hasPrefix("v") ? String(tag.dropFirst()) : tag)
            .split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { Int($0) }
        guard parts.count == numbers.count, (2...3).contains(parts.count),
              numbers.allSatisfy({ $0 >= 0 }) else { return nil }
        return numbers.count == 2 ? numbers + [0] : numbers
    }

    // Only a deliberate click contacts GitHub. Never execute downloaded content.
    static func check() {
        guard !busy else { return }
        busy = true
        let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0"
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!,
                                 cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        URLSession(configuration: .ephemeral).dataTask(with: request) { data, response, _ in
            DispatchQueue.main.async {
                busy = false
                let alert = NSAlert()
                alert.window.level = .floating
                alert.messageText = "Couldn’t check for updates"
                alert.informativeText = "Installed version \(current). Try again later or visit GitHub Releases."
                if let data, (response as? HTTPURLResponse)?.statusCode == 200,
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let tag = json["tag_name"] as? String, let latest = version(tag), let local = version(current) {
                    let newer = local.lexicographicallyPrecedes(latest)
                    alert.messageText = newer ? "\(tag) is available" : "You’re up to date"
                    alert.informativeText = "Installed \(current)  ·  Latest \(tag)" +
                        (newer ? "\nReview the release on GitHub. Quit before replacing the app. Your local data stays in place." : "")
                }
                alert.addButton(withTitle: "OK")
                alert.addButton(withTitle: "View releases")
                if alert.runModal() == .alertSecondButtonReturn { NSWorkspace.shared.open(release) }
            }
        }.resume()
    }
}
