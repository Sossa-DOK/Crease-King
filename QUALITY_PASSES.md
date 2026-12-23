# Crease Kings: build and quality pass log

A short record of how the game was built and checked on 23 December 2026. More detail on each fix is in the
code comments and the README.

## Build
- **Core:** a 3D low-poly match engine with deterministic ball physics, timed batting with aim/loft/defend,
  bowling with a line-and-length marker and an accuracy meter, AI fielding (chase, catch, dive, throw, run outs),
  running between the wickets, a full scoring model (extras, free hits, bowler quotas) and CPU batting/bowling AI.
- **Round 1:** sunny retro look and a stadium with about 5,000 crowd figures drawn cheaply; animated cricketers;
  menus, setup and toss, How to play, Controls and Settings; an HUD with a radar and shot compass; original
  synthesised sound effects and chiptune music; gameplay tuned with a stats harness.
- **Round 2:** animations, umpire signals and sounds wired into the match; Simulate options
  (CPU's innings, your innings, to end of over, rest of match); World Cup mode with 10 nations (fictional
  players), two groups of five, net run rate, semis, final and saves.

## Quality pass 1
- Pause could not be resumed with Esc/Start; fixed.
- Follow camera on straight sixes and skied catches; wicket close-ups; fielders face the ball; feet no longer slide.
- Automatic alternate kits when two teams' colours clash.
- World Cup saves hardened against bad or partial data; super over rules; correct team orientation when recording.
- Navigation test rebuilt to find buttons by name; mashing A can no longer skip screens; banners moved off the run-up.
- An input-driven playtest now plays whole matches with simulated key presses (bowling first and batting first).
- Gameplay: slow ex-bowlers, grounded "sixes", teleporting receivers and stumping off a wide fixed; strike rotation improved.
- 14 player names changed to stay clearly fictional.

## Quality pass 2
- Delivery camera reframed so the batter is about 69 px tall at 640x360; non-striker and umpire moved out of the way.
- Shot-specific batting swings (drive, loft, pull, cut, glance, defence, leave) timed to meet the ball.
- First-match tips, clearer How to play wording, long names no longer clipped.
- World Cup result saved as soon as the result screen opens; the hub plays the menu theme again.
- README written; settings robust to bad values.

## Quality pass 3
- No-ball and run-out edge cases (played on off a no-ball, run-out credit, chase ending on a no-ball).
- Field presets for the human bowler (Balanced / Attacking / Defensive).
- HUD kept clear of the batter, keeper, ball and run-up; meter and timing bar moved.
- Bails land on the turf; spinners have a shorter, slower run-up; swing timing passed explicitly.
- Tested on fresh copies with Godot 4.3, 4.4.1, 4.6.3 and 4.8; `tools/run_all_tests.sh` added.

## Extra polish
- CPU games lose a realistic number of wickets (about 6-7 per 20-over innings).
- Floodlit evening matches (Settings > Time of day).
- An independent player's-eye review, followed by: lofted shots rebalanced against ground shots, simulated CPU
  innings following difficulty, early run calls accepted, plumb LBWs given, World Cup scores shown in batting
  order, clearer HUD labels, a team renamed, and the computer no longer running silly threes.

Final test suite: 17/17 passing.
