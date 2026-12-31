# Dishwasher Simulator

Load the dishwasher against the clock with one badly coordinated hand. A macOS game built on RealityKit, with no dependencies. Needs macOS 15 or later.

## Run

```shell
scripts/make-app.sh
open "Dishwasher Simulator.app"
```

Or `swift run` during development, and `swift test` for the rules, a headless bot that plays the real physics, the screens (in a window that never shows) and the rendered frames. `swift test --filter UITests` and `--filter RenderTests` run just those last two.

## Godot version

`godot/` is a rebuild of the game in [Godot](https://godotengine.org) 4.8 that also runs on Windows, Linux and in a [browser](https://www.zackwag.com/dishwasher-simulator/). With Godot and its export templates installed:

```shell
godot --path godot
godot --headless --path godot --script tests/unit.gd
godot --headless --path godot --fixed-fps 60 --script tests/run.gd
godot --headless --path godot --fixed-fps 60 --script tests/ui.gd
godot --audio-driver Dummy --position 3000,3000 --path godot --fixed-fps 60 --script tests/render.gd
mkdir -p godot/export/web
godot --headless --path godot --export-release Windows
godot --headless --path godot --export-release Linux
godot --headless --path godot --export-release macOS
godot --headless --path godot --export-release Web
godot/pack-web.py godot/export/web "godot/export/Dishwasher Simulator.html"
```

Exports land in `godot/export/`. `pack-web.py` folds the web export into one HTML file that plays from a double-click. `tests/render.gd` checks real frames, so it needs a graphics device and opens a window off screen.

## Releases

Mac and Windows [releases](https://github.com/zackwag/dishwasher-simulator/releases) have their own versions and changelogs. Changes under `godot/` go into Windows releases, and everything else goes into Mac releases.

- `mac-v*` has the Swift version, signed and notarized, for Apple silicon and Intel.
- `windows-v*` has the Godot version, for Windows and 64-bit Intel or AMD Linux. It isn't signed, so Windows warns before opening it. On Linux, unpack the `.tar.gz` and run the file inside.

Each `windows-v*` release also has the web version as one HTML file, and publishes it to GitHub Pages. That needs Pages turned on, with GitHub Actions as its source.

Mac releases need these repository secrets: `CERTIFICATE_P12` (a Developer ID Application certificate and its key, exported as `.p12` and base64-encoded), `CERTIFICATE_PASSWORD`, `APPLE_ID`, `APPLE_APP_PASSWORD` and `TEAM_ID`. To check them, run the `Mac app` workflow without a tag.

## Controls

| Input | Action |
| --- | --- |
| Mouse | Move the hand |
| Hold click | Grab the dish or clutter under the cursor, release to drop or throw it |
| Click the faucet | Water on or off |
| Click the radio | Music on or off |
| Click the red button | Run the garbage disposal |
| Click the cat | Shoo |
| Hold click on the cat | Pick it up, against its wishes |
| A / D | Roll the wrist |
| W / S | Tilt the wrist |
| Grab the rack's front edge and push | Close the dishwasher |
| M | Play or pause the music |
| N / B | Next or previous song |
| L | Dark mode, for the whole outdoors |
| R | Restart with new dishes |
| Esc | Pause, for the options or the menu |

Pick a song on the start screen, or any time from the Music menu.

The hand raises and lowers itself over the counter's edge, the rack and other dishes, but not over clutter: steer around that or plow through. The yellow ring shows what's directly under your fingers.

## Options

Press Esc during a round, or the Options button on the start screen.

- **Effects and Music:** how loud each one is.
- **Hand speed:** Sluggish, Snappy, Very snappy or Butterfingers, which drops any dish you swing too fast. The results say which one you played with, so a change waits for the next round.
- **Hand and Skin tone:** right or left, in any emoji skin tone.

## Rules

- Plates and sheet pans go on edge. Everything else goes face down.
- Nothing can stick out of the rack or the door jams.
- To close without every dish loaded, shove twice: once for the warning, once to mean it. At least one dish has to be in the rack.
- Penalties: 30s per broken dish, 30s per dish left out, 30s for washing the cast iron pan, 15s per dish that isn't clean, 10s for a hand in the garbage disposal, 5s per dish dropped on the floor.

## Points

After the wash, each dish gets its verdict in turn. Click to skip to the results.

- 100 per clean dish, plus 200 if every dish made it through clean.
- A speed bonus of a point for each second your final time is under 5 minutes, scaled by the share of dishes that came out clean.
- The Rental pays x1.5 and The 1974 pays x2. A round that takes the floor with it pays nothing.
- The menu keeps your best points and your best time for each dishwasher. They don't have to come from the same round.

## Achievements

There are 16, saved between rounds and listed from the start screen. The ones you haven't earned show only a name. Some reward good housekeeping. Most don't, and those still count if you quit or restart.

## Bad ideas

- Everything on the counter can be picked up, thrown, or knocked onto the floor.
- Leave the faucet running and the sink overflows. Most dishes float, and the puddle is slippery.
- Let it overflow for a whole minute and the floor gives way. That ends the round, with no time to show for it.
- There's always a toaster. There's always a sink.
- Sometimes there's a cast iron pan in the sink. It isn't one of your dishes, and leaving it out costs nothing. Washing it costs plenty, starting with the spotless bonus.
- The radio is where the music comes from. Drown it, drop it or wash it, and the rest of the round is silent.
- Anything that fits in the rack can be washed. Dish soap counts as anything.
- Dish soap also works in the sink. It makes suds, not clean dishes.
- The garbage disposal eats whatever it can reach. That includes you, if you click the drain while it runs.
- A cat may stop by to push things off the counter and nap in the rack. You can't close the door on it. You also shouldn't put it in the sink.
- Your roommate leaves a note about all of it.

## Dishwashers

- **The New One:** roomy, level, all its tines, and a nearly clear counter.
- **The Rental:** cramped, with a sagging rack, a messier counter, and a drip that leaves a slippery puddle.
- **The 1974:** a counter full of junk, missing tines, a rack that takes three shoves, a door that slams every 20 seconds, and a faucet that bursts once a round. Dishes slip out of a fast-moving hand until you click it off.

## Credits

The Godot version runs on [Godot Engine](https://godotengine.org/license), copyright its contributors and used under the MIT license.

The code is [MIT licensed](LICENSE). The bundled music, sounds, textures and photos are all CC0.

- Music, from OpenGameArt: ["Buy Something!"](https://opengameart.org/content/shop-theme) by Cleyton Kauffman, ["Which Brand Of Mustard Shall I Buy"](https://opengameart.org/content/which-brand-of-mustard-shall-i-buy) by congusbongus, ["Catchy Swing"](https://opengameart.org/content/catchy-swing) by Doge, ["Bossa Nova"](https://opengameart.org/content/bossa-nova) and ["Funked Up"](https://opengameart.org/content/funked-up) by Joth, and ["Ragtime! Jazz"](https://opengameart.org/content/ragtime-jazz) by Tarush Singhal.
- Sounds, from Freesound: [plate break](https://freesound.org/people/jc.sg/sounds/565642/), [glass break](https://freesound.org/people/abstraktgeneriert/sounds/233606/), [gasp](https://freesound.org/people/RadioCounseling/sounds/635110/), [applause](https://freesound.org/people/Sandermotions/sounds/277022/), [record scratch](https://freesound.org/people/ludvique/sounds/71853/), [spray](https://freesound.org/people/KenneysGarage/sounds/754321/), [drip](https://freesound.org/people/florianreichelt/sounds/683102/), [zap](https://freesound.org/people/BigKahuna360/sounds/160421/), [thud](https://freesound.org/people/Qvantor/sounds/879272/), [disposal](https://freesound.org/people/thebiffy/sounds/636564/), [meow](https://freesound.org/people/tuberatanka/sounds/110011/).
- Logo lettering: [Titan One](https://fonts.google.com/specimen/Titan+One) by Rodrigo Fuenzalida, under the SIL Open Font License.
- Textures: Tiles139, Marble012, Tiles107 and Metal009 from [ambientCG](https://ambientcg.com); [oak veneer](https://polyhaven.com/a/oak_veneer_01) and [jogging melange](https://polyhaven.com/a/jogging_melange) from Poly Haven.
- Lighting: [glasshouse interior](https://polyhaven.com/a/glasshouse_interior) from Poly Haven, darkened by half.
- Window: [suburban garden](https://polyhaven.com/a/suburban_garden) from Poly Haven, cropped. The night version is the same photo with the moon and stars painted in.
