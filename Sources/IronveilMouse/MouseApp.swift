import AppKit
import MouseCore
import SwiftUI

/// A small app that stays in the menu bar and makes a mouse behave as on Windows.
@main
struct MouseApp: App {
    @NSApplicationDelegateAdaptor private var delegate: MouseDelegate

    var body: some Scene {
        MenuBarExtra("Ironveil Mouse", systemImage: "computermouse.fill") { MouseMenu(show: delegate.showWindow).environment(delegate.model) }
    }
}

private struct MouseMenu: View {
    @Environment(MouseModel.self) private var model
    let show: () -> Void

    var body: some View {
        @Bindable var model = model
        if model.needsPermission {
            Button("Allow scrolling to be corrected…", action: show)
            Divider()
        }
        Picker("Exact movement", selection: $model.movement) { ForEach(MouseModel.Movement.allCases, id: \.self) { Text($0.name).tag($0) } }
        Toggle("Steady wheel", isOn: $model.steadyWheel)
        Group {
            Toggle("Invert scrolling in games", isOn: $model.invertsInGames)
            Toggle("Invert scrolling in apps", isOn: $model.invertsInApps)
        }
        .disabled(!model.steadyWheel)
        Toggle("Trackpad steps in games", isOn: $model.trackpadSteps)
        if let front = model.front {
            Divider()
            Toggle("\(front.name) is a game", isOn: $model.frontIsGame)
        }
        Divider()
        Button("Settings…", action: show)
        if let update = model.update {
            Button("Update to \(update.version.description)…", action: show)
        } else {
            Button("Check for Updates") {
                model.lookForUpdate()
                show()
            }
        }
        Button("Quit") { NSApp.terminate(nil) }
    }
}

@MainActor
final class MouseDelegate: NSObject, NSApplicationDelegate {
    let model = MouseModel()
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.start()
        // At login and after an update, it should be there without a word. The first time, there is something to allow.
        let settings = UserDefaults.standard
        let isLogin = CommandLine.arguments.contains(LoginItem.word) || NSAppleEventManager.shared().currentAppleEvent?.isLogin == true
        let isQuiet = settings.bool(forKey: "opensQuietly") || isLogin
        if !settings.bool(forKey: "wasOpened") || !isQuiet { showWindow() }
        settings.set(true, forKey: "wasOpened")
        settings.removeObject(forKey: "opensQuietly")
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showWindow()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) { model.stop() }

    func showWindow() {
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: MouseView().environment(model)))
            window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
            window.title = "Ironveil Mouse"
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.appearance = NSAppearance(named: .darkAqua)
            window.backgroundColor = NSColor(Color.night)
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }
}

private extension NSAppleEventDescriptor {
    /// macOS marks the start of a login item.
    var isLogin: Bool { eventID == kAEOpenApplication && paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem }
}
