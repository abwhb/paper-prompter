import SwiftUI

private let ink = Color(red: 0.15, green: 0.14, blue: 0.12)
private let paper = Color(red: 0.985, green: 0.973, blue: 0.925)
private let gold = Color(red: 1, green: 0.845, blue: 0.30)
private let muted = Color(red: 0.38, green: 0.36, blue: 0.32)
private let rust = Color(red: 0.77, green: 0.21, blue: 0.15)

private struct Stamp: ButtonStyle {
    var fill = ink
    var text = Color.white
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 14, weight: .semibold, design: .rounded))
            .padding(.horizontal, 15).frame(height: 38)
            .foregroundStyle(text).background(fill, in: RoundedRectangle(cornerRadius: 10))
            .opacity(configuration.isPressed ? 0.65 : 1)
    }
}

private struct Ruling: View {
    var body: some View {
        Canvas { context, size in
            for y in stride(from: 0.0, to: size.height, by: 26) {
                context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(.blue.opacity(0.085)))
            }
            context.fill(Path(CGRect(x: 35, y: 0, width: 1, height: size.height)), with: .color(rust.opacity(0.24)))
        }.background(paper)
    }
}

private struct SliderRow: View {
    var name: String
    @Binding var value: Double
    var bounds: ClosedRange<Double>
    var step = 1.0
    var unit = ""
    var body: some View {
        VStack(spacing: 3) {
            HStack {
                Text(name).fontWeight(.medium)
                Spacer()
                Text((step < 1 ? String(format: "%.2f", value) : "\(Int(value))") + unit)
                    .monospacedDigit().fontWeight(.semibold)
            }
            Slider(value: $value, in: bounds, step: step).accessibilityLabel(name)
        }
    }
}

private struct Level: View {
    @ObservedObject var capture: Capture
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 3) {
                ForEach(0..<24, id: \.self) { i in
                    Capsule().fill(capture.level > Float(i)*2.5-60 ?
                        (i > 21 ? rust : i > 17 ? .orange : Color(red: 0.12, green: 0.55, blue: 0.39)) : ink.opacity(0.1))
                }
            }.frame(height: 10)
            Text(capture.quiet ? "No signal? Check mute and your mic." :
                    capture.level > -3 ? "Very loud · lower input gain" : "Mic level   \(Int(capture.level)) dBFS")
                .foregroundStyle(capture.quiet || capture.level > -3 ? rust : muted).font(.caption.monospacedDigit())
        }.accessibilityElement(children: .combine)
    }
}

