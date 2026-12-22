import Foundation

struct ScanResult {
    let library: ArcLibrary
    let passwordCounts: [String: Int]
    let historyCounts: [String: Int]
    let noteFiles: [URL]

    var totalPasswords: Int { passwordCounts.values.reduce(0, +) }
    var totalHistory: Int { historyCounts.values.reduce(0, +) }

    var summaryLines: [String] {
        let lib = library
        var lines: [String] = []
        let names = lib.spaces.map(\.title)
        let shown = names.prefix(4).joined(separator: ", ") + (names.count > 4 ? " and \(names.count - 4) more" : "")
        lines.append(Render.count(lib.spaces.count, "space", "spaces") + (names.isEmpty ? "" : ": " + shown))
        var parts = ["\(Render.number(lib.pinnedCount)) pinned", "\(Render.number(lib.openCount)) open"]
        if lib.favoritesCount > 0 { parts.append("\(Render.number(lib.favoritesCount)) favorites") }
        if lib.otherTabs.tabCount > 0 { parts.append("\(Render.number(lib.otherTabs.tabCount)) outside any space") }
        lines.append(Render.count(lib.tabCount, "tab", "tabs") + ": " + parts.joined(separator: ", "))
        if !lib.archived.isEmpty { lines.append(Render.count(lib.archived.count, "archived tab", "archived tabs")) }
        if lib.bookmarksCount > 0 { lines.append(Render.count(lib.bookmarksCount, "bookmark", "bookmarks")) }
        let (notes, easels) = lib.notesAndEasels
        if notes + easels > 0 {
            var bits: [String] = []
            if notes > 0 { bits.append(Render.count(notes, "note", "notes")) }
            if easels > 0 { bits.append(Render.count(easels, "easel", "easels")) }
            lines.append(bits.joined(separator: " and ") + " (titles; contents were online)")
        }
        if totalPasswords > 0 { lines.append(Render.count(totalPasswords, "saved password", "saved passwords")) }
        if totalHistory > 0 { lines.append(Render.count(totalHistory, "page", "pages") + " of history") }
        return lines
    }
}

struct ExportOptions {
    var passwords = true
    var history = true
}

struct ExportResult {
    let folder: URL
    let pageURL: URL
    var files: [(name: String, about: String)] = []
    var savedPasswords = 0
    var failedPasswords = 0
    var historyRows = 0
    var warnings: [String] = []
}

enum Exporter {
    static func scan(_ root: URL) throws -> ScanResult {
        let library = try ArcLibrary.load(from: root)
        var passwords: [String: Int] = [:]
        var history: [String: Int] = [:]
        for profile in library.profiles {
            passwords[profile.dir] = Passwords.count(in: profile)
            history[profile.dir] = History.count(profile)
        }
        return ScanResult(library: library, passwordCounts: passwords, historyCounts: history, noteFiles: noteFiles(root))
    }

    /// Writes everything into a new "Arc Export <date>" folder inside `parent`.
    /// Passwords come last, so a cancelled Keychain prompt can't cost anything else.
    static func export(_ scan: ScanResult, into parent: URL, options: ExportOptions,
                       now: Date = Date(), secret: () throws -> String = Passwords.keychainSecret) throws -> ExportResult {
        let fm = FileManager.default
        let library = scan.library
        let folder = uniqueFolder(in: parent, named: "Arc Export \(Render.fileDate.string(from: now))")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)

        let page = folder.appendingPathComponent("Your Arc tabs.html")
        var result = ExportResult(folder: folder, pageURL: page)

        try write(Render.page(library, saved: now), to: page)
        result.files.append(("Your Arc tabs.html", "Open this in any browser. It lists every space, pinned tab, folder and open tab, your favorites and archived tabs, with a search box."))

        try write(Render.mainBookmarks(library), to: folder.appendingPathComponent("Bookmarks to import.html"))
        result.files.append(("Bookmarks to import.html", "All \(Render.count(library.tabCount + library.bookmarksCount, "tab", "tabs")) as bookmarks, one folder per space, folders kept. Import it into your next browser (steps below)."))

