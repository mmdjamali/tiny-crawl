-- roulette.lua: the chest-opening screen. Powers fly past, slow down, and
-- stop on your prize. The prize is picked BEFORE the spin starts; the spin
-- is pure show. What makes it exciting:
--   * it slows down, so the last few steps feel like forever
--   * every step ticks, so you HEAR it slowing down
--   * a tiny silence before the reveal
--   * rarer prizes get a bigger party (see PARTY below)
local assets = require("src.assets")
local util = require("src.util")
local powers = require("src.powers")

local roulette = {}

local W = 320
local GAP = 38          -- pixels between icons on the strip
local WIN = 26          -- the prize is the 26th icon
local PAUSE = 0.25      -- silence between the stop and the reveal

-- How hard each rarity celebrates. Change these and feel the difference!
--   bits   confetti pieces        waves  shockwave rings
--   shake  screen shake           bulbs  speed of the lights around the edge
--   rain   coins falling per second      gold   bonus gold you win
--   hold   seconds before a press can close it, so you see the good ones
local PARTY = {
    common    = { bits = 18,  waves = 1, shake = 2,  bulbs = 3,  rain = 0,  gold = 0,  hold = 0.25 },
    rare      = { bits = 50,  waves = 2, shake = 5,  bulbs = 6,  rain = 0,  gold = 0,  hold = 0.35, shout = "NICE!" },
    epic      = { bits = 110, waves = 4, shake = 9,  bulbs = 10, rain = 14, gold = 0,  hold = 0.6,  shout = "BIG WIN!" },
    legendary = { bits = 220, waves = 7, shake = 14, bulbs = 16, rain = 60, gold = 25, hold = 1.0,  shout = "JACKPOT!" },
}
local RAINBOW = { { 1, 0.35, 0.4 }, { 1, 0.8, 0.3 }, { 0.45, 0.9, 0.5 }, { 0.4, 0.75, 1 }, { 0.85, 0.5, 1 } }

function roulette.start(game, minOrder)
    local S = game.powers
    local self = { phase = "spin", t = 0, strip = {}, last = 1, sparks = {}, pop = util.spring(0, 320, 11),
        coins = {}, rings = {}, kick = 0, wavesLeft = 0, waveT = 0 }
    for i = 1, WIN + 5 do self.strip[i] = powers.roll(game, minOrder) end
    self.prize = self.strip[WIN]
    self.stopAt = WIN + util.rand(-0.35, 0.35)        -- never lands dead center
    self.time = math.max(1.5, 2.3 - S.opened * 0.05)   -- later chests spin faster
    S.opened = S.opened + 1
    return self
end

local function position(self)
    local t = util.clamp(self.t / self.time, 0, 1)
    return 1 + (self.stopAt - 1) * (1 - (1 - t) ^ 3.2)
end

local function reveal(self, game)
    self.phase, self.t = "reveal", 0
    powers.add(game, self.prize.id)
    self.owned = game.powers.n[self.prize.id]
    local order = powers.rarities[self.prize.rarity].order
    local party = PARTY[self.prize.rarity]
    self.party = party
    self.shake, self.wavesLeft = party.shake, party.waves
    self.pop.x, self.pop.v = -1, 8 + order * 3
    for _ = 1, party.bits do
        local a, s = love.math.random() * math.pi * 2, util.rand(30, 80 + order * 50)
        table.insert(self.sparks, { x = W / 2, y = 72, vx = math.cos(a) * s, vy = math.sin(a) * s - 40,
            life = util.rand(0.6, 0.9 + order * 0.3), spin = love.math.random() * 6,
            -- epic and legendary throw confetti in every color
            color = order >= 3 and util.choose(RAINBOW) or nil, white = love.math.random() < 0.25 })
    end
    game.gold = game.gold + party.gold
    assets.play("chest", 0.5)
    assets.play("win" .. order, 0.45 + order * 0.08, 0)
    if order >= 2 then assets.play("thud", 0.4 + order * 0.1, 0, 0.7) end
    if order >= 3 then assets.play("bowpower", 0.7, 0, 0.8) end
    for _, p in ipairs(game.players) do p.ctl.rumble(0.2 * order, 0.12 * order) end
end

