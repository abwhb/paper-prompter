import Foundation
let path=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer {try? FileManager.default.removeItem(at:path)}
let one=try Notebook(root:path),two=try Notebook(root:path)
var a=Idea.fromShare("Watch the cut. https://www.instagram.com/reel/ABC/?igsh=secret&utm_medium=copy")
precondition(a.source=="https://www.instagram.com/reel/ABC/" && a.notes=="Watch the cut.")
precondition(Idea.link("javascript:alert(1)")==nil && Idea.link("https://instagram.com@evil.org")==nil)
precondition(!Idea.instagram(URL(string:"https://instagram.com.example.org")!))
a.shots=[Shot(text:"Record the close",done:true)]
a.script="# HOOK: Test\n**Ready?** / Go.\n[show: cue]\n# ENDING: Finish\nThanks."
a.voice=["audio.m4a"];a.takes=["clip.mov"];a.reference="src.mp4"
try one.save(a)
var b=Idea.fromShare("Another idea")
try two.save(b)
a.notes += " My version."
try one.save(a)
let list=try two.list()
precondition(list.ideas.count==2 && list.ideas.contains(a))
let plain=try a.portable()
let c=try Idea.imported(plain)
precondition(c.media.isEmpty && c.id != a.id && c.shots.first?.done==true && c.script==a.script)
let malicious=try Idea.imported(JSONEncoder().encode(a))
precondition(malicious.media.isEmpty && !Notebook.validName("../victim.mov"))
precondition(!a.brief.contains("clip.mov"))
let lines=Script(c.script).selected(Choices(),directions:false).flatMap(\.tokens).map(\.text)
precondition(lines==["Ready?","/","Go.","Thanks."])
try two.remove(b)
let after=try one.list()
precondition(after.ideas==[a])
print("Passed shared inbox, storage, transfer, URL, shot list, agent isolation and Mac script parsing")