        if !library.archived.isEmpty {
            try write(Render.archivedBookmarks(library), to: folder.appendingPathComponent("Archived tabs to import.html"))
            result.files.append(("Archived tabs to import.html", "The \(Render.count(library.archived.count, "tab", "tabs")) Arc archived, one folder per month. Optional: import it if you want them as bookmarks."))
        }

        let notesSaved = try saveNotes(scan.noteFiles, root: library.root, into: folder.appendingPathComponent("Notes"))
        if notesSaved > 0 {
            result.files.append(("Notes", "\(Render.count(notesSaved, "note file", "note files")) Arc kept on this Mac. The .txt files are the text we could read; the originals are in Notes/Originals."))
        }

        let captures = library.root.appendingPathComponent("Captures")
        if let items = try? fm.contentsOfDirectory(atPath: captures.path), !items.filter({ !$0.hasPrefix(".") }).isEmpty {
            try fm.copyItem(at: captures, to: folder.appendingPathComponent("Captures"))
            result.files.append(("Captures", "Screenshots and recordings made with Arc's capture tool."))
        }

        try saveRawFiles(library, into: folder.appendingPathComponent("Raw Arc files"))
        result.files.append(("Raw Arc files", "Arc's own data files, unchanged, for any tool that reads Arc's format later."))

        let several = library.hasSeveralProfiles
        if options.history {
            let withHistory = library.profiles.filter { (scan.historyCounts[$0.dir] ?? 0) > 0 }
            for profile in withHistory {
                let entries = History.read(profile)
                let name = fileName("History", profile: profile, library: library, suffix: withHistory.count > 1 || several)
                try write(Render.historyCSV(entries), to: folder.appendingPathComponent(name))
                result.historyRows += entries.count
                result.files.append((name, "\(Render.count(entries.count, "page", "pages")) you visited: date, title, address and visit count. Opens in Numbers or Excel."))
            }
        }

        if options.passwords && scan.totalPasswords > 0 {
            do {
                let key = Passwords.deriveKey(try secret())
                let withPasswords = library.profiles.filter { (scan.passwordCounts[$0.dir] ?? 0) > 0 }
                for profile in withPasswords {
                    let (logins, failed) = Passwords.read(profile, key: key)
                    result.failedPasswords += failed
                    guard !logins.isEmpty else { continue }
                    let name = fileName("Passwords", profile: profile, library: library, suffix: withPasswords.count > 1 || several)
                    try write(Render.passwordsCSV(logins), to: folder.appendingPathComponent(name), privately: true)
                    result.savedPasswords += logins.count
                    result.files.append((name, "\(Render.count(logins.count, "saved password", "saved passwords")) in the CSV format browsers and password managers import. NOT encrypted: import it, then delete it."))
                }
                if result.failedPasswords > 0 {
                    result.warnings.append(result.savedPasswords == 0
                        ? "None of the \(Render.number(result.failedPasswords)) passwords could be unlocked. Passwords only unlock on the Mac where Arc saved them, with that Mac's Keychain."
                        : "\(Render.count(result.failedPasswords, "password", "passwords")) couldn't be unlocked and were left out.")
                }
            } catch {
                result.warnings.append(error.localizedDescription)
            }
        }