-- Returns true when the player is done looking.
function roulette.update(self, dt, game)
    self.t = self.t + dt
    self.shake = math.max(0, (self.shake or 0) - dt * 14)
    self.kick = math.max(0, self.kick - dt * 30)
    util.updateSpring(self.pop, dt)
    if self.phase == "reveal" then
        -- shockwaves go out one after another
        self.waveT = self.waveT - dt
        if self.wavesLeft > 0 and self.waveT <= 0 then
            self.wavesLeft, self.waveT = self.wavesLeft - 1, 0.13
            table.insert(self.rings, { r = 20, life = 0.6 })
        end
        if self.t < 2.5 and love.math.random() < self.party.rain * dt then
            table.insert(self.coins, { x = util.rand(0, W), y = -6, vy = util.rand(50, 110), spin = love.math.random() * 6 })
        end
    end
    for i = #self.rings, 1, -1 do
        local r = self.rings[i]
        r.r, r.life = r.r + 260 * dt, r.life - dt
        if r.life <= 0 then table.remove(self.rings, i) end
    end
    for i = #self.coins, 1, -1 do
        local c = self.coins[i]
        c.vy = c.vy + 90 * dt
        c.y = c.y + c.vy * dt
        if c.y > 190 then table.remove(self.coins, i) end
    end
    for i = #self.sparks, 1, -1 do
        local s = self.sparks[i]
        s.life = s.life - dt
        s.vy = s.vy + 120 * dt
        s.x, s.y = s.x + s.vx * dt, s.y + s.vy * dt
        if s.life <= 0 then table.remove(self.sparks, i) end
    end

    -- each player's own controller, so this also works in LAN games
    local press = false
    for _, p in ipairs(game.players) do
        for _, action in ipairs({ "attack", "start", "dash" }) do
            press = p.ctl.consume(action) or press
        end
    end

    if self.phase == "spin" then
        local here = math.floor(position(self) + 0.5)
        if here ~= self.last then
            self.last = here
            self.kick = 3   -- the pointers jump on every tick
            assets.play("select", 0.35, 0, 0.8 + 0.6 * here / WIN)
        end
        -- a press skips ahead (but not the one that opened the chest)
        if press and self.t > 0.2 then self.t = math.max(self.t, self.time) end
        if self.t >= self.time + PAUSE then reveal(self, game) end
    elseif press and self.t > self.party.hold then
        return true
    end
    return false
end

local function center(str, y, font, color)
    love.graphics.setFont(font)
    local x = math.floor(W / 2 - font:getWidth(str) / 2)
    love.graphics.setColor(0.05, 0.03, 0.08)
    love.graphics.print(str, x + 1, y + 1)
    love.graphics.setColor(color)
    love.graphics.print(str, x, y)
end

local function slot(d, cx, cy, size, alpha)
    local c = powers.rarities[d.rarity].color
    local half = math.floor(size * 9 / 2) + 3
    love.graphics.setColor(c[1] * 0.22, c[2] * 0.22, c[3] * 0.26, alpha)
    love.graphics.rectangle("fill", cx - half, cy - half, half * 2, half * 2)
    love.graphics.setColor(c[1], c[2], c[3], alpha)
    love.graphics.setLineWidth(1)
    love.graphics.rectangle("line", cx - half + 0.5, cy - half + 0.5, half * 2 - 1, half * 2 - 1)
    powers.drawIcon(d, math.floor(cx - size * 4.5), math.floor(cy - size * 4.5), size, alpha)
end

-- also used by powermenu.lua
roulette.center, roulette.slot = center, slot

-- Light bulbs around the screen, like a slot machine. They chase in a
-- circle; nothing flashes the whole screen on and off, which can hurt
-- people with light-sensitive epilepsy.
local function drawBulbs(t, speed, color)
    local n = 0
    local function bulb(x, y)
        n = n + 1
        local on = (n - math.floor(t * speed)) % 4 == 0
        local k = on and 1 or 0.3
        love.graphics.setColor(color[1] * k, color[2] * k, color[3] * k)
        love.graphics.rectangle("fill", x, y, 3, 3)
        if on then
            love.graphics.setColor(1, 1, 1)
            love.graphics.rectangle("fill", x + 1, y + 1, 1, 1)
        end
    end
    for x = 4, 304, 12 do bulb(x, 3) end
    for y = 3, 159, 12 do bulb(314, y) end
    for x = 314, 14, -12 do bulb(x, 174) end
    for y = 174, 18, -12 do bulb(4, y) end
end

