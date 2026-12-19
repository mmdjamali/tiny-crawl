-- hud.lua: health bar under the hero, weapons, gold counter, forest number.
local assets = require("src.assets")
local util = require("src.util")

local Hud = {}
Hud.__index = Hud

function Hud.new()
    local self = setmetatable({}, Hud)
    self.barPop = util.spring(0, 500, 12)   -- the health bar jumps when it changes
    self.healGlow = 0
    self.goldPop = util.spring(0, 500, 14)
    self.swapPop = util.spring(0, 500, 14)
    self.arrowPop = util.spring(0, 500, 14)
    self.shownGold = 0
    self.hurtFlash = 0
    return self
end

function Hud:onHurt()
    self.hurtFlash = 0.35
    self.barPop.v = self.barPop.v + 40
end
function Hud:onHeal()
    self.healGlow = 0.4
    self.barPop.v = self.barPop.v + 25
end
function Hud:onSwap() self.swapPop.v = self.swapPop.v + 30 end
function Hud:onArrows() self.arrowPop.v = self.arrowPop.v + 10 end
function Hud:onGold() self.goldPop.v = self.goldPop.v + 10 end

-- 11x11 bow icon. W = wood, S = string, A = arrow shaft, T = tip, F = feathers
local BOW_ICON = {
    "...WW......",
    "...S.W.....",
    "...S..W....",
    "...S...W...",
    "F..S...W...",
    "FAAAAAAAATT",
    "F..S...W...",
    "...S...W...",
    "...S..W....",
    "...S.W.....",
    "...WW......",
}
local ICON_COLORS = {
    W = { 0.72, 0.47, 0.25 }, S = { 0.9, 0.88, 0.8 }, A = { 0.55, 0.36, 0.22 },
    T = { 0.8, 0.85, 0.9 }, F = { 1, 1, 1 },
}

local function drawIcon(icon, x, y, alpha)
    for row = 1, #icon do
        for col = 1, #icon[row] do
            local c = ICON_COLORS[icon[row]:sub(col, col)]
            if c then
                love.graphics.setColor(c[1], c[2], c[3], alpha)
                love.graphics.rectangle("fill", x + col - 1, y + row - 1, 1, 1)
            end
        end
    end
end

-- p: whose health this HUD tracks (player 1 unless given).
function Hud:update(dt, game, p)
    p = p or game.player
    util.updateSpring(self.barPop, dt)
    self.healGlow = math.max(0, self.healGlow - dt)
    -- the white part of the bar waits a moment, then slides down to your real health
    self.shownHp = math.max(p.hp, (self.shownHp or p.hp) - (self.hurtFlash > 0 and 0 or 4 * dt))
    util.updateSpring(self.goldPop, dt)
    util.updateSpring(self.swapPop, dt)
    util.updateSpring(self.arrowPop, dt)
    self.hurtFlash = math.max(0, self.hurtFlash - dt)
    -- the number counts up instead of jumping
    self.shownGold = util.approach(self.shownGold, game.gold, math.max(10, (game.gold - self.shownGold) * 8) * dt)
end

-- The health bar under a hero: one block per health point, so you can
-- count how many hits you have left. Drawn in room coordinates.
function Hud:drawHealth(p)
    if p.dead then return end
    -- pixels per health point. With lots of health the bar stops growing:
    -- the blocks melt together into one smooth bar.
    local blocks = p.maxHp <= 16
    local block = blocks and 3 or 48 / p.maxHp
    local w = math.floor(p.maxHp * block + 1.5)
    local x = math.floor(p.x + 0.5) - math.floor(w / 2)
    local y = math.floor(p.y + 0.5) + 3 - math.floor(math.abs(self.barPop.x) + 0.5)
    local low = p.hp <= 2
    -- green, then orange, then a pulsing red
    local part = p.hp / p.maxHp
    local c = (part > 0.6 and { 0.35, 0.85, 0.4 }) or (not low and { 1, 0.7, 0.25 }) or { 0.95, 0.25, 0.3 }
    if low then
        local pulse = 0.5 + 0.5 * math.sin(love.timer.getTime() * (p.hp == 1 and 12 or 7))
        c = { c[1], c[2] + 0.3 * pulse, c[3] + 0.3 * pulse }
    end
    if self.healGlow > 0 then c = { 0.75, 1, 0.75 } end

    local fill = math.max(p.hp > 0 and 1 or 0, math.floor(p.hp * block + 0.5))
    love.graphics.setColor(0.06, 0.04, 0.08)
    love.graphics.rectangle("fill", x - 1, y - 1, w + 2, 5)
    love.graphics.setColor(0.28, 0.16, 0.2)
    love.graphics.rectangle("fill", x, y, w, 3)
    love.graphics.setColor(1, 1, 1)
    love.graphics.rectangle("fill", x, y, math.floor(math.min(self.shownHp or p.hp, p.maxHp) * block + 0.5), 3)
    love.graphics.setColor(c)
    love.graphics.rectangle("fill", x, y, fill + (p.hp == p.maxHp and 1 or 0), 3)
    love.graphics.setColor(1, 1, 1, 0.35)        -- a shine along the top
    love.graphics.rectangle("fill", x, y, fill, 1)
    love.graphics.setColor(0.06, 0.04, 0.08)
    for i = 1, blocks and p.maxHp - 1 or 0 do love.graphics.rectangle("fill", x + i * block, y, 1, 3) end
    love.graphics.setColor(1, 1, 1)
