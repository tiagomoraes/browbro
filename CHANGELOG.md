# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- **Open the link on a currently visible Space** (off by default). If the browser's
  last-used window is on a hidden desktop, BrowBro uses a browser window you can
  see, or opens a new window (Chromium and Firefox browsers), so macOS does not
  switch desktops. When BrowBro may control the browser (Automation), it opens the
  link in a specific visible, normal (not incognito) window: a window on the display
  of the frontmost window comes first, also when the browser would use a window on
  another display. Turning the setting on asks for Automation for each open browser
  (direct build only). A Chromium browser with more than one profile opens links as
  usual: its profiles share one process, so BrowBro cannot tell their windows apart.
- **Only on the current display** (off by default; asks to control your browsers
  only when you turn it on). Limits the search to the display of the frontmost
  window and opens a new window on that display. Works with Chromium-based browsers
  (Chrome, Edge, Brave, …) and Safari. Firefox opens a new window as before. Direct
  build only: the Mac App Store build opens a new window and does not script browsers.

## [0.1.9] - 2026-12-29

### Added

- **Brave, Edge and Vivaldi profiles.** BrowBro lists your Brave, Brave Origin, Microsoft
  Edge and Vivaldi profiles in the picker, next to your Chrome profiles, and opens a link in
  the profile you choose. Each browser has its own access row in Settings. The Mac App Store
  build asks for each browser's data folder once.
- **Private windows for Brave Origin.**
- **Custom picker keys.** Give each browser or profile its own key in Settings → Picker keys.
  The picker shows the key and opens that target when you press it. Targets without one keep
  their 1–9 position.
- **Next link only.** The menu-bar dropdown has a "Next link only" picker. Choose a
  browser or profile and the next link opens there, whatever the mode; then routing returns
  to normal.
- **Gentle update reminders.** When a background check finds an update, the menu-bar
  icon gets a dot and the menu shows **Update available** instead of an update window
  opening behind your other apps. Right after launch, the update window still appears
  as before.

### Removed

- **⌃ (Control) as a picker trigger key.** ⌃-click is a right-click on macOS, so a
  ⌃-click on a link opened the app's context menu and never reached BrowBro. A saved ⌃
  falls back to ⌥.

### Fixed

- **Readable menu labels.** Section headings, link details and shortcut hints in the
  menu-bar dropdown no longer disappear on a dark desktop. They use the system's label
  colors, which keep contrast on the menu's glass.