private struct ScriptPane: View {
    @ObservedObject var studio: Studio
    @FocusState private var writing: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Your script").font(.system(size: 23, weight: .bold, design: .rounded))
                Spacer()
                Menu("File") {
                    Button("New blank script") { studio.replace("") }
                    Button("Open a copy…") { studio.open() }
                    Button("Previous drafts…") { studio.open(history: true) }
                    Button("Export as text…") { studio.export() }
                    Divider()
                    Button("Load example") { studio.replace(sample) }
                }.fixedSize()
            }
            TextEditor(text: $studio.source)
                .font(.system(size: 16, design: .rounded)).lineSpacing(4).padding(9)
                .scrollContentBackground(.hidden).focused($writing)
                .background(.white.opacity(0.7), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(writing ? ink.opacity(0.56) : ink.opacity(0.14)))
                .accessibilityLabel("Script editor")
            HStack {
                Label(studio.saved ? "Saved locally" : "Saving…", systemImage: "internaldrive")
                Spacer()
                Button("Open…") { studio.open() }
                Button("Export…") { studio.export() }
            }.font(.caption).foregroundStyle(muted)
            Text(verbatim: "Use **stars** to highlight words and / for a beat. Add [smile] for delivery or [show: clip] for editing.")
                .font(.callout).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
            DisclosureGroup("Alternate takes") {
                Text("Start lines with # HOOK: Name, # BLOCK: Name or # ENDING: Name. Choose your version in Take. Prefix a line with (optional) to skip it there.")
                    .font(.callout).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

private struct TakePane: View {
    @ObservedObject var studio: Studio
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Build a take").font(.title2.bold())
            if !studio.script.hooks.isEmpty {
                Text("Opening").font(.headline)
                ForEach(Array(studio.script.hooks.enumerated()), id: \.offset) { index, part in
                    Button {
                        studio.choices.everyHook = false
                        studio.choices.hook = index
                    } label: {
                        HStack(alignment: .top) {
                            Image(systemName: studio.choices.everyHook || index == studio.choices.hook ? "checkmark.circle.fill" : "circle")
                            VStack(alignment: .leading, spacing: 4) {
                                Text(part.title).bold()
                                Text((part.lines.first ?? "").replacingOccurrences(of: "**", with: "")).lineLimit(2).foregroundStyle(muted)
                            }
                        }.multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                    }.buttonStyle(.plain).padding(9)
                        .background(studio.choices.everyHook || index == studio.choices.hook ? gold.opacity(0.46) : .white.opacity(0.65),
                                    in: RoundedRectangle(cornerRadius: 9))
                }
                Toggle("Read every hook back to back", isOn: $studio.choices.everyHook)
                Toggle("Hooks only", isOn: $studio.choices.hooksOnly)
            }
            if !studio.choices.hooksOnly || studio.script.hooks.isEmpty {
                if !studio.script.blocks.isEmpty {
                    Divider()
                    Text("Blocks").font(.headline)
                    ForEach(studio.script.blocks) { block in
                        Toggle(block.title, isOn: Binding(get: { !studio.choices.omitted.contains(block.id) }, set: { on in
                            if on { studio.choices.omitted.remove(block.id) } else { studio.choices.omitted.insert(block.id) }
                        }))
                    }
                }
                if !studio.script.endings.isEmpty {
                    Picker("Ending", selection: $studio.choices.ending) {
                        ForEach(Array(studio.script.endings.enumerated()), id: \.offset) { index, part in Text(part.title).tag(index) }
                    }
                }
            }
            Divider()
            Toggle("Include optional lines", isOn: $studio.choices.optional)
            Button("Reset selection") { studio.choices = Choices() }
        }
    }
}

private struct ReadingPane: View {
    @ObservedObject var studio: Studio
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("Timed pacing").font(.title2.bold())
            SliderRow(name: "Speed", value: $studio.options.speed, bounds: 40...280, step: 5, unit: " wpm")
            SliderRow(name: "Text size", value: $studio.options.size, bounds: 24...94, step: 2, unit: " pt")
            SliderRow(name: "Text width", value: $studio.options.column, bounds: 42...100, unit: "%")
            SliderRow(name: "Eye line", value: $studio.options.eye, bounds: 12...65, unit: "%")
            SliderRow(name: "Line spacing", value: $studio.options.spacing, bounds: 1.1...2, step: 0.05, unit: "×")
            Picker("Typeface", selection: $studio.options.typeface) {
                ForEach(["Rounded","System","Serif"], id: \.self) { Text($0) }
            }
            Divider()
            Toggle("Mirror text for glass", isOn: $studio.options.mirror)
            Toggle("Show delivery notes", isOn: $studio.options.directions)
            Toggle("Three-second count-in", isOn: $studio.options.countdown)
            Toggle("Start scrolling when recording", isOn: $studio.options.autoScroll)
            Text("Pacing uses the script and a timer. Use the arrow keys to catch up or slow down.").foregroundStyle(muted)
        }
    }
}

struct CameraControls: View {
    let device: Device
    let settings: CameraSettings
    let editable: Bool
    let connected: Bool
    let changeMode: (VideoMode) -> Void
    let changeZoom: (Double) -> Void
    let openControls: () -> Void

