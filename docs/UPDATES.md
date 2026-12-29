# In-app updates (Sparkle)

BrowBro ships outside the App Store (DMG + Homebrew cask), so it updates itself
with [Sparkle](https://sparkle-project.org) — the standard framework for
non-App-Store macOS apps. The bundle ID changed from
`so.aca.browbro` to `cloud.tiagomoraes.browbro` after 0.1.7, and Sparkle updates
across that (see [below](#updating-from-017-or-earlier)). The Mac App Store binary (`BrowBroMAS`) does not
include Sparkle; those copies update through the store (guideline 2.4.5(vii)).
See [MAS.md](MAS.md). From **Settings → Updates** (or the menu-bar
**Check for Updates…** item) BrowBro checks a signed feed, and when a newer build
exists it downloads, verifies, and installs it in place, then relaunches. No
re-download, no drag-to-Applications.

## How trust works

Each update archive is signed with an **EdDSA (ed25519)** key. The matching
public key is embedded in the app (`SUPublicEDKey` in `Resources/Info.plist`);
Sparkle refuses any update whose signature doesn't verify against it. That check
is independent of Apple's — releases are also Developer ID signed and notarized
(see [NOTARIZING.md](NOTARIZING.md)), so an update has to satisfy both.

**The EdDSA key is what makes the signing identity replaceable.** Sparkle accepts
an update when *either* the EdDSA key matches *or* the Apple code-signing identity
matches, precisely so identities can rotate without stranding installed copies.
Keeping `SUPublicEDKey` stable is therefore more load-bearing than the certificate:
lose the certificate and you buy a new one; lose the EdDSA key and every install
stops trusting updates.

- **Feed:** `https://browbro.tiagomoraes.cloud/appcast.xml` (served by GitHub
  Pages from [`site/appcast.xml`](../site/appcast.xml)).
- **Public key:** `WYtqTgJc2C4c4UUZvfj/wa2qpCi11K584cjDcVf+gwU=`
- **Private key:** stored in the maintainer's **login keychain** (generated once
  with Sparkle's `generate_keys`). It is **never** committed. Losing it means a
  new key pair — and every already-installed copy stops trusting updates until
  users manually install a build carrying the new public key. **Back it up:**
  ```sh
  ./bin/generate_keys -x sparkle_private_key.txt   # then store it somewhere safe & delete the file
  ```
  (`generate_keys`/`sign_update` live under
  `build/SourcePackages/artifacts/sparkle/Sparkle/bin/` after
  `xcodebuild -resolvePackageDependencies`.)

## Updating from 0.1.7 or earlier

Sparkle picks the app inside the update by file name (`BrowBro.app`) and trusts it
by EdDSA key, so it installs the renamed build over an `so.aca.browbro` copy. macOS
then sees a different app. On first launch `Sources/LegacySettings.swift` copies the
old settings, and onboarding asks to make BrowBro the default browser again. Two
things can't be carried over: privacy permissions (macOS asks again) and Launch at
login (the user turns it back on in Settings).

## Cutting a release with an update

Sparkle decides "is this newer?" by comparing **`CFBundleVersion`**
(`CURRENT_PROJECT_VERSION` in `project.yml`). It **must strictly increase** on
every public release, or clients won't see the update.

1. Bump both `MARKETING_VERSION` (e.g. `0.1.5`) and `CURRENT_PROJECT_VERSION`
   (e.g. `5`) at the top of `project.yml` — `BrowBroMAS` carries its own pair — and
   move the `CHANGELOG.md` entries under a new heading. (Follow the normal release
   flow in [CONTRIBUTING.md](../CONTRIBUTING.md).)
2. Build the release DMG with `packaging/notarize/notarize-release.sh build/BrowBro.dmg`
   — signed, notarized and stapled (see [NOTARIZING.md](NOTARIZING.md)). Never ship
   `packaging/dmg/build-dmg.sh` output: it's an Apple Development–signed, un-notarized
   local preview, written to `build/BrowBro-preview.dmg` so it can't be mistaken for
   the release file.
3. Generate the appcast `<item>` and paste it at the top of the `<channel>` in
   `site/appcast.xml`:
   ```sh
   packaging/appcast/generate-item.sh build/BrowBro.dmg
   ```
   The script signs the DMG with the keychain private key and prints a ready
   `<item>` (version, download URL, size, EdDSA signature, release notes from
   `CHANGELOG.md`). It refuses a DMG that isn't notarized and stapled, reads the
   version and build from the app inside the DMG (they must match `project.yml`),
   takes `minimumSystemVersion` from `project.yml`, and rewrites relative
   `CHANGELOG.md` links to absolute GitHub URLs so they resolve outside the repo.
4. Create the GitHub release `vX.Y.Z` and upload the DMG as **`BrowBro.dmg`**
   (the exact name the appcast URL and the website expect). Do it before step 5:
   the feed points at this asset. Publishing the release does not touch the Mac
   App Store — that channel ships from its own `mas-v…` tag (see [MAS.md](MAS.md)).
5. Merge `site/appcast.xml` to `main` so GitHub Pages publishes the new feed.
6. Bump the Homebrew cask (see [NOTARIZING.md](NOTARIZING.md) → "Release it").

Existing installs then pick up the update on their next scheduled check (or when
the user hits **Check Now**).

> Sparkle updates only work for builds that already contain Sparkle, i.e. `0.1.4`
> and later. Users on `0.1.3` or earlier must install a newer build by hand once;
> after that, updates are automatic.
