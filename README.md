# Sorta Arc

Arc stopped working on 22 December 2026, but your tabs, spaces and passwords are still on your Mac. Sorta Arc saves them as files you can import into any browser.

### [Download for Mac](https://github.com/Shimku/sorta-arc/releases/latest/download/Sorta-Arc.zip)

Free. Works offline. macOS 12 or later, Apple silicon or Intel.

By the way, I'm also building [Sorta](https://sorta.so), a spatial AI workspace, and the Sorta browser is coming soon. Check it out.

<img src="docs/app.png" width="500" alt="Sorta Arc window listing the spaces, tabs, archived tabs, passwords and history it found">

## How to use it

1. [Download](https://github.com/Shimku/sorta-arc/releases/latest/download/Sorta-Arc.zip) and double-click the zip to unzip it.
2. Double-click **Sorta Arc**. macOS asks if you want to open an app downloaded from the internet. Click Open.
3. Click **Save Everything** and pick a folder.
4. macOS asks for your password to use "Arc Safe Storage", which is the key Arc locked your passwords with. Type your Mac password and click Allow.
5. Open **Your Arc tabs.html**, or import **Bookmarks to import.html** and **Passwords.csv** into your new browser. Delete Passwords.csv afterwards, it isn't encrypted.

Keep Arc and its data folder until you're done, the app reads from it.

### Terminal version

Open Terminal, paste this and press Return. It saves everything to your Desktop, or to Downloads if your Desktop syncs to iCloud:

```sh
curl -fsSLo sorta-arc https://github.com/Shimku/sorta-arc/releases/latest/download/sorta-arc && chmod +x sorta-arc && ./sorta-arc
```

Options: `--out <folder>`, `--no-passwords`, `--no-history`, `--arc-dir <folder>` for an Arc folder restored from a backup. `--help` lists them.

## What you get

A folder called Arc Export with:

- **Your Arc tabs.html**: your spaces, pinned tabs, folders, open tabs, favorites and archived tabs on one page, with search.
- **Bookmarks to import.html**: the same tabs as bookmarks, one folder per space.
- **Archived tabs to import.html**: archived tabs, one folder per month.
- **Passwords.csv**: saved passwords in the format Chrome, Safari, Firefox, Edge, 1Password and Bitwarden import. One file per Arc profile.
- **History.csv**: pages you visited, with dates and visit counts.
- **Notes**: copies of Arc notes, if any are cached on your Mac.
- **Raw Arc files**: Arc's own data files, unchanged.
- **Read me.txt**: what each file is and how to import it.

<img src="docs/tabs-page.png" width="550" alt="The tabs page: favorites, then each space with its pinned folders and open tabs">

## Privacy

- It runs offline. There's no network code in it.
- It's signed and notarized by Apple.
- It reads copies of Arc's files and never changes the originals.
- Passwords are only unlocked after you approve the macOS Keychain prompt, and the CSV can only be read by your user account. You can untick passwords before saving.
- If the folder you pick syncs to iCloud, it warns you before putting the passwords file there.
- About 1,600 lines of Swift in [`Sources`](Sources), no dependencies.

## What it can't recover

- Note and easel contents. Arc kept those on its servers. You get their titles, plus any copies cached on your Mac.
- Passwords from another Mac. They only unlock with the Keychain of the Mac where Arc saved them.
- Windows. Arc for Windows stored its data differently, so it isn't supported yet.

## Build it yourself

You need the Xcode command line tools (`xcode-select --install`).

```sh
./scripts/test.sh     # tests against a made-up Arc folder
./scripts/build.sh    # builds the app and the sorta-arc command in build/release
```

To try it without Arc: `build/release/sorta-arc --arc-dir demo/Arc`.

## How Arc stored things

For anyone writing their own importer. On a Mac everything is in `~/Library/Application Support/Arc`.

- `StorableSidebar.json`: spaces, pinned and open tabs, folders and favorites. Look under `sidebar.containers`, in the entry that has `spaces`. `items` and `spaces` are flat lists that alternate an id string and an object. Each item has `childrenIds` and a `data` object whose only key gives its type: `tab` (with `savedURL` and `savedTitle`; a custom name is in the item's `title`), `list` (a folder), `splitView`, `easel`, `arcDocument` (a note) and others. A space's `containerIDs` alternates `"pinned"` or `"unpinned"` with the id of the item that holds those tabs. `topAppsContainerIDs` does the same for favorites, keyed by profile.
- `StorableArchiveItems.json`: archived tabs. `archivedAt` counts seconds from 1 January 2001.
- `User Data/<profile>/`: a normal Chromium profile, with `History`, `Bookmarks` and `Login Data`. Passwords are AES-128-CBC encrypted. The key comes from PBKDF2-SHA1 over the Keychain item "Arc Safe Storage", with the salt `saltysalt`, 1003 rounds and an IV of 16 spaces.

## License

MIT. Not affiliated with The Browser Company.
