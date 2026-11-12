-- items.lua: coins, potions and chests.
local assets = require("src.assets")
local util = require("src.util")
local fx = require("src.fx")
local input = require("src.input")
local arrows = require("src.arrows")

local T = assets.T
local items = {}

------------------------------------------------------------------------
-- Pickup: a coin or potion that pops out, bounces, and gets collected.
------------------------------------------------------------------------
local Pickup = {}
Pickup.__index = Pickup

function items.pickup(kind, x, y)
    local self = setmetatable({}, Pickup)
    self.kind = kind
    self.x, self.y, self.z = x, y, 6
    local a = love.math.random() * math.pi * 2
    local s = util.rand(20, 55)
    self.vx, self.vy, self.vz = math.cos(a) * s, math.sin(a) * s * 0.7, util.rand(70, 110)
    self.hw, self.hh = 2, 2
    self.t = love.math.random() * 10
    self.age = 0
    self.dead = false
    return self
end

function Pickup:update(dt, game)
    self.t, self.age = self.t + dt, self.age + dt
    -- bouncing physics in the z axis
    self.vz = self.vz - 400 * dt
    self.z = self.z + self.vz * dt
    if self.z <= 0 then
        self.z = 0
        if math.abs(self.vz) > 30 then
            self.vz = -self.vz * 0.45
            if self.kind == "coin" then assets.play("coins", 0.08, 0.3) end
        else
            self.vz = 0
        end
        local f = math.exp(-6 * dt)
        self.vx, self.vy = self.vx * f, self.vy * f
    end

    local p = game.target(self.x, self.y)   -- coins fly to whoever is closest
    local d = util.dist(self.x, self.y, p.x, p.y)
    if self.kind == "coin" and self.age > 0.4 and d < 40 and not p.dead then
        -- MAGNET: coins accelerate toward the player
        local nx, ny = util.norm(p.x - self.x, p.y - self.y)
        local pull = (1 - d / 40) * 600 + 80
        self.vx = self.vx + nx * pull * dt
        self.vy = self.vy + ny * pull * dt
    end

    game.room:move(self, self.vx * dt, self.vy * dt)

    if self.age > 0.3 and d < 7 and not p.dead then
        if self.kind == "coin" then
            self.dead = true
            game.gold = game.gold + 1
            game.hud:onGold()
            assets.play("coins", 0.25, 0.25)
            fx.burst(self.x, self.y, { count = 3, speed = 20, up = 30, life = 0.3, colors = { { 1, 0.9, 0.3 } }, size = 1 })
        elseif self.kind == "potion" and p:heal(1) then
            self.dead = true
            assets.play("heal", 0.5, 0.05)
            fx.text(p.x, p.y - 22, "+1", { 1, 0.4, 0.45 })
            fx.ring(p.x, p.y, 18, 0.4, { 1, 0.4, 0.45 })
            p.hud:onHeal()
        end
    end
end

function Pickup:collectDrawables(list)
    table.insert(list, { y = self.y, draw = function() self:draw() end })
end

function Pickup:draw()
    local x, y = math.floor(self.x + 0.5), math.floor(self.y + 0.5)
    local bob = self.z == 0 and math.floor(math.sin(self.t * 4) + 1) or 0
    assets.shadow(x, y, 3, self.z + bob)
    if self.kind == "coin" then
        -- a "spinning" coin: squeeze its width with a sine wave
        local w = math.max(1, math.floor(math.abs(math.cos(self.t * 6)) * 4 + 0.5))
        local cy = math.floor(y - self.z - bob - 4)
        love.graphics.setColor(0.75, 0.5, 0.15)
        love.graphics.rectangle("fill", x - math.floor(w / 2), cy, w, 5)
        love.graphics.setColor(1, 0.85, 0.3)
        love.graphics.rectangle("fill", x - math.floor(w / 2), cy, math.max(1, w - 1), 4)
        love.graphics.setColor(1, 1, 1)
    else
        assets.draw(T.potion, x, math.floor(y - self.z - bob + 2))
        -- occasional sparkle
        if math.sin(self.t * 3) > 0.97 then
            love.graphics.rectangle("fill", x + 3, y - 12 - self.z, 1, 1)
        end
    end
end

------------------------------------------------------------------------
-- Chest: falls from the ceiling when a room is cleared.
------------------------------------------------------------------------
local Chest = {}
Chest.__index = Chest

function items.chest(x, y)
    local self = setmetatable({}, Chest)
    self.x, self.y = x, y
    self.z, self.vz = 120, 0
    self.landed = false
    self.squash = util.spring(0, 450, 12)
    self.state = "falling"     -- falling -> closed -> wiggle -> open
    self.timer = 0
    self.t = 0
    self.dead = false
    return self
end

function Chest:update(dt, game)
    self.t = self.t + dt
    util.updateSpring(self.squash, dt)
    if self.state == "falling" then
        self.vz = self.vz - 600 * dt
        self.z = self.z + self.vz * dt
        if self.z <= 0 then
            if self.vz < -80 then
                -- first impact: big bounce, dust, thud
                self.z, self.vz = 0, -self.vz * 0.3
                self.squash.v = self.squash.v + 14
                fx.dust(self.x, self.y, 10, 40)
                fx.ring(self.x, self.y, 24, 0.35)
                fx.shake(0.35)
                input.rumble(0.5, 0.2)
                assets.play("thud", 0.9)
            else
                self.z, self.vz = 0, 0
                self.state = "closed"
                self.squash.v = self.squash.v + 5
            end
        end
    elseif self.state == "closed" then
        local p = game.target(self.x, self.y)
        if util.dist(self.x, self.y, p.x, p.y) < 13 then
            self.state, self.timer = "wiggle", 0
            assets.play("chest", 0.7)
        end
    elseif self.state == "wiggle" then
        -- anticipation: shake before it opens
        self.timer = self.timer + dt
        if self.timer > 0.35 then
            self.state = "open"
            self.squash.v = self.squash.v - 12
            fx.burst(self.x, self.y - 8, { count = 14, speed = 30, up = 90, life = 0.6,
                colors = { { 1, 0.9, 0.4 }, { 1, 1, 0.8 } }, size = 1 })
            fx.ring(self.x, self.y, 20, 0.4, { 1, 0.9, 0.4 })
            assets.play("coins", 0.6)
            fx.shake(0.15)
            for _ = 1, 6 + game.depth do table.insert(game.pickups, items.pickup("coin", self.x, self.y - 4)) end
            table.insert(game.pickups, items.pickup("potion", self.x, self.y - 4))
            for _ = 1, love.math.random(3, 5) do table.insert(game.arrows, arrows.loose(self.x, self.y - 4)) end
        end
    end
end

function Chest:collectDrawables(list)
    table.insert(list, { y = self.y, draw = function() self:draw() end })
end

function Chest:draw()
    local x, y = math.floor(self.x + 0.5), math.floor(self.y + 0.5)
    assets.shadow(x, y, 7, self.z)
    local s = self.squash.x * 0.07
    local r = 0
    if self.state == "wiggle" then r = math.sin(self.timer * 60) * 0.12 * (1 - self.timer / 0.35) end
    if self.state == "closed" then
        -- a small "notice me" hop every couple of seconds
        local h = math.max(0, math.sin(self.t * 3) - 0.9) * 10
        y = y - math.floor(h)
    end
    local tile = self.state == "open" and T.chestOpen or T.chest
    assets.draw(tile, x, math.floor(y - self.z + 0.5), r, 1 + s, 1 - s)
end

return items
