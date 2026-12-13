# Apple migration plan

Keep the macOS views and use their existing BacklogBuddyCore interface as the contract. Target macOS 15 and iOS 18. Use Swift, Core Data and system SQLite on both platforms. Run every data check with an in-memory or temporary store. Never run migration tests on user data.

## Work packages and exit checks

1. **Baseline**. Inventory the existing screens, snapshot checks, schema 1–12, export versions 1–10 and command surface. Preserve the bundle identifier and the previous app's data path.
2. **Storage**. Replace UniFFI with Swift value types and a transactional store. Exercise migrations, invalid files, rollback, simultaneous writers, JSON round trips, project exports and backups.
3. **Rules**. Test project keys, task numbering, lanes, ordering, labels, modules, legacy cycles, pins, completion, archive, undoable edits, history folding, ranked search and Git metadata. Keep repository paths and claim secrets local.
4. **Mac**. Build without Cargo. Check each row below with temporary data, the shortcut runner and light and dark screenshots. The command and MCP server were removed by request.
5. **iPhone**. Add an iPhone app target using the shared core. Adapt the sidebar to navigation, inspectors to sheets and pointer interactions to touch. Verify persistence across launches and both appearances in Simulator.
6. **Sync**. Use a private CloudKit database. Test initial merge, offline edits, concurrent writes, deletes, retries, account changes and disabled sync. Verify signed builds on two devices with a test account before release.
7. **Cleanup**. Remove superseded code, platform builds, site, obsolete workflows and docs. Verify a clean Swift build, tests and distribution settings.

## Verification record

The Swift package passed 38 XCTest cases, including 15 core tests. The Mac release app and both Xcode schemes built. The iOS device release compiled with signing disabled. The Mac runner produced 113 captures with no failures. The iPhone screen checks used a debug build with a seeded in-memory store on an iPhone 17 Pro simulator running iOS 26.4.

A visual check covers the rendered screen. Only workflows explicitly marked exercised were driven by the Mac runner or tests. The phone still needs end-to-end interaction checks.

| Workflow | Mac | iPhone |
|---|---|---|
| Home, recent and due work, project navigation | Visual and navigation checks | Visual check |
| New project, settings, theme, icons, order, archive and restore | Creation, theme and restore exercised | Project settings visual check |
| Overview, notes and progress | Visual check | Visual check |
| Board and list, filters, lane management and moves | Filters captured, moves exercised, all measured drop gaps zero | Board and list visual checks, touch moves need device testing |
| Create, inspect, expand, edit, autosave and history | Creation, editing and history exercised | Task editor visual check, atomic save tested in core |
| Markdown, checklists, links and code | Live Preview and long notes exercised | Separate editor and preview with checklists, no desktop syntax highlighting |
| Labels, modules, assignments and pins | Visual and seeded data checks | Labels and modules visual checks |
| Search and actions | Shortcuts, palette and search exercised | Search uses shared ranking, touch menus replace desktop commands |
| Archive, restore and permanent deletion | Archive and restore exercised | Archive visual check, destructive flows need interaction tests |
| Git references | Local lookup and exact timestamp tested | Read-only commit metadata |
| Settings, import, export and backups | Settings exercised, JSON round trips tested | Settings visual check, file pickers need interaction tests |
| Private CloudKit | Local migration and reconciliation tested, signed exchange pending | Same shared code, signed exchange pending |

## Release checks still required

- Sign both targets for the same Apple Developer team and provision the shared private container. No matching local provisioning profile was available during implementation.
- Use two devices with an isolated test account. Verify sync stays off until enabled, then check first upload, download, simultaneous offline changes, a deletion, an account switch and retry after connectivity returns. Test disable and re-enable. Deploy the schema before production distribution.
- Verify phone gestures, autosave across interruptions, backups, file pickers, restoration after restart and accessibility with device testing. Compare the Mac app with a copy of a representative production database before rollout.
- Initialize the development schema using the disabled-by-default Debug argument `-initializeCloudKitSchema`. Verify private Core Data mirroring and push delivery on signed devices. Check the account status and last import and export times. The app must restart for a sync preference change to take effect.
- The legacy migration was tested with version 1 and live WAL version 12 fixtures, including archive, pins, history, task numbers, cycles and offline Git paths. The original database remains untouched. Older experimental whole-board cloud assets are outside this local migration.
