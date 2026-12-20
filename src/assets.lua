-- assets.lua: loads the sprite sheet, sounds, fonts and shaders once.
local assets = {}

assets.TILE = 16

-- Tile numbers inside assets/dungeon.png (12 columns x 11 rows, counted
-- left-to-right, top-to-bottom starting at 0). Naming them keeps the
-- rest of the code readable.
local biomeart = require("src.biomeart")
assets.T = {
    -- walls
    wallTL = 1, wallT = 2, wallTR = 3,
    wallL = 13, wallR = 15,
    wallBL = 25, wallB = 26, wallBR = 27,
    brick = 40, brickGrate = 28, banner = 29,
    doorClosed = 45, doorOpen = 9,
    -- floor
    floor = 48, floorDots = 49, floorRubble = 42,
    floorShadow = 50, floorShadow2 = 51,
    -- props
    barrel = 82, crate = 63, tomb = 65, cross = 64,
    chest = 89, chestOpen = 91,
    -- characters
    hero = 96, hero2 = 99,
    slime = 108, bat = 120, ghost = 121, spider = 122,
    -- items
    sword = 104, potion = 115,
    -- OUTDOORS: tiles from the second sheet, assets/town.png. Same layout,
    -- but we add 200 so both sheets can share one list of numbers.
    grass = 200, grassTufts = 201, grassFlowers = 202, stones = 243,
    bush = 205, tree = 228, treeGold = 227,
    tallTop = 204, tallBottom = 216,           -- a tall tree is two tiles
    tallTopGold = 203, tallBottomGold = 215,
    fern = 217, mushroom = 229,
    log = 306, hive = 294, post = 247,
    dirt = 212,   -- top-left of a 3x3 dirt patch (rows are 12 apart)
}

for name, id in pairs(biomeart.ids) do assets.T[name] = id end    -- desert and snow, from 400 up

