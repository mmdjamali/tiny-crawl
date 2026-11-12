-- hud.lua: hearts, gold counter, floor number. Hearts are drawn with
-- rectangles (pixel art in code!) since the tileset has no heart icon.
local assets = require("src.assets")
local util = require("src.util")

local Hud = {}
Hud.__index = Hud

-- 7x6 heart. 1 = fill, 2 = highlight
local HEART = {
    "0110110",
    "1211111",
    "1111111",
    "0111110",
    "0011100",
    "0001000",
}

function Hud.new()
    local self = setmetatable({}, Hud)
    self.heartPop = {}      -- per-heart bounce springs
    self.goldPop = util.spring(0, 500, 14)
    self.swapPop = util.spring(0, 500, 14)
    self.arrowPop = util.spring(0, 500, 14)
    self.shownGold = 0
    self.hurtFlash = 0
    return self
end

function Hud:onHurt()
    self.hurtFlash = 0.35
    self.lostHeart = true
end
function Hud:onHeal() self.healed = true end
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

local function drawHeart(x, y, full)
    for row = 1, #HEART do
        for col = 1, #HEART[row] do
            local c = HEART[row]:sub(col, col)
            if c ~= "0" then
                if not full then
                    love.graphics.setColor(0.25, 0.15, 0.2)
                elseif c == "2" then
                    love.graphics.setColor(1, 0.75, 0.75)
                else
                    love.graphics.setColor(0.9, 0.2, 0.3)
                end
                love.graphics.rectangle("fill", x + col - 4, y + row - 3, 1, 1)
            end
        end
    end
end

-- p: whose hearts this HUD tracks (player 1 unless given).
function Hud:update(dt, game, p)
    p = p or game.player
    for i = 1, p.maxHp do
        self.heartPop[i] = self.heartPop[i] or util.spring(0, 500, 12)
        util.updateSpring(self.heartPop[i], dt)
    end
    if self.lostHeart then
        self.lostHeart = false
        local i = p.hp + 1
        if self.heartPop[i] then self.heartPop[i].v = self.heartPop[i].v + 25 end
    end
    if self.healed then
        self.healed = false
        if self.heartPop[p.hp] then self.heartPop[p.hp].v = self.heartPop[p.hp].v + 25 end
    end
    util.updateSpring(self.goldPop, dt)
    util.updateSpring(self.swapPop, dt)
    util.updateSpring(self.arrowPop, dt)
    self.hurtFlash = math.max(0, self.hurtFlash - dt)
    -- the number counts up instead of jumping
    self.shownGold = util.approach(self.shownGold, game.gold, math.max(10, (game.gold - self.shownGold) * 8) * dt)
end

-- Player 2 passes p and oy: just their hearts and weapons, one row down.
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

    -- hearts hop when they change; the last one "beats" at 1 hp
    for i = 1, p.maxHp do
        local pop = self.heartPop[i] and self.heartPop[i].x or 0
        local hop = math.floor(-math.abs(pop) * 3 + 0.5)
        if p.hp == 1 and i == 1 then hop = hop - math.floor(math.max(0, math.sin(love.timer.getTime() * 8)) * 2 + 0.5) end
        drawHeart(10 + (i - 1) * 9, 9 + hop + oy, i <= p.hp)
    end

    -- weapon slots: the selected one is lit up and hops when you swap
    local sx = 60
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
    local f = "FLOOR " .. game.depth
    local fw = assets.font:getWidth(f)
    love.graphics.setColor(0, 0, 0)
    love.graphics.print(f, math.floor(w / 2 - fw / 2) + 1, 4)
    if game.room.boss then love.graphics.setColor(1, 0.45, 0.4) else love.graphics.setColor(0.85, 0.8, 0.9) end
    love.graphics.print(f, math.floor(w / 2 - fw / 2), 3)
    love.graphics.setColor(1, 1, 1)

    self:drawBossBar(game, w, h)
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
