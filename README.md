# Sorta Arc

Arc stopped working on 22 December 2026. Open it now and you just get a goodbye window, but your tabs, spaces and saved passwords are still on your Mac. Sorta Arc gets them out, into files any browser can import.

### **[Download for Mac](https://github.com/Shimku/sorta-arc/releases/latest/download/Sorta-Arc.zip)**

Free, works offline, nothing leaves your Mac. macOS 12 or later, Apple silicon or Intel.

Brought to you by [Sorta](https://sorta.so), a UX-first browser. Coming soon.

<img src="docs/app.png" width="500" alt="Sorta Arc window listing the spaces, tabs, archived tabs, passwords and history it found">

## How to use it

1. [Download](https://github.com/Shimku/sorta-arc/releases/latest/download/Sorta-Arc.zip) and double-click the zip to unzip it.
2. Double-click **Sorta Arc**.
   - If macOS says it can't check the app for malware, click **Done**, open **System Settings > Privacy & Security**, scroll down and click **Open Anyway**. (On macOS 14 or older: right-click the app, choose **Open**, then **Open**.)
3. Click **Save Everything** and pick where the folder should go.
4. macOS asks for your password to let the app use **"Arc Safe Storage"**. That's the key Arc locked your passwords with. Type your Mac password and click **Allow**.
5. Open **Your Arc tabs.html**, or import **Bookmarks to import.html** and **Passwords.csv** into your new browser. Then delete Passwords.csv: it isn't encrypted.

Don't delete Arc or its data folder until you're done. Sorta Arc reads from it.

### Or with one line in Terminal

Open Terminal (press Cmd+Space, type Terminal, press Return), paste this and press Return. It saves everything to your Desktop:

```sh
curl -fsSLo sorta-arc https://github.com/Shimku/sorta-arc/releases/latest/download/sorta-arc && chmod +x sorta-arc && ./sorta-arc
```

Options: `--out <folder>`, `--no-passwords`, `--no-history`, `--arc-dir <folder>` (for an Arc folder restored from a backup). `--help` lists them.

## What you get

A folder called **Arc Export** with:

- **Your Arc tabs.html**: every space, pinned tab, folder and open tab, your favorites and your archived tabs, on one page with a search box.
- **Bookmarks to import.html**: the same tabs as bookmarks, one folder per space, folders kept. Every browser imports this.
- **Archived tabs to import.html**: the tabs Arc archived, one folder per month.
- **Passwords.csv**: your saved passwords in the format Chrome, Safari, Firefox, Edge, 1Password and Bitwarden import. One file per Arc profile.
- **History.csv**: every page you visited, with dates and visit counts.
- **Notes**: any copies of Arc notes still cached on your Mac.
- **Raw Arc files**: Arc's own data files, untouched, in case another tool wants them later.
- **Read me.txt**: what each file is and how to import it.

<img src="docs/tabs-page.png" width="550" alt="The tabs page: favorites, then each space with its pinned folders and open tabs">

## Is it safe?

- **It runs entirely on your Mac.** There's no network code in it. The export is plain files in a folder you choose.
- **It never changes Arc's files.** It reads copies of them.
- **You decide about passwords.** They're unlocked only after you approve macOS's Keychain prompt, and written to a file only your user account can read. You can untick passwords before saving.
- **It's small enough to read.** About 1,600 lines of Swift in [`Sources`](Sources), no dependencies. You can [build it yourself](#build-it-yourself).

## What it can't get back

- **Note and easel contents.** Arc kept them on its servers, which are gone. Their titles show on the tabs page, and any copies cached on your Mac go in the Notes folder.
- **Passwords from another Mac.** They only unlock with the Keychain of the Mac where Arc saved them. Run Sorta Arc on that Mac.
- **Windows.** Not yet: Arc for Windows stored its data differently.

## Why "Sorta"

I'm building a browser called [Sorta](https://sorta.so). It's UX-first, and it's coming soon. If Arc was your browser, it's a good one to try next. Check it out at [sorta.so](https://sorta.so).

## Build it yourself

You need the Xcode command line tools (`xcode-select --install`).

```sh
./scripts/test.sh     # tests against a made-up Arc folder
./scripts/build.sh    # builds the app and the sorta-arc command in build/release
```

To try it without Arc, point it at the demo data: `build/release/sorta-arc --arc-dir demo/Arc`.

## How Arc stored things

For anyone writing their own importer. On a Mac everything is in `~/Library/Application Support/Arc`.

- `StorableSidebar.json`: spaces, pinned and open tabs, folders and favorites. Look under `sidebar.containers`, in the entry that has `spaces`. `items` and `spaces` are flat lists that alternate an id string and an object. Each item has `childrenIds` and a `data` object whose only key gives its type: `tab` (with `savedURL` and `savedTitle`; a custom name is in the item's `title`), `list` (a folder), `splitView`, `easel`, `arcDocument` (a note) and others. A space's `containerIDs` alternates `"pinned"` or `"unpinned"` with the id of the item that holds those tabs. `topAppsContainerIDs` does the same for favorites, keyed by profile.
- `StorableArchiveItems.json`: archived tabs. `archivedAt` counts seconds from 1 January 2001.
- `User Data/<profile>/`: a normal Chromium profile, with `History`, `Bookmarks` and `Login Data`. Passwords are AES-128-CBC encrypted. The key comes from PBKDF2-SHA1 over the Keychain item "Arc Safe Storage", with the salt `saltysalt`, 1003 rounds and an IV of 16 spaces.

## License

MIT. Not affiliated with The Browser Company. "Arc" is their name for their browser.