function assets.load()
    -- Sprite sheet + one "quad" (a rectangle inside the image) per tile.
    assets.sheet = love.graphics.newImage("assets/dungeon.png")
    local sw, sh = assets.sheet:getDimensions()
    assets.quads = {}
    for i = 0, 131 do
        local cx, cy = i % 12, math.floor(i / 12)
        assets.quads[i] = love.graphics.newQuad(cx * 16, cy * 16, 16, 16, sw, sh)
    end

    assets.townSheet = love.graphics.newImage("assets/town.png")
    for i = 0, 131 do
        local cx, cy = i % 12, math.floor(i / 12)
        assets.quads[200 + i] = love.graphics.newQuad(cx * 16, cy * 16, 16, 16, assets.townSheet:getDimensions())
    end

    local biomeQuads
    assets.biomeSheet, biomeQuads = biomeart.make(love.image.newImageData("assets/dungeon.png"), love.image.newImageData("assets/town.png"))
    for id, quad in pairs(biomeQuads) do assets.quads[id] = quad end

    -- What you see behind everything: deep forest shade.
    assets.voidColor = { 0.1, 0.16, 0.13 }

    -- Sounds: every folder in assets/sfx is a group; we pick a random
    -- file from the group each time so repeated sounds don't get boring.
    assets.sfx = {}
    for _, group in ipairs(love.filesystem.getDirectoryItems("assets/sfx")) do
        local list = {}
        for _, file in ipairs(love.filesystem.getDirectoryItems("assets/sfx/" .. group)) do
            table.insert(list, love.audio.newSource("assets/sfx/" .. group .. "/" .. file, "static"))
        end
        assets.sfx[group] = list
    end

    -- The bow shot sound is generated in code (see below).
    assets.sfx.bowshoot = {}
    for i = 1, 3 do table.insert(assets.sfx.bowshoot, assets.synthBowShot(i)) end
    assets.sfx.bowpower = {}
    for i = 1, 2 do table.insert(assets.sfx.bowpower, assets.synthBowPower(i)) end
    assets.sfx.bowdraw = {}
    for i = 1, 3 do table.insert(assets.sfx.bowdraw, assets.synthBowDraw(i)) end
    assets.sfx.bowready = {}
    for i = 1, 2 do table.insert(assets.sfx.bowready, assets.synthBowReady(i)) end
    -- boss sounds
    assets.sfx.roar = { assets.synthRoar(1, 1.1), assets.synthRoar(2, 1.1) }
    assets.sfx.roarShort = { assets.synthRoar(3, 0.45), assets.synthRoar(4, 0.45) }
    assets.sfx.orb = {}
    for i = 1, 3 do table.insert(assets.sfx.orb, assets.synthOrb(i)) end

    -- chest wins: one fanfare per rarity, common to legendary
    for i = 1, 4 do assets.sfx["win" .. i] = { assets.synthWin(i) } end

    assets.music = {}
    for _, name in ipairs({ "start", "clear", "death" }) do
        assets.music[name] = love.audio.newSource("assets/music/" .. name .. ".ogg", "static")
    end

    assets.font = love.graphics.newFont(8, "mono")
    assets.bigFont = love.graphics.newFont(16, "mono")

    assets.tinyFont = assets.makeTinyFont()

    -- FIRE SHADER: runs once for every pixel of a rectangle and decides its
    -- color. How it works:
    --   1. start with a candle shape: round at the bottom, pointed at the top
    --   2. push it left and right with noise that scrolls upward. The higher
    --      up, the bigger the push, so the base stands still and the tip dances
    --   3. cut it into tongues with tall, thin noise that rises even faster
    --   4. snap the result to a few flat colors, darkest at the edge
    -- Size and seed are sneaked in through the drawing color (see drawFlame).
    -- That way many flames can be drawn in one go, each a different one.
    assets.fireShader = love.graphics.newShader([[
        extern number time;
        extern vec3 edge;       // dark outline
        extern vec3 outer;
        extern vec3 middle;
        extern vec3 core;

        number hash(vec2 p) { return fract(sin(dot(p, vec2(12.99, 78.23))) * 437.58); }
        number noise(vec2 p) {
            vec2 i = floor(p);
            vec2 f = fract(p);
            f = f * f * (3.0 - 2.0 * f);
            return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
                       mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
        }
        vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen) {
            number heat = color.r * 1.25;                   // 0 = out, 1 = huge
            number seed = color.g * 40.0;
            number x = (uv.x - 0.5) * 2.0;                  // -1 left .. 1 right
            number y = (1.0 - uv.y) / (0.35 + 0.6 * heat);  // 0 bottom .. 1 tip of the flame
            if (heat < 0.02) return vec4(0.0);

            // sway: big slow waves and small quick ones, stronger higher up
            x += (noise(vec2(x * 0.8 + 5.0 + seed, y * 1.6 - time * 1.5)) - 0.5) * y * 0.65;
            x += (noise(vec2(x * 2.0 + 9.0 + seed, y * 3.5 - time * 2.8)) - 0.5) * y * 0.4;

            // candle shape: how far inside are we? 1 = middle, 0 = edge
            number wide = (0.5 + 0.28 * heat) * sqrt(clamp((y + 0.02) * 7.0, 0.0, 1.0))
                        * pow(clamp(1.12 - y, 0.0, 1.0), 0.75);
            number inside = 1.0 - abs(x) / max(wide, 0.001);

            // tongues: noise stretched tall and rising
            number n = noise(vec2(x * 3.6 + seed, y * 1.9 - time * 2.6)) * 0.65
                     + noise(vec2(x * 7.5 + 3.0 + seed, y * 3.8 - time * 4.2)) * 0.35;
            number f = inside * 0.95 + (n - 0.55) * (0.35 + 1.25 * y) + 0.12 - y * 0.22;

            if (f < 0.1) return vec4(0.0);
            vec3 c = edge;
            if (f > 0.2) c = outer;
            if (f > 0.44) c = middle;
            if (f > 0.72) c = core;
            return vec4(c, 1.0);
        }
    ]])
    assets.pixel = love.graphics.newImage(love.image.newImageData(1, 1))     -- see-through: only for shaders
    local white = love.image.newImageData(1, 1)
    white:setPixel(0, 0, 1, 1, 1, 1)
    assets.white = love.graphics.newImage(white)      -- a white dot: stretch and color it to draw boxes in a batch

    -- Shader that turns a sprite white. Used for the "hit flash".
    assets.flashShader = love.graphics.newShader([[
        extern number amount;
        vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen) {
            vec4 px = Texel(tex, uv) * color;
            px.rgb = mix(px.rgb, vec3(1.0), amount);
            return px;
        }
    ]])

    -- A soft round glow texture used for lights.
    local size = 64
    local glow = love.image.newImageData(size, size)
    glow:mapPixel(function(x, y)
        local dx, dy = (x + 0.5) / size * 2 - 1, (y + 0.5) / size * 2 - 1
        local d = math.min(1, math.sqrt(dx * dx + dy * dy))
        local a = (1 - d) ^ 2
        return a, a, a, 1
    end)
    assets.glow = love.graphics.newImage(glow)
    assets.glow:setFilter("linear", "linear")
