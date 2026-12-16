# backlog buddy

A native project manager for macOS 15 and iPhone running iOS 18 or later. Both apps use SwiftUI and a shared Core Data model backed by SQLite. Projects work offline. Private iCloud sync is off by default.

## Moving from OpenBoard

The local Mac build from `./build.sh` uses the existing store under `~/Library/Application Support/OpenBoard/` when there is no backlog buddy store yet. Quit OpenBoard first and keep a backup. If both stores exist, the backlog buddy store takes precedence. The apps accept OpenBoard and OpenAgile JSON exports.

The Xcode and Mac App Store builds use App Sandbox. To move from an unsandboxed Mac build, export your board as JSON first, then import it once in the sandboxed app before enabling sync. Use the folder picker in Project Settings to grant access to local Git repositories. The Mac stores a read-only security-scoped bookmark locally. If access expires, use Choose Folder again and save the project.

The new bundle identifier gives the iPhone app separate local storage. Export from OpenBoard before removing it and import once into backlog buddy. The new iCloud container does not automatically receive data from the OpenBoard container. Sync starts off on each device.

## Build from source

Open `backlog buddy.xcodeproj` in Xcode with Swift 6.2 or later. Choose **backlog buddy Mac** or **backlog buddy iPhone** and select a destination. Both targets use `com.owlmedia.backlogbuddy`.

For local Mac development, `./build.sh` builds and installs the app in ~/Applications. Use `./build.sh --open` to launch, `--debug` for a debug build or `--dmg` for a local-only disk image. This path uses ad hoc signing by default and leaves the iCloud toggle unavailable. Use the Xcode schemes for iCloud. There are no external packages, generated bindings, agent tools or server processes.

## Configure private CloudKit sync

Both Xcode schemes include CloudKit in Debug and Release. Sync is off until the user opts in on a device. The scheme argument below initializes the development schema. Xcode handles provisioning at build time.

1. In Signing & Capabilities, select the same Apple Developer team for **backlog buddy Mac** and **backlog buddy iPhone**. Automatic signing is configured. Keep personal team settings out of source control. For command-line builds, pass `DEVELOPMENT_TEAM=YOUR_TEAM_ID` to xcodebuild.
2. Confirm both app identifiers are authorized for Push Notifications and CloudKit with **iCloud.com.owlmedia.backlogbuddy**. The app targets use separate macOS and iOS entitlements. iPhone enables the remote notification background mode.
3. For initial setup or a schema change, choose either scheme in Xcode. Open **Product → Scheme → Edit Scheme → Run → Arguments**. Check **-initializeCloudKitSchema** under Arguments Passed On Launch and run a signed Debug build. This opens a status screen with a temporary store and leaves the normal database closed. It writes to the development container. Run it once for the shared model.
4. After success, stop the app and uncheck the argument. Inspect the development schema in CloudKit Console and deploy it to production before distributing the app.
5. Launch normally on two devices using the same iCloud account and CloudKit environment. Enable **Settings → Data → Sync with iCloud** on Mac and **Settings → Sync with iCloud** on iPhone. Fully quit and reopen each app after changing the toggle. Until then, the previous setting remains active.

After opt-in, each board save queues changes for Core Data mirroring. Both apps refresh while open when imports arrive. Apple schedules network transfers, so edits may take time to reach other devices. Settings shows account availability, recent imports and exports in the current session, errors and stalls. If the mirrored store fails to load, backlog buddy retries locally and reports the fallback. Check local backups before switching accounts, enabling sync or replacing data. Deletions and replacement imports can propagate to the other device.

The synced model contains projects, lanes, tasks, labels, modules, legacy cycles, pins and history. Device settings, repository paths, backups and claim secrets stay out of CloudKit. An older experimental OpenBoardSnapshot cloud asset is left untouched. If an old build has changes stored only in that asset, export the current board from that build first. Avoid importing the same backup independently on multiple devices.

## Using the apps

On Mac, Home at the top of the sidebar (⌘0) shows what is overdue, due this week, in progress and up next across all projects. The project name at the top of the sidebar switches projects, as do ⌃1 to ⌃9 and ⌘P. Use the New Work Item button on any page or ⌘N to add a work item, ⌘K for search and commands, ⌘O to expand the selected item, and ⌘S to show or hide the sidebar. When the sidebar is hidden, use the button at the top left of Home or the project header to show it again. To link GitHub commits, install Xcode or Apple Command Line Tools, then use Project Settings → Choose Folder to select a local checkout with a GitHub origin.

On iPhone, Home shows Overdue, Due This Week, In Progress and Up Next across all projects, then your projects. New Task at the bottom of Home and of every project adds a task; choose its project in the form. Tap a project and use the title menu for Overview, Board, List, Modules, Labels and Archive. Swipe across lanes, drag cards, or long-press a card for moves, pins and archiving. Tap a lane title to edit it. The ellipsis menu includes project settings, creation and filtering. Existing tasks autosave after a pause. Use Save when creating a new item. Git references are readable on the phone. Link them on Mac.

## Data and tests

When a legacy database exists, the first launch reads it, including pending WAL data, into a temporary copy. It migrates schema versions through 12, verifies references, and publishes a new sibling `.coredata` directory only after successful conversion. The original database remains in place. Later launches use the managed stores without repeating the import. Local Mac builds store these files under `~/Library/Application Support/backlog buddy/`. Xcode and Mac App Store builds use the corresponding Application Support directory inside the app container. Board.sqlite contains board records and Device.sqlite holds local repository paths.

JSON exports still use version 10. Older exports remain importable. Both apps support daily local backups, import and export. Keep a separate export before upgrading.

Run `swift test` for the Swift core and Mac tests. Run `./build.sh` and `tools/snap.sh` for the Mac UI checks. Use `tools/snap-iphone.sh <simulator-UDID>` on a dedicated booted iPhone simulator. Test tooling uses temporary or in-memory stores. See [migration status](MIGRATION.md) for coverage and release checks.

[MIT license](LICENSE)
