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
    fx.trauma = 0      -- screen shake amount 0..1
    fx.hitstop = 0     -- seconds the game is frozen for impact
    fx.shakeX, fx.shakeY = 0, 0
end
fx.reset()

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
            color = util.choose(opts.colors or { { 1, 1, 1 } }),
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
            color = { g, g * 0.9, g * 0.8 }, drag = 5, shrink = true,
        })
    end
end

function fx.ring(x, y, radius, life, color)
    table.insert(fx.rings, { x = x, y = y, r = radius, life = life or 0.25, maxLife = life or 0.25,
        color = color or { 1, 1, 1 } })
end

function fx.ghost(tile, x, y, sx, sy, r)
    table.insert(fx.ghosts, { tile = tile, x = x, y = y, sx = sx, sy = sy or 1, r = r or 0, life = 0.22, maxLife = 0.22 })
end

function fx.text(x, y, str, color)
    table.insert(fx.texts, { x = x, y = y, str = str, life = 0.9, maxLife = 0.9, color = color or { 1, 1, 1 } })
end

function fx.update(dt)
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
