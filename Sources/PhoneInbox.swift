import SwiftUI
import CoreImage.CIFilterBuiltins

final class PhoneInbox: ObservableObject {
    let server: PhoneServer
    @Published private(set) var items: [PhoneNote] = []
    @Published private(set) var latestDelivery: UUID?
    @Published private(set) var pair: PhonePair?
    @Published private(set) var status = "Receiving is off"
    @Published private(set) var busy = false
    @Published var presented = false
    private var indicator: NSStatusItem?
    var showWindow: (() -> Void)?

    init(directory: URL) {
        let receiver = PhoneServer(root: directory.appendingPathComponent("Phone Inbox"))
        server = receiver
        receiver.onInsert = { [weak self] note in
            DispatchQueue.main.async {
                self?.items.insert(note, at: 0)
                self?.latestDelivery = note.id
                self?.status = "Received from Someplace"
                self?.updateIndicator()
            }
        }
        receiver.onStatus = { [weak self] message in
            DispatchQueue.main.async { self?.status = message }
        }
    }

    func restore() { configure(.restore) }
    enum Action { case restore, enable, revoke }
    func configure(_ action: Action) {
        guard !busy else { return }
        busy = true
        let receiver = server
        receiver.queue.async { [weak self] in
            receiver.stop()
            do {
                if action == .revoke { try receiver.store.disable() }
                let pair = try action == .enable ? receiver.store.enable() : receiver.store.pairing()
                let list = try receiver.store.load()
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.pair = pair
                    self.items = list
                    self.status = pair == nil ? "Receiving is off" : "Starting local receiver…"
                    self.busy = false
                    self.updateIndicator()
                }
                if let pair { try receiver.start(pair) }
            } catch {
                DispatchQueue.main.async {
                    self?.status = "Receiver stopped. \(error.localizedDescription)"
                    self?.busy = false
                }
            }
        }
    }
    func remove(_ id: UUID) {
        let receiver = server
        receiver.queue.async { [weak self] in
            do {
                try receiver.store.remove(id)
                DispatchQueue.main.async {
                    self?.items.removeAll { $0.id == id }
                    self?.updateIndicator()
                }
            } catch {
                DispatchQueue.main.async { self?.status = "Couldn’t remove that idea from disk." }
            }
        }
    }
    @objc func show() {
        showWindow?()
        presented = true
    }
    private func updateIndicator() {
        guard pair != nil else {
            if let indicator { NSStatusBar.system.removeStatusItem(indicator) }
            indicator = nil
            return
        }
        if indicator == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.button?.image = NSImage(systemSymbolName: "tray.and.arrow.down", accessibilityDescription: "Someplace inbox")
            item.button?.imagePosition = .imageLeading
            item.button?.target = self
            item.button?.action = #selector(show)
            indicator = item
        }
        indicator?.button?.title = items.isEmpty ? "" : " \(items.count)"
        indicator?.button?.setAccessibilityLabel("Open Someplace phone inbox")
        indicator?.button?.setAccessibilityValue(String(items.count))
        indicator?.button?.toolTip = "Someplace • Open phone inbox"
    }
    static func copy(_ text: String, to pasteboard: NSPasteboard = .general) -> Bool {
        guard !text.isEmpty else { return false }
        pasteboard.prepareForNewContents(with: .currentHostOnly)
        return pasteboard.setString(text, forType: .string)
    }
    static func qr(_ value: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(value.utf8)
        filter.correctionLevel = "M"
        guard let image = filter.outputImage else { return nil }
        let pixels = image.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        guard let cg = CIContext().createCGImage(pixels, from: pixels.extent) else { return nil }
        return NSImage(cgImage: cg, size: pixels.extent.size)
    }
}

struct PhoneButton: View {
    @ObservedObject var inbox: PhoneInbox
    var body: some View {
        Button { inbox.show() } label: {
            Label(inbox.items.isEmpty ? "Phone inbox" : "Phone inbox (\(inbox.items.count))",
                  systemImage: "tray.and.arrow.down")
        }.help("Receive links, notes and scripts from Someplace")
    }
}

