# Tiny Crawl

A tiny top-down action roguelike made with [LÖVE](https://love2d.org) 11.5.
Pick a mode on the title screen:
- **Hex island:** the ground is made of hexagons that fall after a minute. Keep moving!
- **Endless:** one big forest and monsters that never stop coming. How long can you last?
- **Forest run:** clear each clearing, open the chest to win a random power, and take the path deeper into the woods.

Run it with `love .` from this folder.

| Action | Keyboard | Keyboard + mouse | Gamepad |
|---|---|---|---|
| Move | WASD / arrows | WASD | left stick / d-pad |
| Aim | walk direction | mouse cursor | right stick (or walk direction) |
| Attack | J / X / Space | left click | X / RB / RT |
| Dash (dodges damage) | K / C / Left Shift | right click | A / B / LB / LT |
| Swap sword / bow | Q / Tab | mouse wheel or Q | Y |
| Pause | Esc / P | Esc / P | Start |
| Open a chest | F | F | Y (next to it) |
| See your powers | E / I | E / I | Back |
| Fullscreen | F11 | F11 | |
| Old-TV (CRT) effect on/off | F2 | F2 | |

**Bow:** hold attack to draw, release to shoot. A full draw (it sparkles) fires a
2-damage arrow that pierces through enemies. Arrows stick in walls and can be picked
back up. Any left in a clearing are gathered automatically when you leave. Chests,
logs, barrels and beehives drop more.

**Endless mode** (one player): monsters get stronger and more numerous with time, not with your
power, so a good chest really puts you ahead. A crowd arrives every minute and a boss every 3
minutes. From 6:00 on, some hits take 2 health, and it keeps growing. You start with a free
chest, three more are for sale around the map, and bosses drop one. Arrows at the edge of the
screen point to chests (yellow: you can afford it) and the boss (red). Your longest run is saved.

**Hex island** (one player, first version): stepping on a hexagon starts its 60 second clock
(GROUND, at the top). For the last 15 it cracks and shakes, and a green arrow points to safe
ground. Then it falls with everything on it: chests and coins are lost, and monsters count as
kills and drop their coins next to you. Falling costs 2 health. New hexagons rise around you.
Five biomes:
- **Forest:** the normal one.
- **Swamp:** mud slows you down, oozes split in two, rats and green ghosts.
- **Desert:** cactuses hurt whoever touches them (knock monsters into them!) and everything is faster.
- **Snowy forest:** lots of trees, so fights are tight, and monsters are tougher.
- **Frozen lake:** you slide on ice, and spirits come in packs of three.

Monsters get
stronger with time, like in endless mode. There are no bosses here yet.

**Chests and powers:** a free chest drops when a clearing is safe, and some clearings have
another one you can buy with gold. Each one you buy makes the next cost more. Powers are
common, rare, epic or legendary, and they level up with no limit. Boss chests are never common. Stand next to
one and press F to open it.

**Numbers:** hits show their damage (10 times the number in the code), and coins picked up
quickly add up.

**Hit streak:** every hit adds one, from your weapons and your powers, and you lose it after 1
second without a hit. At 25 hits you're ON FIRE and every kill drops a bonus coin; the fire
grows at 75 and turns blue at 150.

**Close call:** if the last enemy goes down at the same time as you, you get back up with
1 health.

**Bosses:** every 5th clearing is a boss arena. Forest 5 is Gruk the Cyclops (charges and
ground slams), forest 10 is Krakka the Red Crab (scuttles and spits orbs), and forest 15 is
Morveth the Hollow Shaman (teleports, rings of orbs, summons bats and slimes). After that
they return with more health. Each boss gets angry at half health. Dash through
shockwaves, hide behind trees, and slash orbs with the sword to destroy them.
A red glow at the way out means a boss is next.

**Two players:** during a forest run, press START on a second gamepad to join (any gamepad
works if player 1 is on keyboard and mouse). Both play on the same screen and share gold.
Each player has their own health bar, weapon and arrows, and monsters chase whoever is
closest. A fallen player gets back up in the next clearing, and the run ends only when both
are down. Bosses have 50% more health with two players. Unplugging player 2's
controller makes them leave.

The game switches between these automatically, based on what you last touched.
On-screen prompts change to match, and the controller rumbles on hits.

## Code map
- `main.lua`: pixel-perfect scaling (draws at 320x180, scales up by a whole number)
- `src/game.lua`: game states, room flow, y-sorting, lighting, iris transition
- `src/endless.lua`: endless mode: the clock, monster waves, chests. Its tuning numbers are at the top
- `src/island.lua`: hex island: hexagon math, biomes, ground that cracks, falls and rises
- `src/biomeart.lua`: desert and snow pictures, drawn in code
- `src/player.lua`: movement, sword swing, dash, waddle/squash animation
- `src/enemies.lua`: monster types (slime, bat, spider, ghost) and their behaviors
- `src/path.lua`: how monsters find their way around trees and logs
- `src/boss.lua`: bosses: a state machine of wind-up, attack and recover, plus shockwaves
- `src/shots.lua`: the glowing orbs bosses throw
- `src/arrows.lua`: arrows: flight, sticking in walls, pickup, pixel drawing
- `src/items.lua`: coins, potions, chests
- `src/powers.lua`: every power you can win. Want to add one? Instructions are at the top
- `src/roulette.lua`: the chest-opening spin
- `src/powermenu.lua`: the screen that shows your powers
- `src/room.lua`: builds the forest clearing: ground, trees, wind, way out, fireflies, props, collision
- `src/fx.lua`: particles, screen shake, hit-stop, afterimages, floor stains
- `src/touch.lua`: on-screen phone controls (joystick, buttons, auto-aim)
- `src/input.lua`: keyboard, mouse and gamepad, aim modes, rumble
- `src/hud.lua`: health bar under the hero, weapons, gold, forest counter
- `src/crt.lua`: old-TV shader (scanlines, curvature, glow), F2 toggles
- `src/util.lua`: math helpers, easing, springs

Art and sounds: [Kenney](https://kenney.nl) (CC0). The bow, arrows, hearts, coins, torches
and all effects are drawn in code.

## Building

### Phone (touch) controls
Left half of the screen: a joystick appears under your thumb. Right side: ATTACK
(tap = auto-aim at the nearest enemy, drag = aim yourself, hold = draw the bow),
DASH, SWAP and PAUSE. The pause screen has a TV-effect toggle.

### Android
`python3 tools/build_android.py` makes `build/TinyCrawl.love` (open it with the
"LÖVE for Android" app for a quick test) and, if Java 17 is available, a real
`build/TinyCrawl-android.apk` made from LÖVE's official embed APK. See the top of
the script for the tools it expects in `build/cache`.

### macOS

`python3 tools/build_mac.py` creates `build/TinyCrawl-macOS.zip`, a macOS app (unsigned: right-click, then Open the first time).