end

-- FIRE. Call startFire once, then drawFlame as often as you like, then
-- love.graphics.setShader() to go back to normal drawing.
local FIRE = {   -- dark edge, outer, middle, core
    { { 0.36, 0.06, 0.1 }, { 0.88, 0.22, 0.12 }, { 1, 0.56, 0.13 }, { 1, 0.9, 0.42 } },
    { { 0.07, 0.07, 0.38 }, { 0.16, 0.3, 0.92 }, { 0.25, 0.68, 1 }, { 0.82, 0.98, 1 } },   -- blue fire
}
local FIRE_PARTS = { "edge", "outer", "middle", "core" }

-- blue: 0 = orange fire, 1 = blue fire, or anything between.
function assets.fireColors(blue)
    local colors = {}
    for i = 1, 4 do
        local a, b = FIRE[1][i], FIRE[2][i]
        colors[i] = { a[1] + (b[1] - a[1]) * blue, a[2] + (b[2] - a[2]) * blue, a[3] + (b[3] - a[3]) * blue }
    end
    return colors
end

function assets.startFire(time, colors)
    local shader = assets.fireShader
    shader:send("time", time % 200)
    for i, part in ipairs(FIRE_PARTS) do shader:send(part, colors[i]) end
    love.graphics.setShader(shader)
end

-- One flame standing on (x, y). heat: 0 = out, 1 = huge. seed: 0..1
function assets.drawFlame(x, y, w, h, heat, seed)
    love.graphics.setColor(math.min(1, heat / 1.25), seed or 0, 0)
    love.graphics.draw(assets.pixel, math.floor(x - w / 2), math.floor(y - h), 0, w, h)
end