end

-- Player 2 passes p and oy: just their weapons, one row down.
function Hud:draw(game, w, h, p, oy)
    p = p or game.player
    oy = oy or 0

    -- red edges when hurt
    if self.hurtFlash > 0 then
        local a = self.hurtFlash / 0.35 * 0.5
        love.graphics.setColor(0.8, 0.05, 0.1, a)
        love.graphics.rectangle("fill", 0, 0, w, 3)
        love.graphics.rectangle("fill", 0, h - 3, w, 3)
        love.graphics.rectangle("fill", 0, 0, 3, h)
        love.graphics.rectangle("fill", w - 3, 0, 3, h)
    end

    -- weapon slots: the selected one is lit up and hops when you swap
    local sx = 4
    for i, w in ipairs({ "sword", "bow" }) do
        local x = sx + (i - 1) * 15
        local active = p.weapon == w
        local y = 2 + oy + (active and math.floor(-math.abs(self.swapPop.x) * 0.1 + 0.5) or 0)
        love.graphics.setColor(0.08, 0.05, 0.1, 0.8)
        love.graphics.rectangle("fill", x, y, 13, 13)
        if active then love.graphics.setColor(1, 0.9, 0.5) else love.graphics.setColor(0.35, 0.3, 0.4) end
        love.graphics.rectangle("line", x + 0.5, y + 0.5, 12, 12)
        local a = active and 1 or 0.45
        if w == "sword" then
            love.graphics.setColor(1, 1, 1, a)
            assets.draw(assets.T.sword, x + 6.5, y + 6.5, math.pi / 4, 0.75, 0.75, 8, 8)
        else
            drawIcon(BOW_ICON, x + 1, y + 1, a)
        end
    end
    love.graphics.setColor(1, 1, 1)

    love.graphics.setFont(assets.font)
    -- arrow count
    local astr = tostring(p.arrows)
    local ay = 4 + oy + math.floor(-math.abs(self.arrowPop.x) * 0.12 + 0.5)
    local acol = p.arrows == 0 and { 1, 0.4, 0.4 } or { 0.9, 0.85, 0.75 }
    love.graphics.setColor(0, 0, 0)
    love.graphics.print(astr, sx + 32, ay + 1)
    love.graphics.setColor(acol)
    love.graphics.print(astr, sx + 31, ay)
    if oy > 0 then love.graphics.setColor(1, 1, 1) return end   -- the rest is shared

    -- gold
    local gy = math.floor(-math.abs(self.goldPop.x) * 0.15 + 0.5)   -- hop when gold is picked up
    local cx = w - 44
    love.graphics.setColor(1, 0.85, 0.3)
    love.graphics.rectangle("fill", cx, 5, 4, 5)
    local str = tostring(math.floor(self.shownGold + 0.5))
    love.graphics.setColor(0, 0, 0)
    love.graphics.print(str, cx + 8, 4 + gy)
    love.graphics.setColor(1, 0.95, 0.7)
    love.graphics.print(str, cx + 7, 3 + gy)

    -- floor number, centered (red on boss floors)
    local f = "FOREST " .. game.depth
    local fw = assets.font:getWidth(f)
    love.graphics.setColor(0, 0, 0)
    love.graphics.print(f, math.floor(w / 2 - fw / 2) + 1, 4)
    if game.room.boss then love.graphics.setColor(1, 0.45, 0.4) else love.graphics.setColor(0.85, 0.8, 0.9) end
    love.graphics.print(f, math.floor(w / 2 - fw / 2), 3)
    love.graphics.setColor(1, 1, 1)

    self:drawStreak(game, w)
    self:drawBossBar(game, w, h)
end

local FIRE = {
    { { 0.75, 0.13, 0.16 }, { 1, 0.45, 0.12 }, { 1, 0.86, 0.35 } },      -- outer, middle, core
    { { 0.16, 0.2, 0.78 }, { 0.2, 0.6, 1 }, { 0.75, 0.97, 1 } },         -- the same for blue fire
}

-- Swirling fire (see fireShader in assets.lua), its bottom middle at (cx, y).
local function drawFire(cx, y, w, h, heat, blue, time)
    local shader = assets.fireShader
    local function mixed(i)
        local a, b = FIRE[1][i], FIRE[2][i]
        return { util.lerp(a[1], b[1], blue), util.lerp(a[2], b[2], blue), util.lerp(a[3], b[3], blue) }
    end
    shader:send("time", time % 200)
    shader:send("heat", heat)
    shader:send("outer", mixed(1))
    shader:send("middle", mixed(2))
    shader:send("core", mixed(3))
    love.graphics.setShader(shader)
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(assets.pixel, cx - math.floor(w / 2), y - h, 0, w, h)
    love.graphics.setShader()
