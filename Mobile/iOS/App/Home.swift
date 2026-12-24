import SwiftUI
import UniformTypeIdentifiers

extension Color {
    init(_ hex: Int) {
        self.init(
            red: Double(hex >> 16) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
    static let paper = Color(0xFFF5E1), ink = Color(0x1D1916), hot = Color(0xF4472B), redInk = Color(0xB92A18)
    static let pencil = Color(0x6B6058), golden = Color(0xFFC53A), line = Color(0xE5D3B4), sheet = Color(0xFFFCF4)
}
struct Stamp: ButtonStyle {
    var fill = Color.ink
    var foreground = Color.white
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.headline).foregroundStyle(foreground).frame(maxWidth: .infinity).frame(minHeight: 50)
            .background(fill, in: RoundedRectangle(cornerRadius: 16)).opacity(c.isPressed ? 0.76 : 1)
    }
}
struct Caption: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased()).font(.system(size: 12, weight: .bold, design: .monospaced)).tracking(1.2)
            .foregroundStyle(Color.pencil)
    }
}
struct Sheet: ViewModifier {
    func body(content: Content) -> some View {
        content.padding(17).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.sheet, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.line, lineWidth: 1))
            .shadow(color: .ink.opacity(0.045), radius: 0, y: 3)
    }
}
extension View { func pageCard() -> some View { modifier(Sheet()) } }

@main struct PaperApp: App {
    var body: some Scene { WindowGroup { Home().preferredColorScheme(.light).tint(.redInk) } }
}

@MainActor final class Book: ObservableObject {
    @Published var ideas: [Idea] = []
    @Published var problem: String?
    let disk: Notebook?
    init() {
        do { disk = try Notebook.local() } catch {
            disk = nil
            problem = error.localizedDescription
        }
        reload()
    }
    func reload() {
        guard let disk else { return }
        do {
            let result = try disk.list()
            ideas = result.ideas
            if result.unreadable > 0 { problem = "Some files couldn’t be read. They were left untouched." }
        } catch { problem = error.localizedDescription }
    }
    func save(_ item: Idea) throws {
        guard let disk else { throw PaperError("Shared folder unavailable. No changes saved.") }
        try disk.save(item)
        ideas.removeAll { $0.id == item.id }
        ideas.insert(item, at: 0)
    }
    func remove(_ item: Idea) {
        do {
            try disk?.remove(item)
            reload()
        } catch { problem = error.localizedDescription }
    }
}

