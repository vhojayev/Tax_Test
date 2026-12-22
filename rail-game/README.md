# Front Range

A railroad tycoon game on real Colorado terrain, made with Godot 4.5.
25 cities, 7 mines and 2 steel works at their real locations, 3 cargoes (coal, iron ore, steel) and 5 locomotive types.
The game starts in 1880; three of the engines arrive between 1881 and 1886.

## Run it
Open `project.godot` in [Godot 4.5](https://godotengine.org/download) and press F5.

## Play
| Key | Action |
|---|---|
| WASD, right-drag, wheel | Move, turn, zoom |
| 1 | Station: near a town, mine or mill |
| 2 | Track: click a start, then an end. The route finds its own way around hills |
| 3 | Train: choose an engine, click two or more stations, then Buy train |
| 4 | Remove track or a station |
| Click a train in the list | Follow it, change its engine or sell it |
| Space, F11, M | Pause, full screen, sound on or off |
| Esc | Cancel, or open the menu: save, load, sound, quit |
| F5, F9 | Save, load |

The game autosaves every 5 minutes and when you quit, keeping the last 3. On Windows, saves are in `%APPDATA%\Godot\app_userdata\Front Range\saves`.

A good opening: Canon City Coal Mine to Pueblo Steel Works. Then bring iron ore to the mill, and carry its steel to the cities.

## Browser version

`tools/build_web.sh <output dir>` makes a lighter copy that runs in a browser (about 65 MB to download): models with roughly a third of the detail, fewer and simpler trees, shorter shadows, no glow. The rules, towns, trains, saving and sound are the same. It needs Godot's `web_nothreads_release.zip` export template, and Python with `bpy` and `Pillow`. Serve the output folder from any web server and open `index.html`; opening the file directly does not work.

It draws with Godot's Compatibility renderer. To see the same light mode on the desktop, run `godot --path . --rendering-method gl_compatibility -- --light`. Saves stay in the browser that made them, and the game also saves when you switch to another tab or window.

## Layout
- `scripts/economy.gd`: the whole economy. No graphics code, so it can be deepened separately.
- `scripts/surveyor.gd`, `rail_network.gd`, `train.gd`: routes, track graph, trains.
- `scripts/terrain.gd`, `town.gd`, `models.gd`: visuals.
- `scripts/save_file.gd`, `menu.gd`: saved games and the main menu. Each script with something to keep has `to_save()` and `restore()`.
- `scripts/sound.gd`, `sounds/`: all sound. `tools/prepare_sounds.py` trims raw recordings, makes loops seamless and evens out loudness.
- `models/`: AI-generated models, each with a light `far` version for distant views. `tools/prepare_models.py` makes them from raw files: size, direction, moving wheels, light version. Conifers, track, water tower and steel loads are still built in code.
- `data/places.json`: cities and industries by latitude and longitude. Edit, then run `python3 tools/fetch_region.py data`.

## Tests
```bash
godot --headless --path . -s tests/test_economy.gd
godot --headless --path . -s tests/test_rail.gd
godot --path . --windowed -s tests/test_play.gd
godot --path . --windowed -s tests/test_save.gd
```

## Credits
Elevation: AWS Terrain Tiles (Mapzen; USGS and others). Imagery: USGS The National Map.
Textures: Poly Haven (CC0). Train, building and industry models: AI-generated with Nano Banana 2 (pictures) and TRELLIS.2 (3D) on fal. Sounds: AI-generated with ElevenLabs Sound Effects v3 on fal.
