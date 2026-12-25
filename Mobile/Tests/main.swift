import Foundation

let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { try? FileManager.default.removeItem(at: path) }
let one = try Notebook(root: path)
let two = try Notebook(root: path)
var a = Idea.fromShare("Watch the cut. https://www.instagram.com/reel/ABC/?igsh=secret&utm_medium=copy")
precondition(a.source == "https://www.instagram.com/reel/ABC/" && a.notes == "Watch the cut.")
precondition(Idea.link("javascript:alert(1)") == nil && Idea.link("https://instagram.com@evil.org") == nil)
precondition(!Idea.instagram(URL(string: "https://instagram.com.example.org")!))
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
