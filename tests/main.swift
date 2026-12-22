// Builds a fake Arc data folder from scratch (no real data anywhere), exports it
// and checks the output. Run with ./scripts/test.sh.
import CommonCrypto
import Foundation
import SQLite3

var failures = 0
func check(_ ok: Bool, _ what: String) {
    print(ok ? "ok    \(what)" : "FAIL  \(what)")
    if !ok { failures += 1 }
}

let fm = FileManager.default
let base = fm.temporaryDirectory.appendingPathComponent("sorta-arc-test-\(UUID().uuidString)", isDirectory: true)
let arc = base.appendingPathComponent("Arc", isDirectory: true)
let userData = arc.appendingPathComponent("User Data", isDirectory: true)
let out = base.appendingPathComponent("out", isDirectory: true)
defer { try? fm.removeItem(at: base) }
for dir in [userData.appendingPathComponent("Default"), userData.appendingPathComponent("Profile 1"), out, arc.appendingPathComponent("StorableARCDocuments")] {
    try! fm.createDirectory(at: dir, withIntermediateDirectories: true)
}

func writeJSON(_ object: Any, _ url: URL) {
    try! JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted]).write(to: url)
}

// MARK: Sidebar fixture

var items: [Any] = []
func item(_ id: String, _ data: [String: Any], title: String? = nil, children: [String] = [], created: Double = 0) {
    var object: [String: Any] = ["id": id, "data": data, "childrenIds": children, "createdAt": created]
    if let title { object["title"] = title }
    items.append(id)
    items.append(object)
}
func tab(_ url: String, _ savedTitle: String) -> [String: Any] { ["tab": ["savedURL": url, "savedTitle": savedTitle]] }
let container: [String: Any] = ["itemContainer": ["containerType": [:] as [String: Any]]]

item("fav", container, children: ["t-fav"])
item("t-fav", tab("https://mail.example.com/", "Mail"))
item("p1", container, children: ["t-a", "f1", "t-js"])
item("t-a", tab("https://a.example.com/", "Example A"))
item("f1", ["list": [:] as [String: Any]], title: "Research & <Stuff>", children: ["t-b", "split"])
item("t-b", tab("https://b.example.com/?q=1&x=\"2\"", "B original"), title: "Renamed B")
item("split", ["splitView": ["layoutOrientation": "vertical"]], children: ["t-c", "t-d"])
item("t-c", tab("https://c.example.com/", "Example C"))
item("t-d", tab("https://d.example.com/", "Example D"))
item("t-js", tab("javascript:alert(1)", "A bookmarklet"))
item("u1", container, children: ["t-e", "n1", "e1"])
item("t-e", tab("https://e.example.com/", "Example E"))
item("n1", ["arcDocument": ["arcDocumentID": "doc1"]], title: "Trip ideas")
item("e1", ["easel": ["easelID": "easel1"]], title: "Mood board")
item("p2", container, children: ["t-g"])
item("t-g", tab("https://work.example.com/dashboard", "Dashboard"))
item("u2", container, children: ["t-h"])
item("t-h", tab("https://work.example.com/ticket/42", "Ticket 42"))
item("t-orphan", tab("https://orphan.example.com/", "Orphan"), created: 5)

let spaces: [Any] = [
    "s1", ["id": "s1", "title": "Personal", "profile": ["default": true],
           "containerIDs": ["unpinned", "u1", "pinned", "p1"]],
    "s2", ["id": "s2", "title": "Work", "profile": ["custom": ["_0": ["directoryBasename": "Profile 1"]]],
           "newContainerIDs": [["pinned": [:] as [String: Any]], "p2", ["unpinned": ["_0": ["shared": [:] as [String: Any]]]], "u2"]],
]
writeJSON(["version": 1, "sidebar": ["containers": [
    ["global": [:] as [String: Any]],
    ["items": items, "spaces": spaces, "topAppsContainerIDs": [["default": true], "fav"]],
]]], arc.appendingPathComponent("StorableSidebar.json"))

