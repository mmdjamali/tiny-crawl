<p align="center"><img width="140" src="./.github/logo.png" alt="Tiny Crawl logo"/></p>
<p align="center">
  <img src="https://skillicons.dev/icons?i=lua" alt="Lua"/>
  <br/>
  <a href="https://love2d.org"><kbd>❤️ LÖVE 11.5</kbd></a>
  <a href="https://kenney.nl"><kbd>🎨 art by Kenney</kbd></a>
</p>

<br/><br/>

# 🗡️ Tiny Crawl

A tiny top-down pixel-art action roguelike made with [LÖVE](https://love2d.org).
Pick a mode on the title screen:
- **Hex island:** the ground is made of hexagons that fall after 30 seconds. Keep moving!
- **Endless:** one big forest and monsters that never stop coming. How long can you last?
- **Forest run:** clear each clearing, open the chest to win a random power, and take the path deeper into the woods.

<p align="center"><img width="800" src="./.github/screenshot.png" alt="Floor 4: the knight facing ghosts, spiders and a bat in a torch-lit room"/></p>

## ✨ Features

- 🗡️ **Sword and bow**, with a dash that dodges damage
- 👹 **A boss every 5th clearing** in Forest run, each with its own attacks
- 👥 **Two-player co-op** on one screen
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
| Pause | Esc / P | Esc / P | Start |
| See your powers | E / I | E / I | Back |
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
back up. Any left in a clearing are gathered automatically when you leave. Chests,
logs, barrels and beehives drop more.

### Endless mode

One player. Monsters get stronger and more numerous with time, not with your
power, so a good chest really puts you ahead. A crowd arrives every minute and a boss every 3
minutes. From 6:00 on, some hits take 2 health, and it keeps growing. You start with a free
chest, three more stand around the map, and bosses drop one. Arrows at the edge of the
screen point to chests (yellow) and the boss (red). Your longest run is saved.

### Hex island

One player, first version. Stepping on a hexagon starts its 30 second clock.
You don't see a timer: watch the ground. For the last 15 seconds cracks spread and it gets
darker. For the last 10 it also shakes and blinks, and a green arrow points to safe
ground. Then it falls with everything on it: chests and coins are lost, and monsters count as
kills and drop their coins next to you. Falling costs 2 health. There are 4 hexagons at a
time, and new ones rise around you.
Five biomes:
- **Forest:** the normal one.
- **Swamp:** mud slows you down, oozes split in two, rats and green ghosts.
- **Desert:** cactuses hurt whoever touches them (knock monsters into them!) and everything is faster.
- **Snowy forest:** lots of trees, so fights are tight, and monsters are tougher.
- **Frozen lake:** you slide on ice, and spirits come in packs of three.

Monsters get
stronger with time, like in endless mode. There are no bosses here yet.

### Chests and powers

A free chest drops when a clearing is safe, and some clearings have
another one from the start. Chests are free. Powers are
common, rare, epic or legendary, and they level up with no limit. Boss chests are never common. To open
a chest, stay in the circle around it for 1 second. If you step out, the ring empties
5 times slower than it fills, so you can come back and finish.

### Numbers

Hits show their damage (10 times the number in the code), and coins picked up
quickly add up.

### Hit streak

Every hit adds one, from your weapons and your powers, and you lose it after 1.25
seconds without a hit. At 25 hits you're ON FIRE and every kill drops a bonus coin; the fire
grows at 75 and turns blue at 150. Each of those levels also makes your sword and arrows hit
10% harder, up to 30%.

### Last chance

Damage that would kill you from 2 health or more leaves you at 1 instead. After that,
monsters drop potions more often (+10%) until you're back at half health. Only then can it
save you again.

### Close call

If the last enemy goes down at the same time as you, you get back up with
1 health.

### Bosses

Every 5th clearing is a boss arena. Forest 5 is Gruk the Cyclops (charges and
ground slams), forest 10 is Krakka the Red Crab (scuttles and spits orbs), and forest 15 is
Morveth the Hollow Shaman (teleports, rings of orbs, summons bats and slimes). After that
they return with more health. Each boss gets angry at half health. Dash through
shockwaves, hide behind trees, and slash orbs with the sword to destroy them.
A red glow at the way out means a boss is next.

## 👥 Two players

During a forest run, press START on a second gamepad to join (any gamepad
works if player 1 is on keyboard and mouse). Both play on the same screen and share gold.
Each player has their own health bar, weapon and arrows, and monsters chase whoever is
closest. A fallen player gets back up in the next clearing, and the run ends only when both
are down. Bosses have 50% more health with two players. Unplugging player 2's
controller makes them leave.

## 📦 Building

| Command | What it does |
|---|---|
| `make run` | Play on this computer |
| `make web` | Build the web version |
| `make serve` | Build the web version and serve it on `0.0.0.0:8000`, so phones on your network can play. Change the port with `PORT=9000` |
| `make android` | Build the Android app |
| `make mac` | Build the macOS app |
| `make all` | Build all three |
| `make clean` | Delete builds, but keep downloaded tools |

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

### Web

`python3 tools/build_web.py` makes `build/web`, a page you can put on any website (GitHub Pages,
Netlify...), and `build/TinyCrawl-web.zip`, the same thing ready for [itch.io](https://itch.io).
It uses [love.js](https://github.com/Davidobot/love.js). Opening `index.html` straight from your disk doesn't work.

### macOS

`python3 tools/build_mac.py` creates `build/TinyCrawl-macOS.zip`, a macOS app (unsigned: right-click, then Open the first time).

## 🤝 Contributing

Bug reports and pull requests are welcome. For anything larger than a small fix, open an
[issue](https://github.com/mmdjamali/tiny-crawl/issues) first so we can agree on the approach.

### Repo layout

| Path | What it is |
|---|---|
| `main.lua` | Draws at 320x180 and scales up to fill the window |
| `src/game.lua` | Game states, room flow, y-sorting, lighting, iris transition |
| `src/endless.lua` | Endless mode: the clock, monster waves, chests. Its tuning numbers are at the top |
| `src/island.lua` | Hex island: hexagon math, biomes, ground that cracks, falls and rises |
| `src/biomeart.lua` | Desert and snow pictures, drawn in code |
| `src/player.lua` | Movement, sword swing, dash, waddle/squash animation |
| `src/enemies.lua` | Monster types (slime, bat, spider, ghost) and their behaviors |
| `src/path.lua` | How monsters find their way around trees and logs |
| `src/boss.lua` | Bosses: a state machine of wind-up, attack and recover, plus shockwaves |
| `src/shots.lua` | The glowing orbs bosses throw |
| `src/arrows.lua` | Arrows: flight, sticking in walls, pickup, pixel drawing |
| `src/items.lua` | Coins, potions, chests |
| `src/powers.lua` | Every power you can win. Want to add one? Instructions are at the top |
| `src/roulette.lua` | The chest-opening spin |
| `src/powermenu.lua` | The screen that shows your powers |
| `src/room.lua` | Builds the forest clearing: ground, trees, wind, way out, fireflies, props, collision |
| `src/fx.lua` | Particles, screen shake, hit-stop, afterimages, floor stains |
| `src/touch.lua` | On-screen phone controls (joystick, buttons, auto-aim) |
| `src/input.lua` | Keyboard, mouse and gamepad, aim modes, rumble |
| `src/hud.lua` | Health bar under the hero, weapons, gold, forest counter |
| `src/crt.lua` | Old-TV shader (scanlines, curvature, glow), F2 toggles |
| `src/util.lua` | Math helpers, easing, springs |
| `src/assets.lua` | Sprite sheet, fonts, shaders, sounds (some synthesized in code) |
| `tools/` | Android, web and macOS build scripts, used by the `Makefile` |

## 📄 License

Code: [MIT](LICENSE). Art and sounds: [Kenney](https://kenney.nl), [CC0](assets/LICENSE-kenney.txt).
The bow, arrows, hearts, coins, torches and all effects are drawn in code.