-- Big letters that slam in one by one and then wave (rainbow = jackpot).
local function shout(str, y, t, color, rainbow)
    local font = assets.bigFont
    local x = math.floor(W / 2 - font:getWidth(str) / 2)
    love.graphics.setFont(font)
    for i = 1, #str do
        local ch = str:sub(i, i)
        local drop = util.clamp((t - i * 0.04) / 0.2, 0, 1)
        if drop > 0 then
            local ly = math.floor(y - (1 - util.ease.outBack(drop)) * 30 + math.sin(t * 7 + i * 0.7) * 2 + 0.5)
            local c = rainbow and RAINBOW[(i + math.floor(t * 6)) % #RAINBOW + 1] or color
            love.graphics.setColor(0.05, 0.03, 0.08)
            love.graphics.print(ch, x + 1, ly + 1)
            love.graphics.setColor(c)
            love.graphics.print(ch, x, ly)
        end
        x = x + font:getWidth(ch)
    end
end

function roulette.draw(self, label)
    love.graphics.setColor(0.03, 0.02, 0.06, 0.8)
    love.graphics.rectangle("fill", 0, 0, W, 180)
    local color = powers.rarities[self.prize.rarity].color

    if self.phase == "spin" then
        drawBulbs(self.t, 14, { 1, 0.8, 0.35 })
        center("CHEST", 24, assets.bigFont, { 1, 0.85, 0.45 })
        local pos = position(self)
        for i, d in ipairs(self.strip) do
            local x = W / 2 + (i - pos) * GAP
            if x > -GAP and x < W + GAP then
                local far = math.abs(x - W / 2) / (W / 2)
                slot(d, math.floor(x), 85, 3, util.clamp(1.1 - far, 0.1, 1))
            end
        end
        love.graphics.setColor(1, 0.95, 0.6)
        local k = math.floor(self.kick)
        love.graphics.polygon("fill", W / 2 - 5, 58 - k, W / 2 + 5, 58 - k, W / 2, 64 - k)
        love.graphics.polygon("fill", W / 2 - 5, 112 + k, W / 2 + 5, 112 + k, W / 2, 106 + k)
        love.graphics.setColor(1, 1, 1)
        return
    end

    drawBulbs(self.t, self.party.bulbs, color)
    love.graphics.push()
    love.graphics.translate(math.floor(math.sin(self.t * 90) * self.shake), math.floor(math.cos(self.t * 77) * self.shake))
    -- turning rays of light: more of them for better prizes
    local order = powers.rarities[self.prize.rarity].order
    local grow = util.ease.outCubic(util.clamp(self.t / 0.4, 0, 1))
    for i = 1, 4 + order * 3 do
        local a = self.t * 0.5 + i / (4 + order * 3) * math.pi * 2
        local r = (45 + order * 22) * grow
        love.graphics.setColor(color[1], color[2], color[3], 0.2)
        love.graphics.polygon("fill", W / 2, 72, W / 2 + math.cos(a - 0.1) * r, 72 + math.sin(a - 0.1) * r,
            W / 2 + math.cos(a + 0.1) * r, 72 + math.sin(a + 0.1) * r)
    end
    love.graphics.setLineStyle("rough")
    love.graphics.setLineWidth(2)
    for _, r in ipairs(self.rings) do
        love.graphics.setColor(color[1], color[2], color[3], r.life / 0.6)
        love.graphics.circle("line", W / 2, 72, r.r)
    end
    love.graphics.setLineWidth(1)
    for _, c in ipairs(self.coins) do
        -- squeeze the width with a sine wave: a spinning coin
        local w = math.max(1, math.floor(math.abs(math.cos(self.t * 8 + c.spin)) * 5 + 0.5))
        love.graphics.setColor(0.75, 0.5, 0.15)
        love.graphics.rectangle("fill", math.floor(c.x - w / 2), math.floor(c.y), w, 6)
        love.graphics.setColor(1, 0.85, 0.3)
        love.graphics.rectangle("fill", math.floor(c.x - w / 2), math.floor(c.y), math.max(1, w - 1), 5)
    end
    slot(self.prize, W / 2, 72, math.max(1, math.floor(5 + self.pop.x * 4 + 0.5)), 1)
    for _, s in ipairs(self.sparks) do
        local c = s.white and { 1, 1, 1 } or s.color or color
        love.graphics.setColor(c[1], c[2], c[3], math.min(1, s.life * 3))
        love.graphics.rectangle("fill", math.floor(s.x), math.floor(s.y),
            s.color and math.floor(math.abs(math.cos(self.t * 9 + s.spin)) * 2) + 1 or 2, 2)
    end
    center(self.prize.rarity:upper(), self.party.shout and 31 or 24, assets.font, color)
    if self.party.shout then shout(self.party.shout, 12, self.t, color, order == 4) end
    center(self.prize.name, 112, assets.bigFont, color)
    center(self.prize.desc, 134, assets.font, { 0.9, 0.88, 0.95 })
    if self.party.gold > 0 then
        -- the bonus counts up instead of just appearing
        local shown = math.floor(self.party.gold * util.clamp((self.t - 0.4) / 0.8, 0, 1))
        center("+" .. shown .. " GOLD", 155, assets.font, { 1, 0.85, 0.3 })
    end
    center(self.owned > 1 and "LEVEL " .. self.owned .. "!" or "NEW!", 146, assets.font, { 1, 0.9, 0.5 })
    if self.t > math.max(0.6, self.party.hold) and math.floor(self.t * 2) % 2 == 0 then
        center(label, 164, assets.font, { 0.65, 0.6, 0.75 })
    end
    love.graphics.pop()
    -- white flash at the moment of the reveal
    if self.t < 0.2 then
        love.graphics.setColor(1, 1, 1, (1 - self.t / 0.2) * (0.3 + order * 0.15))
        love.graphics.rectangle("fill", 0, 0, W, 180)
    end
    love.graphics.setColor(1, 1, 1)
end

return roulette
