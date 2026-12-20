-- arrows.lua: arrows fired from the bow.
-- States: "flying" -> "stuck" (in a wall, wobbling) or "dropped" (fell
-- on the floor after hitting a monster). Stuck/dropped arrows can be
-- picked up again, so you never run out for good.
local assets = require("src.assets")
local util = require("src.util")
local fx = require("src.fx")

local arrows = {}

local Arrow = {}
Arrow.__index = Arrow

local PICKUP = 18  -- how close you need to be to take an arrow back
local HEIGHT = 6   -- arrows fly at hand height above the floor

-- Draws a pixel-art arrow pointing at `angle`, its tip at (x, y).
-- Drawn with lines instead of a sprite, because the tileset has no arrow.
function arrows.drawShape(x, y, angle, alpha, glow)
    local cx, cy = math.cos(angle), math.sin(angle)
    local function pt(d, side)   -- d pixels back from the tip, `side` pixels sideways
        return math.floor(x - cx * d - cy * side + 0.5), math.floor(y - cy * d + cx * side + 0.5)
    end
    alpha = alpha or 1
    love.graphics.setLineWidth(1)
    love.graphics.setLineStyle("rough")    -- no anti-aliasing: crisp pixels
    -- shaft
    love.graphics.setColor(0.55, 0.36, 0.22, alpha)
    local ax, ay = pt(1, 0)
    local bx, by = pt(9, 0)
    love.graphics.line(ax, ay, bx, by)
    -- fletching (feathers)
    love.graphics.setColor(0.95, 0.95, 0.95, alpha)
    local f1x, f1y = pt(10, 1.5)
    local f2x, f2y = pt(10, -1.5)
    local f3x, f3y = pt(8, 0)
    love.graphics.line(f1x, f1y, f3x, f3y)
    love.graphics.line(f2x, f2y, f3x, f3y)
    -- metal tip
    if glow then love.graphics.setColor(1, 1, 0.7, alpha) else love.graphics.setColor(0.8, 0.85, 0.9, alpha) end
    local tx, ty = pt(0, 0)
    local t2x, t2y = pt(2, 1)
    local t3x, t3y = pt(2, -1)
    love.graphics.polygon("fill", tx, ty, t2x, t2y, t3x, t3y)
    love.graphics.setColor(1, 1, 1, 1)
end

-- power: 0..1 (how long the bow was drawn)
function arrows.new(x, y, dirX, dirY, power)
    local self = setmetatable({}, Arrow)
    self.x, self.y, self.z = x, y, HEIGHT
    local speed = 170 + 190 * power
    self.vx, self.vy = dirX * speed, dirY * speed
    self.angle = math.atan2(dirY, dirX)
    self.power = power
    self.charged = power >= 1
    self.damage = self.charged and 2 or 1
    self.pierce = self.charged          -- full-power arrows go through enemies
    self.hw, self.hh = 1, 1
    self.state = "flying"
    self.hitList = {}
    self.t = 0
    self.wobble = 0
    self.dead = false
    return self
end

-- Extra arrows from powers just vanish in a puff.
function Arrow:vanish()
    self.dead = true
    fx.burst(self.x, self.y, { z = self.z, count = 3, speed = 30, up = 20, life = 0.25, size = 1 })
end

function Arrow:stick()
    if self.magic then return self:vanish() end
    self.state = "stuck"
    self.wobble = 1
    self.t = 0
    fx.dust(self.x, self.y, 2, 10)
    fx.burst(self.x, self.y, { z = self.z, count = 3, speed = 25, up = 20, life = 0.3,
        colors = { { 0.6, 0.55, 0.5 } }, size = 1 })
    assets.play("arrowhit", 0.2 + 0.2 * self.power, 0.15)
end

-- After hitting a monster the arrow tumbles to the floor.
function Arrow:drop()
    if self.magic then return self:vanish() end
    self.state = "dropped"
    self.vx, self.vy = -self.vx * 0.12 + util.rand(-15, 15), -self.vy * 0.12 + util.rand(-15, 15)
    self.vz = 60
    self.spin = util.rand(-14, 14)
    self.t = 0
end