        try write(Render.readMe(saved: now, files: result.files, warnings: result.warnings),
                  to: folder.appendingPathComponent("Read me.txt"))
        return result
    }

    /// True when a folder syncs to iCloud Drive, including Desktop and Documents when
    /// "Desktop & Documents Folders" is on. The passwords file is plain text, so it
    /// shouldn't land there without the person knowing.
    static func syncsToICloud(_ url: URL) -> Bool {
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        if path.contains("/Library/Mobile Documents/") { return true }
        if FileManager.default.isUbiquitousItem(at: url) { return true }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let cloud = home + "/Library/Mobile Documents/com~apple~CloudDocs/"
        for folder in ["Desktop", "Documents"] where path == home + "/" + folder || path.hasPrefix(home + "/" + folder + "/") {
            if FileManager.default.fileExists(atPath: cloud + folder) { return true }
        }
        return false
    }

    /// Desktop, or Downloads (then home) if the Desktop syncs to iCloud.
    static func defaultFolder(keepingPasswordsOffICloud: Bool) -> URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let desktop = home.appendingPathComponent("Desktop", isDirectory: true)
        guard keepingPasswordsOffICloud, syncsToICloud(desktop) else { return desktop }
        let downloads = home.appendingPathComponent("Downloads", isDirectory: true)
        return syncsToICloud(downloads) ? home : downloads
    }

    // MARK: - Pieces

    static func noteFiles(_ root: URL) -> [URL] {
        let dir = root.appendingPathComponent("StorableARCDocuments", isDirectory: true)
        guard let walker = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey]) else { return [] }
        return walker.compactMap { $0 as? URL }.filter {
            (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true && !$0.lastPathComponent.hasPrefix(".")
        }
    }

    private static func saveNotes(_ files: [URL], root: URL, into dir: URL) throws -> Int {
        guard !files.isEmpty else { return 0 }
        let fm = FileManager.default
        let originals = dir.appendingPathComponent("Originals", isDirectory: true)
        try fm.createDirectory(at: originals, withIntermediateDirectories: true)
        var used = Set<String>()
        for file in files {
            var name = file.lastPathComponent
            while used.contains(name) { name = "_" + name }
            used.insert(name)
            try fm.copyItem(at: file, to: originals.appendingPathComponent(name))
            if let data = try? Data(contentsOf: file), let text = NoteText.extract(data), !text.isEmpty {
                let base = (name as NSString).deletingPathExtension
                try write(text + "\n", to: dir.appendingPathComponent(base + ".txt"))
            }
        }
        return files.count
    }

    private static func saveRawFiles(_ library: ArcLibrary, into dir: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let names = (try? fm.contentsOfDirectory(atPath: library.root.path)) ?? []
        // Current Storable files only; Arc's dated backups (Name.2026-12-01-...json) are skipped.
        let skip: Set<String> = ["StorableFirebaseEncryptionKey.json", "StorableAuthState.json", "BlockList.json"]
        for name in names where name.hasPrefix("Storable") && name.hasSuffix(".json") && name.split(separator: ".").count == 2 && !skip.contains(name) {
            try fm.copyItem(at: library.root.appendingPathComponent(name), to: dir.appendingPathComponent(name))
        }
        for profile in library.profiles {
            let bookmarks = profile.url.appendingPathComponent("Bookmarks")
            if fm.fileExists(atPath: bookmarks.path) {
                let target = library.profiles.count > 1 ? "Bookmarks (\(profile.dir)).json" : "Bookmarks.json"
                try fm.copyItem(at: bookmarks, to: dir.appendingPathComponent(target))
            }
        }
    }

    private static func fileName(_ base: String, profile: ArcProfile, library: ArcLibrary, suffix: Bool) -> String {
        guard suffix else { return "\(base).csv" }
        let label = library.label(forProfile: profile.dir)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        return "\(base) - \(label).csv"
    }

    private static func uniqueFolder(in parent: URL, named name: String) -> URL {
        var candidate = parent.appendingPathComponent(name, isDirectory: true)
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = parent.appendingPathComponent("\(name) (\(n))", isDirectory: true)
            n += 1
        }
        return candidate
    }

    private static func write(_ text: String, to url: URL, privately: Bool = false) throws {
        let data = Data(text.utf8)
        if privately {
            guard FileManager.default.createFile(atPath: url.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
                throw ArcError.unreadable(url.lastPathComponent)
            }
        } else {
            try data.write(to: url, options: .atomic)
        }
    }
}

/// Best-effort text from a cached Arc note, whatever shape it was stored in.
enum NoteText {
    static func extract(_ data: Data) -> String? {
        if let json = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) {
            let text = blocks(json).trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        }
        if let attributed = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSAttributedString.self, from: data) {
            return attributed.string
        }
        if let text = String(data: data, encoding: .utf8) {
            return text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        }
        return nil
    }

    /// Joins "text" runs, with a line break after each block (rich-text documents).
    private static func blocks(_ any: Any) -> String {
        if let dict = any as? JSONObject {
            if let text = dict["text"] as? String { return text }
            var out = ""
            for key in dict.keys.sorted() where key != "attrs" && key != "marks" {
                out += blocks(dict[key]!)
            }
            if dict["type"] != nil, !out.isEmpty, !out.hasSuffix("\n") { out += "\n" }
            return out
        }
        if let array = any as? [Any] { return array.map(blocks).joined() }
        return ""
    }
}
