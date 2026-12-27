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
        Text(text.uppercased()).font(.system(.caption, design: .monospaced, weight: .bold)).tracking(1.2)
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
    @StateObject private var sender = MacSender()
    @State private var showMac = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @State var filter = "All"
    @State var query = ""
    @State var search = false
    // Pass the action with the selected item so SwiftUI never presents a stale
    // recording flag from the previous sheet.
    private struct EditorRequest: Identifiable {
        let idea: Idea
        let speak: Bool
        var id: UUID { idea.id }
    }
    @State private var editing: EditorRequest?
    @State var removing: Idea?
    @State var importing = false
    @State var help = false
    @State var queuedURL: URL?
    @State private var selectedSource: String?
    let filters = ["All", "Research", "Videos", "Ideas", "Scripts", "Filmed"]
    var sources: [String] {
        Set(book.ideas.compactMap(\.researchSource)).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }
    var visible: [Idea] {
        book.ideas.filter { item in
            guard item.matches(query) else { return false }
            switch filter {
            case "All": return true
            case "Research":
                guard let site = item.researchSource else { return false }
                return selectedSource == nil || selectedSource == site
            case "Videos": return item.reference != nil
            default: return filter == item.stage + "s" || filter == item.stage
            }
        }
    }
    private var sourcePicker: some View {
        Menu {
            Picker("Source", selection: $selectedSource) {
                Text("All sources").tag(nil as String?)
                ForEach(sources, id: \.self) { site in Text(site).tag(Optional(site)) }
            }
        } label: {
            HStack(spacing: 6) {
                Text(selectedSource ?? "All sources").lineLimit(1)
                Image(systemName: "chevron.down").font(.caption.bold())
            }.font(.subheadline.bold()).foregroundStyle(Color.redInk).frame(minHeight: 44)
        }.accessibilityLabel("Filter by source").accessibilityValue(selectedSource ?? "All sources")
    }
    func start(_ idea: Idea = Idea(), speak: Bool = false) {
        guard book.disk != nil else {
            book.problem = "Shared storage unavailable."
            return
        }
        editing = EditorRequest(idea: idea, speak: speak)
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
                    Image(systemName: search ? "xmark" : "magnifyingglass").frame(width: 44, height: 44)
                }.accessibilityLabel(search ? "Close search" : "Search")
                Menu {
                    Button(sender.paired ? "Phone inbox (\(sender.pending) waiting)" : "Pair Mac", systemImage: "desktopcomputer") { showMac = true }
                    Button("Import idea, script or movie", systemImage: "square.and.arrow.down") {
                        importing = true
                    }
                    Button("Using Someplace", systemImage: "questionmark.circle") { help = true }
                    if let url = URL(string: "https://abwhb.github.io/paper-prompter/someplace/privacy/") {
                        Link(destination: url) { Label("Privacy policy", systemImage: "hand.raised") }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title2).frame(width: 44, height: 44)
                }.accessibilityLabel("More")
            }.padding(.horizontal, 20).padding(.vertical, 10)
            if search {
                TextField("Search sources, notes and scripts", text: $query).padding().background(
                    .white, in: RoundedRectangle(cornerRadius: 14)
                ).padding(.horizontal, 20)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline) {
                            sectionTitle.fixedSize()
                            Spacer()
                            sectionInfo.fixedSize()
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            sectionTitle
                            sectionInfo
                        }
                    }.padding(.top, 10)
                    if !book.ideas.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(filters, id: \.self) { f in
                                    Button(f) { filter = f; selectedSource = nil }.font(.subheadline.bold()).padding(.horizontal, 14)
                                        .padding(.vertical, 10)
                                        .frame(minHeight: 44)
                                        .accessibilityAddTraits(filter == f ? .isSelected : [])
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
                        Text(filter == "Research" && query.isEmpty && selectedSource == nil
                            ? "Share a post, passage or video to Someplace to keep it here." : "No matching ideas.").foregroundStyle(Color.pencil).padding(.vertical, 36)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 620 : 310), spacing: 16)], alignment: .leading, spacing: 16) {
                    ForEach(visible) { idea in
                        HStack(spacing: 8) {
                            Button {
                                start(idea)
                            } label: {
                                IdeaRow(item: idea, disk: book.disk, research: filter == "Research")
                                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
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
                            if idea.researchSource != nil {
                                Button { start(idea, speak: true) } label: {
                                    Image(systemName: "mic.fill").font(.title3.weight(.medium))
                                        .foregroundStyle(Color.ink).frame(width: 46, height: 46)
                                        .background(Color.golden.opacity(0.42), in: Circle())
                                }.buttonStyle(.plain)
                                    .accessibilityLabel("Add voice note to \(idea.label)")
                                    .accessibilityHint("Starts recording on this saved item")
                            }
                        }.pageCard()
                    }
                    }
                }.padding(.horizontal, 20).padding(.bottom, 24).frame(maxWidth: 1000).frame(maxWidth: .infinity)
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
                        Color.redInk, in: Circle()
                    ).foregroundStyle(.white)
                }.accessibilityLabel("Record voice note")
            }.padding(.horizontal, 20).padding(.vertical, 10)
        }.frame(maxWidth: 1000).frame(maxWidth: .infinity).foregroundStyle(Color.ink).background(Color.paper.ignoresSafeArea())
            .onChange(of: phase, initial: true) { _, p in
                if p == .active {
                    if editing == nil { book.reload() }
                    sender.retry()
                }
            }
            .onChange(of: book.ideas) { _, _ in
                if let selectedSource, !sources.contains(selectedSource) { self.selectedSource = nil }
            }
            .onOpenURL { url in if editing != nil { queuedURL = url } else { read(url) } }
            .fullScreenCover(
                item: $editing,
                onDismiss: {
                    if filter != "Research" {
                        filter = "All"
                        query = ""
                    }
                    book.reload()
                    if let url = queuedURL {
                        queuedURL = nil
                        read(url)
                    }
                }
            ) { request in
                if let disk = book.disk {
                    Editor(idea: request.idea, disk: disk, book: book, speak: request.speak).environmentObject(sender)
                }
            }
            .sheet(isPresented: $help) { Help() }
            .sheet(isPresented: $showMac) {
                NavigationStack {
                    MacTransfer(idea: nil).environmentObject(sender).toolbar {
                        Button("Done") { showMac = false }
                    }
                }
            }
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
    private var sectionTitle: some View {
        Text(filter == "Research" ? "Research" : "Notebook")
            .font(.system(.largeTitle, design: .rounded, weight: .heavy)).tracking(-1)
            .accessibilityAddTraits(.isHeader)
    }
    @ViewBuilder private var sectionInfo: some View {
        if filter == "Research" { sourcePicker } else { Caption("\(visible.count) saved") }
    }
    var welcome: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Label("FIRST PAGE", systemImage: "bookmark.fill").font(.caption.bold()).tracking(1.3)
                        .foregroundStyle(Color.redInk)
                    Spacer()
                    Image(systemName: "quote.closing").font(.title).foregroundStyle(Color.hot).accessibilityHidden(true)
                }
                Text("What’s on\nyour mind?").font(.system(.largeTitle, design: .serif, weight: .bold)).tracking(-1.6)
                Text("Save a post, jot down a thought or record why it caught your eye.").foregroundStyle(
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
                    }.font(.headline).foregroundStyle(Color.redInk).frame(minHeight: 44)
                }
            }.padding(6).pageCard()
            Button {
                help = true
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: "square.and.arrow.up").font(.title2).frame(width: 42, height: 42).background(
                        Color.sheet, in: Circle())
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Save from other apps").font(.headline)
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
    let research: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                if item.pinned { Image(systemName: "pin.fill").foregroundStyle(Color.redInk) }
                if research, let source = item.researchSource {
                    Label(source, systemImage: !item.source.isEmpty ? "link" : (item.reference == nil ? "text.quote" : "film"))
                        .font(.subheadline.bold()).lineLimit(1).foregroundStyle(Color.redInk)
                } else {
                    Text(item.stage.uppercased()).font(.caption.bold().monospaced()).tracking(1.2)
                        .foregroundStyle(Color.redInk)
                }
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
            } else if item.notes.isEmpty, item.title.isEmpty, let url = Idea.link(item.source) {
                Text(url.host.map { $0 + url.path } ?? item.source)
                    .font(.subheadline).foregroundStyle(Color.pencil).lineLimit(1).truncationMode(.middle)
            }
            if research {
                if !item.voice.isEmpty {
                    Label(item.voice.count == 1 ? "1 voice note" : "\(item.voice.count) voice notes",
                          systemImage: "waveform")
                        .font(.subheadline).foregroundStyle(Color.pencil)
                }
            } else {
                HStack(spacing: 14) {
                    if let url = Idea.link(item.source) {
                        Label(Idea.sourceName(url), systemImage: "link").lineLimit(1)
                    } else if item.sharedText == true, item.reference == nil {
                        Label("Text", systemImage: "text.quote")
                    }
                    if !item.voice.isEmpty { Label("\(item.voice.count)", systemImage: "waveform") }
                    if !item.shots.isEmpty {
                        Label("\(item.shots.filter(\.done).count)/\(item.shots.count)", systemImage: "checkmark.circle")
                    }
                    if !item.takes.isEmpty { Label("\(item.takes.count)", systemImage: "video") }
                    if !item.script.isEmpty { Text("\(item.script.split(whereSeparator:\.isWhitespace).count) words") }
                    Spacer()
                    if item.researchSource == nil { Image(systemName: "arrow.up.right") }
                }.font(.subheadline).foregroundStyle(Color.pencil)
            }
        }
    }
}
struct Help: View {
    @Environment(\.dismiss) var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section("Save research") {
                    Text(
                        "Share a post from X, TikTok, Instagram or a browser. In the iPhone share sheet, choose Someplace. If it’s missing, tap More, then Edit to add it to Favorites."
                    )
                    Text("Save link keeps a bookmark. Save text keeps a passage you selected. Save video keeps a playable copy when an app shares a file.")
                    Text("Open Research to filter by source. Tap the microphone on a saved post to explain why you kept it. The recording and transcript stay with that post.")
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