-- A loose arrow that pops out of a chest or barrel, ready to pick up.
function arrows.loose(x, y)
    local a = arrows.new(x, y, 1, 0, 0)
    a:drop()
    local ang = love.math.random() * math.pi * 2
    local s = util.rand(20, 50)
    a.vx, a.vy, a.vz = math.cos(ang) * s, math.sin(ang) * s * 0.7, util.rand(70, 110)
    a.angle = love.math.random() * math.pi * 2
    return a
end

function Arrow:update(dt, game)
    self.t = self.t + dt

    if self.state == "flying" then
        -- move in small steps so fast arrows can't skip through things
        local steps = math.ceil(util.len(self.vx, self.vy) * dt / 3)
        for _ = 1, steps do
            local nx, ny = self.x + self.vx * dt / steps, self.y + self.vy * dt / steps

            -- props (barrels etc.)
            local prop = game.room:propAt(math.floor(nx / 16), math.floor(ny / 16))
            if prop then
                if game.room:hitProp(prop) then game:onPropBroken(prop) end
                self:drop()
                return
            end
            if game.room:blocksShot(nx, ny) then
                self:stick()
                return
            end
            self.x, self.y = nx, ny

            for _, e in ipairs(game.enemies) do
                if not self.hitList[e] and e:canBeHit() and (util.dist(self.x, self.y, e.x, e.y) < e.hw + 3
                    or (e.tall and util.dist(self.x, self.y, e.x, e.y - 12 - e.z) < e.hw + 3)) then
                    self.hitList[e] = true
                    local dx, dy = util.norm(self.vx, self.vy)
                    e:hurt(self.damage * game.streakDamage(), dx, dy, game)
                    game.power("onHit", e)
                    if not self.pierce then
                        self:drop()
                        return
                    end
                end
            end
        end
        -- charged arrows leave a sparkly trail
        if self.charged and love.math.random() < 0.7 then
            fx.particle({ x = self.x, y = self.y, z = self.z, life = 0.25, size = 1,
                color = util.choose({ { 1, 1, 0.7 }, { 1, 0.85, 0.4 } }), drag = 8 })
        end

    elseif self.state == "dropped" then
        self.vz = self.vz - 400 * dt
        self.z = self.z + self.vz * dt
        self.angle = self.angle + self.spin * dt
        if self.z <= 0 then
            self.z = 0
            self.spin = 0
            if self.vz < -40 then assets.play("arrowhit", 0.15, 0.3) end
            self.vz = 0
            local f = math.exp(-8 * dt)
            self.vx, self.vy = self.vx * f, self.vy * f
        end
        game.room:move(self, self.vx * dt, self.vy * dt)

    elseif self.state == "stuck" then
        self.wobble = math.max(0, self.wobble - dt * 2.5)
    end

    -- pick up arrows lying around (whoever walks over them)
    local p = game.target(self.x, self.y)
    if self.state ~= "flying" and self.t > 0.3 and not p.dead
        and util.dist(self.x, self.y, p.x, p.y - 4) < PICKUP then
        self.dead = true
        p.arrows = p.arrows + 1
        p.hud:onArrows()
        assets.play("pickup", 0.4, 0.2)
        fx.text(p.x, p.y - 22, "+1", { 0.85, 0.75, 0.6 })
    end
end

function Arrow:collectDrawables(list)
    -- flying arrows draw above everything; others sort with the world
    local y = self.state == "flying" and self.y + 100 or self.y
    table.insert(list, util.drawEntry(self, y))
end

function Arrow:draw()
    local angle = self.angle
    if self.state == "stuck" then
        -- decaying wobble right after hitting the wall: "thwang!"
        angle = angle + math.sin(self.t * 45) * 0.25 * self.wobble
    end
    assets.shadow(self.x, self.y, 2, self.z)
    local glow = self.charged and self.state == "flying"
    -- the tip is at (x, y - z); a stuck arrow is half buried, so shift it in
    local bury = self.state == "stuck" and 3 or 0
    arrows.drawShape(self.x + math.cos(angle) * bury, self.y - self.z + math.sin(angle) * bury, angle, 1, glow)
end

-- Charged arrows light up the room as they fly.
function arrows.lights(list, out)
    for _, a in ipairs(list) do
        if a.state == "flying" and a.charged then
            table.insert(out, { x = a.x, y = a.y - a.z, r = 20, color = { 1, 0.9, 0.5 }, power = 0.5 })
        end
    end
end

return arrows
