import AVKit
import PhotosUI
import SwiftUI

struct SendItem: Identifiable {
    let id = UUID()
    let url: URL
}
struct SendSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct Editor: View {
    @EnvironmentObject private var sender: MacSender
    @Environment(\.dynamicTypeSize) private var typeSize
    @State var idea: Idea
    let disk: Notebook
    @ObservedObject var book: Book
    var speak: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @StateObject private var voice = Voice()
    @State private var tab = 0
    @State private var task = ""
    @State private var message = ""
    @State private var status = ""
    @State private var showPicker = false
    @State private var copying = false
    @State private var transfer: SendItem?
    @State private var playback: SendItem?
    @State private var proposal = ""
    @State private var review = false
    @State private var studio = false
    @State private var lastWrite: Idea?
    @State private var showReference = false
    @State private var showingShots = false
    @AppStorage("offlineLanguage") var language = "auto"
    @AppStorage("wpm") var wpm = 140.0
    @State private var sharing = false
    @FocusState private var typing: Bool
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button {
                    if persist() { dismiss() }
                } label: {
                    Image(systemName: "chevron.left").font(.headline)
                    Text("Notebook")
                }.frame(minHeight: 44).accessibilityLabel("Notebook").disabled(voice.busy || copying)
                Spacer()
                if !typeSize.isAccessibilitySize { Text(status).font(.caption).foregroundStyle(Color.pencil) }
                Button {
                    idea.pinned.toggle()
                } label: {
                    Image(systemName: idea.pinned ? "pin.fill" : "pin")
                        .foregroundStyle(idea.pinned ? Color.redInk : Color.ink).frame(width: 44, height: 44)
                }.accessibilityLabel(idea.pinned ? "Unpin note" : "Pin note")
                Button {
                    typing = false
                    sharing = true
                } label: {
                    Image(systemName: "square.and.arrow.up").frame(width: 44, height: 44)
                }.accessibilityLabel("Share or transfer idea").disabled(voice.busy || copying)
            }.padding(.horizontal, 18)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    TextField("Name your idea", text: $idea.title, axis: .vertical).font(
                        .system(.title, design: .serif, weight: .bold)
                    ).focused($typing)
                    Picker("Page", selection: $tab) {
                        Text("Notes").tag(0)
                        Text("Script").tag(1)
                        Text("Takes \(idea.takes.count)").tag(2)
                    }.pickerStyle(.segmented).disabled(voice.busy)
                    if tab == 0 { notes } else if tab == 1 { writing } else { takes }
                    if tab != 2 { shots }
                }.padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 28)
            }.scrollDismissesKeyboard(.interactively)
            if typing && !voice.recording {
                HStack {
                    Spacer()
                    Button("Done") { typing = false }.font(.headline)
                }.padding(.horizontal, 22).padding(.vertical, 10)
            } else if tab == 0 {
                HStack(spacing: 10) {
                    Button {
                        toggleVoice()
                    } label: {
                        Label(
                            voice.recording ? "Stop \(voice.seconds)s" : (idea.researchSource == nil ? "Speak" : "Voice note"),
                            systemImage: voice.recording ? "stop.fill" : "waveform")
                    }.buttonStyle(Stamp(fill: voice.recording ? .redInk : .ink)).disabled(
                        voice.busy && !voice.recording)
                    Button {
                        tab = 1
                    } label: {
                        Label("Script", systemImage: "arrow.right")
                    }.buttonStyle(Stamp(fill: .line, foreground: .ink)).disabled(voice.busy)
                }.padding(.horizontal, 20).padding(.vertical, 10)
            } else {
                Button {
                    if persist() { studio = true }
                } label: {
                    Label("Open prompter", systemImage: "text.viewfinder")
                }.buttonStyle(Stamp())
                    .disabled(voice.busy || idea.script.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .opacity(idea.script.isEmpty ? 0.4 : 1).padding(.horizontal, 20).padding(.vertical, 10)
            }
        }.frame(maxWidth: 740).frame(maxWidth: .infinity).background(Color.paper.ignoresSafeArea()).foregroundStyle(Color.ink)
            .onAppear {
                if lastWrite == nil {
                    lastWrite = idea
                    if !speak && !idea.script.isEmpty { tab = 1 }
                    if !book.ideas.contains(where: { $0.id == idea.id }) { _ = persist() } else { status = "Saved" }
                    if speak { toggleVoice() }
                }
            }
            .onChange(of: idea) { _, new in if new != lastWrite { _ = persist() } }
            .onChange(of: phase) { _, new in if new != .active && voice.recording { voice.stop() } }
            .onChange(of: voice.saved) { _, name in
                guard let name, !idea.voice.contains(name) else { return }
                idea.voice.append(name)
                guard persist() else { return }
                voice.transcribe(disk.media(idea, name), locale: language) { appendNote($0) }
            }
            .alert(
                "Someplace", isPresented: Binding(get: { !message.isEmpty }, set: { if !$0 { message = "" } })
            ) {
                Button("OK") {}
            } message: {
                Text(message)
            }
            .sheet(isPresented: $showPicker) {
                SelectMovie { provider in
                    showPicker = false
                    if let provider { attach(provider) }
                }
            }
            .sheet(item: $playback) { item in PlayerSheet(url: item.url) }
            .sheet(item: $transfer) { item in SendSheet(url: item.url) }
            .sheet(isPresented: $sharing) { shareMenu.presentationDetents([.large]) }
            .sheet(isPresented: $review) { agent }
            .fullScreenCover(isPresented: $studio) {
                StudioView(script: idea.script, folder: disk.folder(idea.id)) { name in
                    idea.takes.append(name)
                    tab = 2
                    _ = persist()
                }
            }
    }
    private func attach(_ provider: NSItemProvider) {
        guard !copying, idea.reference == nil else { return }
        copying = true
        Task { @MainActor in
            defer { copying = false }
            do {
                let name = try await VideoImport.receive(provider, disk: disk, id: idea.id)
                idea.reference = name
                if !persist() {
                    idea.reference = nil
                    try? FileManager.default.removeItem(at: disk.media(idea, name))
                }
            } catch { message = error.localizedDescription }
        }
    }
    @ViewBuilder var reference: some View {
        VStack(alignment: .leading, spacing: 10) {
            Caption("Reference")
            HStack {
                Image(systemName: "link").foregroundStyle(Color.redInk)
                TextField("Paste a post or web link", text: $idea.source).keyboardType(.URL)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().focused($typing)
                if let link = Idea.link(idea.source) {
                    Link(destination: link) { Image(systemName: "arrow.up.right.square").font(.title2) }
                        .accessibilityLabel("Open \(Idea.sourceName(link)) link")
                }
            }.padding(14).background(Color.sheet, in: RoundedRectangle(cornerRadius: 13))
            if let link = Idea.link(idea.source), idea.reference == nil {
                Text("\(Idea.sourceName(link)) · Opens online").font(.caption).foregroundStyle(Color.pencil)
            } else if !idea.source.isEmpty && Idea.link(idea.source) == nil {
                Text("Use a full http or https link.").font(.caption).foregroundStyle(Color.redInk)
            }
            if let file = idea.reference {
                let url = disk.media(idea, file)
                HStack(spacing: 14) {
                    Button {
                        playback = SendItem(url: url)
                    } label: {
                        ReferencePreview(url: url)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Play video").font(.headline)
                            Text("Saved on this iPhone").font(.caption).foregroundStyle(Color.pencil)
                        }
                    }.buttonStyle(.plain).accessibilityLabel("Play saved video").disabled(voice.busy)
                    Spacer()
                    Button {
                        transfer = SendItem(url: url)
                    } label: {
                        Image(systemName: "square.and.arrow.up").frame(width: 38, height: 44)
                    }
                    .accessibilityLabel("Share saved video")
                }.pageCard()
            } else if copying {
                ProgressView("Saving video on this iPhone…")
            } else {
                Button {
                    typing = false
                    showPicker = true
                } label: {
                    Label("Add video from Photos", systemImage: "video.badge.plus")
                        .font(.subheadline.bold()).frame(minHeight: 44)
                }.disabled(voice.busy)
            }
        }
    }
    @ViewBuilder var notes: some View {
        let attached = idea.reference != nil || !idea.source.isEmpty
        if attached || showReference { reference }
        VStack(alignment: .leading, spacing: 10) {
            Caption(attached ? "What caught your eye?" : "Note to self")
            TextField(attached ? "Why did you save this?" : "Write a thought or tap Speak…", text: $idea.notes, axis: .vertical)
                .lineLimit(5...20).lineSpacing(5).font(.system(.body, design: .serif)).focused($typing)
            if !idea.notes.isEmpty {
                Divider()
                Button(
                    idea.script.isEmpty ? "Copy notes to script" : "Append notes to script",
                    systemImage: "doc.on.doc"
                ) {
                    idea.script += (idea.script.isEmpty ? "" : "\n\n") + idea.notes
                    tab = 1
                    typing = false
                }.font(.subheadline.bold()).disabled(voice.busy)
            }
        }.pageCard()
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Caption("Voice notes")
                Spacer()
                Menu {
                    ForEach(LocalSpeech.languages, id: \.self) { id in
                        Button(LocalSpeech.displayName(id)) { language = id }
                    }
                } label: {
                    Label(LocalSpeech.displayName(language), systemImage: "globe").font(
                        .caption.bold())
                }.disabled(voice.busy)
            }
            Text(
                voice.status.isEmpty
                    ? "Record up to 3 minutes. Your words appear here when you stop."
                    : voice.status
            )
            .font(.subheadline).foregroundStyle(Color.pencil)
            if voice.decoding {
                HStack {
                    ProgressView()
                    Spacer()
                    Button("Cancel", action: voice.cancelTranscription).frame(minHeight: 44)
                }
            }
            ForEach(Array(idea.voice.enumerated()), id: \.element) { i, name in
                mediaRow(name, label: "Voice note \(i+1)")
            }
        }
        if !attached && !showReference {
            Button {
                typing = false
                showReference = true
            } label: {
                Label("Add a link or video", systemImage: "paperclip")
                    .font(.subheadline.bold()).frame(minHeight: 44)
            }.disabled(voice.busy)
        }
    }
    @ViewBuilder var writing: some View {
        HStack {
            Caption("Your words")
            Spacer()
            let tokens = Script(idea.script).selected(Choices(), directions: false).flatMap(\.tokens)
            let words = tokens.filter(\.spoken).count
            let seconds = Int(ceil(tokens.reduce(0) { $0 + $1.weight } * 60 / max(wpm, 1)))
            Text("\(words) words · ~\(seconds)s").font(.caption.monospacedDigit()).foregroundStyle(Color.pencil)
        }
        VStack(alignment: .leading, spacing: 12) {
            TextField("Write how you speak…", text: $idea.script, axis: .vertical).focused($typing).lineLimit(
                10...80
            )
            .font(.system(size: 21, design: .serif)).lineSpacing(6)
            Divider()
            HStack {
                ForEach(["Hook", "Block", "Ending"], id: \.self) { name in
                    Button("+ \(name)") {
                        idea.script += (idea.script.isEmpty ? "" : "\n\n") + "# \(name.uppercased()): \(name)\n"
                        typing = true
                    }
                }
            }.font(.subheadline.bold())
        }.pageCard()
        Text("A slash / adds a beat. Wrap emphasis in **stars**. [show: visual cues] stay off the prompter.").font(
            .subheadline
        ).foregroundStyle(Color.pencil)
        Button {
            typing = false
            review = true
        } label: {
            HStack {
                Image(systemName: "sparkles")
                Text("Work with an agent").bold()
                Spacer()
                Image(systemName: "arrow.up.right")
            }.padding().background(Color.golden, in: RoundedRectangle(cornerRadius: 16))
        }.buttonStyle(.plain)
    }
    var shots: some View {
        DisclosureGroup(isExpanded: $showingShots) {
            ForEach($idea.shots) { $shot in
                HStack {
                    Button {
                        shot.done.toggle()
                    } label: {
                        Image(systemName: shot.done ? "checkmark.circle.fill" : "circle").font(.title2)
                    }
                    Text(shot.text).strikethrough(shot.done)
                    Spacer()
                    Button {
                        let id = shot.id
                        idea.shots.removeAll { $0.id == id }
                    } label: {
                        Image(systemName: "minus.circle")
                    }.accessibilityLabel("Remove \(shot.text)")
                }.padding(.vertical, 6)
            }
            HStack {
                TextField("Add a shot or task", text: $task).focused($typing).onSubmit(addShot)
                Button("Add", action: addShot).disabled(
                    task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }.padding(.vertical, 8)
        } label: {
            HStack {
                Label("Shot list", systemImage: "checklist").bold()
                Spacer()
                Text("\(idea.shots.filter(\.done).count)/\(idea.shots.count)").font(.subheadline.monospacedDigit())
            }
        }.pageCard()
    }
    func addShot() {
        let text = task.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty {
            idea.shots.append(Shot(text: text))
            task = ""
        }
    }
    func appendNote(_ text: String) -> Bool {
        guard idea.notes != text, !idea.notes.hasSuffix("\n" + text) else { return false }
        idea.notes += (idea.notes.isEmpty ? "" : "\n") + text
        return true
    }
    func toggleVoice() {
        typing = false
        if voice.recording {
            voice.stop()
            return
        }
        do {
            try FileManager.default.createDirectory(at: disk.folder(idea.id), withIntermediateDirectories: true)
            voice.begin(disk.media(idea, UUID().uuidString + ".m4a"))
        } catch { message = error.localizedDescription }
    }
    var takes: some View {
        VStack(alignment: .leading, spacing: 12) {
            if idea.takes.isEmpty {
                Text(
                    "Your recordings will appear here. Write a script, open the prompter and turn on the camera to record."
                ).foregroundStyle(Color.pencil)
            }
            ForEach(Array(idea.takes.enumerated().reversed()), id: \.element) { i, name in
                mediaRow(name, label: "Take \(i+1)")
            }
        }.pageCard()
    }
    func mediaRow(_ name: String, label: String) -> some View {
        let url = disk.media(idea, name)
        return HStack {
            Button {
                playback = SendItem(url: url)
            } label: {
                Label(label, systemImage: "play.circle.fill")
            }.disabled(voice.busy)
            Spacer()
            if name.hasSuffix(".m4a") {
                Button("Transcribe") { voice.transcribe(url, locale: language) { appendNote($0) } }.font(
                    .caption.bold()
                ).disabled(voice.busy)
            }
            Button {
                transfer = SendItem(url: url)
            } label: {
                Image(systemName: "square.and.arrow.up").frame(width: 44, height: 44)
            }.accessibilityLabel("Share \(label)")
        }
    }
    var shareMenu: some View {
        NavigationStack {
            List {
                Section("Local Wi-Fi") {
                    NavigationLink {
                        MacTransfer(idea: idea).environmentObject(sender)
                    } label: {
                        Label("Send to Mac", systemImage: "desktopcomputer")
                    }
                }
                Section("Export a file") {
                    Button("Draft file · notes, link, script and tasks", systemImage: "doc") {
                        export("Idea.paper.json")
                    }
                    Button("Script for Mac · plain text", systemImage: "text.alignleft") { export("Script.txt") }
                        .disabled(idea.script.isEmpty)
                    Button("Brief for an agent · Markdown", systemImage: "sparkles") { export("Brief.md") }
                }
                Text(
                    "Send via AirDrop, Messages or Save to Files. Audio and video stay private unless you share them separately."
                ).foregroundStyle(Color.pencil)
            }.navigationTitle("Transfer").toolbar { Button("Done") { sharing = false } }
        }
    }
    func export(_ name: String) {
        do {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let url = dir.appendingPathComponent(name)
            let data =
                try name.hasSuffix(".json")
                ? idea.portable() : Data((name == "Script.txt" ? idea.script : idea.brief).utf8)
            try data.write(to: url, options: .atomic)
            sharing = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { transfer = SendItem(url: url) }
        } catch {
            sharing = false
            message = error.localizedDescription
        }
    }
    var agent: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Share just this page").font(.title2.bold())
                    Text(
                        "Copy the text below into your agent. It includes the link, notes, tasks and script. Your media stays here."
                    ).foregroundStyle(Color.pencil)
                    Text(idea.brief).font(.callout).textSelection(.enabled).pageCard()
                    Button("Copy brief") {
                        UIPasteboard.general.string = idea.brief
                        status = "Brief copied"
                    }.buttonStyle(Stamp(fill: .golden, foreground: .ink))
                    Text("Review the response").font(.title2.bold())
                    TextField("Paste or edit a proposed script", text: $proposal, axis: .vertical).lineLimit(5...30)
                        .pageCard()
                    Button("Save as a separate script") {
                        do {
                            var copy = try Idea.imported(idea.portable())
                            copy.title = idea.label + " · Revision"
                            copy.script = proposal
                            try book.save(copy)
                            proposal = ""
                            review = false
                            message = "Revision saved to your notebook. Your original is unchanged."
                        } catch {
                            review = false
                            message = error.localizedDescription
                        }
                    }.buttonStyle(Stamp()).disabled(
                        proposal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }.padding(20)
            }.background(Color.paper).navigationTitle("Agent draft").navigationBarTitleDisplayMode(.inline).toolbar
            { Button("Done") { review = false } }
        }
    }
    @discardableResult func persist() -> Bool {
        if idea.title.isEmpty && idea.notes.isEmpty && idea.source.isEmpty && idea.script.isEmpty
            && idea.shots.isEmpty && idea.media.isEmpty && !book.ideas.contains(where: { $0.id == idea.id })
        {
            return true
        }
        if idea == lastWrite, book.ideas.contains(where: { $0.id == idea.id }) { return true }
        do {
            var item = idea
            item.modified = Date().timeIntervalSince1970
            if let url = Idea.link(item.source) { item.source = Idea.normalized(url) }
            try book.save(item)
            lastWrite = idea
            status = "Saved"
            return true
        } catch {
            message = error.localizedDescription
            status = "Unsaved"
            return false
        }
    }
}
struct PlayerSheet: View {
    @State var player: AVPlayer
    init(url: URL) { _player = State(initialValue: AVPlayer(url: url)) }
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button("Done") { dismiss() }.font(.headline).foregroundStyle(.white)
                    .frame(minWidth: 60, minHeight: 48).accessibilityIdentifier("Close playback")
            }.padding(.horizontal)
            VideoPlayer(player: player).onAppear { player.play() }.onDisappear { player.pause() }
        }.background(Color.black.ignoresSafeArea())
    }
}

struct SelectMovie: UIViewControllerRepresentable {
    let receive: (NSItemProvider?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(receive: receive) }
    func makeUIViewController(context: Context) -> PHPickerViewController {
        let picker = VideoImport.picker()
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller: PHPickerViewController, context: Context) {}
    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let receive: (NSItemProvider?) -> Void
        init(receive: @escaping (NSItemProvider?) -> Void) { self.receive = receive }
        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            receive(results.first?.itemProvider)
        }
    }
}
struct ReferencePreview: View {
    let url: URL
    @State private var image: UIImage?
    var body: some View {
        ZStack {
            Color.ink
            if let image { Image(uiImage: image).resizable().scaledToFill() }
        }
        .frame(width: 62, height: 76).clipShape(RoundedRectangle(cornerRadius: 11))
        .overlay { Image(systemName: "play.circle.fill").font(.title).foregroundStyle(.white).shadow(radius: 5) }
        .task(id: url) { image = await VideoImport.thumbnail(url) }
        .accessibilityHidden(true)
    }
}
