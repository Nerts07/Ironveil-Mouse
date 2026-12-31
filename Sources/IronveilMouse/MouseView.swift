import AppKit
import MouseCore
import SwiftUI

extension Color {
    static let ember = Color(red: 1.0, green: 0.48, blue: 0.13)
    static let night = Color(red: 0.035, green: 0.033, blue: 0.038)
}

/// The only window: the permission, the choices, and a place to try the wheel.
struct MouseView: View {
    @Environment(MouseModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 0) {
            Text("Ironveil Mouse").font(.system(size: 26, weight: .heavy).width(.expanded)).accessibilityAddTraits(.isHeader)
            Text("For your mouse and trackpad, in every game and app.")
                .font(.system(size: 13)).foregroundStyle(.secondary).padding(.top, 4).padding(.bottom, 14)
            if model.needsPermission { permission.padding(.bottom, 10) }
            Choice("Exact movement", "Every step of the mouse counts the same. No acceleration.", $model.movement, MouseModel.Movement.allCases.map { ($0, $0.name) })
            Row("Steady wheel", "Each notch is the same, however fast you turn.", $model.steadyWheel)
            // Side by side, so that the window fits on a small display.
            HStack(alignment: .top, spacing: 36) {
                VStack(alignment: .leading, spacing: 0) {
                    Heading("Wheel in games")
                    Row("Invert scrolling", model.invertsInGames ? "Forward is down." : "Forward is up.", $model.invertsInGames)
                    Choice("Steps for each notch", "1 suits nearly all.", $model.linesInGames, [1, 2, 3].map { ($0, "\($0)") })
                    Row("Works with Shift held", "macOS turns it sideways.", $model.shiftWorksInGames, line: false)
                }
                .disabled(!model.steadyWheel).opacity(model.steadyWheel ? 1 : 0.4)
                VStack(alignment: .leading, spacing: 0) {
                    Heading("Trackpad in games")
                    Row("One step for each swipe", "A long swipe goes on evenly.", $model.trackpadSteps)
                    Group {
                        Choice("Long swipes", "How fast steps follow.", $model.trackpadPace, Pace.allCases.map { ($0, $0.name) })
                        Row("Invert swipes", model.invertsTrackpad ? "Fingers up is down." : "Fingers up is up.", $model.invertsTrackpad, line: false)
                    }
                    .disabled(!model.trackpadSteps).opacity(model.trackpadSteps ? 1 : 0.4)
                }
            }
            Heading("Wheel in apps")
            HStack(alignment: .top, spacing: 36) {
                Row("Invert scrolling", model.invertsInApps ? "Forward is down." : "Forward is up.", $model.invertsInApps, line: false).frame(maxWidth: .infinity)
                Choice("Lines for each notch", "Windows has 3.", $model.linesInApps, [1, 3, 5, 8].map { ($0, "\($0)") }, line: false).frame(maxWidth: .infinity)
            }
            .disabled(!model.steadyWheel).opacity(model.steadyWheel ? 1 : 0.4)
            WheelTrial().padding(.top, 8).padding(.bottom, 14)
            Line()
            HStack(alignment: .top, spacing: 36) {
                Row("Open at login", model.loginNote ?? "So that it is always there.", $model.opensAtLogin, line: false)
                    .frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 0) {
                    Row("Update by itself", updateLine, $model.updatesItself, line: false)
                    if model.update != nil {
                        Button(model.isUpdating ? "Updating…" : "Update now") { model.installUpdate() }.buttonStyle(.borderedProminent).foregroundStyle(.black).disabled(model.isUpdating).padding(.bottom, 9)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 28).padding(.top, 28).padding(.bottom, 14)
        .frame(width: 700)
        .background(Color.night)
        .preferredColorScheme(.dark)
        .tint(.ember)
    }

    private var updateLine: String {
        guard let update = model.update else { return model.updateNote ?? "Version \(model.version). It looks every six hours." }
        if let note = model.updateNote { return note }
        return "Version \(update.version.description) is here." + (model.updateKeepsPermission ? "" : " After it, allow the wheel in the list again.")
    }

    private var permission: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Allow scrolling to be corrected").font(.system(size: 14, weight: .bold))
                Text("1. Open the list.\n2. Switch on Ironveil Mouse. If it is not there, drag this icon into the list.").font(.system(size: 12))
                Text("The app only gets scrolling: no keys, no clicks.").font(.system(size: 12)).foregroundStyle(.secondary)
                HStack {
                    Button("Open the list") { model.openPermissionList() }.buttonStyle(.borderedProminent).foregroundStyle(.black)
                    Button("Show in Finder") { model.showInFinder() }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72)
                .onDrag { NSItemProvider(contentsOf: Bundle.main.bundleURL) ?? NSItemProvider() }
                .help("Drag this into the list in System Settings")
                .accessibilityLabel("Ironveil Mouse, to drag into the list")
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.ember.opacity(0.14), in: .rect(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.ember.opacity(0.5)))
    }
}

