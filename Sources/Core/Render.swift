import Foundation

enum Render {
    // MARK: - Helpers

    static func escape(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count)
        for char in text {
            switch char {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&#39;"
            default: out.append(char)
            }
        }
        return out
    }

    /// Bookmarklets stay in the bookmarks file but aren't clickable in the page.
    static func isSafeLink(_ url: String) -> Bool {
        let lower = url.lowercased()
        return !(lower.hasPrefix("javascript:") || lower.hasPrefix("data:") || lower.hasPrefix("vbscript:"))
    }

    static func host(_ url: String) -> String {
        guard let host = URL(string: url)?.host else { return "" }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    private static let numberFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "en_US")
        return f
    }()

    static func number(_ n: Int) -> String { numberFormatter.string(from: NSNumber(value: n)) ?? String(n) }

    static func count(_ n: Int, _ one: String, _ many: String) -> String { "\(number(n)) \(n == 1 ? one : many)" }

    static func dateFormatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = format
        return f
    }

    static let longDate = dateFormatter("d MMMM yyyy")
    static let month = dateFormatter("MMMM yyyy")
    static let shortDate = dateFormatter("d MMM, HH:mm")
    static let isoDate = dateFormatter("yyyy-MM-dd HH:mm:ss")
    static let fileDate = dateFormatter("yyyy-MM-dd")

    // MARK: - Bookmarks file (Netscape format, imported by every browser)

    static func bookmarksFile(_ nodes: [SidebarNode]) -> String {
        var out = """
            <!DOCTYPE NETSCAPE-Bookmark-file-1>
            <!-- This is an automatically generated file. -->
            <META HTTP-EQUIV="Content-Type" CONTENT="text/html; charset=UTF-8">
            <TITLE>Bookmarks</TITLE>
            <H1>Bookmarks</H1>
            <DL><p>

            """
        bookmarkNodes(nodes, indent: "    ", into: &out)
        out += "</DL><p>\n"
        return out
    }

    private static func bookmarkNodes(_ nodes: [SidebarNode], indent: String, into out: inout String) {
        for node in nodes {
            switch node {
            case .tab(let title, let url):
                out += "\(indent)<DT><A HREF=\"\(escape(url))\">\(escape(title))</A>\n"
            case .folder(let title, let children) where children.tabCount > 0:
                out += "\(indent)<DT><H3>\(escape(title))</H3>\n\(indent)<DL><p>\n"
                bookmarkNodes(children, indent: indent + "    ", into: &out)
                out += "\(indent)</DL><p>\n"
            default:
                break
            }
        }
    }

    /// Spaces, favorites and the rest, as one "Arc" folder.
    static func mainBookmarks(_ library: ArcLibrary) -> String {
        var arc: [SidebarNode] = []
        let several = library.hasSeveralProfiles
        for fav in library.favorites {
            arc.append(.folder(title: several ? "Favorites (\(library.label(forProfile: fav.profile)))" : "Favorites", children: fav.nodes))
        }
        for space in library.spaces {
            arc.append(.folder(title: space.title, children: [
                .folder(title: "Pinned", children: space.pinned),
                .folder(title: "Open tabs (Today)", children: space.today),
            ]))
        }
        if library.otherTabs.tabCount > 0 {
            arc.append(.folder(title: "Other tabs", children: library.otherTabs))
        }
        for set in library.bookmarks {
            arc.append(.folder(title: several ? "Bookmarks (\(library.label(forProfile: set.profile)))" : "Bookmarks", children: set.nodes))
        }
        return bookmarksFile([.folder(title: "Arc", children: arc)])
    }

    static func archivedBookmarks(_ library: ArcLibrary) -> String {
        var months: [SidebarNode] = []
        for (title, tabs) in archiveByMonth(library.archived) {
            months.append(.folder(title: title, children: tabs.map { .tab(title: $0.title, url: $0.url) }))
        }
        return bookmarksFile([.folder(title: "Arc archived tabs", children: months)])
    }

    static func archiveByMonth(_ tabs: [ArchivedTab]) -> [(String, [ArchivedTab])] {
        var groups: [(String, [ArchivedTab])] = []
        for tab in tabs {
            let key = month.string(from: tab.date)
            if groups.last?.0 == key { groups[groups.count - 1].1.append(tab) } else { groups.append((key, [tab])) }
        }
        return groups
    }

    // MARK: - CSV

    static func csv(_ rows: [[String]]) -> String {
        rows.map { row in
            row.map { field in
                field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" })
                    ? "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
                    : field
            }.joined(separator: ",")
        }.joined(separator: "\r\n") + "\r\n"
    }

    /// The column layout Chrome exports, which browsers and password managers import.
    static func passwordsCSV(_ logins: [SavedLogin]) -> String {
        csv([["name", "url", "username", "password", "note"]] + logins.map {
            [host($0.url).isEmpty ? $0.url : host($0.url), $0.url, $0.username, $0.password, $0.note]
        })
    }

    static func historyCSV(_ entries: [HistoryEntry]) -> String {
        csv([["last_visited", "title", "url", "visit_count"]] + entries.map {
            [$0.date.map { isoDate.string(from: $0) } ?? "", $0.title, $0.url, String($0.visits)]
        })
    }

    // MARK: - The page people open

    static func page(_ library: ArcLibrary, saved: Date) -> String {
        let several = library.hasSeveralProfiles
        var body = ""
        var nav: [(String, String)] = []

        if library.favoritesCount > 0 {
            nav.append(("favorites", "Favorites"))
            body += "<section id=\"favorites\"><h2>Favorites</h2>\n"
            for fav in library.favorites {
                if several { body += "<h3>\(escape(library.label(forProfile: fav.profile)))</h3>\n" }
                body += list(fav.nodes)
            }
            body += "</section>\n"
        }

        for (index, space) in library.spaces.enumerated() {
            let id = "space-\(index + 1)"
            nav.append((id, space.title))
            var meta = [count(space.pinned.tabCount, "pinned tab", "pinned tabs"), count(space.today.tabCount, "open tab", "open tabs")]
            if several { meta.append("profile: \(library.profiles.first { $0.dir == space.profile }?.name ?? space.profile)") }
            body += "<section id=\"\(id)\"><h2>\(escape(space.title))</h2>\n<p class=\"meta\">\(escape(meta.joined(separator: ", ")))</p>\n"
            if !space.pinned.isEmpty { body += "<h3>Pinned</h3>\n" + list(space.pinned) }
            if !space.today.isEmpty { body += "<h3>Open tabs (Today)</h3>\n" + list(space.today) }
            body += "</section>\n"
        }

        if library.otherTabs.tabCount > 0 {
            nav.append(("other", "Other tabs"))
            body += "<section id=\"other\"><h2>Other tabs</h2>\n<p class=\"meta\">Tabs Arc still had that weren't in any space.</p>\n" + list(library.otherTabs) + "</section>\n"
        }

        let (notes, easels) = library.notesAndEasels
        if notes + easels > 0 {
            body += "<p class=\"meta notes\">Notes and easels are listed where they sat in your sidebar. Arc kept their contents online, so only copies found on this Mac are saved, in the Notes folder.</p>\n"
        }

        if !library.archived.isEmpty {
            nav.append(("archived", "Archived"))
            body += "<section id=\"archived\"><h2>Archived tabs</h2>\n<p class=\"meta\">\(count(library.archived.count, "tab", "tabs")) Arc archived, newest first.</p>\n"
            for (title, tabs) in archiveByMonth(library.archived) {
                body += "<details><summary>\(escape(title)) <span class=\"c\">\(number(tabs.count))</span></summary>\n<ul>\n"
                for tab in tabs {
                    let space = several || library.spaces.count > 1 ? (tab.space.map { escape($0) } ?? "") : ""
                    body += "<li class=\"t\"><span class=\"d\">\(escape(shortDate.string(from: tab.date)))</span>\(link(tab.title, tab.url, extra: space))</li>\n"
                }
                body += "</ul></details>\n"
            }
            body += "</section>\n"
        }

        if library.bookmarksCount > 0 {
            nav.append(("bookmarks", "Bookmarks"))
            body += "<section id=\"bookmarks\"><h2>Bookmarks</h2>\n<p class=\"meta\">Bookmarks Arc kept, usually imported from another browser.</p>\n"
            for set in library.bookmarks {
                if several { body += "<h3>\(escape(library.label(forProfile: set.profile)))</h3>\n" }
                body += list(set.nodes)
            }
            body += "</section>\n"
        }

        let navHTML = nav.map { "<a href=\"#\($0.0)\">\(escape($0.1))</a>" }.joined(separator: "\n")
        let summary = [
            count(library.spaces.count, "space", "spaces"),
            count(library.tabCount, "tab", "tabs"),
            library.archived.isEmpty ? nil : count(library.archived.count, "archived tab", "archived tabs"),
        ].compactMap { $0 }.joined(separator: ", ")

        return """
            <!doctype html>
            <html lang="en">
            <head>
            <meta charset="utf-8">
            <meta name="viewport" content="width=device-width, initial-scale=1">
            <title>Your Arc tabs</title>
            <style>
            :root { color-scheme: light dark; --fg: #1d1d1f; --muted: #6e6e73; --line: #e3e3e8; --bg: #fff; --link: #0a58ca; }
            @media (prefers-color-scheme: dark) { :root { --fg: #f2f2f7; --muted: #9a9aa0; --line: #3a3a3c; --bg: #1c1c1e; --link: #8ab4f8; } }
            * { box-sizing: border-box; }
            [hidden] { display: none !important; }
            body { margin: 0; background: var(--bg); color: var(--fg); font: 15px/1.45 -apple-system, BlinkMacSystemFont, "Segoe UI", Helvetica, Arial, sans-serif; }
            main { max-width: 880px; margin: 0 auto; padding: 40px 24px 96px; }
            h1 { font-size: 30px; margin: 0 0 4px; letter-spacing: -0.01em; }
            h2 { font-size: 21px; margin: 44px 0 2px; padding-top: 20px; border-top: 1px solid var(--line); }
            h3 { font-size: 12px; font-weight: 600; text-transform: uppercase; letter-spacing: 0.06em; color: var(--muted); margin: 22px 0 6px; }
            .meta { color: var(--muted); margin: 0; }
            .notes { margin-top: 32px; }
            .bar + section h2 { border-top: 0; padding-top: 0; margin-top: 32px; }
            .bar { position: sticky; top: 0; z-index: 1; background: var(--bg); padding: 14px 0 10px; border-bottom: 1px solid var(--line); margin-top: 20px; }
            input[type=search] { width: 100%; font: inherit; padding: 9px 12px; border: 1px solid var(--line); border-radius: 8px; background: transparent; color: inherit; outline-offset: 1px; }
            nav { display: flex; flex-wrap: wrap; gap: 4px 16px; margin-top: 10px; font-size: 14px; }
            nav a { color: var(--muted); text-decoration: none; }
            nav a:hover { color: var(--fg); }
            ul { list-style: none; margin: 0; padding: 0; }
            ul ul { margin: 2px 0 4px 7px; padding-left: 14px; border-left: 1px solid var(--line); }
            li.t { display: flex; align-items: baseline; gap: 10px; padding: 3px 0; min-width: 0; }
            li.t a { color: var(--link); text-decoration: none; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; min-width: 0; }
            li.t a:hover { text-decoration: underline; }
            .h, .d, .k { color: var(--muted); font-size: 12.5px; white-space: nowrap; flex: none; }
            .d { width: 92px; font-variant-numeric: tabular-nums; }
            .x { color: var(--fg); overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
            summary { cursor: pointer; padding: 4px 0; font-weight: 600; }
            summary .c { color: var(--muted); font-weight: 400; margin-left: 4px; }
            details details { margin-left: 0; }
            footer { margin-top: 56px; color: var(--muted); font-size: 13px; }
            #none { display: none; color: var(--muted); margin-top: 28px; }
            </style>
            </head>
            <body>
            <main>
            <h1>Your Arc tabs</h1>
            <p class="meta">\(escape(summary)). Saved \(escape(longDate.string(from: saved))).</p>
            <div class="bar">
            <input id="q" type="search" placeholder="Search titles and addresses" autocomplete="off" autofocus>
            <nav>
            \(navHTML)
            </nav>
            </div>
            \(body)<p id="none">No tabs match.</p>
            <footer>Saved by \(appName) \(appVersion). This page is a file on your computer: opening it sends nothing anywhere.</footer>
            </main>
            <script>
            (() => {
              const q = document.getElementById('q');
              const tabs = [...document.querySelectorAll('li.t')];
              const text = new Map(tabs.map(li => {
                const a = li.querySelector('a');
                return [li, (li.textContent + ' ' + (a ? a.getAttribute('href') : '')).toLowerCase()];
              }));
              const folders = [...document.querySelectorAll('li.f')].reverse();
              const details = [...document.querySelectorAll('details')];
              details.forEach(d => d.dataset.open = d.open ? '1' : '');
              const sections = [...document.querySelectorAll('section')];
              const lists = [...document.querySelectorAll('section h3')];
              q.addEventListener('input', () => {
                const words = q.value.trim().toLowerCase().split(/\\s+/).filter(Boolean);
                tabs.forEach(li => { li.hidden = words.length > 0 && !words.every(w => text.get(li).includes(w)); });
                folders.forEach(f => { f.hidden = words.length > 0 && !f.querySelector('li.t:not([hidden])'); });
                details.forEach(d => { d.open = words.length ? !!d.querySelector('li.t:not([hidden])') : d.dataset.open === '1'; });
                lists.forEach(h => { const ul = h.nextElementSibling; h.hidden = words.length > 0 && !!ul && !ul.querySelector('li.t:not([hidden])'); });
                let any = false;
                sections.forEach(s => { const show = !words.length || !!s.querySelector('li.t:not([hidden])'); s.hidden = !show; any = any || show; });
                document.getElementById('none').style.display = any ? 'none' : 'block';
              });
            })();
            </script>
            </body>
            </html>

            """
    }

    private static func link(_ title: String, _ url: String, extra: String = "") -> String {
        let host = escape(Render.host(url))
        guard isSafeLink(url) else {
            return "<span class=\"x\">\(escape(title))</span><span class=\"h\">bookmarklet</span>"
        }
        return "<a href=\"\(escape(url))\" target=\"_blank\" rel=\"noreferrer\">\(escape(title))</a><span class=\"h\">\(host)</span>" + (extra.isEmpty ? "" : "<span class=\"h\">\(extra)</span>")
    }

    private static func list(_ nodes: [SidebarNode]) -> String {
        var out = "<ul>\n"
        for node in nodes {
            switch node {
            case .tab(let title, let url):
                out += "<li class=\"t\">\(link(title, url))</li>\n"
            case .folder(let title, let children):
                out += "<li class=\"f\"><details open><summary>\(escape(title)) <span class=\"c\">\(number(children.tabCount))</span></summary>\n\(list(children))</details></li>\n"
            case .note(let title, _):
                out += "<li class=\"t\"><span class=\"k\">Note</span><span class=\"x\">\(escape(title))</span></li>\n"
            case .easel(let title):
                out += "<li class=\"t\"><span class=\"k\">Easel</span><span class=\"x\">\(escape(title))</span></li>\n"
            }
        }
        return out + "</ul>\n"
    }

    // MARK: - Read me

    static func readMe(saved: Date, files: [(name: String, about: String)], warnings: [String]) -> String {
        var out = """
            Your Arc export, saved \(longDate.string(from: saved))

            Made by \(appName) \(appVersion), \(appURL)
            Everything was read from this Mac and written to this folder. Nothing was uploaded.


            WHAT'S HERE


            """
        for file in files {
            out += file.name + "\n" + wrap(file.about, indent: "    ") + "\n\n"
        }
        if !warnings.isEmpty {
            out += "\nNOTES FROM THIS EXPORT\n\n"
            for warning in warnings { out += wrap(warning, indent: "    ") + "\n\n" }
        }
        out += """

            MOVING TO ANOTHER BROWSER

            Bookmarks: import "Bookmarks to import.html".
                Chrome: three-dot menu > Bookmarks and lists > Import bookmarks and settings > Bookmarks HTML file.
                Safari: File > Import From > Bookmarks HTML File.
                Firefox: Bookmarks > Manage Bookmarks > Import and Backup > Import Bookmarks from HTML.
                Edge: Settings > Profiles > Import browser data > Favorites or bookmarks HTML file.
                Others (Brave, Vivaldi, Opera, Zen, Dia): look for "Import bookmarks" in settings.

            """
        if files.contains(where: { $0.name.hasPrefix("Passwords") }) {
            out += """

                Passwords: import the Passwords CSV file.
                    Apple Passwords app: File > Import Passwords.
                    Chrome: Google Password Manager > Settings > Import passwords.
                    Firefox: about:logins > three-dot menu > Import from a File.
                    Edge: Settings > Passwords > three-dot menu > Import passwords.
                    1Password, Bitwarden and others: choose their "Chrome (CSV)" import.

                The passwords file is not encrypted. Once they're imported, delete it and empty the Trash.

                """
        }
        return out
    }

    private static func wrap(_ text: String, indent: String, width: Int = 76) -> String {
        var lines: [String] = []
        var line = ""
        for word in text.split(separator: " ") {
            if !line.isEmpty, line.count + word.count + 1 > width - indent.count {
                lines.append(indent + line)
                line = ""
            }
            line += (line.isEmpty ? "" : " ") + word
        }
        if !line.isEmpty { lines.append(indent + line) }
        return lines.joined(separator: "\n")
    }
}
