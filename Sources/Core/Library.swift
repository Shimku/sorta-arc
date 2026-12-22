import Foundation

let appName = "Sorta Arc"
let appVersion = "1.0.0"
let appURL = "https://github.com/Shimku/sorta-arc"

typealias JSONObject = [String: Any]

/// One entry in Arc's sidebar, simplified to what another browser can use.
indirect enum SidebarNode {
    case tab(title: String, url: String)
    case folder(title: String, children: [SidebarNode])
    case note(title: String, id: String?)
    case easel(title: String)

    var tabCount: Int {
        switch self {
        case .tab: return 1
        case .folder(_, let children): return children.tabCount
        case .note, .easel: return 0
        }
    }
}

extension Array where Element == SidebarNode {
    var tabCount: Int { reduce(0) { $0 + $1.tabCount } }

    /// Notes and easels anywhere in the tree.
    var notesAndEasels: (notes: Int, easels: Int) {
        var notes = 0, easels = 0
        for node in self {
            switch node {
            case .note: notes += 1
            case .easel: easels += 1
            case .folder(_, let children):
                let inner = children.notesAndEasels
                notes += inner.notes
                easels += inner.easels
            case .tab: break
            }
        }
        return (notes, easels)
    }
}

struct ArcProfile {
    let dir: String
    let name: String
    let url: URL
}

struct ArcSpace {
    let id: String
    let title: String
    let profile: String
    let pinned: [SidebarNode]
    let today: [SidebarNode]
}

struct Favorites {
    let profile: String
    let nodes: [SidebarNode]
}

struct ArchivedTab {
    let date: Date
    let space: String?
    let title: String
    let url: String
}

struct ProfileBookmarks {
    let profile: String
    let nodes: [SidebarNode]
}

enum ArcError: LocalizedError {
    case notFound(URL)
    case unreadable(String)
    case keychain(String)

    var errorDescription: String? {
        switch self {
        case .notFound(let url):
            return "Couldn't find Arc's data in \((url.path as NSString).abbreviatingWithTildeInPath). Arc keeps it in ~/Library/Application Support/Arc. If that folder is gone, restore it from Time Machine first, then choose it here."
        case .unreadable(let what):
            return "Couldn't read \(what)."
        case .keychain(let message):
            return message
        }
    }
}

/// Everything Arc kept about tabs and spaces, read from its data folder.
struct ArcLibrary {
    let root: URL
    let profiles: [ArcProfile]
    let spaces: [ArcSpace]
    let favorites: [Favorites]
    let otherTabs: [SidebarNode]
    let archived: [ArchivedTab]
    let bookmarks: [ProfileBookmarks]

    static var defaultRoot: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Arc", isDirectory: true)
    }

    var pinnedCount: Int { spaces.reduce(0) { $0 + $1.pinned.tabCount } }
    var openCount: Int { spaces.reduce(0) { $0 + $1.today.tabCount } }
    var favoritesCount: Int { favorites.reduce(0) { $0 + $1.nodes.tabCount } }
    var bookmarksCount: Int { bookmarks.reduce(0) { $0 + $1.nodes.tabCount } }
    var tabCount: Int { pinnedCount + openCount + favoritesCount + otherTabs.tabCount }

    var notesAndEasels: (notes: Int, easels: Int) {
        var all: [SidebarNode] = []
        for space in spaces { all += space.pinned + space.today }
        return all.notesAndEasels
    }

    /// Profiles that spaces actually use, in sidebar order.
    var usedProfiles: [String] {
        var seen: [String] = []
        for p in spaces.map(\.profile) + favorites.map(\.profile) where !seen.contains(p) { seen.append(p) }
        return seen
    }

    var hasSeveralProfiles: Bool { Set(usedProfiles + profiles.map(\.dir)).count > 1 }

    /// A name people recognise for a profile: the spaces that use it.
    func label(forProfile dir: String) -> String {
        let names = spaces.filter { $0.profile == dir }.map(\.title)
        if names.isEmpty { return profiles.first { $0.dir == dir }?.name ?? dir }
        if names.count <= 3 { return names.joined(separator: ", ") }
        return names.prefix(3).joined(separator: ", ") + " and \(names.count - 3) more"
    }

    static func load(from root: URL) throws -> ArcLibrary {
        let sidebarURL = root.appendingPathComponent("StorableSidebar.json")
        guard FileManager.default.fileExists(atPath: sidebarURL.path) else { throw ArcError.notFound(root) }
        guard let sidebarJSON = loadJSON(sidebarURL) as? JSONObject else {
            throw ArcError.unreadable("StorableSidebar.json")
        }

        let containers = objects((sidebarJSON["sidebar"] as? JSONObject)?["containers"])
        let main = containers.first { $0["spaces"] != nil } ?? containers.first { $0["items"] != nil } ?? [:]
        let parser = SidebarParser(items: indexItems(main["items"]))

        var spaces: [ArcSpace] = []
        for (index, space) in objects(main["spaces"]).enumerated() {
            let ids = spaceContainers(space)
            spaces.append(ArcSpace(
                id: space["id"] as? String ?? "",
                title: nonEmpty(space["title"]) ?? "Space \(index + 1)",
                profile: profileDir(space["profile"]),
                pinned: ids.pinned.map { parser.children(of: $0) } ?? [],
                today: ids.unpinned.map { parser.children(of: $0) } ?? []
            ))
        }

        var favorites: [Favorites] = []
        for (key, value) in alternatingPairs(main["topAppsContainerIDs"]) {
            guard let id = value as? String else { continue }
            let nodes = parser.children(of: id)
            if !nodes.isEmpty { favorites.append(Favorites(profile: profileDir(key), nodes: nodes)) }
        }

        let profiles = loadProfiles(root)
        var spaceTitles: [String: String] = [:]
        for space in spaces { spaceTitles[space.id] = space.title }

        return ArcLibrary(
            root: root,
            profiles: profiles,
            spaces: spaces,
            favorites: favorites,
            otherTabs: parser.unvisitedTabs(),
            archived: loadArchive(root, spaceTitles: spaceTitles),
            bookmarks: profiles.compactMap(loadChromiumBookmarks)
        )
    }
}

