-- items.lua: coins, potions and chests.
local assets = require("src.assets")
local util = require("src.util")
local fx = require("src.fx")
local input = require("src.input")
local arrows = require("src.arrows")
local powers = require("src.powers")

local T = assets.T
local items = {}

-- How far away you can be, in pixels (a tile is 16).
local COIN_PULL = 64       -- coins start flying to you
local POTION_PULL = 44     -- potions too, if you're hurt
local COLLECT = 10         -- close enough to pick up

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
    local reach = self.kind == "coin" and COIN_PULL or (p.hp < p.maxHp and POTION_PULL or 0)
    if reach > 0 then reach = reach + powers.magnet(game.has("magnet")) end
    if self.age > 0.4 and d < reach and not p.dead then
        -- MAGNET: they speed up as they get closer
        local nx, ny = util.norm(p.x - self.x, p.y - self.y)
        local pull = (1 - d / reach) * 600 + 80
        self.vx = self.vx + nx * pull * dt
        self.vy = self.vy + ny * pull * dt
    end

    game.room:move(self, self.vx * dt, self.vy * dt)

    if self.age > 0.3 and d < COLLECT and not p.dead then
        if self.kind == "coin" then
            self.dead = true
            game.gold = game.gold + 1
            game.hud:onGold()
            -- coins picked up quickly add up, and each one sounds a bit higher
            local n = fx.number(p, p.x, p.y - 26, 1, { kind = "coin", window = 0.7, stay = true })
            assets.play("coins", 0.25, 0.03, 0.9 + 0.05 * math.min(n.amount, 16))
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
    table.insert(list, util.drawEntry(self, self.y))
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
-- Chest: holds a random power (see roulette.lua).
-- The free one falls from the sky when a clearing is safe. One with
-- opts.cost already stands there, and you can buy it. Opening takes a button
-- press (F), see Player:update.
-- opts.min: lowest rarity inside (boss chests are never common).
------------------------------------------------------------------------
local Chest = {}
Chest.__index = Chest

function items.chest(x, y, opts)
    opts = opts or {}
    local self = setmetatable({}, Chest)
    self.x, self.y = x, y
    self.z, self.vz = 120, 0
    self.landed = false
    self.squash = util.spring(0, 450, 12)
    self.state = "falling"     -- falling -> closed -> wiggle -> open
    self.timer = 0
    self.t = 0
    self.dead = false
    self.cost, self.min = opts.cost, opts.min
    if self.cost then self.state, self.z = "closed", 0 end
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
            game.openChest(self)
            if self.paid then return end   -- bought chests: just the power
            for _ = 1, 5 do table.insert(game.pickups, items.pickup("coin", self.x, self.y - 4)) end
            table.insert(game.pickups, items.pickup("potion", self.x, self.y - 4))
            for _ = 1, love.math.random(1, 2) do table.insert(game.arrows, arrows.loose(self.x, self.y - 4)) end
        end
    end
end

-- The chest this hero could open right now (the closest one in reach), or nil.
function items.chestNear(game, p)
    local best, bestD = nil, 22
    for _, c in ipairs(game.chests) do
        local d = util.dist(c.x, c.y, p.x, p.y)
        if c.state == "closed" and d < bestD then best, bestD = c, d end
    end
    return best
end

-- Someone pressed the open button next to it.
function Chest:tryOpen(game)
    if self.cost and game.gold < self.cost then
        fx.text(self.x, self.y - 30, "NEED " .. self.cost .. " GOLD", { 1, 0.5, 0.45 })
        assets.play("select", 0.3, 0, 0.6)
        self.squash.v = self.squash.v + 6
        return
    end
    if self.cost then game.payChest(self) end
    self.state, self.timer = "wiggle", 0
    assets.play("chest", 0.7)
end

-- A little key cap over the chest: "[F] OPEN". Drawn after the lighting.
function Chest:drawPrompt(game, key)
    local poor = self.cost and game.gold < self.cost
    local font, text = assets.font, self.cost and "BUY" or "OPEN"
    local kw, tw = font:getWidth(key) + 5, font:getWidth(text)
    local x = math.floor(self.x - (kw + 3 + tw) / 2)
    local y = math.floor(self.y - (self.cost and 42 or 31) + math.sin(self.t * 5) + 0.5)
    love.graphics.setFont(font)
    love.graphics.setColor(0.06, 0.04, 0.08, 0.85)
    love.graphics.rectangle("fill", x - 2, y - 2, kw + tw + 8, 14)
    love.graphics.setColor(0.55, 0.52, 0.65)
    love.graphics.rectangle("fill", x, y, kw, 10)
    love.graphics.setColor(0.95, 0.94, 1)
    love.graphics.rectangle("fill", x, y, kw, 8)
    love.graphics.setColor(0.12, 0.09, 0.16)
    love.graphics.print(key, x + 3, y - 1)
    love.graphics.setColor(poor and { 1, 0.45, 0.4 } or { 1, 0.9, 0.5 })
    love.graphics.print(text, x + kw + 3, y - 1)
    love.graphics.setColor(1, 1, 1)
end

function Chest:collectDrawables(list)
    table.insert(list, util.drawEntry(self, self.y))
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
    if self.cost and self.state == "closed" then
        -- price tag
        local str = tostring(self.cost)
        local left = math.floor(x - (assets.font:getWidth(str) + 6) / 2)
        love.graphics.setFont(assets.font)
        love.graphics.setColor(0.05, 0.03, 0.08, 0.75)
        love.graphics.rectangle("fill", left - 2, self.y - 28, assets.font:getWidth(str) + 10, 11)
        love.graphics.setColor(1, 0.85, 0.3)
        love.graphics.rectangle("fill", left, math.floor(self.y) - 25, 4, 5)
        love.graphics.print(str, left + 6, math.floor(self.y) - 27)
        love.graphics.setColor(1, 1, 1)
    end
end

return items
