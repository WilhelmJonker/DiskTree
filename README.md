<img src="Icon/icon.png" width="128" alt="DiskTree icon: a tree whose leaves are a disk-usage ring">

# DiskTree

A small native Mac app that shows which folders are using your disk space.

DiskTree scans the whole disk when it opens and shows the result as an expandable tree, largest folders first. It is written in Swift and SwiftUI and has no dependencies.

<img src="docs/disk-usage.png" width="820" alt="The Disk Usage tab: folders sorted by size, each with a size bar, percentage, size and trash button">

## Features

- Shows each item's size on disk and its share of the parent folder
- Scans in parallel: 3.2 million files took about 25 seconds on a 10-core Apple silicon Mac
- Moves files and folders to the Trash, after asking you to confirm
- Scans a single folder if you pick one (⌘O) or drop it on the window
- Shows items in Finder and copies their paths from the right-click menu

## Install

You need macOS 14 or later and Apple's Command Line Tools with Swift 6 (`xcode-select --install`). There is no prebuilt download, so build it from source. In the project folder, run:

```sh
./build.sh
open build/DiskTree.app
```

To keep the app, move `build/DiskTree.app` to your Applications folder.

### Full Disk Access

macOS blocks apps from reading some folders, such as Mail data. DiskTree tells you how many items it could not read. To include them, allow DiskTree in **System Settings > Privacy & Security > Full Disk Access**, then reopen it. You may need to do this again after rebuilding, because the build is not signed with a developer certificate.

## Deleting files

Deleted items go to the Trash, so you can put them back. The space is freed only when you empty the Trash.

DiskTree does not offer to delete system folders, top-level folders such as `/Applications`, or anyone's home folder. It does allow deleting most other things, including individual folders inside `~/Library` that may hold app data, so check the path before you confirm.

## How sizes are measured

- Sizes are space used on disk, as reported by `du`, not the length of the files.
- A file with several hard links is counted once.
- Copies that share storage on APFS (clones) are each counted in full, so deleting one may free less than its listed size.
- Other disks, network drives and cloud folders that have not been downloaded are skipped.
- Files under 1 MB are grouped into one row per folder to save memory.
- The total for the whole disk is lower than the used space macOS reports, because snapshots and hidden system volumes are not included.

## Command line

The app's executable can also start on a specific folder, or print sizes in bytes without opening a window:

```sh
build/DiskTree.app/Contents/MacOS/DiskTree -folder ~/Downloads
build/DiskTree.app/Contents/MacOS/DiskTree --print ~/Downloads
```

## Project layout

| Path | Contents |
| --- | --- |
| `Sources/DiskTree/Scanner.swift` | Parallel disk scanner and the size tree |
| `Sources/DiskTree/ScanModel.swift` | App state: scanning, cancelling, deleting |
| `Sources/DiskTree/ContentView.swift` | The disk usage page |
| `Sources/DiskTree/CreditsView.swift` | The tabs and the Credits page |
| `Sources/DiskTree/Trash.swift` | Rules for what can be deleted |
| `Sources/DiskTree/DiskTreeApp.swift` | App entry point and command line options |
| `Icon/` | The icon and the script that draws it |
| `docs/` | Screenshots for this page |
| `build.sh` | Builds the app |

`Package.swift` is there so editors understand the project. `build.sh` does not use it.

## Author

Created by Wilhelm Jonker, [www.wilhelmjonker.com](https://www.wilhelmjonker.com).

<img src="docs/credits.png" width="500" alt="The Credits tab: the DiskTree icon, version, author and license">

## License

[MIT](LICENSE), © 2026 Wilhelm Jonker