end

-- The kill streak, top right. From 10 kills it burns, hotter with every
-- kill, and at 50 it turns blue.
function Hud:drawStreak(game, w)
    local s = game.streak
    local cx = w - 32          -- everything is centered on this column
    -- the phone's pause button is in this corner, so move down there
    local top = require("src.input").device == "touch" and 46 or 24
    if s.heat > 0.03 then
        drawFire(cx, top + 19, 60, 46, math.min(1.15, s.heat + s.flare * 0.3), s.blue, game.time)
    end
    if s.n < 2 then return end
    local level = (s.n >= 50 and 3) or (s.n >= 25 and 2) or (s.n >= game.ON_FIRE and 1) or 0
    local font = assets.bigFont
    local str = tostring(s.n)
    local y = top - math.floor(math.abs(s.pop.x) * 2 + 0.5)
    local x = cx - math.floor(font:getWidth(str) / 2)
    if level >= 2 then x = x + math.floor(math.sin(game.time * 40) * (level - 1) * 0.6 + 0.5) end

    love.graphics.setFont(font)
    love.graphics.setColor(0.08, 0.03, 0.06)
    for _, o in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 }, { 1, 1 } }) do love.graphics.print(str, x + o[1], y + o[2]) end
    love.graphics.setColor(1, 1, 1)
    love.graphics.print(str, x, y)

    local label = ({ [0] = "STREAK", "ON FIRE!", "BLAZING!", "INFERNO!" })[level]
    local lx = cx - math.floor(assets.font:getWidth(label) / 2)
    love.graphics.setFont(assets.font)
    love.graphics.setColor(0.08, 0.03, 0.06)
    love.graphics.print(label, lx + 1, y + 20)
    love.graphics.setColor(level == 3 and { 0.6, 0.85, 1 } or level > 0 and { 1, 0.75, 0.3 } or { 0.85, 0.82, 0.9 })
    love.graphics.print(label, lx, y + 19)
    -- time left before the streak is lost
    local left = util.clamp(s.t / game.STREAK_TIME, 0, 1)
    love.graphics.setColor(0.08, 0.03, 0.06, 0.85)
    love.graphics.rectangle("fill", cx - 15, y + 30, 30, 4)
    love.graphics.setColor(left < 0.35 and { 1, 0.3, 0.25 } or { 1, 0.85, 0.4 })
    love.graphics.rectangle("fill", cx - 14, y + 31, math.floor(28 * left + 0.5), 2)
    love.graphics.setColor(1, 1, 1)
end

-- Boss health bar along the bottom. The red part drops at once; a
-- white part trails behind it, so you can SEE how much a hit took.
function Hud:drawBossBar(game, w, h)
    local b = game.boss
    if not b or not b.barT then return end
    local t = util.ease.outCubic(util.clamp(b.barT / 0.5, 0, 1))
    if b.dead then t = 1 - util.clamp((b.goneT or 0) / 0.4, 0, 1) end
    if t <= 0 then return end
    local bw, bh = 150, 3
    local x = math.floor(w / 2 - bw / 2)
    local y = math.floor(h - 6 + (1 - t) * 20)

    local name = b.def.name .. "  " .. b.def.title
    local nw = assets.font:getWidth(name)
    love.graphics.setFont(assets.font)
    love.graphics.setColor(0, 0, 0, t)
    love.graphics.print(name, math.floor(w / 2 - nw / 2) + 1, y - 9)
    love.graphics.setColor(1, 0.85, 0.6, t)
    love.graphics.print(name, math.floor(w / 2 - nw / 2), y - 10)

    love.graphics.setColor(0.08, 0.05, 0.1, 0.9 * t)
    love.graphics.rectangle("fill", x - 1, y - 1, bw + 2, bh + 2)
    love.graphics.setColor(0.25, 0.12, 0.15, t)
    love.graphics.rectangle("fill", x, y, bw, bh)
    local trail = math.floor(bw * util.clamp(b.shownHp / b.maxHp, 0, 1) + 0.5)
    local fill = math.floor(bw * util.clamp(b.hp / b.maxHp, 0, 1) + 0.5)
    love.graphics.setColor(1, 0.95, 0.85, t)
    love.graphics.rectangle("fill", x, y, trail, bh)
    local pulse = b.rage and (0.5 + 0.5 * math.sin(love.timer.getTime() * 10)) or 0
    love.graphics.setColor(0.85 + 0.15 * pulse, 0.15 + 0.15 * pulse, 0.2, t)
    love.graphics.rectangle("fill", x, y, fill, bh)
    love.graphics.setColor(1, 0.5, 0.5, 0.6 * t)
    love.graphics.rectangle("fill", x, y, fill, 1)     -- highlight on top
    -- a notch at half health: that's where it gets angry
    love.graphics.setColor(0.08, 0.05, 0.1, t)
    love.graphics.rectangle("fill", x + math.floor(bw / 2), y, 1, bh)
    love.graphics.setColor(1, 1, 1)
end

-- shared with touch.lua
Hud.drawIcon = drawIcon
Hud.BOW_ICON = BOW_ICON

return Hud
