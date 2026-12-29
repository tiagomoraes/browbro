# browbro
BowBro is a macos application that let's the user select the browser they want to use to open a link from the web.

## Install

Requires macOS 14 (Sonoma) or later.

**Download the DMG** from the [latest release](https://github.com/tiagomoraes/browbro/releases/latest)
and drag BrowBro into Applications.

**Or with Homebrew:**

```sh
brew install --cask tiagomoraes/browbro/browbro
```

BrowBro is signed with an Apple Developer ID and notarized by Apple, so it opens on first
launch with no warning to click past. macOS will ask once for permission to read other apps'
data — that's how BrowBro finds your Chrome profiles. If you use [Ardia](https://ardia.dev), its
profiles are listed too, and macOS asks to let BrowBro control Ardia the first time you pick one.

**Also on the Mac App Store:** [Download on the Mac App Store](https://apps.apple.com/us/app/browbro/id6806885539).
Same app, sandboxed, updated by the store. For Chrome profiles it asks you to pick Chrome's
folder once in an open panel (Settings → Grant access…). Switching between the two builds
works, but settings and permissions start over. See [docs/MAS.md](docs/MAS.md) for what differs.

**Also on the Mac App Store:** [Download on the Mac App Store](https://apps.apple.com/us/app/browbro/id6806885539).
Same app, sandboxed, updated by the store. For Chrome profiles it asks you to pick Chrome's
folder once in an open panel (Settings → Grant access…). Switching between the two builds
works, but settings and permissions start over. See [docs/MAS.md](docs/MAS.md) for what differs.

## Updating

BrowBro updates itself. From **Settings → Updates** you can hit **Check Now** or leave
**Automatically check for updates** on, and the menu-bar dropdown has a **Check for
Updates…** item too. Updates (powered by [Sparkle](https://sparkle-project.org)) are
signature-verified and installed in place. Homebrew users can also just
`brew upgrade --cask browbro`. See [docs/UPDATES.md](docs/UPDATES.md) for how releases are
signed and published.

A separate Mac App Store binary (`BrowBroMAS`) is sandboxed and does not include
Sparkle — the store updates that copy. See [docs/MAS.md](docs/MAS.md).

## Website

The marketing site lives in [`site/`](site/): a self-contained static site (no build
step) that mirrors the app's design system. It's published to GitHub Pages at
**[browbro.tiagomoraes.cloud](https://browbro.tiagomoraes.cloud)** by the
[`deploy-pages`](.github/workflows/deploy-pages.yml) workflow on every push to `main`
that touches `site/`. To preview locally: `cd site && python3 -m http.server` then open
the printed URL.

## Contributing

Contributions are welcome! Active development happens on the `develop` branch. `main` is
reserved for tagged releases. Please read [CONTRIBUTING.md](CONTRIBUTING.md) for the branching
model, naming conventions, and release process, and [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md)
before opening an issue or pull request.
