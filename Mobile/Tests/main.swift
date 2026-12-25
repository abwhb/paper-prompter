import Foundation

let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { try? FileManager.default.removeItem(at: path) }
let one = try Notebook(root: path)
let two = try Notebook(root: path)
var a = Idea.fromShare("Watch the cut. https://www.instagram.com/reel/ABC/?igsh=secret&utm_medium=copy")
precondition(a.source == "https://www.instagram.com/reel/ABC/" && a.notes == "Watch the cut.")
precondition(Idea.link("javascript:alert(1)") == nil && Idea.link("https://instagram.com@evil.org") == nil)
precondition(Idea.platform(URL(string: "https://instagram.com.example.org")!) == nil)
a.shots = [Shot(text: "Record the close", done: true)]
a.script = "# HOOK: Test\n**Ready?** / Go.\n[show: cue]\n# ENDING: Finish\nThanks."
a.voice = ["audio.m4a"]
a.takes = ["clip.mov"]
a.reference = "src.mp4"
try one.save(a)
var b = Idea.fromShare("Another idea")
try two.save(b)
a.notes += " My version."
try one.save(a)
let list = try two.list()
precondition(list.ideas.count == 2 && list.ideas.contains(a))
let plain = try a.portable()
let c = try Idea.imported(plain)
precondition(c.media.isEmpty && c.id != a.id && c.shots.first?.done == true && c.script == a.script)
let malicious = try Idea.imported(JSONEncoder().encode(a))
precondition(malicious.media.isEmpty && !Notebook.validName("../victim.mov"))
precondition(!a.brief.contains("clip.mov"))
let lines = Script(c.script).selected(Choices(), directions: false).flatMap(\.tokens).map(\.text)
precondition(lines == ["Ready?", "/", "Go.", "Thanks."])
try two.remove(b)
let after = try one.list()
precondition(after.ideas == [a])
print("Passed shared inbox, storage, transfer, URL, shot list, agent isolation and Mac script parsing")

var pasted = Idea()
pasted.source = "https://www.instagram.com/reel/DEMO/?igsh=private"
let export = try pasted.portable()
let decoded = try Idea.imported(export)
precondition(!pasted.brief.contains("igsh") && decoded.source == "https://www.instagram.com/reel/DEMO/")
pasted.source = "broken link"
precondition((try? pasted.portable()) == nil)
pasted.source = ""
pasted.shots = Array(repeating: Shot(text: "shot"), count: 1001)
precondition((try? pasted.portable()) == nil)
let sampleURL = URL(fileURLWithPath: "Mobile/Examples/first-take.paper.json")
if FileManager.default.fileExists(atPath: sampleURL.path) {
    let example = try Idea.imported(Data(contentsOf: sampleURL))
    precondition(example.shots.count == 2 && example.media.isEmpty && Script(example.script).hooks.count == 2)
}
print("Passed sharing limits and tracking removal")

let staged = path.appendingPathComponent("sample.MP4")
let data = Data("Sample file for copy checks".utf8)
try data.write(to: staged)
var videoIdea = Idea()
let copy = try one.addMovie(staged, to: videoIdea.id)
videoIdea.reference = copy
try one.save(videoIdea)
try FileManager.default.removeItem(at: staged)
let local = two.media(videoIdea, copy)
let restored = try Data(contentsOf: local)
precondition(restored == data && copy.hasSuffix(".mp4"))
let portable = try Idea.imported(videoIdea.portable())
precondition(portable.reference == nil && portable.id != videoIdea.id)
try two.remove(videoIdea)
precondition(!FileManager.default.fileExists(atPath: local.path))
try Data().write(to: staged)
precondition((try? one.addMovie(staged, to: UUID())) == nil)
let oversized = try FileHandle(forWritingTo: staged)
try oversized.truncate(atOffset: 500_000_001)
try oversized.close()
precondition((try? one.addMovie(staged, to: UUID())) == nil)
precondition((try? one.addMovie(URL(string:"https://example.org/sample.mp4")!, to:UUID())) == nil)
let other = path.appendingPathComponent("image.png")
try data.write(to: other)
precondition((try? one.addMovie(other, to: UUID())) == nil)
print("Passed independent video copies, transfer, removal, file type and size limits")

let bareReel = "https://www.instagram.com/reel/ABC/?igsh=private"
let annotatedReel = "Try this cut. https://www.instagram.com/reel/ABC/?utm_source=feed"
for variants in [[bareReel, annotatedReel], [annotatedReel, bareReel], ["file:///tmp/clip.mp4", annotatedReel]] {
    let merged = Idea.sharedReference(variants)
    precondition(merged.notes == "Try this cut." && merged.source == "https://www.instagram.com/reel/ABC/")
    precondition(merged.reference == nil && merged.media.isEmpty)
}
let different = Idea.sharedReference([bareReel, "Wrong post. https://www.instagram.com/reel/XYZ/"])
precondition(different.source == "https://www.instagram.com/reel/ABC/" && different.notes.isEmpty)
let pathOnly = Idea.sharedReference([" file:///tmp/example.mp4 ", ""])
precondition(pathOnly.source.isEmpty && pathOnly.notes.isEmpty && pathOnly.media.isEmpty)
precondition(Idea.sharedReference(["Just a thought"]).notes == "Just a thought")
precondition(Idea.sharedReference([String(repeating: "a", count: 512_000), bareReel]).source == a.source)
print("Passed mixed Reel representations, tracking removal, link-only and local-path handling")

