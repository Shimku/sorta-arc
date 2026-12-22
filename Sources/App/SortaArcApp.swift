import AppKit
import SwiftUI

@main
enum SortaArcApp {
    static let delegate = AppDelegate()

    static func main() {
        let app = NSApplication.shared
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }
}

/// A plain AppKit window that always fits its SwiftUI content, on every macOS from 12 on.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMenu()
        let content = ContentView(model: Model())
            .frame(width: 500)
            .fixedSize(horizontal: false, vertical: true)
        let window = NSWindow(contentViewController: NSHostingController(rootView: content))
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.title = appName
        window.center()
        window.makeKeyAndOrderFront(nil)
        self.window = window
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    private func makeMenu() -> NSMenu {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About \(appName)", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide \(appName)", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Quit \(appName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        main.addItem(editItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = windowMenu
        main.addItem(windowItem)
        return main
    }
}

final class Model: ObservableObject {
    enum Phase {
        case scanning
        case ready(ScanResult)
        case exporting
        case done(ExportResult)
        case problem(String)
    }

    @Published var phase: Phase = .scanning
    @Published var includePasswords = true
    @Published var includeHistory = true
    private var root: URL
    private var saveTo: URL?

    /// `--arc-dir <folder>` reads another Arc folder; `--save-to <folder>` saves there without asking.
    init() {
        func folder(after flag: String) -> URL? {
            let args = CommandLine.arguments
            guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
            return URL(fileURLWithPath: (args[i + 1] as NSString).expandingTildeInPath, isDirectory: true)
        }
        root = folder(after: "--arc-dir") ?? ArcLibrary.defaultRoot
        saveTo = folder(after: "--save-to")
        scan()
    }

    func scan() {
        phase = .scanning
        let root = self.root
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try Exporter.scan(root) }
            DispatchQueue.main.async {
                switch result {
                case .success(let scan):
                    self.phase = .ready(scan)
                    if let parent = self.saveTo {
                        self.saveTo = nil
                        self.save(scan, into: parent)
                    }
                case .failure(let error):
                    self.phase = .problem(error.localizedDescription)
                }
            }
        }
    }

    func chooseArcFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.showsHiddenFiles = true
        panel.prompt = "Use This Folder"
        panel.message = "Choose Arc's data folder (the one with StorableSidebar.json in it)."
        panel.directoryURL = root.deletingLastPathComponent()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        root = url
        scan()
    }

    func export(_ scan: ScanResult) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Save Here"
        panel.message = "Choose where to put the \"Arc Export\" folder."
        let withPasswords = includePasswords && scan.totalPasswords > 0
        panel.directoryURL = Exporter.defaultFolder(keepingPasswordsOffICloud: withPasswords)
        guard panel.runModal() == .OK, let parent = panel.url else { return }
        if withPasswords && Exporter.syncsToICloud(parent) {
            let alert = NSAlert()
            alert.messageText = "This folder syncs to iCloud"
            alert.informativeText = "The passwords file isn't encrypted, so iCloud would upload a copy of it. Pick a folder that doesn't sync, like Downloads, or save without passwords."
            alert.addButton(withTitle: "Choose Another Folder")
            alert.addButton(withTitle: "Save Without Passwords")
            alert.addButton(withTitle: "Save Anyway")
            switch alert.runModal() {
            case .alertFirstButtonReturn:
                export(scan)
                return
            case .alertSecondButtonReturn:
                includePasswords = false
            default:
                break
            }
        }
        save(scan, into: parent)
    }

    private func save(_ scan: ScanResult, into parent: URL) {
        var options = ExportOptions()
        options.passwords = includePasswords
        options.history = includeHistory
        phase = .exporting
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try Exporter.export(scan, into: parent, options: options) }
            DispatchQueue.main.async {
                switch result {
                case .success(let export): self.phase = .done(export)
                case .failure(let error): self.phase = .problem(error.localizedDescription)
                }
            }
        }
    }
}

struct ContentView: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(appName).font(.title2).bold()
                    Text("Save your Arc tabs, spaces and passwords.").foregroundColor(.secondary)
                }
            }

            switch model.phase {
            case .scanning:
                ProgressView("Looking for Arc's data...")
                    .frame(maxWidth: .infinity, alignment: .leading)
            case .ready(let scan):
                ready(scan)
            case .exporting:
                VStack(alignment: .leading, spacing: 10) {
                    ProgressView().progressViewStyle(.linear)
                    Text("Saving. If macOS asks for your password, that's to unlock Arc's saved passwords: type it and click Allow.")
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            case .done(let result):
                done(result)
            case .problem(let message):
                VStack(alignment: .leading, spacing: 14) {
                    Text(message).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button("Choose Arc Folder...") { model.chooseArcFolder() }
                        Spacer()
                        Button("Try Again") { model.scan() }
                    }
                }
            }
        }
        .padding(24)
    }

    private func ready(_ scan: ScanResult) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Found on this Mac").font(.headline)
                ForEach(Array(scan.summaryLines.enumerated()), id: \.offset) { _, line in
                    Text(line).fixedSize(horizontal: false, vertical: true)
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: $model.includePasswords) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Saved passwords")
                        Text("macOS will ask for your Mac password to unlock them. They're saved as a plain CSV so you can import them anywhere, so delete it afterwards.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .disabled(scan.totalPasswords == 0)
                Toggle("Browsing history", isOn: $model.includeHistory)
                    .disabled(scan.totalHistory == 0)
            }
            HStack {
                Button("Use a Different Arc Folder...") { model.chooseArcFolder() }
                    .buttonStyle(.link)
                Spacer()
                Button("Save Everything...") { model.export(scan) }
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
            }
            Text("Nothing is uploaded. \(appName) reads Arc's files on this Mac and writes a folder where you choose.")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func done(_ result: ExportResult) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label {
                Text("Saved to \"\(result.folder.lastPathComponent)\"")
            } icon: {
                Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
            }
            .font(.headline)
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(result.files.enumerated()), id: \.offset) { _, file in
                    Text(file.name)
                }
            }
            ForEach(Array(result.warnings.enumerated()), id: \.offset) { _, warning in
                Text(warning)
                    .foregroundColor(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if result.savedPasswords > 0 {
                Text("The passwords file isn't encrypted. Import it into your new browser or password manager, then delete it.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([result.pageURL]) }
                Spacer()
                Button("Open Your Tabs") { NSWorkspace.shared.open(result.pageURL) }
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
            }
        }
    }
}
