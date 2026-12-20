-- fx.lua: "juice" — particles, screen shake, hit-stop, afterimages,
-- shockwave rings, floor stains and floating text.
-- None of this changes gameplay, but it's what makes hits feel good.
local util = require("src.util")
local assets = require("src.assets")

local fx = {}

function fx.reset()
    fx.particles = {}
    fx.stains = {}     -- marks left on the floor (cleared each room)
    fx.ghosts = {}     -- dash afterimages
    fx.rings = {}      -- expanding circles
    fx.texts = {}      -- floating "+1" etc.
    fx.numbers = {}    -- damage numbers and coin combos
    fx.trauma = 0      -- screen shake amount 0..1
    fx.hitstop = 0     -- seconds the game is frozen for impact
    fx.shakeX, fx.shakeY = 0, 0
end
fx.reset()

-- PALE GROUND: white effects can't be seen on snow, so there they turn dark
-- blue, and other bright colors get darker. fx.room is set by game.lua.
fx.INK = { 0.14, 0.24, 0.58 }
function fx.pale(x, y) return fx.room ~= nil and fx.room.paleAt ~= nil and fx.room:paleAt(x, y) end
function fx.tone(x, y, c)
    if not fx.pale(x, y) then return c end
    if math.min(c[1], c[2], c[3]) > 0.55 then return fx.INK end
    if c[1] * 0.3 + c[2] * 0.6 + c[3] * 0.1 < 0.55 then return c end      -- dark enough already
    return { c[1] * 0.7, c[2] * 0.7, c[3] * 0.7 }
end

-- Screen shake uses "trauma": it stacks, then fades. The actual offset is
-- trauma squared, so small hits shake gently and big ones shake hard.
function fx.shake(amount) fx.trauma = math.min(1, fx.trauma + amount) end

-- Freeze the game for a split second. Tiny, but makes hits feel heavy.
function fx.freeze(seconds) fx.hitstop = math.max(fx.hitstop, seconds) end

-- Spawn a single particle. `z` is height above the floor: particles with
-- gravity fall to z=0 and bounce, which looks great in top-down games.
function fx.particle(p)
    p.z = p.z or 0
    p.vx, p.vy, p.vz = p.vx or 0, p.vy or 0, p.vz or 0
    p.life = p.life or 0.5
    p.maxLife = p.life
    p.size = p.size or 2
    p.drag = p.drag or 4
    p.gravity = p.gravity or 0
    p.color = p.color or { 1, 1, 1 }
    table.insert(fx.particles, p)
end

-- A burst of particles flying out from a point.
-- opts: count, colors, speed, up (upward speed), life, size, gravity, stain
function fx.burst(x, y, opts)
    for _ = 1, opts.count or 10 do
        local a = love.math.random() * math.pi * 2
        local s = util.rand(0.3, 1) * (opts.speed or 60)
        fx.particle({
            x = x, y = y, z = opts.z or 4,
            vx = math.cos(a) * s, vy = math.sin(a) * s * 0.7,
            vz = util.rand(0.5, 1) * (opts.up or 60),
            gravity = opts.gravity or 300,
            life = util.rand(0.6, 1) * (opts.life or 0.7),
            size = opts.size or love.math.random(1, 2),
            color = fx.tone(x, y, util.choose(opts.colors or { { 1, 1, 1 } })),
            drag = opts.drag or 2,
            stain = opts.stain,
        })
    end
end

-- Little dust puffs at the feet.
function fx.dust(x, y, count, spread)
    for _ = 1, count or 3 do
        local a = love.math.random() * math.pi * 2
        local s = util.rand(5, spread or 20)
        local g = util.rand(0.75, 0.9)
        fx.particle({
            x = x + util.rand(-2, 2), y = y,
            vx = math.cos(a) * s, vy = math.sin(a) * s * 0.5,
            vz = util.rand(4, 12), z = 1,
            life = util.rand(0.25, 0.5), size = love.math.random(2, 3),
            color = fx.pale(x, y) and { g * 0.5, g * 0.58, g * 0.85 } or { g, g * 0.9, g * 0.8 }, drag = 5, shrink = true,
        })
    end