let researchFixtures = [
    ("https://x.com/studio/status/345?s=20&t=click#post", "X", "https://x.com/studio/status/345#post"),
    ("https://mobile.twitter.com/name/status/12?s=1", "X", "https://mobile.twitter.com/name/status/12"),
    ("https://t.co/example", "X", "https://t.co/example"),
    ("https://x.com/search?q=notes&t=recent", "X", "https://x.com/search?q=notes&t=recent"),
    ("https://vm.tiktok.com/ZDemo/?_r=1&_t=xx", "TikTok", "https://vm.tiktok.com/ZDemo/"),
    ("https://www.tiktok.com/@demo/video/12?lang=en&sender_web_id=private&share_app_id=1",
     "TikTok", "https://www.tiktok.com/@demo/video/12?lang=en"),
    ("https://youtu.be/clip?si=x&t=73#test", "YouTube", "https://youtu.be/clip?t=73#test"),
    ("https://m.youtube.com/watch?v=vv&feature=shared&list=one&index=4",
     "YouTube", "https://m.youtube.com/watch?v=vv&list=one&index=4"),
    ("https://www.reddit.com/r/study/comments/id?UTM_SOURCE=test&sort=old",
     "Reddit", "https://www.reddit.com/r/study/comments/id?sort=old"),
    ("https://www.threads.net/@study/post/x?igsh=private", "Threads", "https://www.threads.net/@study/post/x"),
    ("https://www.threads.com/@study/post/x", "Threads", "https://www.threads.com/@study/post/x"),
    ("https://www.linkedin.com/posts/abc?ref=one%26two&ref=2&utm_medium=test",
     "LinkedIn", "https://www.linkedin.com/posts/abc?ref=one%26two&ref=2"),
    ("https://m.facebook.com/watch?v=500&fbclid=abc", "Facebook", "https://m.facebook.com/watch?v=500"),
    ("https://pin.it/a12", "Pinterest", "https://pin.it/a12"),
    ("https://bsky.app/profile/example.org/post/demo", "Bluesky", "https://bsky.app/profile/example.org/post/demo"),
    ("https://www.example.org/read?si=abc&utm_keep=a%26b#methods", "example.org",
     "https://www.example.org/read?si=abc&utm_keep=a%26b#methods"),
    ("https://x.com.example.org/s/status/78?t=keep", "x.com.example.org", "https://x.com.example.org/s/status/78?t=keep"),
    ("https://notiktok.com/post?_t=keep", "notiktok.com", "https://notiktok.com/post?_t=keep"),
]
for (link, site, expected) in researchFixtures {
    let entry = Idea.sharedReference(["Why this works", link])
    precondition(entry.researchSource == site && entry.source == expected, "Bad source for " + site)
    precondition(entry.matches(site) && entry.notes == "Why this works" && entry.media.isEmpty)
    let restored = try Idea.imported(entry.portable())
    precondition(restored.source == expected && restored.researchSource == site)
    precondition(Idea.sharedReference([link, "Why this works"]).notes == entry.notes)
}
precondition(Idea.fromShare("https://x.com/studio/status/123").label == "Post by @studio")
precondition(Idea.fromShare("https://www.tiktok.com/@demo/video/12").label == "TikTok by @demo")
precondition(Idea.fromShare("Just notes").researchSource == nil)
var referenceOnly = Idea()
referenceOnly.reference = "film.mp4"
precondition(referenceOnly.researchSource == "Video")
print("Passed \(researchFixtures.count) research link cases, independent captions, source labels and transfers")

let article = "https://example.org/wiki/Paper_(book)"
precondition(Idea.fromShare(article).source == article)
precondition(Idea.fromShare("Cite this (" + article + ").").source == article)
precondition(Idea.fromShare("Cite this <" + article + ">").notes == "Cite this")
precondition(Idea.fromShare("Compare “https://x.com/w/status/20?s=4”").source == "https://x.com/w/status/20")
precondition(Idea.fromShare("An idea about Twitter").matches("twitter"))
precondition(Idea.fromShare("https://x.com/studio/status/123").matches("twitter"))
print("Passed quoted links, balanced parentheses and source search")

let quote = Idea.sharedReference(["A line from an article."])
let restoredQuote = try Idea.imported(quote.portable())
precondition(restoredQuote.notes == quote.notes && restoredQuote.researchSource == "Text")
precondition(Idea.sharedReference([""]).researchSource == nil && Idea().researchSource == nil)
precondition(Idea.sharedReference(["caption", bareReel]).sharedText == nil)
print("Passed shared excerpt transfer and ordinary note separation")