    private var sizes: [FrameSize] {
        device.modes.reduce(into: []) { if !$0.contains($1.size) { $0.append($1.size) } }
    }
    private func quality(_ mode: VideoMode) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Resolution").font(.headline)
                Picker("Resolution", selection: Binding(get: { mode.size }, set: { size in
                    if let match = VideoMode.best(device.modes.filter { $0.size == size },
                                                  near: VideoMode(size: size, fps: mode.fps)) {
                        changeMode(match)
                    }
                })) {
                    ForEach(sizes.contains(mode.size) ? sizes : [mode.size] + sizes, id: \.self) { size in
                        Text(size.label).tag(size)
                    }
                }.labelsHidden()
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Frame rate").font(.headline)
                Picker("Frame rate", selection: Binding(get: { mode }, set: changeMode)) {
                    if !device.modes.contains(mode) { Text("Auto").tag(mode) }
                    ForEach(device.modes.filter { $0.size == mode.size }, id: \.self) { choice in
                        Text("\(choice.rateLabel) fps").tag(choice)
                    }
                }.labelsHidden()
            }.frame(width: 108)
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let mode = settings.mode, !device.modes.isEmpty { quality(mode) }
            else { Text("Camera quality · Automatic").foregroundStyle(muted) }
            VStack(spacing: 7) {
                HStack {
                    Text("Digital zoom").font(.headline)
                    Spacer()
                    Text(String(format: "%.2f×", settings.zoom)).monospacedDigit().bold()
                }
                HStack(spacing: 5) {
                    ForEach([1.0, 1.5, 2, 3], id: \.self) { factor in
                        let selected = abs(settings.zoom - factor) < 0.001
                        Button { changeZoom(factor) } label: {
                            Text(String(format: "%g×", factor)).font(.system(size: 14, weight: .semibold, design: .rounded))
                                .frame(maxWidth: .infinity, minHeight: 28)
                                .background(selected ? gold : .white.opacity(0.9), in: RoundedRectangle(cornerRadius: 7))
                                .overlay(RoundedRectangle(cornerRadius: 7).stroke(ink.opacity(0.12)))
                        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                Slider(value: Binding(get: { settings.zoom }, set: changeZoom), in: 1...3, step: 0.05)
                    .accessibilityLabel("Digital zoom").accessibilityValue(String(format: "%.2f×", settings.zoom))
            }
            if settings.zoom > 1 {
                let detail = settings.mode.map { "Uses about \($0.size.detail(at: settings.zoom)) source pixels." } ?? "Digital zoom can soften detail."
                Text("\(detail) Full take kept in Originals.").font(.callout).foregroundStyle(muted)
            }
            if device.manualFraming {
                Divider()
                Button(action: openControls) {
                    HStack {
                        Image(systemName: "viewfinder")
                        Text(device.continuity ? "0.5× & iPhone framing" : "Mac camera framing")
                        Spacer()
                        Image(systemName: "arrow.up.right")
                    }.font(.headline).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(!connected)
                    .help("Reset digital zoom to 1× and open the macOS Video menu")
                Text(connected
                    ? "Resets digital zoom to 1×. Turn off Center Stage and hover over the Video menu preview to zoom or pan."
                    : "Connect to use the Mac Video menu. Wide zoom depends on the camera.")
                    .font(.callout).foregroundStyle(muted)
            }
        }.disabled(!editable).fixedSize(horizontal: false, vertical: true)
    }
}

private struct InputsPane: View {
    @ObservedObject var studio: Studio
    @ObservedObject var capture: Capture
    func device(_ title: String, devices: [Device], id: Binding<String>) -> some View {
        HStack(spacing: 7) {
            Text(title).font(.headline).frame(width: 78, alignment: .leading)
            Picker(title, selection: id) {
                Text("System default").tag("")
                if !id.wrappedValue.isEmpty && !devices.contains(where: { $0.id == id.wrappedValue }) {
                    Text("Disconnected · reconnect or choose another").tag(id.wrappedValue)
                }
                ForEach(devices) { Text($0.name).tag($0.id) }
            }.labelsHidden().frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Recording setup").font(.title2.bold())
                Spacer()
                Button { capture.refresh() } label: { Image(systemName: "arrow.clockwise") }.accessibilityLabel("Refresh camera and microphone list").help("Refresh devices")
                    .disabled(!capture.canEditInputs)
            }
            Group {
                Picker("Mode", selection: studio.input(\.audioOnly)) {
                    Text("Video + voice").tag(false)
                    Text("Voice only").tag(true)
                }.pickerStyle(.segmented).labelsHidden()
                if !studio.options.audioOnly { device("Camera", devices: capture.cameras, id: studio.input(\.camera)) }
                device("Microphone", devices: capture.microphones, id: studio.input(\.microphone))
            }.disabled(!capture.canEditInputs)
            if !studio.options.audioOnly {
                if let layer = capture.previewLayer, !studio.options.behind {
                    let size = (capture.activeMode ?? .standard).size.dimensions
                    Preview(layer: layer, mode: capture.activeMode, zoom: capture.zoom)
                        .aspectRatio(size.width / size.height, contentMode: .fit).frame(maxHeight: 210)
                        .frame(maxWidth: .infinity).background(.black).clipShape(RoundedRectangle(cornerRadius: 10))
                }
                if let device = capture.camera(for: studio.options.camera) {
                    CameraControls(device: device, settings: capture.settings(for: device),
                        editable: capture.canEditInputs, connected: capture.configured,
                        changeMode: { capture.setMode($0, for: device) },
                        changeZoom: { capture.setZoom($0, for: device) },
                        openControls: capture.openCameraControls)
                }
                Toggle("Preview behind the words", isOn: $studio.options.behind)
            }
            if capture.phase == .idle {
                Text("Use Connect & test below the reader to check framing and sound.").foregroundStyle(muted)
            } else if let permission = capture.permissionPrompt {
                Text("Waiting for macOS permission. Check the \(permission) prompt.").foregroundStyle(muted)
                Button("Cancel connection") { capture.cancelPermissionWait() }
            }
            Divider()
            Text("Save takes to").font(.headline)
            Text(studio.folder.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")).lineLimit(2).truncationMode(.middle)
                .foregroundStyle(muted).textSelection(.enabled)
            HStack {
                Button("Choose folder…") { studio.chooseFolder() }.disabled(capture.locked)
                Button("Show in Finder") { studio.openFolder() }
            }
        }
    }
}

struct Workspace: View {
    @ObservedObject var studio: Studio
    @ObservedObject var control: Transport
    @ObservedObject var capture: Capture
    @State private var showTakes = false
    @State private var takes = [URL]()
    private var header: some View {
        HStack(spacing: 14) {
            Image(systemName: "text.viewfinder").font(.system(size: 23, weight: .bold)).accessibilityHidden(true)
            Text("Paper Prompter").font(.custom("MarkerFelt-Wide", size: 26))
                .background(alignment: .bottom) { Rectangle().fill(gold).frame(height: 12).rotationEffect(.degrees(-2)) }
            Spacer()
            PhoneButton(inbox: studio.inbox)
            Button { studio.open() } label: { Label("Open script", systemImage: "doc.text") }.disabled(capture.locked)
            Button {
                takes = studio.takes
                showTakes = true
            } label: { Label("Takes", systemImage: "film.stack") }.popover(isPresented: $showTakes) {
                VStack(alignment: .leading, spacing: 13) {
                    HStack {
                        Text("Recent takes").font(.title2.bold())
                        Spacer()
                        Button("Open folder") { studio.openFolder() }
                    }
                    if takes.isEmpty { Text("Record a take and it will appear here.").foregroundStyle(muted) }
                    ForEach(Array(takes.prefix(8)), id: \.self) { file in
                        HStack {
                            Button { NSWorkspace.shared.open(file) } label: {
                                Label(file.lastPathComponent, systemImage: "play.circle.fill").lineLimit(1).truncationMode(.middle)
                            }
                            Spacer()
                            Button { NSWorkspace.shared.activateFileViewerSelecting([file]) } label: { Image(systemName: "folder") }.accessibilityLabel("Show take in Finder")
                        }
                    }
                }.padding(20).frame(width: 425)
            }
            Button { Update.check() } label: { Image(systemName: "arrow.down.circle") }.accessibilityLabel("Check for updates").help("Check for updates").disabled(capture.locked)
        }.buttonStyle(.plain).font(.system(size: 14, weight: .semibold)).padding(.horizontal, 25).frame(height: 65)
    }
    private var stage: some View {
        VStack(spacing: 0) {
            HStack {
                Text(control.section.uppercased()).tracking(1.1).lineLimit(1)
                Spacer()
                if capture.phase == .framing { Label("Saving zoomed take…", systemImage: "crop") }
                else if capture.locked { Label("REC   \(clockText(Double(capture.duration)))", systemImage: "record.circle.fill").foregroundStyle(.red) }
                Text("\(control.words) words    ·    ~\(clockText(Double(control.remaining))) left").monospacedDigit()
                Button { studio.setFocus(!studio.focus) } label: {
                    Image(systemName: studio.focus ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                }.buttonStyle(.plain).accessibilityLabel(studio.focus ? "Exit focus view" : "Enter focus view").help("Toggle focus (F)")
            }.font(.system(size: 12, weight: .bold, design: .rounded)).foregroundStyle(gold)
                .padding(.horizontal, 20).frame(height: 44)
            ZStack {
                if studio.options.behind && !studio.options.audioOnly, let layer = capture.previewLayer {
                    Preview(layer: layer, mode: capture.activeMode, zoom: capture.zoom).opacity(0.48)
                }
                Stage(control: control, options: studio.options, paragraphs: studio.paragraphs)
                if control.count > 0 {
                    Text("\(control.count)").font(.system(size: 90, weight: .heavy, design: .rounded))
                        .foregroundStyle(ink).frame(width: 147, height: 147).background(gold, in: Circle())
                }
            }.clipped()
            GeometryReader { proxy in
                Rectangle().fill(gold).frame(width: proxy.size.width * control.progress)
            }.frame(height: 4).background(.white.opacity(0.13))
        }.background(Color(red: 0.09, green: 0.094, blue: 0.09))
            .clipShape(RoundedRectangle(cornerRadius: studio.focus ? 0 : 17))
    }

    private var transport: some View {
        HStack(spacing: 14) {
            Button { studio.window?.makeFirstResponder(nil); control.toggle() } label: {
                Label(control.count > 0 ? "Cancel" : control.running ? "Pause" : "Play", systemImage: control.running || control.count > 0 ? "pause.fill" : "play.fill")
                    .frame(minWidth: 64)
            }.buttonStyle(Stamp(fill: gold, text: ink)).disabled(studio.paragraphs.isEmpty)
            Group {
                Button { control.reset() } label: { Image(systemName: "arrow.counterclockwise") }.accessibilityLabel("Restart script").help("Restart (R)")
                Button { control.nudge(-1) } label: { Image(systemName: "backward.end.fill") }.accessibilityLabel("Previous line").help("Previous line (←)")
                Button { control.nudge(1) } label: { Image(systemName: "forward.end.fill") }.accessibilityLabel("Next line").help("Next line (→)")
            }.buttonStyle(.plain).font(.system(size: 17))
            Spacer(minLength: 2)
            Stepper("\(Int(studio.options.speed)) wpm", value: $studio.options.speed, in: 40...280, step: 5)
                .monospacedDigit().fixedSize()
            Spacer(minLength: 2)
            Button {
                if capture.phase == .idle && studio.panel == "Inputs" && !studio.focus {
                    capture.prepare(studio.options)
                } else { studio.record() }
            } label: {
                Label(recordTitle, systemImage: capture.locked ? "stop.fill" : capture.configured ? "record.circle" : "slider.horizontal.3")
            }.buttonStyle(Stamp(fill: capture.configured ? rust : ink))
                .disabled(!capture.canEditInputs && capture.phase != .starting && capture.phase != .recording)
        }.frame(height: 62)
    }
    private var recordTitle: String {
        switch capture.phase {
        case .idle: return studio.panel == "Inputs" && !studio.focus ? "Connect & test" : "Set up recording"
        case .preparing: return "Connecting…"
        case .disconnecting: return "Disconnecting…"
        case .adjusting: return "Applying…"
        case .framing: return "Cropping…"
        case .ready: return "Record"
        case .recording, .starting: return "Stop"
        case .finishing: return "Saving…"
        }
    }
    private var sidebar: some View {
        VStack(spacing: 18) {
            Picker("Workspace", selection: $studio.panel) {
                ForEach(["Script", "Take", "Reading", "Inputs"], id: \.self) { Text($0) }
            }.pickerStyle(.segmented).labelsHidden().controlSize(.large)
            if studio.panel == "Script" {
                ScriptPane(studio: studio).disabled(capture.locked)
            } else {
                ScrollView {
                    Group {
                        if studio.panel == "Take" { TakePane(studio: studio).disabled(capture.locked) }
                        else if studio.panel == "Reading" { ReadingPane(studio: studio) }
                        else { InputsPane(studio: studio, capture: capture) }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(2)
                }
            }
        }.padding(17).frame(width: 350)
            .background(Color(red: 1, green: 0.987, blue: 0.94), in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(ink.opacity(0.17)))
    }
    var body: some View {
        VStack(spacing: 0) {
            if !studio.focus { header }
            HStack(spacing: 18) {
                VStack(spacing: 0) {
                    stage
                    transport.padding(.horizontal, studio.focus ? 22 : 0)
                    if !capture.issue.isEmpty || !studio.message.isEmpty {
                        HStack {
                            Text(capture.issue.isEmpty ? studio.message : capture.issue).foregroundStyle(rust).lineLimit(3)
                            Button("Dismiss") { capture.issue = ""; studio.message = "" }
                        }.padding(.bottom, 6)
                    }
                    if capture.configured {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(capture.inputName).lineLimit(1).truncationMode(.middle)
                                if let mode = capture.activeMode {
                                    Text("\(mode.size.label) · \(mode.rateLabel) fps · \(String(format: "%g", capture.zoom))× digital")
                                        .font(.caption.monospacedDigit()).foregroundStyle(muted).lineLimit(1)
                                }
                            }
                            Spacer()
                            Level(capture: capture).frame(width: 210)
                            if capture.phase == .ready { Button("Disconnect") { capture.disconnect() } }
                        }.padding(.horizontal, 10).padding(.bottom, 6)
                    }
                    if let file = capture.lastFile, !capture.locked {
                        HStack {
                            Text("Saved · " + file.lastPathComponent).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Button("Play take") { NSWorkspace.shared.open(file) }
                            Button("Reveal") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
                            if let original = capture.lastOriginal {
                                Button("Original") { NSWorkspace.shared.activateFileViewerSelecting([original]) }
                            }
                        }.padding(8)
                    }
                    if !studio.focus {
                        Text("Space  Play / pause     ← →  Line     ↑ ↓  Speed     R  Reset     F  Focus     C  Record")
                            .font(.system(size: 12, weight: .medium, design: .rounded)).foregroundStyle(muted)
                            .lineLimit(1).minimumScaleFactor(0.8).padding(.vertical, 5)
                    }
                }
                if !studio.focus { sidebar }
            }.padding(.horizontal, studio.focus ? 0 : 22).padding(.bottom, studio.focus ? 0 : 20)
        }.background(Ruling()).foregroundStyle(ink).tint(ink)
            .preferredColorScheme(.light).frame(minWidth: 940, minHeight: 615)
            .background(InboxPresenter(studio: studio, inbox: studio.inbox))
    }
}