// MARK: - Sidebar

/// Walks Arc's flat item table into trees. Arc links items by id: each has
/// `childrenIds` and a `data` object whose single key says what it is.
final class SidebarParser {
    private let items: [String: JSONObject]
    private var visited = Set<String>()

    init(items: [String: JSONObject]) { self.items = items }

    func children(of id: String) -> [SidebarNode] {
        guard let item = items[id] else { return [] }
        visited.insert(id)
        var nodes: [SidebarNode] = []
        for childID in (item["childrenIds"] as? [String]) ?? [] {
            guard !visited.contains(childID), let child = items[childID] else { continue }
            nodes += convert(childID, child)
        }
        return nodes
    }

    private func convert(_ id: String, _ item: JSONObject) -> [SidebarNode] {
        visited.insert(id)
        let data = item["data"] as? JSONObject ?? [:]
        let kind = data.keys.first ?? ""
        let payload = data[kind] as? JSONObject ?? [:]
        let title = nonEmpty(item["title"])

        switch kind {
        case "tab":
            guard let url = nonEmpty(payload["savedURL"]) else { return [] }
            return [.tab(title: title ?? nonEmpty(payload["savedTitle"]) ?? url, url: url)]
        case "list":
            return [.folder(title: title ?? "Untitled folder", children: children(of: id))]
        case "easel":
            return [.easel(title: title ?? nonEmpty(payload["title"]) ?? "Untitled easel")]
        case "arcDocument":
            return [.note(title: title ?? "Untitled note", id: nonEmpty(payload["arcDocumentID"]))]
        default:
            // Split views, tab groups and anything newer: keep the tabs they hold.
            let kids = children(of: id)
            if kids.isEmpty, let url = findURL(payload) { return [.tab(title: title ?? url, url: url)] }
            return kids
        }
    }

    /// Tabs that no space or favorites row reaches, so nothing is silently dropped.
    func unvisitedTabs() -> [SidebarNode] {
        let leftovers = items.filter { id, item in
            !visited.contains(id) && (item["data"] as? JSONObject)?["tab"] != nil
        }
        return leftovers
            .sorted { (($0.value["createdAt"] as? Double) ?? 0) < (($1.value["createdAt"] as? Double) ?? 0) }
            .flatMap { convert($0.key, $0.value) }
    }
}

private func spaceContainers(_ space: JSONObject) -> (pinned: String?, unpinned: String?) {
    var pinned: String?, unpinned: String?
    for field in ["containerIDs", "newContainerIDs"] {
        for (key, value) in alternatingPairs(space[field]) {
            guard let id = value as? String, let name = keyName(key) else { continue }
            if name == "pinned", pinned == nil { pinned = id }
            if name == "unpinned", unpinned == nil { unpinned = id }
        }
    }
    return (pinned, unpinned)
}

/// `{"default": true}` or `{"custom": {"_0": {"directoryBasename": "Profile 1"}}}`.
private func profileDir(_ any: Any?) -> String {
    guard let dict = any as? JSONObject,
          let custom = dict["custom"] as? JSONObject,
          let inner = custom["_0"] as? JSONObject,
          let dir = nonEmpty(inner["directoryBasename"]) else { return "Default" }
    return dir
}

// MARK: - Archive, profiles, bookmarks

