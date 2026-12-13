<!--
Thanks for helping! Please read CONTRIBUTING.md first.

Title: start with the part of backlog buddy this changes, then a colon. It becomes a changelog line.
  Core: · Mac: · iPhone: · Docs: · Build:
  Example: "Mac: Add due-date reminders"
If it seems to need two prefixes, it probably should be two pull requests.
-->

## What and why

<!-- A sentence or two: what changed, and why. -->

Closes #<!-- issue number; features need an agreed issue first -->

## Screenshots

<!--
Anything you can see: before and after, in light and dark mode.
Movement or interaction (dragging, animations, transitions, hover): add a screen recording too.
Delete this section if nothing visible changed.
-->

| | Before | After |
|---|---|---|
| Light | | |
| Dark | | |

Recording:

## Checklist

### Scope
- [ ] It does one thing: one fix, one feature, or one refactor.
- [ ] It changes one platform (Mac or iPhone). A core change may include the app changes it needs.
- [ ] It branches from `main`, is up to date with it, and isn't stacked on another open pull request.
- [ ] No unrelated formatting, renames, or moved files.

### Checks
- [ ] `swift test` passes.
- [ ] The affected Xcode schemes build.
- [ ] For Mac changes, `./build.sh` builds without warnings.

### If it applies
<!-- Tick what applies, and delete the lines that don't. -->
- [ ] Shared rules and data changes have Swift core tests.
- [ ] Storage changes preserve existing stores and exports.
- [ ] New Mac actions have menu items and keyboard shortcuts.
- [ ] I checked UI changes in light and dark mode using temporary data.
