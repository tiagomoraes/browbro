# Ardia profiles open through Apple Events

Ardia runs on Chromium, so its profiles look like they should work the way Chrome's do. They
don't: Ardia keeps its own app layer on top of the engine, and both halves of the Chrome
approach fail there.

- **Listing.** Chromium's `Local State` only has placeholders ("Person 1"). The real names,
  order and colors are in `~/Library/Application Support/com.ardia.browser/session.json`.
- **Opening.** Ardia reads `--incognito` and `--new-window` from its launch arguments and
  ignores `--profile-directory`. Passing it would open the link in whatever profile is showing.

So BrowBro reads `session.json` and opens links through Ardia's AppleScript dictionary:
`focus` the profile, then `make new tab`. If there is no window that can show the profile, it
makes a new window with that `active profile`. Ardia's own Raycast extension switches profiles
the same way.

## Considered options

- **The `ardia` command / control socket.** Can open a URL in a profile, but needs a plugin
  installed, a setting turned on, and an approval inside Ardia.
- **Always `make new window`.** One event instead of two, but a new window for every link.

## Consequences

- **macOS asks once** to let BrowBro control Ardia. This needs `NSAppleEventsUsageDescription`
  and, under the hardened runtime, the `com.apple.security.automation.apple-events` entitlement.
- **Never the wrong profile silently.** If permission is denied or the profile is gone, BrowBro
  says so and offers to open the link in Ardia anyway.
- **Descriptors, not AppleScript source.** A link's text is never parsed as script.
- **Direct build only.** The App Sandbox blocks these events without a temporary-exception
  entitlement, which App Review has to accept. `BrowBroMAS` lists Ardia as a plain browser.
- **Ids are `ardia:<profile id>`**, written into saved preferences, so the scheme is frozen.
- **`session.json` is Ardia's private format.** If it changes, the profiles drop out of the
  picker and Ardia itself stays.
