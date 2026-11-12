-- shots.lua: glowing orbs that bosses throw at you. They fly in a
-- straight line, pop on walls and props, and hurt the hero on touch.
-- Slashing one with the sword destroys it.
local assets = require("src.assets")
local util = require("src.util")
local fx = require("src.fx")

local shots = {}
local Shot = {}
Shot.__index = Shot

-- color sets: { core, glow, dark outline }
shots.colors = {
    purple = { { 1, 0.85, 1 }, { 0.8, 0.4, 1 }, { 0.25, 0.08, 0.35 } },
    red    = { { 1, 0.9, 0.7 }, { 1, 0.35, 0.25 }, { 0.35, 0.05, 0.08 } },
    blue   = { { 0.85, 1, 1 }, { 0.35, 0.7, 1 }, { 0.05, 0.15, 0.35 } },
}

-- opts: speed, color, delay (seconds before it starts moving), accel
function shots.new(x, y, dirX, dirY, opts)
    opts = opts or {}
    local self = setmetatable({}, Shot)
    self.x, self.y, self.z = x, y, 7
    self.dirX, self.dirY = util.norm(dirX, dirY)
    self.speed = opts.speed or 70
    self.accel = opts.accel or 0
    self.delay = opts.delay or 0
    self.colors = shots.colors[opts.color or "purple"]
    self.t = love.math.random() * 10
    self.age = 0
    self.dead = false
    return self
end

function Shot:pop()
    if self.dead then return end
    self.dead = true
    fx.burst(self.x, self.y, { z = self.z, count = 6, speed = 40, up = 30, life = 0.3, size = 1,
        colors = { self.colors[1], self.colors[2] } })
    fx.ring(self.x, self.y, 8, 0.2, self.colors[2])
end

function Shot:update(dt, game)
    self.t, self.age = self.t + dt, self.age + dt
    if self.age < self.delay then return end
    self.speed = self.speed + self.accel * dt
    local nx = self.x + self.dirX * self.speed * dt
    local ny = self.y + self.dirY * self.speed * dt
    if game.room:isSolidAt(nx, ny) then
        local prop = game.room:propAt(math.floor(nx / 16), math.floor(ny / 16))
        if prop and prop.hp ~= math.huge then game.room:hitProp(prop) end
        self:pop()
        return
    end
    self.x, self.y = nx, ny

    -- a little sparkle trail
    if love.math.random() < dt * 30 then
        fx.particle({ x = self.x, y = self.y, z = self.z + util.rand(-1, 1), life = 0.25, size = 1,
            color = self.colors[2], drag = 6 })
    end

    for _, p in ipairs(game.players) do
        if not p.dead and not self.dead and util.dist(self.x, self.y, p.x, p.y) < 6 then
            if p.invuln <= 0 and not p:isDashing() then
                p:hurt(self.x - self.dirX * 4, self.y - self.dirY * 4, game)
                self:pop()
            end
        end
    end
end

function Shot:collectDrawables(list)
    table.insert(list, { y = self.y, draw = function() self:draw() end })
end

function Shot:draw()
    local x, y = math.floor(self.x + 0.5), math.floor(self.y - self.z + 0.5)
    assets.shadow(self.x, self.y, 3, self.z)
    -- before it launches it "charges up": grows from a dot
    local grow = self.delay > 0 and util.clamp(self.age / self.delay, 0, 1) or 1
    local pulse = math.floor(math.sin(self.t * 18) + 1)   -- 0..2 flicker
    local r = math.floor(2 * grow + 0.5) + (pulse > 1 and 1 or 0)
    local c = self.colors
    love.graphics.setColor(c[3])
    love.graphics.circle("fill", x, y, r + 1.5)
    love.graphics.setColor(c[2])
    love.graphics.circle("fill", x, y, r + 0.5)
    love.graphics.setColor(c[1])
    love.graphics.rectangle("fill", x - 1, y - 1, 2, 2)
    love.graphics.setColor(1, 1, 1)
end

-- Sword slashes: called by the player with a test function for the arc.
function shots.slash(list, inArc)
    local hit = false
    for _, s in ipairs(list) do
        if not s.dead and inArc(s.x, s.y - s.z, 3) then
            s:pop()
            hit = true
        end
    end
    if hit then assets.play("arrowhit", 0.35, 0.2, 1.4) end
    return hit
end

function shots.lights(list, out)
    for _, s in ipairs(list) do
        table.insert(out, { x = s.x, y = s.y - s.z, r = 20, color = s.colors[2], power = 0.7 })
    end
end

return shots