-- Turns pixel art written as text into a picture. Drawing the picture is one
-- step; drawing the text pixel by pixel would be about 60, every frame.
function assets.iconImage(rows, colors)
    local data = love.image.newImageData(#rows[1], #rows)
    for y = 1, #rows do
        for x = 1, #rows[y] do
            local c = colors[rows[y]:sub(x, x)]
            if c then data:setPixel(x - 1, y - 1, c[1], c[2], c[3], 1) end
        end
    end
    return love.graphics.newImage(data)
end

-- A 3x5 pixel font for damage numbers. LÖVE can turn a picture into a font:
-- glyphs side by side, with a column of one special color between them.
function assets.makeTinyFont()
    local glyphs = "0123456789+"
    local rows = {
        "### .#. ### ### #.# ### ### ### ### ### ...",
        "#.# ##. ..# ..# #.# #.. #.. ..# #.# #.# .#.",
        "#.# .#. ### .## ### ### ### .#. ### ### ###",
        "#.# .#. #.. ..# ..# ..# #.# .#. #.# ..# .#.",
        "### ### ### ### ..# ### ### .#. ### ### ...",
    }
    local w = #rows[1] + 2
    local data = love.image.newImageData(w, 5)
    for y = 0, 4 do
        for x = 0, w - 1 do
            local c = rows[y + 1]:sub(x, x)
            if x % 4 == 0 then data:setPixel(x, y, 1, 0, 1, 1)          -- separator
            elseif c == "#" then data:setPixel(x, y, 1, 1, 1, 1) end
        end
    end
    return love.graphics.newImageFont(data, glyphs, 1)   -- 1 = gap between letters
end

-- SYNTHESIZED SOUND: a soft bowstring "thwip", built sample by sample.
-- A sound is just a list of numbers between -1 and 1 (44100 per second).
-- We mix two things:
--   * a low "thrum": a sine wave sliding down in pitch, fading fast
--   * an air "whoosh": random noise, smoothed so it isn't hissy
function assets.synthBowShot(variant)
    local rate = 44100
    local duration = 0.2
    local count = math.floor(rate * duration)
    local data = love.sound.newSoundData(count, rate, 16, 1)
    local base = 150 + variant * 12           -- each variant a bit different
    local phase, smooth = 0, 0
    for i = 0, count - 1 do
        local t = i / rate
        local fadeIn = math.min(1, t / 0.003)   -- avoid a click at the start
        local freq = base - 50 * (t / duration)
        phase = phase + freq / rate * 2 * math.pi
        local thrum = (math.sin(phase) + 0.25 * math.sin(phase * 2)) * math.exp(-t * 24)
        smooth = smooth + (love.math.random() * 2 - 1 - smooth) * 0.12   -- low-pass filter
        local whoosh = smooth * math.min(1, t / 0.015) * math.exp(-t * 20) * 1.6
        data:setSample(i, (thrum * 0.5 + whoosh * 0.5) * fadeIn * 0.7)
    end
    return love.audio.newSource(data, "static")
end

-- SYNTHESIZED: the FULL-POWER shot. Four layers mixed together:
--   snap     a tiny crisp click when the string lets go
--   thump    deep wooden string "thoom" (two slightly detuned tones
--            beating against each other sound warmer than one)
--   whoosh   noise through a filter whose pitch sweeps high -> low,
--            like the arrow rushing away from you
--   shimmer  two faint chime notes that match the sparkle trail
function assets.synthBowPower(variant)
    local rate = 44100
    local duration = 0.5
    local count = math.floor(rate * duration)
    local samples = {}
    local detune = variant * 1.3

    local p1, p2, p3 = 0, 0, 0           -- oscillator phases
    local low, band = 0, 0               -- filter state (whoosh)
    local snapLp = 0                     -- filter state (snap)
    local peak = 0
    for i = 0, count - 1 do
        local t = i / rate

        -- SNAP: bright noise burst, gone in ~10ms
        local noise = love.math.random() * 2 - 1
        snapLp = snapLp + (noise - snapLp) * 0.5
        local snap = (noise - snapLp) * math.exp(-t * 350) * 0.9

        -- THUMP: ~105 Hz dropping a little, with a fast-fading overtone
        local f = 105 + detune - 18 * math.min(1, t / 0.15)
        p1 = p1 + f / rate * 2 * math.pi
        p2 = p2 + (f + 1.7) / rate * 2 * math.pi
        p3 = p3 + (f * 2.02) / rate * 2 * math.pi
        local attack = math.min(1, t / 0.004)
        local thump = (math.sin(p1) + math.sin(p2)) * 0.5 * math.exp(-t * 11) * attack
                    + math.sin(p3) * 0.35 * math.exp(-t * 28) * attack

        -- WHOOSH: band-pass filtered noise, center sweeping 2600 -> 350 Hz
        local center = 350 + 2250 * math.exp(-t * 7)
        local fc = 2 * math.sin(math.pi * center / rate)
        local high = noise - low - 0.6 * band
        band = band + fc * high
        low = low + fc * band
        local swell = math.min(1, t / 0.03) * math.exp(-t * 6.5)
        local whoosh = band * swell * 0.55

        -- SHIMMER: A6 + E7 chime, starting just after the snap
        local st = math.max(0, t - 0.02)
        local shimmer = (math.sin(st * 1760 * 2 * math.pi) + 0.7 * math.sin(st * 2637 * 2 * math.pi))
                      * math.exp(-st * 9) * math.min(1, st / 0.01) * 0.05

        local v = snap * 0.35 + thump * 0.6 + whoosh + shimmer
        v = math.tanh(v * 1.4)   -- soft saturation adds warmth
        samples[i] = v
        peak = math.max(peak, math.abs(v))
    end

    -- normalize, and fade the last 20ms so it ends cleanly
    local data = love.sound.newSoundData(count, rate, 16, 1)
    local gain = 0.75 / peak
    local fadeStart = count - math.floor(rate * 0.02)
    for i = 0, count - 1 do
        local fade = i > fadeStart and (count - i) / (count - fadeStart) or 1
        data:setSample(i, samples[i] * gain * fade)
    end
    return love.audio.newSource(data, "static")
end

-- RESONATOR: the building block of "wooden" sounds. Hit it with a tiny
-- impulse and it rings at one frequency, like tapping a piece of wood.
-- `decay` close to 1 = rings long, smaller = dull "tok".
local function resonator(freq, decay, rate)
    local r = { y1 = 0, y2 = 0 }
    function r:set(f)
        self.a1 = 2 * decay * math.cos(2 * math.pi * f / rate)
        self.a2 = -decay * decay
    end
    r:set(freq)
    function r:step(x)
        local y = self.a1 * self.y1 + self.a2 * self.y2 + x
        self.y2, self.y1 = self.y1, y
        return y
    end
    return r
end

-- Turn a table of samples into a sound: normalize to `level` and
-- fade the last few ms so it never ends with a click.
local function toSource(samples, count, rate, level)
    local peak = 0
    for i = 0, count - 1 do peak = math.max(peak, math.abs(samples[i])) end
    local data = love.sound.newSoundData(count, rate, 16, 1)
    local gain = level / math.max(peak, 1e-6)
    local fadeStart = count - math.floor(rate * 0.015)
    for i = 0, count - 1 do
        local fade = i > fadeStart and (count - i) / (count - fadeStart) or 1
        data:setSample(i, samples[i] * gain * fade)
    end
    return love.audio.newSource(data, "static")
end

-- SYNTHESIZED: pulling the bow back. A wooden "cre-e-e-eak" that
-- tightens as you pull:
--   creak    wood bending is really thousands of tiny stick-slip
--            "ticks". We fire random ticks into two wooden resonators;
--            the ticks get faster and the pitch rises as tension builds
--   stretch  a faint low groan of the string and limbs under load
-- Lasts about as long as the draw (~0.45s), then fades while you hold.
function assets.synthBowDraw(variant)
    local rate = 44100
    local pull = 0.45                         -- time to full tension
    local duration = 0.75
    local count = math.floor(rate * duration)
    local samples = {}
    local bodyA = resonator(480, 0.996, rate) -- the wooden limbs
    local bodyB = resonator(1250, 0.993, rate)
    local groan = resonator(170, 0.998, rate)
    local tone = 1 + (variant - 2) * 0.06     -- each variant a bit different
    local tick, smooth = 0, 0
    for i = 0, count - 1 do
        local t = i / rate
        local p = math.min(1, t / pull)       -- 0..1 tension
        bodyA:set((480 + 260 * p) * tone)
        bodyB:set((1250 + 450 * p) * tone)
        groan:set((150 + 70 * p) * tone)

        -- stick-slip ticks: ~30/s when loose, ~220/s at full tension,
        -- with random spacing and strength (that's what makes it "wood")
        local tickRate = 30 + 190 * p * p
        if love.math.random() < tickRate / rate then
            tick = (0.4 + 0.6 * love.math.random()) * (love.math.random() < 0.5 and -1 or 1)
        else
            tick = tick * 0.6                 -- each tick is a tiny spike
        end
        local creak = bodyA:step(tick) * 0.004 + bodyB:step(tick) * 0.0025

        -- stretch: smoothed noise ringing a low resonator
        smooth = smooth + (love.math.random() * 2 - 1 - smooth) * 0.05
        local stretch = groan:step(smooth * 0.0015) * (0.3 + 0.7 * p)

        -- envelope: swell in, get louder with tension, fade while holding
        local env = math.min(1, t / 0.03) * (0.35 + 0.65 * p)
        if t > pull then env = env * math.exp(-(t - pull) * 7) end
        samples[i] = math.tanh((creak + stretch * 0.6) * 2) * env
    end
    return toSource(samples, count, rate, 0.6)
end

-- SYNTHESIZED: the bow reaching full draw. A solid wooden "tok"
-- (like a latch clicking into place) plus a faint taut-string "ting".
function assets.synthBowReady(variant)
    local rate = 44100
    local count = math.floor(rate * 0.25)
    local samples = {}
    local lo = resonator(820 + variant * 40, 0.990, rate)
    local hi = resonator(2300 + variant * 90, 0.982, rate)
    local lo2 = resonator(640 + variant * 30, 0.988, rate)
    for i = 0, count - 1 do
        local t = i / rate
        -- two quick ticks 25ms apart: "t-tok", the second one heavier
        local x = 0
        if i == 0 then x = 0.5 end
        if i == math.floor(rate * 0.025) then x = 1 end
        local tok = lo:step(x) * 0.06 + hi:step(x) * 0.03 + lo2:step(x * (t > 0.02 and 1 or 0)) * 0.05
        local ting = math.sin(t * 1568 * 2 * math.pi) * math.exp(-t * 14) * math.min(1, t / 0.005) * 0.12
        samples[i] = math.tanh(tok * 3) + ting
    end
    return toSource(samples, count, rate, 0.7)
end

-- SYNTHESIZED: slot machine win bells. Each note is a bell (a sine plus two
-- quieter, higher ones) and they run up a happy major chord. Rarer wins
-- play more notes, and the top two end on a chord that rings out.
function assets.synthWin(order)
    local rate = 44100
    local steps = ({ { 0, 7 }, { 0, 4, 7, 12 }, { 0, 4, 7, 12, 16, 19, 24 },
        { 0, 4, 7, 12, 7, 12, 16, 19, 16, 19, 24, 28, 24, 28, 31, 36 } })[order]
    local gap = order == 4 and 0.075 or 0.07
    local notes = {}
    for i, s in ipairs(steps) do notes[i] = { at = (i - 1) * gap, semi = s, ring = 9 } end
    if order >= 3 then
        for _, s in ipairs({ 12, 16, 19, 24 }) do table.insert(notes, { at = #steps * gap, semi = s, ring = 3 }) end
    end
    local duration = #steps * gap + ({ 0.35, 0.5, 1.1, 1.6 })[order]
    local count = math.floor(rate * duration)
    local samples = {}
    for i = 0, count - 1 do samples[i] = 0 end
    for _, n in ipairs(notes) do
        local w = 523.25 * 2 ^ (n.semi / 12) * 2 * math.pi   -- 523 Hz is the note C5
        for i = math.floor(n.at * rate), count - 1 do
            local t = i / rate - n.at
            local env = math.exp(-t * n.ring) * math.min(1, t / 0.003)
            samples[i] = samples[i] + env * (math.sin(w * t) + 0.35 * math.sin(w * 2 * t) + 0.15 * math.sin(w * 3.01 * t))
        end
    end
    return toSource(samples, count, rate, 0.6)
end

-- SYNTHESIZED: a monster ROAR. A buzzy low "sawtooth" wave (rich in
-- harmonics, like a throat) plus rough noise, both run through a
-- low-pass filter so it rumbles instead of hissing. A fast wobble in
-- volume (tremolo) makes it sound like a growl.
function assets.synthRoar(variant, duration)
    local rate = 44100
    local count = math.floor(rate * duration)
    local samples, peak = {}, 0
    local phase, lp1, lp2, noiseLp = 0, 0, 0, 0
    local base = 62 + variant * 5
    for i = 0, count - 1 do
        local t = i / rate
        local u = t / duration
        -- swell in, hold, die away
        local env = math.min(1, t / 0.07) * (1 - u) ^ 1.4
        -- pitch rises a little, then sags: "rrrAAAWWrr"
        local freq = base * (1 + 0.35 * math.sin(math.min(1, u * 1.3) * math.pi)) * (1 - 0.2 * u)
        phase = (phase + freq / rate) % 1
        local saw = phase * 2 - 1
        noiseLp = noiseLp + ((love.math.random() * 2 - 1) - noiseLp) * 0.15
        local growl = 0.65 + 0.35 * math.sin(t * 2 * math.pi * (23 + variant * 2) + math.sin(t * 9) * 2)
        local raw = (saw * 0.8 + noiseLp * 0.9) * growl
        -- two filters in a row: smoother, darker sound
        local cut = 0.05 + 0.06 * math.sin(math.min(1, u * 1.3) * math.pi)
        lp1 = lp1 + (raw - lp1) * cut
        lp2 = lp2 + (lp1 - lp2) * cut
        local v = math.tanh(lp2 * 3) * env
        samples[i] = v
        peak = math.max(peak, math.abs(v))
    end
    local data = love.sound.newSoundData(count, rate, 16, 1)
    local gain = 0.6 / math.max(peak, 0.001)
    for i = 0, count - 1 do data:setSample(i, samples[i] * gain) end
    return love.audio.newSource(data, "static")
end

-- SYNTHESIZED: a soft magic "fwoop" when a boss throws orbs.
-- A sine whose pitch slides down quickly, with a gentle start.
function assets.synthOrb(variant)
    local rate = 44100
    local duration = 0.22
    local count = math.floor(rate * duration)
    local data = love.sound.newSoundData(count, rate, 16, 1)
    local phase = 0
    local top = 520 + variant * 60
    for i = 0, count - 1 do
        local t = i / rate
        local u = t / duration
        local freq = top * (1 - 0.65 * u ^ 0.6)
        phase = phase + freq / rate * 2 * math.pi
        local env = math.min(1, t / 0.012) * (1 - u) ^ 2
        local v = (math.sin(phase) + 0.3 * math.sin(phase * 1.5)) * env
        data:setSample(i, v * 0.32)
    end
    return love.audio.newSource(data, "static")
end

-- Play a random sound from a group with a slightly random pitch.
-- `pitch` shifts the base pitch (1 = normal). Returns the playing source,
-- so the caller can stop it early.
local lastPlayed = {}
local soundRng = love.math.newRandomGenerator(os.time())
function assets.play(name, volume, pitchVariation, pitch)
    local list = assets.sfx[name]
    if not list or #list == 0 then return end
    -- Don't stack the same sound many times in the same instant:
    -- that's what makes spammy sounds painful.
    local now = love.timer.getTime()
    if lastPlayed[name] and now - lastPlayed[name] < 0.045 then return end
    lastPlayed[name] = now
    -- own random generator: sounds skip on real time, so they mustn't touch
    -- the game's random numbers (so a run can be replayed exactly)
    local src = list[soundRng:random(#list)]:clone()
    src:setVolume(volume or 1)
    src:setPitch((pitch or 1) + (soundRng:random() * 2 - 1) * (pitchVariation or 0.1))
    src:play()
    return src
end

function assets.jingle(name, volume)
    local src = assets.music[name]
    src:stop()
    src:setVolume(volume or 0.6)
    src:play()
end

-- Which image a tile number lives in.
function assets.sheetFor(id)
    return id >= 400 and assets.biomeSheet or id >= 200 and assets.townSheet or assets.sheet
end

-- Draw a tile. By default its origin is the bottom-center, which is where
-- a character's feet are. Scaling then squashes "into the floor".
-- `lean` slants the tile sideways (feet stay put): used for wind.
function assets.draw(id, x, y, r, sx, sy, ox, oy, lean)
    love.graphics.draw(assets.sheetFor(id), assets.quads[id], x, y, r or 0, sx or 1, sy or 1, ox or 8, oy or 16, lean or 0)
end

-- Draw a tile with a white flash on top (amount 0..1).
function assets.drawFlash(amount, ...)
    if amount > 0 then
        love.graphics.setShader(assets.flashShader)
        assets.flashShader:send("amount", amount)
        assets.draw(...)
        love.graphics.setShader()
    else
        assets.draw(...)
    end
end

-- Soft blob shadow under a character. `z` is height above the floor.
function assets.shadow(x, y, w, z)
    local s = 1 / (1 + (z or 0) * 0.04)
    love.graphics.setColor(0, 0, 0, 0.35 * s)
    love.graphics.ellipse("fill", math.floor(x + 0.5), math.floor(y + 0.5), w * s, w * 0.4 * s)
    love.graphics.setColor(1, 1, 1, 1)
end

return assets