/// Shows what programs get from the wheel, so that the player sees at once whether it is right.
private struct WheelTrial: View {
    @Environment(MouseModel.self) private var model
    @State private var notches = 0
    @State private var last: String?

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Try it").font(.system(size: 14, weight: .semibold))
                Spacer()
                Picker("Try it as", selection: $model.triesAsGame) { Text("As a game").tag(true); Text("As an app").tag(false) }.pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            field
        }
        .onChange(of: model.triesAsGame) { (notches, last) = (0, nil) }
    }

    private var field: some View {
        VStack(spacing: 4) {
            Text(last ?? "Turn the wheel or swipe here").font(.system(size: 15, weight: .semibold)).monospacedDigit()
            Text(last == nil ? "Each notch and each short swipe is one step in a game." : "\(notches) in a row in this direction").font(.system(size: 12)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity).frame(height: 70)
        .background(.white.opacity(0.06), in: .rect(cornerRadius: 12))
        .overlay(WheelCatcher { lines, isTrackpad in
            guard !isTrackpad else { return (notches, last) = (1, "The trackpad, as macOS sends it") }
            let text = "\(lines > 0 ? "Up" : "Down"), \(abs(lines).formatted(.number.precision(.fractionLength(0...1)))) \(abs(lines) == 1 ? "line" : "lines")"
            notches = last?.prefix(2) == text.prefix(2) ? notches + 1 : 1
            last = text
        })
    }
}

private struct WheelCatcher: NSViewRepresentable {
    let turned: (_ lines: Double, _ isTrackpad: Bool) -> Void

    final class Catcher: NSView {
        var turned: (Double, Bool) -> Void = { _, _ in }
        override func scrollWheel(with event: NSEvent) {
            let way = event.scrollingDeltaY != 0 ? event.scrollingDeltaY : event.scrollingDeltaX
            if way != 0 { turned(way, event.hasPreciseScrollingDeltas) }
        }
    }

    func makeNSView(context: Context) -> Catcher { Catcher() }
    func updateNSView(_ view: Catcher, context: Context) { view.turned = turned }
}

private struct Note: View {
    let title: String, note: String
    init(_ title: String, _ note: String) { (self.title, self.note) = (title, note) }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 14, weight: .semibold))
            Text(note).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct Row: View {
    let title: String, note: String
    @Binding var isOn: Bool
    let line: Bool
    init(_ title: String, _ note: String, _ isOn: Binding<Bool>, line: Bool = true) { (self.title, self.note, _isOn, self.line) = (title, note, isOn, line) }

    var body: some View {
        Toggle(isOn: $isOn) { Note(title, note).frame(maxWidth: .infinity, alignment: .leading) }.toggleStyle(.switch).padding(.vertical, 9)
        if line { Line() }
    }
}

private struct Choice<Value: Hashable>: View {
    let title: String, note: String, options: [(value: Value, name: String)]
    @Binding var value: Value
    let line: Bool
    init(_ title: String, _ note: String, _ value: Binding<Value>, _ options: [(Value, String)], line: Bool = true) {
        (self.title, self.note, _value, self.options, self.line) = (title, note, value, options.map { (value: $0.0, name: $0.1) }, line)
    }

    var body: some View {
        HStack {
            Note(title, note)
            Spacer()
            Picker(title, selection: $value) { ForEach(options, id: \.value) { Text($0.name).tag($0.value) } }.pickerStyle(.segmented).labelsHidden().fixedSize()
        }
        .padding(.vertical, 9)
        if line { Line() }
    }
}

private struct Heading: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.system(size: 12, weight: .bold)).foregroundStyle(Color.ember).padding(.top, 16).padding(.bottom, 2).accessibilityAddTraits(.isHeader) }
}

private struct Line: View {
    var body: some View { Rectangle().fill(.white.opacity(0.08)).frame(height: 1) }
}