// Archive: Apple reference dates (seconds since 2001).
func archived(_ id: String, _ url: String, _ title: String, _ date: String, space: String) -> [Any] {
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd"
    f.timeZone = TimeZone(identifier: "UTC")
    let seconds = f.date(from: date)!.timeIntervalSinceReferenceDate
    return [id, ["archivedAt": seconds, "reason": "auto", "source": ["space": ["_0": space]],
                 "sidebarItem": ["id": id, "data": tab(url, title)]]]
}
writeJSON(["version": 1, "items": archived("x1", "https://old1.example.com/", "Old one", "2026-12-10", space: "s1")
    + archived("x2", "https://old2.example.com/", "Old two", "2026-11-03", space: "s2")
    + archived("x3", "https://old3.example.com/", "Old three", "2026-12-01", space: "s1")],
    arc.appendingPathComponent("StorableArchiveItems.json"))

writeJSON(["profile": ["info_cache": ["Default": ["name": "Person 1"], "Profile 1": ["name": "Work profile"]]]],
          userData.appendingPathComponent("Local State"))
writeJSON(["roots": ["bookmark_bar": ["type": "folder", "name": "Bookmarks bar", "children": [
    ["type": "url", "name": "Imported", "url": "https://imported.example.com/"]]]]],
    userData.appendingPathComponent("Profile 1/Bookmarks"))
writeJSON(["content": ["type": "doc", "content": [
    ["type": "paragraph", "content": [["type": "text", "text": "Lisbon "], ["type": "text", "text": "in May"]]],
    ["type": "paragraph", "content": [["type": "text", "text": "Book flights"]]]]]],
    arc.appendingPathComponent("StorableARCDocuments/doc1.json"))
writeJSON(["version": 1], arc.appendingPathComponent("StorableLiveData.json"))
writeJSON(["version": 1], arc.appendingPathComponent("StorableSidebar.2026-12-01-10-00-00-000.json"))
writeJSON(["secret": "x"], arc.appendingPathComponent("StorableFirebaseEncryptionKey.json"))

// MARK: Databases

let secret = "fake-safe-storage-secret"
let key = Passwords.deriveKey(secret)
func encrypt(_ text: String) -> Data { Data("v10".utf8) + Passwords.aes(CCOperation(kCCEncrypt), Data(text.utf8), key: key)! }

let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
func makeDB(_ url: URL, _ schema: String, _ rows: [[Any?]], insert: String) {
    var db: OpaquePointer?
    sqlite3_open(url.path, &db)
    sqlite3_exec(db, schema, nil, nil, nil)
    for row in rows {
        var statement: OpaquePointer?
        sqlite3_prepare_v2(db, insert, -1, &statement, nil)
        for (i, value) in row.enumerated() {
            let index = Int32(i + 1)
            switch value {
            case let s as String: sqlite3_bind_text(statement, index, s, -1, transient)
            case let d as Data: _ = d.withUnsafeBytes { sqlite3_bind_blob(statement, index, $0.baseAddress, Int32(d.count), transient) }
            case let n as Int: sqlite3_bind_int64(statement, index, Int64(n))
            default: sqlite3_bind_null(statement, index)
            }
        }
        sqlite3_step(statement)
        sqlite3_finalize(statement)
    }
    sqlite3_close(db)
}

let loginSchema = """
    CREATE TABLE logins (id INTEGER PRIMARY KEY, origin_url TEXT, signon_realm TEXT, username_value TEXT, password_value BLOB, blacklisted_by_user INTEGER);
    CREATE TABLE password_notes (id INTEGER PRIMARY KEY, parent_id INTEGER, key VARCHAR, value BLOB, date_created INTEGER, confidential INTEGER);
    """
let loginInsert = "INSERT INTO logins VALUES (?, ?, ?, ?, ?, ?)"
makeDB(userData.appendingPathComponent("Default/Login Data"), loginSchema, [
    [1, "https://site.example/login", "https://site.example/", "alice", encrypt("p@ss, \"word\""), 0],
    [2, "https://never.example/", "https://never.example/", "", Data(), 1],
    [3, "", "android://app.example/", "carol", encrypt("droid"), 0],
], insert: loginInsert)
makeDB(userData.appendingPathComponent("Default/Login Data"), "", [[1, 1, "", encrypt("recovery code 1234"), 0, 0]],
       insert: "INSERT INTO password_notes VALUES (?, ?, ?, ?, ?, ?)")
