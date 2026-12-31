# Agent instructions

The game exists twice, and both versions are meant to play the same:

| Version | Code | Tests | Releases |
| --- | --- | --- | --- |
| Swift and RealityKit, for Macs | `Sources/`, `Tests/` | `swift test` | `mac-v*` |
| Godot 4.8, for Windows and Linux | `godot/` | the four commands below | `windows-v*` |

Change the rules, the levels or anything a player would notice in both, along with both sets of tests. [CONTRIBUTING.md](CONTRIBUTING.md) has the commands to run and export each version, and the [README](README.md) has the rules of the game.

## Layout

The Swift version keeps the rules in `Sources/DishwasherCore` (dishes, levels, scoring), which knows nothing about RealityKit. Everything else is in `Sources/DishwasherSimulator`. Most Godot scripts match a Swift file:

| What | Swift | Godot |
| --- | --- | --- |
| The round: physics, hand, clutter, phases | `Game.swift` | `game.gd` |
| Screens, keys and records | `App.swift`, `Options.swift`, `Reveal.swift` | `main.gd`, `options.gd`, `cheer.gd`, `settings.gd` |
| The room, sink and rack | `Kitchen.swift` | `kitchen.gd` |
| Sounds and songs | `Music.swift` | `jukebox.gd` |
| The roommate's note | `Note.swift` | `deed.gd` |
| Meshes and materials | `Meshes.swift`, `Assets.swift` | `shapes.gd` |

## Test

```shell
swift test
godot --headless --path godot --import
godot --headless --path godot --script tests/unit.gd
godot --headless --path godot --fixed-fps 60 --script tests/ui.gd
godot --headless --path godot --fixed-fps 60 --script tests/run.gd
godot --audio-driver Dummy --position 3000,3000 --path godot --fixed-fps 60 --script tests/render.gd
```

- Add `-- <part of a test's name>` to a Godot command, or `--filter` to `swift test`, to run just some.
- Godot exits with 0 when a script doesn't parse. Look for `tests, 0 failures` in the output.
- `render.gd` needs a graphics device, opens a window off screen and takes keyboard focus.
- Godot keeps the player's records in `user://settings.cfg`, and starting the game writes to it. Any script that loads the game must first point `Settings._path` at a temporary file, as `run.gd` and `ui.gd` do, or it overwrites them.
- Physics isn't exactly repeatable. In tests, move random clutter out of the way, and check that a new physics test passes several times in a row.
- Tests can't judge looks, sound or feel. Look at the game after changing any of those, and say what you didn't check.

## Conventions

- Always put braces around `if` bodies in Swift.
- Comment only what the code can't show, in a line.
- No dependencies beyond Apple's frameworks and Godot itself.
- Bundled music, sounds, textures and photos have to be CC0. Credit them in [CREDITS.md](CREDITS.md).
- GitHub's Mac runner has an older Swift compiler than current Xcode, which gives up on long `simd` expressions. Split them up and spell out their types.

## Pull requests

- Titles follow [Conventional Commits](https://www.conventionalcommits.org), and CI checks them. PRs are squashed, so the title ends up in the changelog and picks the next version number.
- Files under `godot/` count toward the Windows release and all others toward the Mac release. A PR that touches both shows up in both.
- Release Please writes the changelogs and version numbers. Don't edit those, or its PRs.
- The `Test` check only runs when the Swift app could be affected. If it fails with "not acquired by Runner", GitHub had no Mac free: run it again.