end

function fx.ring(x, y, radius, life, color)
    table.insert(fx.rings, { x = x, y = y, r = radius, life = life or 0.25, maxLife = life or 0.25,
        color = fx.tone(x, y, color or { 1, 1, 1 }) })
end

function fx.ghost(tile, x, y, sx, sy, r)
    table.insert(fx.ghosts, { tile = tile, x = x, y = y, sx = sx, sy = sy or 1, r = r or 0, life = 0.22, maxLife = 0.22 })
end

function fx.text(x, y, str, color)
    table.insert(fx.texts, { x = x, y = y, str = str, life = 0.9, maxLife = 0.9, color = color or { 1, 1, 1 } })
end

-- NUMBERS that pop out of things. Amounts with the same `key` (an enemy, or
-- a player's coins) that come quickly add up into one growing number, so a
-- swarm of bees makes one big "45" instead of nine tiny fives.
-- opts: window (seconds to keep adding up), stay (each add restarts the window)
local drift = 0
function fx.number(key, x, y, amount, opts)
    for _, n in ipairs(fx.numbers) do
        if n.key == key and n.kind == opts.kind and n.age < opts.window then
            n.amount = n.amount + amount
            n.life, n.pop = n.maxLife, 0.1
            if opts.stay then n.age, n.x, n.y = 0, x, y end
            return n
        end
    end
    drift = (drift + 1) % 5       -- fan out, so numbers don't cover each other
    local n = { key = key, kind = opts.kind, x = x, y = y, amount = amount, vx = (drift - 2) * 9, vy = -42,
        age = 0, life = 0.75, maxLife = 0.75, pop = 0.1 }
    if opts.kind == "coin" then n.vx, n.vy = 0, -14 end
    table.insert(fx.numbers, n)
    if #fx.numbers > 60 then table.remove(fx.numbers, 1) end
    return n
end

function fx.damage(e, x, y, amount)
    fx.number(e, x, y, util.showDamage(amount), { kind = "damage", window = 0.22 })
end

-- Small hits are white; the bigger the hit, the hotter the color.
local HEAT = {
    { 200, { 1, 0.35, 0.75 } }, { 80, { 1, 0.3, 0.25 } }, { 40, { 1, 0.6, 0.2 } },
    { 20, { 1, 0.9, 0.35 } }, { 0, { 1, 1, 1 } },
}

-- Drawn after the lighting, so they stay bright.
function fx.drawNumbers()
    for _, n in ipairs(fx.numbers) do
        local coin = n.kind == "coin"
        local str = coin and "+" .. n.amount or tostring(n.amount)
        local color = { 1, 0.85, 0.3 }
        if not coin then
            for _, h in ipairs(HEAT) do
                if n.amount >= h[1] then color = h[2] break end
            end
        end
        -- tiny digits; only really big hits get the normal font
        local font = (not coin and n.amount >= 80) and assets.font or assets.tinyFont
        if n.pop > 0 then color = { 1, 1, 1 } end   -- blinks white when it changes
        local x = math.floor(n.x - font:getWidth(str) / 2)
        local y = math.floor(n.y - font:getHeight() / 2) - (n.pop > 0.05 and 2 or 0)
        local a = math.min(1, n.life * 5)
        love.graphics.setFont(font)
        love.graphics.setColor(0.06, 0.03, 0.08, a)
        for _, o in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }) do love.graphics.print(str, x + o[1], y + o[2]) end
        love.graphics.setColor(color[1], color[2], color[3], a)
        love.graphics.print(str, x, y)
    end
    love.graphics.setColor(1, 1, 1, 1)
end

