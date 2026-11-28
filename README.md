# Tiny Crawl

A tiny top-down dungeon crawler made with [LÖVE](https://love2d.org) 11.5.
Clear each room, open the chest, and take the door down to the next floor.

Run it with `love .` from this folder.

| Action | Keyboard | Keyboard + mouse | Gamepad |
|---|---|---|---|
| Move | WASD / arrows | WASD | left stick / d-pad |
| Aim | walk direction | mouse cursor | right stick (or walk direction) |
| Attack | J / X / Space | left click | X / RB / RT |
| Dash (dodges damage) | K / C / Left Shift | right click | A / B / LB / LT |
| Swap sword / bow | Q / Tab | mouse wheel or Q | Y |
| Pause | Esc / P | Esc / P | Start / Back |
| Fullscreen | F11 | F11 | |
| Old-TV (CRT) effect on/off | F2 | F2 | |

**Bow:** hold attack to draw, release to shoot. A full draw (it sparkles) fires a
2-damage arrow that pierces through enemies. Arrows stick in walls and can be picked
back up. Any left in a room are gathered automatically when you leave. Chests and
barrels drop more.

**Bosses:** every 5th floor is a boss arena. Floor 5 is Gruk the Cyclops (charges and
ground slams), floor 10 is Krakka the Red Crab (scuttles and spits orbs), and floor 15 is
Morveth the Hollow Shaman (teleports, rings of orbs, summons bats and slimes). After that
they return with more health. Each boss gets angry at half health. Dash through
shockwaves, hide behind tombstones, and slash orbs with the sword to destroy them.
A red glow behind the door means a boss is next.

**Two players:** during a run, press START on a second gamepad to join (any gamepad
works if player 1 is on keyboard and mouse). Both play on the same screen and share gold.
Each player has their own hearts, weapon and arrows, and monsters chase whoever is
closest. A fallen player gets back up in the next room, and the run ends only when both
are down. Bosses have 50% more health with two players. Unplugging player 2's
controller makes them leave.

**LAN co-op:** on two computers on the same network, pick HOST LAN GAME on one. The other
lists it on the title screen as `JOIN <ip>`; pick it. If it doesn't show up (some routers
block this), pick JOIN BY IP and type the host's address, or run `love . join <host IP>`.
The host is player 1. A LAN game can't be paused; Esc leaves it.

The game switches between these automatically, based on what you last touched.
On-screen prompts change to match, and the controller rumbles on hits.

## Code map
- `main.lua`: pixel-perfect scaling (draws at 320x180, scales up by a whole number)
- `src/game.lua`: game states, room flow, y-sorting, lighting, iris transition
- `src/player.lua`: movement, sword swing, dash, waddle/squash animation
- `src/enemies.lua`: monster types (slime, bat, spider, ghost) and their behaviors
- `src/boss.lua`: bosses: a state machine of wind-up, attack and recover, plus shockwaves
- `src/shots.lua`: the glowing orbs bosses throw
- `src/arrows.lua`: arrows: flight, sticking in walls, pickup, pixel drawing
- `src/items.lua`: coins, potions, chests
- `src/room.lua`: room building, collision, door, torches, breakable props
- `src/fx.lua`: particles, screen shake, hit-stop, afterimages, floor stains
- `src/touch.lua`: on-screen phone controls (joystick, buttons, auto-aim)
- `src/input.lua`: keyboard, mouse and gamepad, aim modes, rumble
- `src/hud.lua`: hearts, gold, floor counter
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
`build/TinyCrawl-android.apk` made from LÖVE's official embed APK.

For the APK, download these into `build/cache` first and rename them as shown:

| Save as | From |
|---|---|
| `tools/apktool.jar` | [Apktool releases](https://github.com/iBotPeaches/Apktool/releases) |
| `tools/uber-apk-signer.jar` | [uber-apk-signer releases](https://github.com/patrickfav/uber-apk-signer/releases) |
| `love-android/love-embed.apk` | embed APK from [love-android releases](https://github.com/love2d/love-android/releases) (11.5) |

The APK is signed with a test key. With Pillow installed (`pip install pillow`) it
gets the game's own icon.

### macOS

`python3 tools/build_mac.py` creates `build/TinyCrawl-macOS.zip`, a macOS app (unsigned: right-click, then Open the first time).

## License
Code: [MIT](LICENSE). Kenney art and sounds: [CC0](assets/LICENSE-kenney.txt).
