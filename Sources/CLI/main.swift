import Foundation

let usage = """
    \(appName) \(appVersion): save your Arc tabs, spaces and passwords.

    Usage: sorta-arc [options]

      --out <folder>     Where to put the "Arc Export" folder (default: Desktop,
                         or Downloads if your Desktop syncs to iCloud)
      --arc-dir <folder> Arc's data folder (default: ~/Library/Application Support/Arc)
      --no-passwords     Don't export saved passwords
      --no-history       Don't export browsing history
      --no-open          Don't show the result in Finder
      --help             Show this

    """

func tilde(_ url: URL) -> String { (url.path as NSString).abbreviatingWithTildeInPath }

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("Error: \(message)\n".utf8))
    exit(1)
}

var arguments = Array(CommandLine.arguments.dropFirst())
var options = ExportOptions()
var root = ArcLibrary.defaultRoot
var parent: URL?
var reveal = true

while !arguments.isEmpty {
    let arg = arguments.removeFirst()
    func path() -> URL {
        guard !arguments.isEmpty else { fail("\(arg) needs a folder") }
        return URL(fileURLWithPath: (arguments.removeFirst() as NSString).expandingTildeInPath, isDirectory: true)
    }
    switch arg {
    case "--help", "-h": print(usage, terminator: ""); exit(0)
    case "--version": print(appVersion); exit(0)
    case "--out": parent = path()
    case "--arc-dir": root = path()
    case "--no-passwords": options.passwords = false
    case "--no-history": options.history = false
    case "--no-open": reveal = false
    default: fail("unknown option \(arg). Try --help.")
    }
}

print("\(appName) \(appVersion)")
print("Reading \(tilde(root))\n")

let scan: ScanResult
do { scan = try Exporter.scan(root) } catch { fail(error.localizedDescription) }

print("Found:")
for line in scan.summaryLines { print("  \(line)") }

let withPasswords = options.passwords && scan.totalPasswords > 0
let destination: URL
if let chosen = parent {
    destination = chosen
    if withPasswords && Exporter.syncsToICloud(chosen) {
        print("\nNote: \(tilde(chosen)) syncs to iCloud, so iCloud will get a copy of the passwords file. Use --no-passwords or another --out folder to avoid that.")
    }
} else {
    destination = Exporter.defaultFolder(keepingPasswordsOffICloud: withPasswords)
    if !destination.path.hasSuffix("/Desktop") {
        print("\nYour Desktop syncs to iCloud, so this goes in \(tilde(destination)) to keep the passwords file off iCloud.")
    }
}

if withPasswords {
    print("\nmacOS will now ask for your Mac password so Arc's saved passwords can be unlocked.")
    print("Type it and click Allow (not Always Allow).")
}

do {
    let result = try Exporter.export(scan, into: destination, options: options)
    print("\nSaved to \(tilde(result.folder)):")
    for file in result.files { print("  \(file.name)") }
    for warning in result.warnings { print("\nNote: \(warning)") }
    if result.savedPasswords > 0 {
        print("\nThe passwords file is not encrypted. Import it into your new browser or password manager, then delete it.")
    }
    print("\nStart with \"Your Arc tabs.html\" and \"Read me.txt\".")
    if reveal {
        let open = Process()
        open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        open.arguments = ["-R", result.pageURL.path]
        try? open.run()
    }
} catch {
    fail(error.localizedDescription)
}