function fx.update(dt)
    for i = #fx.numbers, 1, -1 do
        local n = fx.numbers[i]
        n.age, n.life, n.pop = n.age + dt, n.life - dt, n.pop - dt
        local slow = math.exp(-4 * dt)
        n.vx, n.vy = n.vx * slow, n.vy * slow
        n.x, n.y = n.x + n.vx * dt, n.y + n.vy * dt
        if n.life <= 0 then table.remove(fx.numbers, i) end
    end

    -- shake
    fx.trauma = math.max(0, fx.trauma - dt * 2)
    local power = fx.trauma * fx.trauma * 6
    fx.shakeX = (love.math.random() * 2 - 1) * power
    fx.shakeY = (love.math.random() * 2 - 1) * power

    for i = #fx.particles, 1, -1 do
        local p = fx.particles[i]
        p.life = p.life - dt
        local drag = math.exp(-p.drag * dt)
        p.vx, p.vy = p.vx * drag, p.vy * drag
        p.x, p.y = p.x + p.vx * dt, p.y + p.vy * dt
        p.vz = p.vz - p.gravity * dt
        p.z = p.z + p.vz * dt
        if p.z < 0 then
            p.z = 0
            if p.gravity > 0 then
                -- bounce, losing energy, and slide along the floor
                p.vz = -p.vz * 0.35
                p.vx, p.vy = p.vx * 0.6, p.vy * 0.6
                if p.stain and not p.stained then
                    p.stained = true
                    table.insert(fx.stains, { x = p.x, y = p.y, size = p.size, color = p.color })
                end
            end
        end
        if p.life <= 0 then table.remove(fx.particles, i) end
    end

    for _, list in ipairs({ fx.rings, fx.ghosts, fx.texts }) do
        for i = #list, 1, -1 do
            list[i].life = list[i].life - dt
            if list[i].life <= 0 then table.remove(list, i) end
        end
    end
    for _, t in ipairs(fx.texts) do t.y = t.y - 14 * dt end

    -- keep the stain count reasonable
    while #fx.stains > 400 do table.remove(fx.stains, 1) end
end

-- Drawn on the floor, under everyone.
function fx.drawFloor()
    for _, s in ipairs(fx.stains) do
        love.graphics.setColor(s.color[1] * 0.6, s.color[2] * 0.6, s.color[3] * 0.6, 0.7)
        love.graphics.rectangle("fill", math.floor(s.x), math.floor(s.y), s.size, s.size)
    end
    for _, r in ipairs(fx.rings) do
        local t = 1 - r.life / r.maxLife
        local e = util.ease.outCubic(t)
        love.graphics.setColor(r.color[1], r.color[2], r.color[3], 1 - t)
        love.graphics.setLineWidth(2 * (1 - t) + 1)
        love.graphics.ellipse("line", r.x, r.y, r.r * e, r.r * e * 0.6)
    end
    love.graphics.setColor(1, 1, 1, 1)
end

-- Drawn on top of characters.
function fx.drawTop()
    for _, g in ipairs(fx.ghosts) do
        local a = g.life / g.maxLife
        love.graphics.setShader(assets.flashShader)
        assets.flashShader:send("amount", 0.6)
        love.graphics.setColor(0.6, 0.8, 1, a * 0.6)
        assets.draw(g.tile, g.x, g.y, g.r, g.sx, g.sy)
        love.graphics.setShader()
    end
    for _, p in ipairs(fx.particles) do
        local t = p.life / p.maxLife
        local size = p.shrink and math.max(1, math.floor(p.size * t + 0.5)) or p.size
        love.graphics.setColor(p.color[1], p.color[2], p.color[3], math.min(1, t * 3))
        love.graphics.rectangle("fill", math.floor(p.x - size / 2), math.floor(p.y - p.z - size / 2), size, size)
    end
    love.graphics.setFont(assets.font)
    for _, t in ipairs(fx.texts) do
        local a = math.min(1, t.life / t.maxLife * 3)
        local w = assets.font:getWidth(t.str)
        love.graphics.setColor(0, 0, 0, a)
        love.graphics.print(t.str, math.floor(t.x - w / 2) + 1, math.floor(t.y) + 1)
        love.graphics.setColor(t.color[1], t.color[2], t.color[3], a)
        love.graphics.print(t.str, math.floor(t.x - w / 2), math.floor(t.y))
    end
    love.graphics.setColor(1, 1, 1, 1)
end

return fx
