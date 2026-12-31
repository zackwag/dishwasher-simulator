# Contributing

The game exists twice: a Swift version for Macs in `Sources/`, and a Godot version for everything else in `godot/`. Both should play the same. [AGENTS.md](AGENTS.md) covers the code layout, tests and conventions.

## Swift

Needs macOS 15 or later. Use `swift run` during development, or build the app:

```shell
scripts/make-app.sh
open "Dishwasher Simulator.app"
```

## Godot

Needs [Godot](https://godotengine.org) 4.8, and its export templates to export.

```shell
godot --path godot
mkdir -p godot/export/web
godot --headless --path godot --export-release Windows
godot --headless --path godot --export-release Linux
godot --headless --path godot --export-release macOS
godot --headless --path godot --export-release Web
godot/pack-web.py godot/export/web "godot/export/Dishwasher Simulator.html"
```

Exports land in `godot/export/`. `pack-web.py` folds the web export into one HTML file that plays from a double-click.

## Releases

Mac and Windows releases have their own versions and changelogs. Changes under `godot/` go into Windows releases, and everything else goes into Mac releases.

- `mac-v*` has the Swift version, signed and notarized, for Apple silicon and Intel.
- `windows-v*` has the Godot version for Windows, Linux and the web, and publishes the web version to GitHub Pages. That needs Pages turned on, with GitHub Actions as its source.

Mac releases need these repository secrets: `CERTIFICATE_P12` (a Developer ID Application certificate and its key, exported as `.p12` and base64-encoded), `CERTIFICATE_PASSWORD`, `APPLE_ID`, `APPLE_APP_PASSWORD` and `TEAM_ID`. To check them, run the `Mac app` workflow without a tag.