- **Mac App Store: Chrome profiles and private windows open again.** The sandbox drops launch
  arguments, so these rows opened Chrome's profile chooser or a normal window. They now go
  through a small launch helper you save once (Settings → Launch helper, or the first time
  you pick such a row). The direct download is unchanged.
  See [docs/MAS.md](https://github.com/tiagomoraes/browbro/blob/main/docs/MAS.md).
- **Links no longer vanish when the picker has nothing to show.** If every visible
  target disappears (say the only one was a private window and Private Windows was
  switched off), the picker offers every browser instead of dropping the link.
- **Only http, https and file links are routed.** Anything else is dropped before it
  reaches a browser, including strings a browser would read as a command-line switch.
- **Profile and private-window launches go through Launch Services** in the DMG /
  Homebrew build too, instead of starting the browser as BrowBro's child process. A
  browser started this way now asks for camera and microphone under its own name.
- **Picker number keys** work while ⌘ or ⇧ is still held, on the numeric keypad, and on
  layouts such as AZERTY.
- **Clicking a recent link in the menu always shows the picker**, including in hold-a-key
  mode.
- **Hidden and reordered targets are remembered** while they're temporarily missing
  (Private Windows off, Chrome folder unreadable), and a plain-click browser that's
  missing for the moment isn't replaced.
- **"Restore previous browser"** brings back the browser that was default most recently,
  not the first one BrowBro ever saw.
- **The plain-click browser starts as the browser you used before BrowBro**, not the
  alphabetically first one, and stays valid when private windows are switched off.
- **Settings and the menu refresh their status when reopened**, and "x seconds ago"
  times keep counting.
- **Settings drag-and-drop:** a cancelled drag no longer leaves a row dimmed as if hidden,
  and the open-hand cursor comes back after leaving a row's switch.
- **The picker header shows the port** (`localhost:3000` vs `localhost:5173`).
- **Onboarding says "Previously:"** once BrowBro is the default.
- **Accessibility:** switches, the plain-click browser menu, the trigger-key choices and
  picker rows are labelled for VoiceOver, and catalog rows have Move up / Move down
  actions.
- **Mac App Store build:** Chrome folder access is restored before the first link of a
  cold launch, the saved grant only allows reading, and choosing a
  folder other than Chrome's (e.g. Chrome Beta) is refused with an explanation. The menu
  links to "BrowBro on GitHub" without a donation ask.
- **Website:** fonts are self-hosted, and the privacy policy now covers the site itself
  and says exactly what the update check sends.

## [0.1.8] - 2026-12-29

### Changed

- **BrowBro has a new app ID, so set it as your default browser again after updating.** macOS
  treats the update as a different app. Your settings come along, and BrowBro asks to be
  your default browser the first time it opens. macOS may ask again for access to your Chrome
  profiles, and Launch at login needs to be turned back on in Settings.

### Added

- **Mac App Store channel.** A second target, `BrowBroMAS`, builds the sandboxed,
  Sparkle-free binary the store requires (guideline 2.4.5). Chrome profile access
  persists via a security-scoped bookmark; profile / private-window launches go
  through `NSWorkspace` instead of `Process()`. Direct DMG + Homebrew + Sparkle
  builds are unchanged. See
  [docs/MAS.md](https://github.com/tiagomoraes/browbro/blob/main/docs/MAS.md).
- **Ardia profiles.** Your Ardia profiles show up in the picker with their names and colors,
  next to your Chrome profiles, and a link opens in the one you choose. The first time, macOS
  asks to let BrowBro control Ardia. Not in the Mac App Store build.

## [0.1.7] - 2026-08-27

### Changed

- **Signed and notarized by Apple.** Releases now ship with a Developer ID signature, the
  hardened runtime, and a stapled Apple notarization ticket. Downloading the DMG and dragging
  BrowBro to Applications just works — no "unidentified developer" block, no trip through
  System Settings, no Terminal incantation. macOS will ask once more for permission to read
  other apps' data (that's how it finds your Chrome profiles), because the app now carries a
  different signing identity than earlier builds.

## [0.1.6] - 2026-07-07

### Added

- **Private windows.** A new **Settings → Private windows** switch adds picker entries that
  open links in a browser's incognito/private window — per browser and even per Chrome
  profile ("Work Incognito" opens that profile's incognito window). Supported for Chrome,
  Chromium, Brave, Edge, Vivaldi, Opera, and Firefox; entries wear a sunglasses badge so a
  private pick is unmistakable. Safari is not supported (it offers no way to open a private
  window programmatically).

## [0.1.5] - 2026-07-06

### Added

- **Hold a key to pick.** A new **Settings → Behavior** option, "Ask only when I hold a key",
  makes a plain click open your default browser straight away and only pops the picker when you
  hold a modifier while clicking. Choose the trigger key (⌘ / ⌥ / ⌃ / ⇧, default ⌥) and which
  browser plain clicks open in. The picker's always-on behavior is unchanged when the option
  is off.

## [0.1.4] - 2026-07-05

### Added

- **In-app updates.** BrowBro now updates itself (via [Sparkle](https://sparkle-project.org)),
  so DMG and Homebrew installs no longer need a manual re-download. **Settings → Updates** has a
  **Check Now** button and an **Automatically check for updates** toggle, and the menu-bar
  dropdown gains a **Check for Updates…** item. Updates are verified with an EdDSA signature and
  installed in place — and, unlike a manual download, they skip the first-run "Open Anyway"
  prompt. See [docs/UPDATES.md](docs/UPDATES.md).
- A **version indicator** in Settings: the current version and build show at the bottom of the
  window ("BrowBro 0.1.4 (4)").

## [0.1.3] - 2026-07-05

### Added

- Support the project from inside the app: a **Support the project** group in Settings
  (Sponsor on GitHub, Buy me a coffee, Star the repo) and a **Support BrowBro** item in the
  menu-bar dropdown. Any amount helps — no tiers, no minimums.

### Fixed

- A background Settings window no longer jumps to the front every time a link is routed.
  Opening a link activates BrowBro (it's the default handler) and the window server would
  raise its front window; the routed-link path now restores the window to its prior stacking
  order. The picker is also non-activating now, so the app you clicked the link in keeps focus.
- Restored the **Settings…** (⌘,) menu command.

## [0.1.2] - 2026-07-04

### Changed

- The DMG's mounted volume now shows the BrowBro icon (instead of the generic disk icon).

### Added

- Notarization pipeline: `packaging/notarize/notarize-release.sh` and `docs/NOTARIZING.md`
  for producing a signed + notarized DMG once a Developer ID certificate is available. Opt-in;
  the default build is unchanged. The app itself is unchanged from 0.1.0.

## [0.1.1] - 2026-07-04

### Changed

- Styled the DMG installer window: a branded background with the BrowBro wordmark and a
  drag-BrowBro-onto-Applications arrow, replacing the bare Finder window. Retina background,
  reproducible via `packaging/dmg/`. The app itself is unchanged from 0.1.0.

## [0.1.0] - 2026-07-04

First public preview. Universal (Apple Silicon + Intel) build, code-signed but not
yet notarized, so the first launch needs a manual "Open Anyway" (see the release notes).

### Added

- The cursor picker: a keyboard-first popover at the click point. `1`–`9` opens a target
  directly, `↑`/`↓` and first-letter jumps move the highlight, `Enter` opens, `Esc` cancels.
  Browsers and Chrome profiles appear as peers in one flat list, with profile color swatches
  and quick-key badges.
- Menu-bar dropdown: default-browser status at a glance, one-click "Set as default browser"
  when needed, recent links that re-open the picker, and Settings/Quit actions.
- Settings window: default-browser status with one-click restore of the previous default,
  Chrome-profile access management, a "Shown in the picker" catalog with drag-to-reorder and
  show/hide per target, and behavior toggles (remember last used, skip picker for a single
  target, launch at login).
- First-run onboarding with a transparent, reversible default-browser takeover.
- BrowBro brand: the unibrow logomark, a monochrome menu-bar template glyph, the blue-squircle
  app icon, and a full set of native design tokens (adaptive light/dark) from the BrowBro
  Design System.
- Marketing website (static, in `site/`) published to GitHub Pages at browbro.tiagomoraes.cloud.
- Project scaffolding: Gitflow branching model, contribution guidelines, issue/PR templates.

[Unreleased]: https://github.com/tiagomoraes/browbro/compare/v0.1.9...HEAD
[0.1.9]: https://github.com/tiagomoraes/browbro/compare/v0.1.8...v0.1.9
[0.1.8]: https://github.com/tiagomoraes/browbro/compare/v0.1.7...v0.1.8
[0.1.7]: https://github.com/tiagomoraes/browbro/compare/v0.1.6...v0.1.7
[0.1.6]: https://github.com/tiagomoraes/browbro/compare/v0.1.5...v0.1.6
[0.1.5]: https://github.com/tiagomoraes/browbro/compare/v0.1.4...v0.1.5
[0.1.4]: https://github.com/tiagomoraes/browbro/compare/v0.1.3...v0.1.4
[0.1.3]: https://github.com/tiagomoraes/browbro/compare/v0.1.2...v0.1.3
[0.1.2]: https://github.com/tiagomoraes/browbro/compare/v0.1.1...v0.1.2
[0.1.1]: https://github.com/tiagomoraes/browbro/compare/v0.1.0...v0.1.1
[0.1.0]: https://github.com/tiagomoraes/browbro/releases/tag/v0.1.0
