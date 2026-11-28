<p align="center"><img width="140" src="./.github/logo.png" alt="Tiny Crawl logo"/></p>
<p align="center">
  <img src="https://skillicons.dev/icons?i=lua" alt="Lua"/>
  <br/>
  <a href="https://love2d.org"><kbd>❤️ LÖVE 11.5</kbd></a>
  <a href="https://kenney.nl"><kbd>🎨 art by Kenney</kbd></a>
</p>

<br/><br/>

# 🗡️ Tiny Crawl

A tiny top-down pixel-art dungeon crawler made with [LÖVE](https://love2d.org).
Clear each room, open the chest, and take the door down to the next floor.

<p align="center"><img width="800" src="./.github/screenshot.png" alt="Floor 4: the knight facing ghosts, spiders and a bat in a torch-lit room"/></p>

## ✨ Features

- 🗡️ **Sword and bow**, with a dash that dodges damage
- 👹 **A boss every 5th floor**, each with its own attacks
- 👥 **Two-player co-op**, on one screen or over LAN
- 🎮 **Keyboard, mouse, gamepad and touch** controls
- 📺 **Old-TV (CRT) effect** you can toggle

## 📥 Run it

Install [LÖVE 11.5](https://love2d.org), then:

```sh
git clone https://github.com/mmdjamali/tiny-crawl.git
cd tiny-crawl
love .
```

## 🎮 Controls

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

The game switches between these automatically, based on what you last touched.
On-screen prompts change to match, and the controller rumbles on hits.

### Phone (touch)

Left half of the screen: a joystick appears under your thumb. Right side: ATTACK
(tap = auto-aim at the nearest enemy, drag = aim yourself, hold = draw the bow),
DASH, SWAP and PAUSE. The pause screen has a TV-effect toggle.

## ⚔️ How to play

### Bow

Hold attack to draw, release to shoot. A full draw (it sparkles) fires a
2-damage arrow that pierces through enemies. Arrows stick in walls and can be picked
back up. Any left in a room are gathered automatically when you leave. Chests and
barrels drop more.

### Bosses

Every 5th floor is a boss arena. Floor 5 is Gruk the Cyclops (charges and
ground slams), floor 10 is Krakka the Red Crab (scuttles and spits orbs), and floor 15 is
Morveth the Hollow Shaman (teleports, rings of orbs, summons bats and slimes). After that
they return with more health. Each boss gets angry at half health. Dash through
shockwaves, hide behind tombstones, and slash orbs with the sword to destroy them.
A red glow behind the door means a boss is next.

## 👥 Two players

### Same screen

During a run, press START on a second gamepad to join (any gamepad
works if player 1 is on keyboard and mouse). Both play on the same screen and share gold.
Each player has their own hearts, weapon and arrows, and monsters chase whoever is
closest. A fallen player gets back up in the next room, and the run ends only when both
are down. Bosses have 50% more health with two players. Unplugging player 2's
controller makes them leave.

### LAN co-op

On two computers on the same network, pick HOST LAN GAME on one. The other
lists it on the title screen as `JOIN <ip>`; pick it. If it doesn't show up (some routers
block this), pick JOIN BY IP and type the host's address, or run `love . join <host IP>`.
The host is player 1. A LAN game can't be paused; Esc leaves it.

## 📦 Building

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

## 🤝 Contributing

Bug reports and pull requests are welcome. For anything larger than a small fix, open an
[issue](https://github.com/mmdjamali/tiny-crawl/issues) first so we can agree on the approach.

### Repo layout

| Path | What it is |
|---|---|
| `main.lua` | Pixel-perfect scaling (draws at 320x180, scales up by a whole number) |
| `src/game.lua` | Game states, room flow, y-sorting, lighting, iris transition |
| `src/player.lua` | Movement, sword swing, dash, waddle/squash animation |
| `src/enemies.lua` | Monster types (slime, bat, spider, ghost) and their behaviors |
| `src/boss.lua` | Bosses: a state machine of wind-up, attack and recover, plus shockwaves |
| `src/shots.lua` | The glowing orbs bosses throw |
| `src/arrows.lua` | Arrows: flight, sticking in walls, pickup, pixel drawing |
| `src/items.lua` | Coins, potions, chests |
| `src/room.lua` | Room building, collision, door, torches, breakable props |
| `src/fx.lua` | Particles, screen shake, hit-stop, afterimages, floor stains |
| `src/touch.lua` | On-screen phone controls (joystick, buttons, auto-aim) |
| `src/input.lua` | Keyboard, mouse and gamepad, aim modes, rumble |
| `src/hud.lua` | Hearts, gold, floor counter |
| `src/crt.lua` | Old-TV shader (scanlines, curvature, glow), F2 toggles |
| `src/util.lua` | Math helpers, easing, springs |
| `src/net.lua` | Two players over LAN, in lockstep |
| `src/assets.lua` | Sprite sheet, fonts, shaders, sounds (some synthesized in code) |
| `tools/` | Android and macOS build scripts |

## 📄 License

Code: [MIT](LICENSE). Art and sounds: [Kenney](https://kenney.nl), [CC0](assets/LICENSE-kenney.txt).
The bow, arrows, hearts, coins, torches and all effects are drawn in code.