struct PhoneSheet: View {
    @ObservedObject var studio: Studio
    @ObservedObject var inbox: PhoneInbox
    @ObservedObject var capture: Capture
    @State private var showPairing = false
    @State private var confirmRevoke = false
    @State private var deleting: PhoneNote?
    @State private var addresses = LocalAddress.all()
    @State private var selectedIP = ""
    @State private var feedback = ""
    @State private var picked: UUID?
    private var selection: PhoneNote? { inbox.items.first { $0.id == picked } ?? inbox.items.first }
    private var setup: Bool { inbox.pair == nil || showPairing }
    private var ip: String { addresses.contains(selectedIP) ? selectedIP : (addresses.first ?? "") }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            Divider()
            if setup && (inbox.items.isEmpty || showPairing) {
                pairing
            } else {
                if inbox.pair == nil {
                    Button("Enable receiving and pair a phone") { enable() }.disabled(inbox.busy)
                }
                if let note = selection {
                    content(note)
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "tray").font(.system(size: 36)).accessibilityHidden(true)
                        Text("Ready for your first idea").font(.title2.bold())
                        Text("In Someplace, open a note or share a link, then tap Send to Mac.")
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }.padding(24).frame(width: 762, height: 486)
            .background(Color(red: 1, green: 0.978, blue: 0.915))
            .onAppear { picked = selection?.id }
            .onDisappear { showPairing = false }
            .onChange(of: feedback) { _, value in
                if !value.isEmpty { AccessibilityNotification.Announcement(value).post() }
            }
            .onChange(of: inbox.status) { _, value in
                if inbox.presented { AccessibilityNotification.Announcement(value).post() }
            }
            .onChange(of: inbox.latestDelivery) { _, id in
                if showPairing || picked == nil {
                    showPairing = false
                    picked = id
                    feedback = ""
                }
            }
            .alert("Disconnect all paired phones?", isPresented: $confirmRevoke) {
                Button("Revoke pairing", role: .destructive) {
                    showPairing = false
                    inbox.configure(.revoke)
                }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Your inbox stays on this Mac. Phones will need to scan a new code.") }
            .alert("Remove this idea from the Mac?", isPresented: Binding(
                get: { deleting != nil }, set: { if !$0 { deleting = nil } }
            ), presenting: deleting) { item in
                Button("Remove", role: .destructive) { inbox.remove(item.id); picked = nil; feedback = "" }
                Button("Cancel", role: .cancel) {}
            } message: { _ in Text("The copy on your phone stays in Someplace.") }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 5) {
                Text("Phone inbox").font(.system(size: 23, weight: .bold, design: .rounded))
                    .accessibilityAddTraits(.isHeader)
                Text(inbox.status).font(.callout).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if inbox.pair != nil {
                Button(showPairing ? "Hide code" : "Pair phone") {
                    addresses = LocalAddress.all()
                    showPairing.toggle()
                }
                .accessibilityHint(showPairing ? "Hide the private code." : "Show a private pairing code for Someplace on iPhone or Android.")
                Menu {
                    Button("Restart receiver") { inbox.restore() }
                    Button("Turn off and revoke pairing…", role: .destructive) { confirmRevoke = true }
                } label: { Image(systemName: "ellipsis.circle").frame(width: 24, height: 24) }
                    .disabled(inbox.busy)
                    .menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Receiver settings")
            }
            Button("Done") { inbox.presented = false }.keyboardShortcut(.cancelAction)
        }
    }

    private func enable() {
        addresses = LocalAddress.all()
        showPairing = true
        inbox.configure(.enable)
    }

    private var pairing: some View {
        HStack(spacing: 28) {
            if let pair = inbox.pair, !ip.isEmpty, let qr = PhoneInbox.qr(pair.code(ip)) {
                VStack(spacing: 12) {
                    Image(nsImage: qr).interpolation(.none).resizable()
                        .frame(width: 212, height: 212).padding(24).background(.white)
                        .accessibilityLabel("Private pairing code for Someplace")
                    if let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: [qr]) {
                        Button("AirDrop code to my iPhone…") {
                            service.perform(withItems: [qr])
                        }
                        .accessibilityHint("Choose your own iPhone. Import the image in Someplace, then delete it from Photos.")
                    }
                }
            } else {
                Image(systemName: "iphone.gen3.radiowaves.left.and.right").font(.system(size: 60))
                    .frame(width: 245, height: 220).foregroundStyle(.secondary).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 14) {
                Text("Pair with Someplace").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Text("1. Connect your iPhone or Android phone to the same Wi-Fi as this Mac. Allow local network access.")
                Text("2. In Someplace, open Pair Mac and scan this code. Keep it private. Anyone with the code can send to your inbox.")
                Text("3. Open a note or link and tap Send to Mac. Keep Paper Prompter running to receive it.")
                if inbox.pair == nil {
                    Button("Enable receiving") { enable() }
                        .buttonStyle(.borderedProminent).tint(.black).disabled(inbox.busy)
                } else {
                    if addresses.count > 1 {
                        Picker("Mac address", selection: Binding(get: { ip }, set: { selectedIP = $0 })) {
                            ForEach(addresses, id: \.self) { Text($0) }
                        }
                    } else {
                        Text(ip.isEmpty ? "Connect to Wi-Fi or Ethernet, then refresh." : "Local address   \(ip)")
                            .font(.callout.monospacedDigit())
                    }
                    Button("Refresh network") { addresses = LocalAddress.all(); inbox.restore() }.disabled(inbox.busy)
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func copy(_ value: String, label: String) {
        feedback = PhoneInbox.copy(value) ? label : "Couldn’t copy this text."
    }

    private func content(_ note: PhoneNote) -> some View {
        HStack(alignment: .top, spacing: 18) {
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(inbox.items) { item in
                        Button {
                            picked = item.id
                            feedback = ""
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(alignment: .top) {
                                    Text(verbatim: item.label).font(.headline).lineLimit(2)
                                    if item.id == note.id {
                                        Spacer(minLength: 2)
                                        Image(systemName: "checkmark").accessibilityHidden(true)
                                    }
                                }
                                Text(verbatim: item.source.isEmpty ? "Note" : item.source).font(.caption)
                                    .foregroundStyle(.secondary).lineLimit(1)
                            }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
                                .background(item.id == note.id ? Color.yellow.opacity(0.4) : Color.white.opacity(0.7),
                                            in: RoundedRectangle(cornerRadius: 9))
                        }.buttonStyle(.plain)
                            .accessibilityLabel(Text(verbatim: item.label))
                            .accessibilityValue(Text(verbatim: item.source))
                            .accessibilityAddTraits(item.id == note.id ? .isSelected : [])
                    }
                }
            }.frame(width: 212)
            VStack(alignment: .leading, spacing: 11) {
                ScrollView {
                    Text(verbatim: note.brief).font(.system(size: 18, design: .serif))
                        .lineSpacing(5).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(16)
                }.id(note.id).frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 10))
                HStack {
                    Button("Copy for ChatGPT") {
                        picked = note.id
                        copy(note.brief, label: "Copied. Paste into ChatGPT with ⌘V.")
                    }.buttonStyle(.borderedProminent).tint(.black)
                        .accessibilityHint("Copies this idea on this Mac. You choose where to paste it.")
                    if !note.source.isEmpty {
                        Button("Copy link") { picked = note.id; copy(note.source, label: "Link copied.") }
                    }
                    if !note.readable.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Button("Use in prompter") {
                            studio.replace(note.readable)
                            if studio.source == note.readable && studio.saved { inbox.presented = false }
                            else { feedback = studio.message }
                        }.disabled(capture.locked)
                    }
                    Spacer()
                    Button { deleting = note } label: { Image(systemName: "trash").frame(minWidth: 18, minHeight: 20) }
                        .help("Remove from Mac").accessibilityLabel("Remove this idea from the Mac")
                }
                Text(feedback.isEmpty ? "Copy the text above, then paste it into the chat you choose." : feedback)
                    .font(.callout).foregroundStyle(.primary).lineLimit(2)
            }
        }
    }
}

struct InboxPresenter: View {
    let studio: Studio
    @ObservedObject var inbox: PhoneInbox
    var body: some View {
        Color.clear.sheet(isPresented: $inbox.presented) {
            PhoneSheet(studio: studio, inbox: inbox, capture: studio.capture)
        }
    }
}