makeDB(userData.appendingPathComponent("Profile 1/Login Data"), loginSchema, [
    [1, "https://work.example/", "https://work.example/", "bob", encrypt("hunter2"), 0],
], insert: loginInsert)
makeDB(userData.appendingPathComponent("Default/History"),
       "CREATE TABLE urls (id INTEGER PRIMARY KEY, url TEXT, title TEXT, visit_count INTEGER, last_visit_time INTEGER);",
       [[1, "https://a.example.com/", "Example A, with comma", 3, 13_400_000_000_000_000]],
       insert: "INSERT INTO urls VALUES (?, ?, ?, ?, ?)")

// MARK: Scan

let scan = try! Exporter.scan(arc)
let lib = scan.library
check(lib.spaces.map(\.title) == ["Personal", "Work"], "reads both spaces in order")
check(lib.spaces[1].profile == "Profile 1", "maps a space to its profile")
check(lib.spaces[0].pinned.tabCount == 5, "pinned tabs include folders and split views")
check(lib.spaces[0].today.tabCount == 1, "open (Today) tabs")
check(lib.spaces[1].pinned.tabCount == 1 && lib.spaces[1].today.tabCount == 1, "reads newContainerIDs")
check(lib.favoritesCount == 1, "favorites")
check(lib.otherTabs.tabCount == 1, "keeps tabs that aren't in any space")
check(lib.archived.map(\.title) == ["Old one", "Old three", "Old two"], "archived tabs, newest first")
check(lib.archived.first?.space == "Personal", "archived tabs know their space")
check(lib.notesAndEasels.notes == 1 && lib.notesAndEasels.easels == 1, "notes and easels")
check(lib.bookmarksCount == 1, "Chromium bookmarks")
check(scan.totalPasswords == 3, "counts passwords without decrypting")
check(scan.totalHistory == 1, "counts history")
check(lib.tabCount == 10, "total tabs")

// MARK: Export

func read(_ folder: URL, _ name: String) -> String {
    (try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)) ?? ""
}

let now = Date(timeIntervalSinceReferenceDate: 820_000_000)
let result = try! Exporter.export(scan, into: out, options: ExportOptions(), now: now, secret: { secret })
let folder = result.folder
check(folder.lastPathComponent.hasPrefix("Arc Export "), "export folder name")

let page = read(folder, "Your Arc tabs.html")
check(page.contains("Renamed B"), "page uses renamed titles")
check(page.contains("Research &amp; &lt;Stuff&gt;"), "page escapes folder names")
check(page.contains("href=\"https://b.example.com/?q=1&amp;x=&quot;2&quot;\""), "page escapes links")
check(!page.contains("href=\"javascript:"), "bookmarklets are not clickable")
check(page.contains("Trip ideas") && page.contains("Mood board"), "page lists notes and easels")
check(page.contains("Old three") && page.contains("November 2026"), "page lists archived tabs by month")
check(!page.contains("<script src") && !page.contains("<link"), "page loads nothing from the network")

let bookmarks = read(folder, "Bookmarks to import.html")
check(bookmarks.hasPrefix("<!DOCTYPE NETSCAPE-Bookmark-file-1>"), "bookmarks file format")
check(bookmarks.contains("<H3>Personal</H3>") && bookmarks.contains("<H3>Open tabs (Today)</H3>"), "bookmarks keep spaces")
check(bookmarks.contains("HREF=\"https://c.example.com/\""), "bookmarks include split view tabs")
check(bookmarks.contains("orphan.example.com"), "bookmarks include other tabs")
check(bookmarks.contains("imported.example.com"), "bookmarks include Chromium bookmarks")
check(read(folder, "Archived tabs to import.html").contains("<H3>December 2026</H3>"), "archived bookmarks by month")