struct Home: View {
    @Environment(\.scenePhase) var phase
    @StateObject var book = Book()
    @State var filter = "All"
    @State var query = ""
    @State var search = false
    @State var editing: Idea?
    @State var removing: Idea?
    @State var importing = false
    @State var help = false
    @State var queuedURL: URL?
    @State var capturing = false
    let filters = ["All", "Videos", "Ideas", "Scripts", "Filmed"]
    var visible: [Idea] {
        book.ideas.filter { i in
            (filter == "All" || (filter == "Videos" && i.reference != nil) || filter == i.stage + "s" || filter == i.stage)
                && (query.isEmpty
                    || [i.title, i.notes, i.script, i.source].joined(separator: " ")
                        .localizedCaseInsensitiveContains(query))
        }
    }
    func start(_ idea: Idea = Idea(), speak: Bool = false) {
        guard book.disk != nil else {
            book.problem = "Shared storage unavailable."
            return
        }
        capturing = speak
        editing = idea
    }
    func read(_ url: URL) {
        do {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let ext = url.pathExtension.lowercased()
            if ["mov", "mp4", "m4v"].contains(ext) {
                guard let disk = book.disk else { return }
                var item = Idea()
                item.title = url.deletingPathExtension().lastPathComponent
                item.reference = try disk.addMovie(url, to: item.id)
                try book.save(item)
                start(item)
            } else {
                guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 2_000_000 else {
                    throw PaperError("Choose a text file under 2 MB.")
                }
                let data = try Data(contentsOf: url)
                if ext == "json" {
                    start(try Idea.imported(data))
                } else {
                    guard let text = String(data: data, encoding: .utf8) else {
                        throw PaperError("Choose a UTF-8 script.")
                    }
                    var item = Idea()
                    item.title = url.deletingPathExtension().lastPathComponent
                    item.script = text
                    start(item)
                }
            }
        } catch { book.problem = error.localizedDescription }
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image("Mark").resizable().frame(width: 40, height: 40).clipShape(RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
                Text("Someplace").font(.system(size: 25, weight: .heavy, design: .rounded)).tracking(-1)
                    .lineLimit(1).minimumScaleFactor(0.75)
                Spacer()
                Button {
                    search.toggle()
                    query = ""
                } label: {
                    Image(systemName: search ? "xmark" : "magnifyingglass").frame(width: 40, height: 44)
                }.accessibilityLabel("Search")
                Menu {
                    Button("Import idea, script or movie", systemImage: "square.and.arrow.down") {
                        importing = true
                    }
                    Button("Using Someplace", systemImage: "questionmark.circle") { help = true }
                    if let url = URL(string: "https://abwhb.github.io/paper-prompter/someplace/privacy/") {
                        Link(destination: url) { Label("Privacy policy", systemImage: "hand.raised") }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title2).frame(width: 40, height: 44)
                }.accessibilityLabel("More")
            }.padding(.horizontal, 20).padding(.vertical, 10)
            if search {
                TextField("Search ideas, notes and scripts", text: $query).padding().background(
                    .white, in: RoundedRectangle(cornerRadius: 14)
                ).padding(.horizontal, 20)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Notebook").font(.system(size: 41, weight: .heavy, design: .rounded)).tracking(-1.8)
                        Spacer()
                        Caption("\(book.ideas.count) saved")
                    }.padding(.top, 10)
                    if !book.ideas.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(filters, id: \.self) { f in
                                    Button(f) { filter = f }.font(.subheadline.bold()).padding(.horizontal, 14)
                                        .padding(.vertical, 10)
                                        .background(
                                            filter == f ? Color.ink : Color.line.opacity(0.55), in: Capsule()
                                        )
                                        .foregroundStyle(filter == f ? Color.paper : .ink)
                                }
                            }
                        }
                    }
                    if book.ideas.isEmpty {
                        welcome
                    } else if visible.isEmpty {
                        Text("No matching ideas.").foregroundStyle(Color.pencil).padding(.vertical, 36)
                    }
                    ForEach(visible) { idea in
                        Button {
                            start(idea)
                        } label: {
                            IdeaRow(item: idea, disk: book.disk)
                        }.buttonStyle(.plain)
                            .contextMenu {
                                Button(idea.pinned ? "Unpin" : "Pin to top", systemImage: "pin") {
                                    do {
                                        var copy = idea
                                        copy.pinned.toggle()
                                        try book.save(copy)
                                        book.reload()
                                    } catch { book.problem = error.localizedDescription }
                                }
                                Button("Delete", systemImage: "trash", role: .destructive) { removing = idea }
                            }
                    }
                }.padding(.horizontal, 20).padding(.bottom, 24)
            }.scrollDismissesKeyboard(.immediately).refreshable { book.reload() }
            HStack(spacing: 12) {
                Button {
                    start()
                } label: {
                    Label("New idea", systemImage: "plus")
                }.buttonStyle(Stamp())
                Button {
                    start(speak: true)
                } label: {
                    Image(systemName: "waveform").font(.title2.bold()).frame(width: 54, height: 54).background(
                        Color.hot, in: Circle()
                    ).foregroundStyle(.white)
                }.accessibilityLabel("Record voice note")
            }.padding(.horizontal, 20).padding(.vertical, 10)
        }.foregroundStyle(Color.ink).background(Color.paper.ignoresSafeArea())
            .onChange(of: phase) { _, p in if p == .active && editing == nil { book.reload() } }
            .onOpenURL { url in if editing != nil { queuedURL = url } else { read(url) } }
            .fullScreenCover(
                item: $editing,
                onDismiss: {
                    filter = "All"
                    query = ""
                    book.reload()
                    if let url = queuedURL {
                        queuedURL = nil
                        read(url)
                    }
                }
            ) { idea in
                if let disk = book.disk { Editor(idea: idea, disk: disk, book: book, speak: capturing) }
            }
            .sheet(isPresented: $help) { Help() }
            .fileImporter(
                isPresented: $importing,
                allowedContentTypes: [.json, .plainText, .movie, UTType(filenameExtension: "md") ?? .plainText]
            ) { r in
                do { read(try r.get()) } catch { book.problem = error.localizedDescription }
            }
            .alert(
                "Delete this idea and its media?",
                isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })
            ) {
                Button("Cancel", role: .cancel) {}
                Button("Delete", role: .destructive) { if let removing { book.remove(removing) } }
            }
            .alert(
                "Notebook",
                isPresented: Binding(get: { book.problem != nil }, set: { if !$0 { book.problem = nil } })
            ) {
                Button("OK") {}
            } message: {
                Text(book.problem ?? "")
            }
    }
    var welcome: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Label("FIRST PAGE", systemImage: "bookmark.fill").font(.caption.bold()).tracking(1.3)
                        .foregroundStyle(Color.redInk)
                    Spacer()
                    Image(systemName: "quote.closing").font(.title).foregroundStyle(Color.hot)
                }
                Text("What’s on\nyour mind?").font(.system(size: 43, weight: .bold, design: .serif)).tracking(-1.6)
                Text("Write it down, say it out loud or save a Reel with a note about why you liked it.").foregroundStyle(
                    Color.pencil
                ).fixedSize(horizontal: false, vertical: true)
                Divider()
                Button {
                    var item = Idea()
                    item.title = "Two ways to start"
                    item.script = sample
                    item.shots = [Shot(text: "Film both openings")]
                    start(item)
                } label: {
                    HStack {
                        Text("Try a practice script")
                        Spacer()
                        Image(systemName: "arrow.up.right")
                    }.font(.headline).foregroundStyle(Color.redInk)
                }
            }.padding(6).pageCard()
            Button {
                help = true
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: "square.and.arrow.up").font(.title2).frame(width: 42, height: 42).background(
                        Color.sheet, in: Circle())
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Save from Instagram").font(.headline)
                        Text("Share → Someplace").font(.subheadline).foregroundStyle(Color.pencil)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption)
                }
            }.padding(.horizontal, 6)
        }
    }
}
struct IdeaRow: View {
    let item: Idea
    let disk: Notebook?
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                if item.pinned { Image(systemName: "pin.fill").foregroundStyle(Color.redInk) }
                Text(item.stage.uppercased()).font(.caption.bold().monospaced()).tracking(1.2).foregroundStyle(
                    Color.redInk)
                Spacer()
                Text(Date(timeIntervalSince1970: item.modified), format: .dateTime.day().month()).font(.caption)
                    .foregroundStyle(Color.pencil)
            }
            HStack(spacing: 12) {
                if let name = item.reference, let disk {
                    ReferencePreview(url: disk.media(item, name))
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(item.label).font(.system(size: 25, weight: .bold, design: .serif)).lineLimit(2)
                    if item.reference != nil {
                        Text("Saved video").font(.caption.bold()).foregroundStyle(Color.redInk)
                    }
                }
            }
            if !item.notes.isEmpty && item.label != item.notes {
                Text(item.notes).lineLimit(2).foregroundStyle(Color.pencil)
            }
            HStack(spacing: 14) {
                if let url = Idea.link(item.source) {
                    Label(Idea.instagram(url) ? "Instagram" : (url.host ?? "Link"), systemImage: "link").lineLimit(
                        1)
                }
                if !item.voice.isEmpty { Label("\(item.voice.count)", systemImage: "waveform") }
                if !item.shots.isEmpty {
                    Label("\(item.shots.filter(\.done).count)/\(item.shots.count)", systemImage: "checkmark.circle")
                }
                if !item.takes.isEmpty { Label("\(item.takes.count)", systemImage: "video") }
                if !item.script.isEmpty { Text("\(item.script.split(whereSeparator:\.isWhitespace).count) words") }
                Spacer()
                Image(systemName: "arrow.up.right")
            }.font(.subheadline).foregroundStyle(Color.pencil)
        }.pageCard()
    }
}
struct Help: View {
    @Environment(\.dismiss) var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section("From Instagram") {
                    Text(
                        "On a Reel, tap Share and open the system share sheet. In the apps row, tap More, then Edit to add Someplace to Favorites. When you see Save video, a copy stays on your phone. If Instagram only sends a link, use Add video from Photos to attach a video you have permission to save. You can also share a video directly from Photos or Files."
                    )
                }
                Section("Local by default") {
                    Text(
                        "Tap the waveform for a quick note to yourself. When you stop recording, Whisper Base transcribes your voice offline. Choose a spoken language if Auto gets it wrong, then tap Transcribe. Your original recording stays in the note."
                    )
                }
                Section("Offline transcription") {
                    Text("Whisper Base · Multilingual · 60 MB included. No account or speech service needed.")
                    if let url = Bundle.main.url(forResource: "NOTICES", withExtension: "txt"),
                        let licenses = try? String(contentsOf: url, encoding: .utf8) {
                        NavigationLink("Open-source licenses") {
                            ScrollView { Text(licenses).font(.footnote).padding().textSelection(.enabled) }
                                .navigationTitle("Licenses").navigationBarTitleDisplayMode(.inline)
                        }
                    }
                }
                Section("Move an idea") {
                    Text(
                        "Use Share inside an idea to send the text and checklist as a draft file. Send audio and videos separately. Share a script as text to open it in Paper Prompter on your Mac. Export important work before deleting the app."
                    )
                }
                Section("Your agent") {
                    Text(
                        "Send a single brief. Review the response and save it as a separate script. An external agent may process anything you choose to share."
                    )
                }
                Section("Help and privacy") {
                    if let url = URL(string: "https://abwhb.github.io/paper-prompter/someplace/") {
                        Link("Someplace support", destination: url)
                    }
                    if let url = URL(string: "https://abwhb.github.io/paper-prompter/someplace/privacy/") {
                        Link("Privacy policy", destination: url)
                    }
                }
            }.navigationTitle("Field guide").toolbar { Button("Done") { dismiss() } }
        }
    }
}