private func loadArchive(_ root: URL, spaceTitles: [String: String]) -> [ArchivedTab] {
    guard let json = loadJSON(root.appendingPathComponent("StorableArchiveItems.json")) as? JSONObject else { return [] }
    var tabs: [ArchivedTab] = []
    for entry in objects(json["items"]) {
        guard let item = entry["sidebarItem"] as? JSONObject else { continue }
        let data = item["data"] as? JSONObject ?? [:]
        let tab = data["tab"] as? JSONObject
        guard let url = nonEmpty(tab?["savedURL"]) ?? findURL(data) else { continue }
        let spaceID = ((entry["source"] as? JSONObject)?["space"] as? JSONObject)?["_0"] as? String
        tabs.append(ArchivedTab(
            date: Date(timeIntervalSinceReferenceDate: (entry["archivedAt"] as? Double) ?? 0),
            space: spaceID.flatMap { spaceTitles[$0] },
            title: nonEmpty(item["title"]) ?? nonEmpty(tab?["savedTitle"]) ?? url,
            url: url
        ))
    }
    return tabs.sorted { $0.date > $1.date }
}

private func loadProfiles(_ root: URL) -> [ArcProfile] {
    let userData = root.appendingPathComponent("User Data", isDirectory: true)
    var names: [String: String] = [:]
    if let state = loadJSON(userData.appendingPathComponent("Local State")) as? JSONObject,
       let cache = (state["profile"] as? JSONObject)?["info_cache"] as? JSONObject {
        for (dir, info) in cache { names[dir] = nonEmpty((info as? JSONObject)?["name"]) ?? dir }
    }
    var dirs = Set(names.keys)
    for dir in (try? FileManager.default.contentsOfDirectory(atPath: userData.path)) ?? []
    where dir == "Default" || dir.hasPrefix("Profile ") {
        dirs.insert(dir)
    }
    var isDir: ObjCBool = false
    return dirs
        .filter { FileManager.default.fileExists(atPath: userData.appendingPathComponent($0).path, isDirectory: &isDir) && isDir.boolValue }
        .sorted { $0 == "Default" || ($1 != "Default" && $0.localizedStandardCompare($1) == .orderedAscending) }
        .map { ArcProfile(dir: $0, name: names[$0] ?? $0, url: userData.appendingPathComponent($0, isDirectory: true)) }
}

/// Arc is Chromium underneath, so imported bookmarks live in the usual `Bookmarks` file.
private func loadChromiumBookmarks(_ profile: ArcProfile) -> ProfileBookmarks? {
    guard let json = loadJSON(profile.url.appendingPathComponent("Bookmarks")) as? JSONObject,
          let roots = json["roots"] as? JSONObject else { return nil }
    func convert(_ node: JSONObject) -> SidebarNode? {
        let name = nonEmpty(node["name"])
        if node["type"] as? String == "url", let url = nonEmpty(node["url"]) {
            return .tab(title: name ?? url, url: url)
        }
        let children = objects(node["children"]).compactMap(convert)
        return children.tabCount > 0 ? .folder(title: name ?? "Folder", children: children) : nil
    }
    var nodes: [SidebarNode] = []
    for (key, label) in [("bookmark_bar", "Bookmarks bar"), ("other", "Other bookmarks"), ("synced", "Mobile bookmarks")] {
        guard let root = roots[key] as? JSONObject,
              case .folder(_, let children)? = convert(root) else { continue }
        nodes.append(.folder(title: label, children: children))
    }
    return nodes.isEmpty ? nil : ProfileBookmarks(profile: profile.dir, nodes: nodes)
}

// MARK: - JSON helpers

func loadJSON(_ url: URL) -> Any? {
    guard let data = try? Data(contentsOf: url) else { return nil }
    return try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
}

/// Arc writes many maps as flat arrays: key, value, key, value.
func alternatingPairs(_ any: Any?) -> [(key: Any, value: Any)] {
    guard let array = any as? [Any] else { return [] }
    return stride(from: 0, to: array.count - 1, by: 2).map { (array[$0], array[$0 + 1]) }
}

/// The objects in an array (skipping the id strings between them) or in a dictionary.
func objects(_ any: Any?) -> [JSONObject] {
    if let array = any as? [Any] { return array.compactMap { $0 as? JSONObject } }
    if let dict = any as? JSONObject { return dict.values.compactMap { $0 as? JSONObject } }
    return []
}

private func indexItems(_ any: Any?) -> [String: JSONObject] {
    var items: [String: JSONObject] = [:]
    for item in objects(any) {
        if let id = item["id"] as? String { items[id] = item }
    }
    return items
}

private func keyName(_ any: Any) -> String? {
    if let string = any as? String { return string }
    return (any as? JSONObject)?.keys.first
}

func nonEmpty(_ any: Any?) -> String? {
    guard let string = any as? String else { return nil }
    let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
}

private func findURL(_ any: Any?, depth: Int = 0) -> String? {
    guard depth < 6 else { return nil }
    if let dict = any as? JSONObject {
        for key in ["savedURL", "url", "URL"] {
            if let url = nonEmpty(dict[key]), url.contains(":") { return url }
        }
        for value in dict.values { if let url = findURL(value, depth: depth + 1) { return url } }
    } else if let array = any as? [Any] {
        for value in array { if let url = findURL(value, depth: depth + 1) { return url } }
    }
    return nil
}