let personal = read(folder, "Passwords - Personal.csv")
check(personal.hasPrefix("name,url,username,password,note\r\n"), "Chrome CSV header")
check(personal.contains("site.example,https://site.example/login,alice,\"p@ss, \"\"word\"\"\",recovery code 1234"), "decrypts, quotes, and keeps notes")
check(personal.contains("android://app.example/,carol,droid"), "falls back to signon_realm")
check(!personal.contains("never.example"), "skips never-save entries")
check(read(folder, "Passwords - Work.csv").contains("bob,hunter2"), "one passwords file per profile")
let perms = (try? fm.attributesOfItem(atPath: folder.appendingPathComponent("Passwords - Work.csv").path)[.posixPermissions] as? Int) ?? 0
check(perms == 0o600, "passwords file is private to the user")
check(result.savedPasswords == 3 && result.failedPasswords == 0, "password counts")

check(read(folder, "History - Personal.csv").contains("\"Example A, with comma\",https://a.example.com/,3"), "history CSV")
check(read(folder, "Notes/doc1.txt") == "Lisbon in May\nBook flights\n", "note text")
check(fm.fileExists(atPath: folder.appendingPathComponent("Notes/Originals/doc1.json").path), "note original")
let raw = (try? fm.contentsOfDirectory(atPath: folder.appendingPathComponent("Raw Arc files").path)) ?? []
check(raw.contains("StorableSidebar.json") && raw.contains("Bookmarks (Profile 1).json"), "raw files copied")
check(!raw.contains("StorableSidebar.2026-12-01-10-00-00-000.json"), "dated backups skipped")
check(!raw.contains("StorableFirebaseEncryptionKey.json"), "account secrets not copied")

let readMe = read(folder, "Read me.txt")
check(readMe.contains("Passwords - Personal.csv") && readMe.contains("Import Passwords"), "read me explains files")

let allText = (try? fm.subpathsOfDirectory(atPath: folder.path))?.filter { $0.hasSuffix(".html") || $0.hasSuffix(".txt") || $0.hasSuffix(".csv") }
    .map { read(folder, $0) }.joined() ?? ""
check(!["\u{2014}", "\u{2013}", "\u{2018}", "\u{2019}", "\u{201C}", "\u{201D}", "\u{2026}", "\u{00B7}"].contains { allText.contains($0) }, "plain punctuation only in output")

// Wrong key: nothing decrypts, everything else still saved.
let wrong = try! Exporter.export(scan, into: out, options: ExportOptions(), now: now, secret: { "not the key" })
check(wrong.savedPasswords == 0 && wrong.failedPasswords == 3 && !wrong.warnings.isEmpty, "wrong key is reported")
check(wrong.folder.lastPathComponent.hasSuffix("(2)"), "never overwrites an earlier export")

// Keychain refused: a warning, and the rest is still there.
let refused = try! Exporter.export(scan, into: out, options: ExportOptions(), now: now, secret: { throw ArcError.keychain("refused") })
check(refused.warnings == ["refused"] && fm.fileExists(atPath: refused.pageURL.path), "cancelled Keychain prompt keeps the rest")

// Opt-outs.
var lean = ExportOptions()
lean.passwords = false
lean.history = false
let skipped = try! Exporter.export(scan, into: out, options: lean, now: now, secret: { fatalError("must not ask") })
check(!skipped.files.contains { $0.name.hasPrefix("Passwords") || $0.name.hasPrefix("History") }, "--no-passwords and --no-history")
check(!read(skipped.folder, "Read me.txt").contains("Import Passwords"), "read me skips password steps when there's no passwords file")

// iCloud: anything inside iCloud Drive counts as synced; a temp folder doesn't.
check(Exporter.syncsToICloud(URL(fileURLWithPath: NSHomeDirectory() + "/Library/Mobile Documents/com~apple~CloudDocs/x")), "iCloud Drive folders count as synced")
check(!Exporter.syncsToICloud(out), "a local folder isn't synced")
check(!Exporter.defaultFolder(keepingPasswordsOffICloud: false).path.isEmpty, "default folder")

// Missing folder.
do {
    _ = try Exporter.scan(base.appendingPathComponent("nope"))
    check(false, "missing Arc folder is an error")
} catch {
    check(error.localizedDescription.contains("Couldn't find Arc's data"), "missing Arc folder is an error")
}

print(failures == 0 ? "\nAll checks passed." : "\n\(failures) check(s) failed.")
exit(failures == 0 ? 0 : 1)
