# Crease Kings

An original retro-style limited-overs cricket game, made in **Godot 4** with GDScript.
It has the chunky 640x360 look and simple feel of a mid-90s PC sports game, with modern
controls (keyboard or gamepad, on-screen prompts, a timing flash, a field radar).

Everything is made in code: the 3D ground, stands, crowd and low-poly cricketers are built from
simple meshes, and every sound effect and music track is synthesised in code. There are no
image, model or audio files to import.

**Play in your browser:** <https://sossa-dok.github.io/Crease-King/> (keyboard, gamepad, or a phone or tablet held sideways).

All club teams and all player names are invented. The World Cup uses real country names, but
every player in it is fictional and isn't meant to depict a real cricketer.

---

## How to import into Godot

1. Install **Godot 4.3 or newer**, the standard build (the .NET/C# build isn't needed). Download it
   from godotengine.org.
2. Copy this whole folder (the one with `project.godot` in it) somewhere on your computer. If the
   copy has a `.godot` folder in it, you can delete that first — it's only Godot's import cache and is
   rebuilt automatically.
3. Start Godot. In the Project Manager choose **Import**, browse to the folder and pick
   `project.godot`, then press **Import** (or **Import & Edit**).
4. On Godot 4.4 or newer you'll be asked whether to convert/upgrade the project to your version.
   Say yes — nothing in the project depends on 4.3-only features. Newer versions also add small
   `.uid` files next to the scripts and update a line or two in `project.godot`; that's normal, keep them.
5. The first import takes a few seconds. Press **F5** (or the Play button, top right) to run the
   game. If Godot asks which scene to run, the main scene is already set:
   `scenes/main_menu.tscn`.

**Versions checked:** the full headless test suite (`tools/run_all_tests.sh --fresh`, on a fresh copy with
no `.godot` folder) passes on **Godot 4.3**, **4.4.1**, **4.6.3** and **4.8** (the newest stable release when
this was written). On 4.8 the project was also opened in the editor and the match was rendered with
the Compatibility renderer, with no errors.

The project uses the **Compatibility** (OpenGL) renderer, so it runs on modest hardware and
integrated graphics. The window opens at 1280x720 (you can resize it or go fullscreen) and the
game draws at 640x360, scaled up.

To run it from a terminal instead:

```
godot --path /path/to/cricket-game
```

### Browser version

`tools/build_web.sh` builds it into `build/web/` (Godot 4.8 or newer, with that version's web export templates
installed). Every push to `main` runs the tests, builds it and publishes it to GitHub Pages
(`.github/workflows/web.yml`).

- It's exported without threads, because GitHub Pages can't send the headers that threads need. Making the audio
  at startup would then freeze the page for several seconds, so the build makes it first
  (`tools/bake_audio.tscn` saves it to `baked/`, which isn't kept in git) and the web version loads that.
- Settings and the World Cup save are kept in the browser's own storage. Clearing the site's data, or using a
  private window, loses them.
- On a phone it goes fullscreen and sideways on the first tap. iPhones don't let web pages do that: there, use
  Share > Add to Home Screen and play from the icon (`web/manifest.webmanifest`).
- It always starts in a window: browsers only allow fullscreen after a key press or click.

### First match tips

- **Play match** from the title screen, keep the defaults (5 overs, Normal) and call the toss.
- **TIP** boxes explain each control the first couple of times it comes up (batting,
  bowling, the meter, running, throwing). The bar along the bottom always shows the keys for what
  you can do right now, for keyboard or pad, whichever you used last.
- Batting: play your shot just before the ball reaches the bat, so the two meet. The bar after each
  shot names it and tells you if you were early or late. The yellow ring shows where the ball will
  pitch (Easy and Normal), and the yellow line on the field radar shows where you're aiming.
- Bowling: aim the marker, run in with J / A, then stop the meter on the white line before the
  bowler lets go.
- Not a fan of calling runs? Turn on **Automatic running** in Settings. Bored of the CPU batting?
  Pick **Simulate the CPU's innings** when it's offered, or from the pause menu.
- **How to play** (main menu or pause menu) has six short pages on everything above.

### Saved files

Settings and the World Cup save live in Godot's user folder for the project ("Crease Kings"):

- Windows: `%APPDATA%\Godot\app_userdata\Crease Kings\`
- macOS: `~/Library/Application Support/Godot/app_userdata/Crease Kings/`
- Linux: `~/.local/share/godot/app_userdata/Crease Kings/`

Files: `settings.cfg` (settings) and `world_cup.save` (the World Cup in progress, plain JSON).
Delete them to start fresh. A broken or hand-edited save is ignored safely rather than crashing.

---

## Controls

Every control works on keyboard and on a gamepad (Xbox-style names shown; other pads map to the
same positions). Prompts on screen switch automatically to whichever device you used last. The
full list is also in the game under **Controls**.

| Action | Keyboard | Gamepad |
|---|---|---|
| **Batting** | | |
| Aim the shot (hold while you swing) | WASD / Arrow keys | Left stick / D-pad |
| Normal shot, along the ground | J / Z / Space | A |
| Lofted shot, in the air | K / X | X |
| Defensive shot | L / C | B |
| Leave the ball | (don't press anything) | (don't press anything) |
| Run / call another run | E / R | Y |
| Stop / send your partner back | Q | B |
| **Bowling** | | |
| Move the line & length marker | WASD / Arrow keys | Left stick / D-pad |
| Change delivery type | Z / C | LB / RB |
| Switch between over and round the wicket | E / R | Y |
| Change the field (Attacking / Balanced / Defensive), before you run in | K | X |
| Run in, then press again to stop the meter | J / Space | A |
| **Fielding** | | |
| Throw to the keeper's end | J / Space | A |
| Throw to the bowler's end | K | X |
| **General** | | |
| Speed up play (hold) | F | Hold LT |
| Scorecard | Tab | Back / View |
| Pause | Esc / P | Start / Menu |
| Menus: move / select / back | Arrows, Enter / J / Space, Esc | D-pad or left stick, A, B |
| Menus: change a value | Left / Right (Enter cycles round) | D-pad left / right (A cycles round) |
| Switch page or view (How to play, World Cup hub, result screen) | Z / C | LB / RB |

### Phones and tablets

On a touchscreen the match shows its own controls, and the menus get bigger buttons.

- **Left thumb:** a stick that appears wherever the thumb lands. It aims the shot when you bat and moves the
  target when you bowl.
- **Right thumb:** only the buttons that do something at that moment. Batting: NORMAL, LOFT, DEFEND and RUN, then
  RUN and STOP once the ball is hit. Bowling: BOWL, `<` `>` for the delivery, FIELD and OVER / ROUND, then STOP for
  the meter. Fielding: THROW keeper and THROW bowler.
- **Beside the radar:** pause (with the scorecard and simulating in its menu) and `>>`, held to speed up play.
- Buttons act the moment the finger lands, and tapping the `<` of a menu row steps it back.
- Held upright, the game waits and asks for the phone to be turned. Switching to another app pauses the match.
- Text is drawn sharp on a touchscreen even with Retro pixels on; only the 3D keeps the chunky pixels.
- Connect a keyboard or gamepad and the on-screen controls step aside at the first press.

To try it on a desktop, run `godot --path . -- --touch`, or touch a touchscreen.

Notes:

- Keys are bound by **position** (physical keys), so WASD sits in the same place on AZERTY or
  other layouts.
- Shot direction: you aim at a side of the screen. **Up** = straight back past the bowler, **left** = off
  side and **right** = leg side for a right-hander, **down** = glance it behind the wicket. For a
  left-hander, marked **(lh)**, left is the leg side and right is the off side; the shot compass swaps
  its labels to match. The diagonals and sides go into the gaps of the usual field. With no direction the
  bat follows the line of the ball. Early drags it to leg, late steers it to the off side.
- J K L suit aiming with WASD, and Z X C suit aiming with the arrow keys.
- Timing on Normal: within 0.03 s is PERFECT and goes where you aim, 0.06 s is GOOD, and beyond 0.12 s
  misses. Easy allows 0.14 s and Hard 0.10 s, and a defensive shot gets a quarter more.
- Lofting is a gamble on timing and length: a well-timed loft off a full, short or wide ball goes
  for four or six, a loft off a good-length ball usually lands in the deep for a couple, and a
  mistimed one balloons up to the fielders in the ring. Well-timed drives along the ground can beat
  the field too.
- You can call Run early, any time after the bowler lets go: your batters set off as soon as the
  ball is hit. Q / B cancels the call, and it's dropped if you leave or miss the ball.
- Bowling: the meter swings out and back; stop it on the white line for a perfect ball. Yellow is
  loose, and the red far end is wild — maybe a wide or a no-ball (a no-ball gives the batting side a
  free hit). Not pressing at all bowls a loose ball.
- Field settings (when you bowl): press K / X between balls to cycle Attacking (slips and close
  catchers, gaps on the rope), Balanced (the usual automatic field) and Defensive (boundary riders
  out). The fielders jog to their new spots and the field stays until you change it.
- Deliveries: a front-line bowler has six to ten (swing, cutters, bouncer, yorker, slower ball and reverse swing for
  quicks; breaks, googly, doosra, flipper, arm ball and flight for spinners). Better bowlers own more of them. The list
  is on screen before you run in; picking one moves the target to a good length for it, and the orange line shows
  which way it moves off the pitch and how far. A well-timed release moves it more.
- Some bowlers are left-armers (**(la)** in the squad lists). Going round the wicket changes the angle the ball comes in
  from. CPU bowlers do all of this too: they set you up (outswingers, then the inswinger), go for yorkers at the
  death and don't repeat the ball you just hit for four.
- Left-handers: the field, the starting line and the wide and lbw rules all switch sides when a left-hander
  is on strike. Outswingers and inswingers still go away from and into the batter, but spin and cutters
  keep turning the same way, so an off break turns away from a left-hander.
- Fielding: your fielders chase automatically. Press a throw button before or just after the
  gather to pick the end; otherwise they throw to the better end for you.
- Don't want to call runs? Turn on **Automatic running** in Settings.

The input actions are registered in code at startup (`scripts/autoload/controls.gd`), so the
project works without touching Project Settings > Input Map. You can still add extra bindings
there.

---

## Game modes

From the main menu:

- **Play match** — pick your team, the opposition (8 fictional club sides), overs (2, 5, 10 or
  20) and difficulty (Easy, Normal, Hard), then call heads or tails. If you win the toss, you choose to
  bat or bowl first. Each bowler may bowl at most a fifth of the overs (rounded up).
- **Watch CPU v CPU** — same setup, but the computer plays both sides. Hold F / LT to speed it up.
- **New World Cup** — pick one of 10 nations, the overs and the difficulty. The nations are drawn
  into two groups of five and each group plays once round (5 rounds; each side sits out one round
  with a bye). Win = 2 points, tie = 1. Teams level on points are split by net run rate (a side
  bowled out counts as having used all its overs), then wins. The top two in each group reach the
  semi-finals (A1 v B2, B1 v A2), then the final. A tied knockout goes to a simulated super over.
  - In the hub you can **Play match** or **Simulate match** for your fixture, then **Simulate other
    matches** to finish the round. Use LB/RB (Z/C) to switch between the Groups, Fixtures and
    Bracket views. Results list the side that batted first on the left (Fixtures) or on top
    (Bracket), so "A 52/4 v B 53/2" means B chased it down. In the group table a **\*** marks a side
    that's sure of a semi-final place.
  - Progress saves after every match. **Continue World Cup** appears on the main menu while a
    tournament is saved.
  - Quitting a World Cup match from the pause menu leaves that fixture unplayed — you can play or
    simulate it later. A finished match is recorded and saved as soon as the result screen opens.
  - If you're knocked out you can simulate round by round or straight to the end. After the final
    you get the champions' screen (a special one if it's you), and can start a new World Cup from
    there.
  - **Abandon tournament** deletes the save (it asks first).

### Simulating

You don't have to play every ball:

- **At the start of the CPU's innings** you're asked: *Bowl this innings* or *Simulate the CPU's
  innings*.
- **Pause menu**: *Simulate to end of over*, and *Simulate CPU's innings* (when you're bowling) or
  *Simulate rest of my innings* (when you're batting). In CPU v CPU you also get *Simulate rest of
  innings* and *Simulate rest of match*.
- Simulated balls use the same scoring rules and players' ratings, so the scorecards stay real.
  A ball that's already in play finishes first.
- A simulated CPU innings against you follows the difficulty: the CPU scores less on Easy and more
  on Hard, as it would if you bowled it yourself. Your own simulated innings, CPU v CPU matches and
  the other World Cup fixtures are simulated evenly.

The pause menu also has Resume, Scorecard, How to play, Controls, Settings, Restart match and
Quit to main menu.

---

## Settings

Settings are saved as soon as you change them (main menu **Settings**, or from the pause menu).

| Setting | Default | What it does |
|---|---|---|
| Ball speed | Normal | Slow / Normal / Fast deliveries. Applies from the next ball. |
| Time of day | Auto | Day (sunny afternoon) or Evening (floodlit night game). Auto makes about 3 matches in 10 evening games. Applies from the next match. |
| Automatic running | Off | The computer calls your runs when you bat. |
| Match tips | On | Short hints the first few times you bat, bowl, run and field. Turning it back on shows them all again. |
| Shot aim guide | On | A line on the field showing where your shot is aimed. |
| Shot compass (HUD) | On | Small direction dial while you bat. |
| Field radar (HUD) | On | Mini-map of the fielders and the ball. |
| Sound effects | 80% | Bat, ball, crowd and umpire sounds. |
| Music | 60% | Menu music, innings-break and result jingles (0 mutes it). There's no music during play — the crowd takes over. |
| Retro pixels | On | Chunky 640x360 pixels. Off = smooth scaling and sharper text. |
| Fullscreen | Off | Window or fullscreen. |

---

## Project structure

```
project.godot            Project settings (main scene, autoloads, 640x360 viewport, Compatibility renderer)
icon.svg                 Project icon
scenes/                  Tiny scenes: one root node + script each (UI and 3D are built in code)
  main_menu, setup, match, result, world_cup   the game's screens
  hud_preview, setup_preview, menu_preview      dev previews of UI states
  nav_test, ui_shots                            dev test / screenshot scenes
scripts/autoload/        Singletons
  game.gd                Match setup, innings, settings (user://settings.cfg), scene changes,
                         clean quit, autotest flags and screenshot capture
  controls.gd            Registers keyboard + gamepad input actions, prompt names, aim vector
  touch.gd               Phones: turn-sideways screen, browser fullscreen, pausing when the player leaves
  sfx.gd                 Synthesised sound effects and the reactive crowd
  music.gd               Synthesised chiptune music (rendered on a worker thread)
scripts/core/            Rules and data (no nodes)
  teams.gd               8 fictional club teams
  nations.gd             10 World Cup nations with fictional players
  innings.gd             Scoring rules: runs, wickets, overs, extras, free hits, bowler limits
  ball_physics.gd        Deterministic delivery and ball-in-play physics
  shot_model.gd          Batting outcome from shot, aim and timing
  deliveries.gd          Every delivery, and each bowler's arm, pace, action and repertoire
  ai.gd                  CPU bowling, shot choice, bowler choice, aggression
  quick_sim.gd           Instant ball-by-ball simulator (Simulate options, World Cup)
  world_cup.gd           Groups, fixtures, points table, NRR, knockouts, super over, JSON save
  stats.gd, human_sim.gd Stats harness and a simulated human player for balancing
scripts/match/           The match scene
  match.gd               Match state machine: bowling, batting, running, fielding, run outs, sims
  camera_rig.gd          Cameras
  figure.gd              Low-poly cricketers with procedural animation
  field_builder.gd       Sky, ground, pitch, stumps, rope, boards, stands and crowd
  hud.gd, pause_menu.gd  HUD, overlays and the pause menu
  touch_pad.gd           On-screen stick and buttons for phones and tablets
  visual/                Mesh helpers, ball trail, and dev preview tools
scripts/ui/              Menus: main menu, setup + toss, result, scorecard, World Cup hub,
                         How to play, Controls, Settings, shared UI kit
tools/                   Headless tests and harnesses (see below)
notes/                   Development notes from the build
```

Coordinates in the match (metres): the pitch runs along Z, the striker's stumps are at z = -10.06,
the bowler's end at z = +10.06, +X is the leg side of a right-handed batter (the off side of a
left-hander), and the boundary is 62 m from the middle.

Left-handed batters are marked with `LH` as the sixth player field, and left-arm bowlers with `LA` as the seventh, in `teams.gd` and `nations.gd`. Field
layouts, CPU decisions, shots and batting poses are all written for a right-hander; `match.gd` mirrors
them for the batter on strike with `bat_side` (+1 right-hander, -1 left-hander).

---

## Developer tools and tests

All of these run from the project folder. Headless runs print a lot of
`Parameter "m" is null ... mesh_storage.h` errors: that's the headless dummy renderer and can be
ignored. Any `SCRIPT ERROR` line is a real bug.

**Run everything at once:** `tools/run_all_tests.sh` runs the whole suite below with timeouts, hides the
dummy-renderer noise and prints one PASS/FAIL line per test plus a summary (`RESULT: PASS`, exit code 0).
Options: `--quick` (skips the 20-over match and the 7-setup playtest matrix), `--fresh` (copies the
project to a temp folder without `.godot/`, imports it and tests the copy with an empty user folder,
like a first run), `--keep-logs`. To test another Godot version:
`GODOT=/path/to/Godot_v4.x_linux.x86_64 tools/run_all_tests.sh --fresh`. Takes about a minute.

| What | Command | Pass looks like |
|---|---|---|
| Whole suite | `tools/run_all_tests.sh` | `RESULT: PASS` |
| Compile every script (scripts/ and tools/), load every scene, audio checks | `godot --headless --path . res://tools/load_all.tscn` | `load_all done, failures: 0` |
| Browser build | `tools/build_web.sh` | `Web build ready in build/web` |
| Quick import check | `tools/check.sh` | no output |
| Full CPU v CPU match (~1 s) | `godot --headless --fixed-fps 30 --path . -- --autotest --overs=5` | `AUTOTEST RESULT: ...` |
| Same, as a World Cup fixture | add `--wc` to the line above | `WC AUTOTEST: ...` then `AUTOTEST RESULT: ...` |
| World Cup logic + screens | `godot --headless --path . res://tools/wc_test.tscn` | `WC TEST PASSED` |
| Simulator + roster checks | `godot --headless --path . res://tools/sim_test.tscn` | `SIM TEST PASSED` |
| Bowling variety (add `-- --table` to list every delivery) | `godot --headless --path . res://tools/bowling_test.tscn` | `BOWLING TEST PASSED` |
| Left-handed batters | `godot --headless --path . res://tools/left_hand_test.tscn` | `LEFT HAND TEST PASSED` |
| Batting feel (timing, aim, buttons, bat on ball) | `godot --headless --path . res://tools/batting_feel_test.tscn` | `BATTING FEEL TEST PASSED` |
| Touch controls and phone layouts | `godot --headless --path . res://tools/touch_test.tscn` | `TOUCH TEST PASSED` |
| Menu / overlay navigation | `godot --headless --path . res://scenes/nav_test.tscn` | `NAV TEST PASS` |
| Whole match played through real key presses | `godot --headless --fixed-fps 30 --path . res://tools/input_playtest.tscn` (env: `BATFIRST=0/1 OVERS=2 SEED=n SIMCPU=1 AUTORUN=1`) | `PLAYTEST PASS` |
| Playtest over several setups | `tools/input_playtest.sh` | `input playtest configs failed: 0` |
| Simulate flows in the match scene | `SIDE=-1 godot --headless --path . res://tools/integ_sim_test.tscn` | `SIMTEST exit: ... fails=0` |
| Balance / stats harness | `tools/stats.sh --matches=10 --overs=20 [--human-sim=bat\|bowl\|both] [--difficulty=0-2]` | a stats report |

Screenshots (needs a display; on a headless Linux box start one with `Xvfb :55 -screen 0 1280x720x24 &`):

```
DISPLAY=:55 godot --path . --rendering-driver opengl3 --audio-driver Dummy -- \
    --shots=/tmp/shots --every=0.8 --count=16 --scene=match
```

`--scene` can be `match`, `main_menu`, `setup`, `result`, `world_cup`, `hud_preview`,
`setup_preview` or `menu_preview`. Other screenshot tools (run them the same way:
`DISPLAY=:55 godot --path . --rendering-driver opengl3 --audio-driver Dummy <scene> -- <options>`):

- `res://scenes/ui_shots.tscn -- --out=/tmp/shots_ui [--part=menus|wc|match]` — every menu,
  World Cup view, overlay and HUD state.
- `res://scripts/match/visual/phase_shots.tscn -- --out=/tmp/phase --overs=2 --max=60` — every
  match phase (run-up, shot, chase, run out, wicket close-up ...). Add `--fixed-fps 30`.
- `res://scripts/match/visual/figure_preview.tscn -- --out=/tmp/fig` — the cricketer poses. Add `--motion=run` (or walk, jog,
  bat_run, stop, throw, dive, celebrate, pickup; with `--fixed-fps 60`) for a film strip of one movement, or
  `--delivery` for the view from behind the bowler (`--cam=x,y,z,lookx,looky,lookz,fov` tries another framing).

`wc_test`, `nav_test` and `ui_shots` back up and restore your real World Cup save.

### Dev-only files

These are kept because they're handy for development; the game never loads them, and none of them
runs anything in the editor (no `@tool` scripts, no editor plugins), so they can't affect importing or
playing. You can delete them if you want a smaller project — nothing in the game refers to them.

- `scenes/hud_preview.tscn`, `setup_preview.tscn`, `menu_preview.tscn` — previews of HUD and menu states.
- `scenes/nav_test.tscn`, `scenes/ui_shots.tscn` — menu navigation test and a menu screenshot tool.
- `scripts/match/visual/figure_preview.tscn`, `phase_shots.tscn`, `swing_sheet.tscn` — cricketer pose,
  match-phase and batting-swing screenshot tools.
- `tools/` — the headless tests (`*.tscn` + `*.gd`) and shell helpers (`*.sh`, Linux/macOS).
- `scripts/core/stats.gd`, `human_sim.gd` — balancing harness (used by `tools/stats.sh` and the
  `--autotest` / `--human-sim` flags, which only act when passed on the command line).
- `notes/` — development notes from the build.

The screenshot tools write PNGs to a folder in the user folder above (for example
`.../app_userdata/Crease Kings/shots_ui/`) unless you pass `--out=<folder>`; the `--shots=<folder>` flag
always takes a folder. If you run one of these scenes from the editor by mistake (F6), just close its window.

---

## Known issues and limitations

- One ground (day or floodlit evening), no weather or rain rules, and every bowler is right-handed.
- Matches are limited-overs only (up to 20 overs a side in the menus).
- There's no key rebinding screen yet; add bindings in Project Settings > Input Map if you need to.
- Godot 4.4 and newer can run the game inside the editor's **Game** tab ("embedded") instead of in its own
  window. It plays fine there, but the window is the size of the tab and the Fullscreen setting can't take
  over the screen. For the normal 1280x720 window, turn off embedding in the Game tab (its menu has an
  "Embed Game on Next Play" option) or run the project from the Project Manager / an export.
- On the very first run the music takes about a second to appear while it's synthesised in the
  background; that's expected.
- Some of the dev tools exit straight away and can print "ObjectDB instances leaked at exit"
  warnings in the console. They're harmless; the game itself (Quit button or closing the window)
  shuts its audio down first and exits cleanly.
- The desktop version has been run on Linux only and the browser version in Chromium only. There are no touch
  controls, so on a phone or tablet you can't play without a keyboard or gamepad attached.
- Rendering is deliberately simple (Compatibility renderer, low-poly meshes). Software rendering
  (for example in a VM) works but is slow.
