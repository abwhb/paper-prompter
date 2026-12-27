import AVFoundation
import PhotosUI
import SwiftUI
import Vision
import VisionKit

/// The same destination is accessible from More and the editor's Transfer sheet.
/// Pairing never sends anything. Only the explicit send button enqueues a snapshot.
struct MacTransfer: View {
    let idea: Idea?
    @EnvironmentObject private var sender: MacSender
    @Environment(\.dismiss) private var dismiss
    @State private var scan = false
    @State private var photo: PhotosPickerItem?
    @State private var progress = false
    @State private var problem = ""
    @State private var confirmForget = false
    @State private var canOpenSettings = false
    @State private var sent = false
    @State private var changed = false

    private var hasContent: Bool {
        guard let idea else { return false }
        return [idea.source, idea.notes, idea.script].contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let idea {
                    VStack(alignment: .leading, spacing: 10) {
                        Caption("This idea")
                        Text(idea.label).font(.title2.bold()).lineLimit(4)
                        if !idea.source.isEmpty { Text(idea.source).font(.callout).foregroundStyle(Color.redInk).lineLimit(3) }
                        Text(hasContent
                             ? "Only the title, link, notes and script go to your Mac. Recordings and the shot list stay here."
                             : "Add a link, note or script before sending.").foregroundStyle(Color.pencil)
                        if sender.paired && hasContent {
                            Button {
                                problem = ""
                                changed = true
                                sent = true
                                sender.send(idea)
                            } label: { Label(sent ? "Send another copy" : "Send to Mac", systemImage: "paperplane.fill") }
                            .buttonStyle(Stamp()).disabled(sender.busy || (sent && sender.pending > 0))
                        }
                    }.pageCard()
                }
                if sender.busy || (changed && !sender.status.isEmpty) || sender.pending > 0 {
                    VStack(alignment: .leading, spacing: 10) {
                        if sender.busy { ProgressView().accessibilityHidden(true) }
                        if !sender.status.isEmpty { Text(sender.status).font(.headline) }
                        if sender.pending > 0 {
                            Text("Waiting to send: \(sender.pending)").bold()
                            Text("Keep Paper Prompter open on the same Wi-Fi. Someplace retries when you return to the app.")
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                Link("Check Local Network in Settings", destination: url).frame(minHeight: 44)
                            }
                            Button("Retry now", systemImage: "arrow.clockwise") {
                                changed = true
                                sender.retry()
                            }.frame(minHeight: 44).disabled(sender.busy)
                        }
                    }.pageCard()
                }
                VStack(alignment: .leading, spacing: 14) {
                    Label(sender.paired ? "Mac paired" : "Pair Mac", systemImage: "desktopcomputer")
                        .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    if sender.paired {
                        Text("Open Phone inbox in Paper Prompter to see your ideas and copy text for ChatGPT. Nothing is sent to ChatGPT automatically.")
                        if idea == nil {
                            Text("Open an idea and choose Share → Send to Mac.").foregroundStyle(Color.pencil)
                        }
                        DisclosureGroup("Refresh pairing code") {
                            Text("Use a fresh code from the same Mac if its network address changed. Waiting copies will stay in the queue.")
                            scanControls
                        }
                        Button("Forget Mac", role: .destructive) { confirmForget = true }
                            .frame(minHeight: 44).disabled(sender.busy)
                    } else {
                        Text("1. On your Mac, open Paper Prompter 2.2 or later and choose Phone inbox (⌘I).")
                        Text("2. Enable receiving and show the pairing code. Keep both devices on the same Wi-Fi.")
                        Text("3. Scan the code from your own Mac. Keep it private.").foregroundStyle(Color.pencil)
                        if let link = URL(string: "https://github.com/abwhb/paper-prompter/releases") {
                            Link("Get Paper Prompter for Mac", destination: link).frame(minHeight: 44)
                        }
                        scanControls
                        Text("If you use an image, remove it from Photos after pairing. Anyone with the code can send to this inbox.")
                            .font(.footnote).foregroundStyle(Color.pencil)
                    }
                }.pageCard()
            }.frame(maxWidth: 570).padding(18).frame(maxWidth: .infinity)
        }
        .background(Color.paper.ignoresSafeArea()).foregroundStyle(Color.ink)
        .navigationTitle(idea == nil ? "Phone inbox" : "Send to Mac")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Forget this Mac?", isPresented: $confirmForget) {
            Button("Forget Mac", role: .destructive) {
                sent = false
                changed = true
                sender.forget()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes the pairing and any waiting copies. Ideas in your notebook and copies already on the Mac stay intact.")
        }
        .onChange(of: sender.busy) { _, busy in
            if changed && !busy { UIAccessibility.post(notification: .announcement, argument: sender.status) }
        }
        .onChange(of: problem) { _, value in
            if !value.isEmpty { UIAccessibility.post(notification: .announcement, argument: value) }
        }
        .task(id: photo) {
            guard let photo else { return }
            progress = true
            problem = ""
            canOpenSettings = false
            defer { progress = false; self.photo = nil }
            do {
                guard let data = try await photo.loadTransferable(type: Data.self), data.count < 20_000_000 else {
                    throw PaperError("Choose an image smaller than 20 MB.")
                }
                let code = try await Task.detached(priority: .userInitiated) {
                    let request = VNDetectBarcodesRequest()
                    request.symbologies = [.qr]
                    try VNImageRequestHandler(data: data).perform([request])
                    return request.results?.compactMap(\.payloadStringValue).first(where: { $0.hasPrefix("SP1|") })
                }.value
                guard !Task.isCancelled else { return }
                receive(code)
            } catch { problem = "Couldn’t read that image. Choose a clear picture of the pairing code." }
        }
        .fullScreenCover(isPresented: $scan) {
            ZStack(alignment: .bottom) {
                PairScanner { code in
                    guard scan else { return }
                    scan = false
                    receive(code)
                }.ignoresSafeArea()
                VStack {
                    Text("Point the camera at the code in Phone inbox.").multilineTextAlignment(.center)
                    Button("Cancel") { scan = false }.buttonStyle(Stamp())
                }.padding().background(Color.paper)
            }
        }
    }
    @ViewBuilder private var scanControls: some View {
        if !problem.isEmpty {
            Text(problem).foregroundStyle(Color.redInk)
            if canOpenSettings, let settings = URL(string: UIApplication.openSettingsURLString) {
                Link("Open Settings", destination: settings).frame(minHeight: 44)
            }
        }
        Button { requestScan() } label: { Label("Scan code", systemImage: "qrcode.viewfinder") }
            .buttonStyle(Stamp()).disabled(progress || sender.busy)
        PhotosPicker(selection: $photo, matching: .images) {
            Label("Choose a QR image", systemImage: "photo").frame(minHeight: 44)
        }.disabled(progress || sender.busy)
    }
    private func receive(_ code: String?) {
        guard let code else {
            problem = "No pairing code found. Try scanning again or choose a QR image."
            return
        }
        problem = ""
        changed = true
        sender.pair(code)
    }
    private func requestScan() {
        canOpenSettings = false
        problem = ""
        guard DataScannerViewController.isSupported else {
            problem = "Live scanning isn’t available here. Choose a QR image instead."
            return
        }
        progress = true
        Task { @MainActor in
            defer { progress = false }
            guard await AVCaptureDevice.requestAccess(for: .video) else {
                canOpenSettings = true
                problem = "Allow camera access in Settings or choose a QR image."
                return
            }
            guard DataScannerViewController.isAvailable else {
                problem = "Camera unavailable. Close other camera apps or choose a QR image."
                return
            }
            scan = true
        }
    }
}

private struct PairScanner: UIViewControllerRepresentable {
    let found: (String?) -> Void
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var completion: ((String?) -> Void)?
        func finish(_ code: String?) {
            let callback = completion
            completion = nil
            callback?(code)
        }
        func dataScanner(_ scanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in addedItems {
                if case .barcode(let barcode) = item, let value = barcode.payloadStringValue {
                    scanner.stopScanning()
                    finish(value)
                    return
                }
            }
        }
        func dataScanner(_ scanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
            finish(nil)
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])], recognizesMultipleItems: false, isHighlightingEnabled: true)
        let delegate = context.coordinator
        delegate.completion = found
        scanner.delegate = delegate
        DispatchQueue.main.async { [weak scanner] in
            guard let scanner, delegate.completion != nil else { return }
            do { try scanner.startScanning() } catch { delegate.finish(nil) }
        }
        return scanner
    }
    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {}
    static func dismantleUIViewController(_ controller: DataScannerViewController, coordinator: Coordinator) {
        coordinator.completion = nil
        controller.stopScanning()
    }
}
