-- powers.lua: everything you can win from a chest.
--
-- HOW TO ADD YOUR OWN POWER: copy one of the blocks below and change it.
--   id      short unique name
--   rarity  "common", "rare", "epic" or "legendary"
--   max     optional: how many you can stack. Ours have no limit
--   now     text for the POWERS screen: what n of them give you (it also gets S,
--           the collection, if you need to look something up)
--   icon    9x9 pixel art, one letter per pixel (see COLORS)
-- Then add one or more "hooks": functions the game calls when something
-- happens. `n` is how many of this power you own, so use it to make
-- stacking stronger!
--   onGain(game, n)              you just won it
--   onSwing(game, n, p)          player p swung the sword
--   onShoot(game, n, p, power)   player p shot an arrow (power 0..1)
--   onDash(game, n, p)           player p started a dash
--   onHit(game, n, e)            your sword or arrow hit enemy e
--   onKill(game, n, e)           enemy e died
--   onHurt(game, n, p)           player p got hurt
--   onChest(game, n)             you opened a chest
--   update(game, n, dt)          every frame
-- Handy helpers: powers.damage(e, amount, fromX, fromY, game)
--                powers.nearby(game, x, y, radius)  -> enemies, closest first
local assets = require("src.assets")
local util = require("src.util")
local fx = require("src.fx")
local arrows = require("src.arrows")

local powers = {}
local FIRE_COLORS                 -- made the first time something burns
local show = util.showDamage   -- damage in texts is 10 times bigger, like the numbers on screen

-- weight: how often it shows up. Bigger = more common.
powers.rarities = {
    common    = { order = 1, weight = 60, luck = 0,    color = { 0.8, 0.85, 0.9 } },
    rare      = { order = 2, weight = 28, luck = 0.25, color = { 0.4, 0.7, 1 } },
    epic      = { order = 3, weight = 10, luck = 0.4,  color = { 0.8, 0.45, 1 } },
    legendary = { order = 4, weight = 3,  luck = 0.5,  color = { 1, 0.75, 0.2 } },
}

local COLORS = {
    W = { 1, 1, 1 },        S = { 0.72, 0.78, 0.88 }, D = { 0.4, 0.45, 0.58 },
    R = { 0.9, 0.2, 0.3 },  P = { 1, 0.7, 0.75 },     O = { 1, 0.55, 0.2 },
    Y = { 1, 0.88, 0.35 },  B = { 0.6, 0.38, 0.22 },  N = { 0.36, 0.22, 0.16 },
    G = { 0.45, 0.8, 0.4 }, F = { 0.22, 0.5, 0.3 },   C = { 0.5, 0.85, 1 },
    K = { 0.12, 0.08, 0.12 }, V = { 0.75, 0.5, 1 },
}

------------------------------------------------------------------------
-- helpers
------------------------------------------------------------------------

-- Hurt an enemy with a power. These hits are "soft": they don't freeze the
-- screen or stop the enemy, or a swarm of bees would lock the whole game up.
function powers.damage(e, amount, fromX, fromY, game)
    if game.state == "dead" then return end   -- the run is over: powers stop working
    if e.dead or not e:canBeHit() then return end
    local dx, dy = util.norm(e.x - fromX, e.y - fromY)
    e:hurt(amount, dx, dy, game, true)
end

-- Enemies that can be hit within `radius` of (x, y), closest first.
function powers.nearby(game, x, y, radius)
    local list = {}
    for i, e in ipairs(game.enemies) do
        if not e.dead and e:canBeHit() then
            local d = util.dist(x, y, e.x, e.y) - e.hw
            if d < radius then table.insert(list, { e = e, d = d, i = i }) end
        end
    end
    table.sort(list, function(a, b) if a.d == b.d then return a.i < b.i end return a.d < b.d end)
    for i, item in ipairs(list) do list[i] = item.e end
    return list
end

-- Just the closest one: same answer as nearby(...)[1] without building and
-- sorting a list. Every bee asks this every frame.
function powers.nearest(game, x, y, radius)
    local best, bestD = nil, radius
    for _, e in ipairs(game.enemies) do
        if not e.dead and e:canBeHit() then
            local d = util.dist(x, y, e.x, e.y) - e.hw
            if d < bestD then best, bestD = e, d end
        end
    end
    return best
end

local function explode(game, x, y, radius, damage)
    fx.ring(x, y, radius, 0.35, { 1, 0.5, 0.4 })
    fx.burst(x, y, { count = 24, speed = 110, up = 70, life = 0.6, colors = { COLORS.R, COLORS.O, COLORS.W } })
    fx.shake(0.3)
    assets.play("thud", 0.6, 0.15, 0.8)
    for _, e in ipairs(powers.nearby(game, x, y, radius)) do powers.damage(e, damage, x, y, game) end
end

-- NO LIMITS: every power can be found again and again, so each one needs a
-- formula that still works at level 50. Two tricks used below:
--   * things that would break the game (running speed) grow less each time
--   * things there can't be endless copies of (bees) get stronger instead
local WAVE_SPEED = 190
local function moon(n)
    return {
        damage = 0.5 * n,
        reach = 50 + 20 * (n - 1),                 -- pixels it flies (a tile is 16)
        size = math.min(40, 7 + n),
        waves = 1 + 2 * math.min(8, math.floor(n / 5)),   -- 2 more waves every 5 levels
    }
end

-- 1.1x speed with one pair of boots, closing in on 2.5x but never reaching it.
function powers.speed(n) return 1 + 1.5 * n / (n + 14) end

local MAX_BEES = 30
local function beeCount(n) return math.min(n, MAX_BEES) end
local function beeDamage(n) return 0.5 * n / beeCount(n) end

local function boom(n)
    return { chance = math.min(1, 0.15 + 0.15 * n), radius = math.min(110, 32 + 4 * n), damage = 1.5 + 0.5 * n }
end

-- STAR SHIELD: seconds you're untouchable, and seconds until it's ready again.
-- Both stop somewhere, or at high levels nothing could ever hurt you.
local function starTime(n) return math.min(6, 1.5 + 0.5 * n) end
local function starWait(n) return math.max(8, 20 - n) end

-- FROST: how fast a cold enemy still is (1 = normal), and for how long
local function cold(n) return math.max(0.15, 1 / (1 + 0.4 * n)), math.min(4, 1.5 + 0.1 * n) end

-- WIND BELL: how far it blows
local function gust(n) return math.min(90, 34 + 4 * n) end

-- COIN MAGNET: extra pixels (a tile is 16)
function powers.magnet(n) return 28 * n end

-- kills needed, and how much you heal
local function vampire(n) return math.max(4, 12 - 2 * n), math.max(1, n - 3) end

------------------------------------------------------------------------
-- THE POWERS
------------------------------------------------------------------------
powers.list = {
    {
        id = "blade", name = "SHARP BLADE", rarity = "common", desc = "sword hits 50% harder",
        now = function(n) return "sword does " .. show(1 + 0.5 * n) .. " damage" end,
        icon = { ".......SW", "......SWS", ".....SWS.", "....SWS..", "B..SWS...", ".BSWS....", "..BS.....", ".B.B.....", "B........" },
        -- no hook: player.lua asks game.has("blade") when the sword hits
    },
    {
        id = "boots", name = "SWIFT BOOTS", rarity = "common", desc = "run 10% faster",
        now = function(n) return "+" .. math.floor((powers.speed(n) - 1) * 100 + 0.5) .. "% speed" end,
        icon = { ".........", "..BBB....", "..BOB....", "..BOB....", "W.BOB....", "WWBOOBB..", ".WBOOOOB.", "..NNNNNN.", "........." },
    },
    {
        id = "thorns", name = "THORN COAT", rarity = "common", desc = "getting hurt stabs everyone near",
        now = function(n) return show(1 + n) .. " damage to everyone near" end,
        icon = { "....G....", ".G..G..G.", "..GGFGG..", "..GFFFG..", "GGFFRFFGG", "..GFFFG..", "..GGFGG..", ".G..G..G.", "....G...." },
        onHurt = function(game, n, p)
            fx.ring(p.x, p.y, 44, 0.35, COLORS.G)
            fx.burst(p.x, p.y, { count = 20, speed = 130, up = 30, life = 0.4, colors = { COLORS.G, COLORS.F } })
            for _, e in ipairs(powers.nearby(game, p.x, p.y, 44)) do powers.damage(e, 1 + n, p.x, p.y, game) end
        end,
    },
    {
        id = "acorn", name = "LUCKY ACORN", rarity = "common", desc = "more gold and better chests",
        now = function(n) return "+" .. 0.25 * n .. " coins per kill" end,
        icon = { "....N....", "....N....", "..NNNNN..", ".NBNBNBN.", ".NNNNNNN.", "..OYOOO..", "..OYOOO..", "...OOO...", "....O...." },
        onKill = function(game, n, e)
            -- 2.25 coins means: 2 for sure, and a 25% chance of a third
            local coins = 0.25 * n
            local count = math.floor(coins) + (love.math.random() < coins % 1 and 1 or 0)
            for _ = 1, math.min(count, 12) do game.dropCoin(e.x, e.y - 2) end
        end,
    },
    {
        id = "snack", name = "SNACK BOX", rarity = "common", desc = "opening a chest heals you",
        now = function(n) return "heal " .. n .. " per chest, or " .. 4 * n .. " gold if you're full" end,
        icon = { "....N....", "...NGG...", ".RRRNRRR.", "RPRRRRRRR", "RPRRRRRRR", "RRRRRRRRR", "RRRRRRRRR", ".RRRRRRR.", "..RR.RR.." },
        onChest = function(game, n)
            local healed = false
            for _, p in ipairs(game.players) do
                if not p.dead and p:heal(n) then
                    healed = true
                    p.hud:onHeal()
                    fx.text(p.x, p.y - 22, "+" .. n, COLORS.R)
                    fx.ring(p.x, p.y, 18, 0.4, COLORS.R)
                end
            end
            if healed then assets.play("heal", 0.5, 0.05)
            else
                game.gold = game.gold + 4 * n
                game.hud:onGold()
                fx.text(game.player.x, game.player.y - 22, "+" .. 4 * n .. " GOLD", COLORS.Y)
            end
        end,
    },
    {
        id = "magnet", name = "COIN MAGNET", rarity = "common", desc = "coins and potions fly to you from further",
        now = function(n) return "+" .. powers.magnet(n) / 16 .. " tiles of reach" end,
        icon = { "SS.....SS", "SS.....SS", "RR.....RR", "RR.....RR", "RR.....RR", "RRR...RRR", ".RRRRRRR.", "..RRRRR..", "........." },
        -- no hook: items.lua asks for powers.magnet(n)
    },
    {
        id = "bell", name = "WIND BELL", rarity = "common", desc = "your dash blows monsters away",
        now = function(n) return show(0.5 * n) .. " damage and a push, " .. gust(n) .. " pixels around" end,
        icon = { "....Y....", "...YYY...", "..YWYYY..", "..YWYYY..", "..YWYYY..", ".YYYYYYY.", "YYYYYYYYY", "....O....", "........." },
        onDash = function(game, n, p)
            local r = gust(n)
            fx.ring(p.x, p.y, r, 0.3, COLORS.W)
            fx.ring(p.x, p.y, r * 0.6, 0.2, COLORS.C)
            for _, e in ipairs(powers.nearby(game, p.x, p.y, r)) do
                powers.damage(e, 0.5 * n, p.x, p.y, game)
                if not e.heavy then                          -- bosses don't move
                    local dx, dy = util.norm(e.x - p.x, e.y - p.y)
                    e.kx, e.ky = dx * 260, dy * 260
                end
            end
        end,
    },
    {
        id = "split", name = "TRIPLE ARROW", rarity = "rare", desc = "shoot 2 extra arrows",
        now = function(n) return 2 * n .. " extra arrows" end,
        icon = { "W...W...W", "SW..W..WS", ".B..B..B.", ".B..B..B.", "..B.B.B..", "..B.B.B..", "...BBB...", "....B....", "...R.R..." },
        onShoot = function(game, n, p, power)
            local base = math.atan2(p.aimY, p.aimX)
            local gap = math.min(0.2, math.pi / (n + 1))   -- at high levels they fill the whole circle
            for i = 1, n do
                for side = -1, 1, 2 do
                    local a = base + side * i * gap
                    local arrow = arrows.new(p.x + math.cos(a) * 6, p.y + math.sin(a) * 6, math.cos(a), math.sin(a), power)
                    arrow.damage = arrow.damage * 0.5
                    arrow.magic = true   -- vanishes after landing, so you can't farm arrows
                    table.insert(game.arrows, arrow)
                end
            end
        end,
    },
    {
        id = "heart", name = "BIG HEART", rarity = "rare", desc = "+1 max health",
        now = function(n) return "+" .. n .. " max health" end,
        icon = { ".........", ".RRR.RRR.", "RPPRRRRRR", "RPRRRRRRR", "RRRRRRRRR", ".RRRRRRR.", "..RRRRR..", "...RRR...", "....R...." },
        onGain = function(game)
            for _, p in ipairs(game.players) do
                p.maxHp = p.maxHp + 1
                if not p.dead then p:heal(1) p.hud:onHeal() end
            end
        end,
    },
    {
        id = "firedash", name = "FIRE DASH", rarity = "rare", desc = "your dash leaves burning ground",
        now = function(n) return show(0.5 * n) .. " damage per burn, lasts " .. math.min(6, 1.2 + 0.4 * n) .. "s" end,
        icon = { "....R....", "...RR....", "...ROR...", "..ROOR.R.", ".RROOORR.", ".ROOYOOR.", ".ROYYYOR.", "..OYWYO..", "...OOO..." },
        update = function(game, n, dt)
            local S = game.powers
            for _, p in ipairs(game.players) do
                if p:isDashing() and not p.dead then
                    p.fireT = (p.fireT or 0) - dt
                    if p.fireT <= 0 then
                        p.fireT = 0.03
                        table.insert(S.flames, { x = p.x, y = p.y, life = math.min(6, 1.2 + 0.4 * n), damage = 0.5 * n, born = S.t, seed = love.math.random() * 10 })
                    end
                end
            end
        end,
    },
    {
        id = "mushroom", name = "BOOM SHROOM", rarity = "rare", desc = "enemies may explode when they die",
        now = function(n) local b = boom(n) return math.floor(b.chance * 100 + 0.5) .. "% chance, " .. show(b.damage) .. " damage" end,
        icon = { ".........", "..RRRRR..", ".RWWRRRR.", "RRWWRRWRR", "RRRRRRRRR", "RRRWRRRRR", "...SWW...", "...SWW...", "...SWW..." },
        onKill = function(game, n, e)
            local b = boom(n)
            if love.math.random() < b.chance then explode(game, e.x, e.y, b.radius, b.damage) end
        end,
    },
    {
        id = "bees", name = "ANGRY BEES", rarity = "rare", desc = "a bee fights for you",
        now = function(n) return beeCount(n) .. (n == 1 and " bee, " or " bees, ") .. show(beeDamage(n)) .. " damage each" end,
        icon = { "..WW.WW..", ".WSSWSSW.", ".WSSWSSW.", "..WWWWW..", ".KYKYKYY.", "KKYKYKYKY", ".KYKYKYY.", "..YKYKY..", "........." },
        update = function(game, n, dt)
            local S = game.powers
            while #S.bees < beeCount(n) do
                table.insert(S.bees, { x = game.player.x, y = game.player.y, vx = 0, vy = 0, wait = 0, seed = #S.bees * 2.4 })
            end
            for _, b in ipairs(S.bees) do
                b.wait = math.max(0, b.wait - dt)
                local p = game.target(b.x, b.y)
                local e = b.wait == 0 and game.state ~= "dead" and powers.nearest(game, p.x, p.y, 95)
                -- no enemy? buzz in a circle around the hero
                local a = S.t * 2.5 + b.seed
                local tx, ty = p.x + math.cos(a) * 18, p.y + math.sin(a) * 12
                if e then tx, ty = e.x, e.y end
                local nx, ny = util.norm(tx - b.x, ty - b.y)
                local speed = math.min(130, util.dist(tx, ty, b.x, b.y) * 8)
                b.vx, b.vy = util.damp(b.vx, nx * speed, 7, dt), util.damp(b.vy, ny * speed, 7, dt)
                b.x, b.y = b.x + b.vx * dt, b.y + b.vy * dt
                if e and util.dist(b.x, b.y, e.x, e.y) < e.hw + 4 then
                    powers.damage(e, beeDamage(n), b.x, b.y, game)
                    b.wait = 0.9
                    b.vx, b.vy = -nx * 90, -ny * 90   -- bounce off
                end
            end
        end,
    },
    {
        id = "frost", name = "FROST EDGE", rarity = "rare", desc = "your hits slow enemies down",
        now = function(n) local slow, time = cold(n) return math.floor((1 - slow) * 100 + 0.5) .. "% slower for " .. time .. "s" end,
        icon = { "....C....", ".C..C..C.", "..C.C.C..", "...CWC...", "CCCWWWCCC", "...CWC...", "..C.C.C..", ".C..C..C.", "....C...." },
        onHit = function(game, n, e)
            local slow, time = cold(n)
            if e.isBoss then slow = 1 - (1 - slow) * 0.4 end       -- bosses feel less of it
            e.cold, e.coldT = slow, time
            fx.burst(e.x, e.y, { z = 8, count = 5, speed = 30, up = 20, gravity = 60, life = 0.6, size = 1, colors = { COLORS.C, COLORS.W } })
        end,
    },
    {
        id = "star", name = "STAR SHIELD", rarity = "epic", desc = "blocks a hit, then nothing can touch you",
        now = function(n) return "untouchable for " .. starTime(n) .. "s, ready again after " .. starWait(n) .. "s" end,
        icon = { "....Y....", "....Y....", "...YYY...", "YYYYWYYYY", ".YYWWWYY.", "..YYWYY..", "..YYYYY..", ".YYY.YYY.", ".Y.....Y." },
        -- it starts in powers.block (below), when something hits you
        update = function(game, n, dt)
            for _, p in ipairs(game.players) do
                if (p.star or 0) > 0 then
                    p.star = p.star - dt
                    -- running into monsters hurts THEM now
                    for _, e in ipairs(powers.nearby(game, p.x, p.y, 12)) do
                        if (e.starAt or 0) <= game.powers.t then
                            e.starAt = game.powers.t + 0.3
                            powers.damage(e, 1 + n, p.x, p.y, game)
                        end
                    end
                else
                    local before = p.starWait or 0
                    p.starWait = math.max(0, before - dt)
                    if before > 0 and p.starWait == 0 then
                        fx.ring(p.x, p.y - 6, 16, 0.3, COLORS.Y)
                        assets.play("bowpower", 0.25, 0, 1.6)
                    end
                end
            end
        end,
    },
    {
        id = "storm", name = "STORM HIT", rarity = "epic", desc = "every 5th hit calls lightning",
        now = function(n) return "hits " .. n + 1 .. " enemies for " .. show(1.5 + 0.5 * n) .. " damage" end,
        icon = { ".....YY..", "....YY...", "...YYY...", "..YYY....", ".YYYWYY..", "...WYY...", "..YYY....", "..YY.....", ".Y......." },
        onHit = function(game, n, e)
            local S = game.powers
            S.hits = S.hits + 1
            if S.hits % 5 ~= 0 then return end
            for i, other in ipairs(powers.nearby(game, e.x, e.y, 110)) do
                if i > n + 1 then break end
                -- a jagged line from the sky, remade for every bolt
                local points, x = {}, other.x
                for step = 0, 8 do
                    table.insert(points, math.floor(x + (step == 8 and 0 or util.rand(-6, 6))))
                    table.insert(points, math.floor(other.y - (8 - step) * 14))
                end
                table.insert(S.bolts, { points = points, x = other.x, y = other.y, life = 0.22 })
                fx.ring(other.x, other.y, 18, 0.25, COLORS.C)
                powers.damage(other, 1.5 + 0.5 * n, other.x, other.y + 1, game)
            end
            fx.shake(0.25)
            assets.play("bowpower", 0.4, 0.1, 1.4)
        end,
    },
    {
        id = "vampire", name = "VAMPIRE TOOTH", rarity = "epic", desc = "kills slowly heal you",
        now = function(n) local kills, heal = vampire(n) return "heal " .. heal .. " every " .. kills .. " kills" end,
        icon = { ".........", ".RRRRRRR.", ".WWWWWWW.", ".WWSWWSW.", "..WW.WW..", "..WW.WW..", "...W..W..", "...R..R..", "......R.." },
        onKill = function(game, n)
            local S = game.powers
            S.kills = S.kills + 1
            local kills, heal = vampire(n)
            if S.kills < kills then return end
            S.kills = 0
            for _, p in ipairs(game.players) do
                if not p.dead and p:heal(heal) then
                    p.hud:onHeal()
                    fx.text(p.x, p.y - 22, "+" .. heal, COLORS.R)
                    assets.play("heal", 0.4, 0.05, 0.8)
                end
            end
        end,
    },
    {
        id = "phoenix", name = "PHOENIX FEATHER", rarity = "legendary", desc = "come back to life once",
        now = function(n, S)
            local left = n - S.revived
            return left == 0 and "used up, find another one" or left .. (left == 1 and " life left" or " lives left")
        end,
        icon = { ".......RO", "......ROY", ".....ROYO", "....ROYO.", "...ROYOR.", "..ROYOR..", "..RYOR...", ".N.RR....", "N........" },
        -- see powers.revive below
    },
    {
        id = "moon", name = "MOON BLADE", rarity = "legendary", desc = "your sword throws waves of light",
        now = function(n) local m = moon(n) return show(m.damage) .. " damage, reach " .. m.reach .. (m.waves > 1 and ", " .. m.waves .. " waves" or "") end,
        icon = { "...YYY...", ".YYY.....", ".YYW.....", "YYW......", "YYW......", "YYW......", ".YYW...Y.", ".YYYYYY..", "...YYY..." },
        onSwing = function(game, n, p)
            local cx, cy = p:center()
            local m = moon(n)
            local base = math.atan2(p.aimY, p.aimX)
            for i = 1, m.waves do
                local a = base + (i - (m.waves + 1) / 2) * 0.35
                local dx, dy = math.cos(a), math.sin(a)
                table.insert(game.powers.waves, { x = cx + dx * 10, y = cy + dy * 10, dx = dx, dy = dy,
                    life = m.reach / WAVE_SPEED, damage = m.damage, size = m.size, hit = {} })
            end
            assets.play("orb", 0.25, 0.1, 1.5)
        end,
    },
}

powers.byId = {}
for _, d in ipairs(powers.list) do powers.byId[d.id] = d end

------------------------------------------------------------------------
-- the collection you carry during one run (shared by both players)
------------------------------------------------------------------------
function powers.new()
    return { n = {}, order = {}, t = 0, hits = 0, kills = 0, opened = 0, revived = 0,
        flames = {}, bees = {}, bolts = {}, waves = {} }
end

-- Things lying around in the old clearing shouldn't follow you.
function powers.enterRoom(game)
    local S = game.powers
    S.flames, S.bolts, S.waves, S.bees = {}, {}, {}, {}
end

function powers.add(game, id)
    local S = game.powers
    if not S.n[id] then table.insert(S.order, id) end
    S.n[id] = (S.n[id] or 0) + 1
    local d = powers.byId[id]
    if d.onGain then d.onGain(game, S.n[id]) end
end

-- Tell every power you own that something happened.
function powers.call(game, hook, ...)
    for _, id in ipairs(game.powers.order) do
        local f = powers.byId[id][hook]
        if f then f(game, game.powers.n[id], ...) end
    end
end

-- Something is about to hurt player p. True if their Star Shield stops it.
function powers.block(game, p)
    local n = game.has("star")
    if n == 0 or (p.starWait or 0) > 0 then return false end
    p.star, p.starWait = starTime(n), starWait(n)
    fx.ring(p.x, p.y - 6, 40, 0.4, COLORS.Y)
    fx.burst(p.x, p.y, { count = 20, speed = 90, up = 60, life = 0.5, colors = { COLORS.Y, COLORS.W } })
    fx.text(p.x, p.y - 24, "BLOCKED!", COLORS.Y)
    fx.shake(0.25)
    assets.play("win2", 0.35, 0.05, 1.2)
    return true
end

-- Player p has no health left. True if a Phoenix Feather brings them back.
function powers.revive(game, p)
    local S = game.powers
    if game.has("phoenix") <= S.revived then return false end
    S.revived = S.revived + 1
    p.hp, p.invuln = math.ceil(p.maxHp / 2), 2.5
    p.hud:onHeal()
    explode(game, p.x, p.y, 75, 3 + 2 * game.has("phoenix"))
    fx.ring(p.x, p.y, 75, 0.6, COLORS.Y)
    fx.text(p.x, p.y - 26, "REBORN!", COLORS.O)
    assets.play("win2", 0.6, 0)
    return true
end

-- Pick a random power. Rare ones have a smaller "weight": imagine a wheel
-- where each power gets a slice as big as its weight, then we spin it.
-- minOrder: only this rarity or better (boss chests).
function powers.roll(game, minOrder)
    local S = game.powers
    local luck = S.n.acorn or 0
    local count, pool, total = {}, {}, 0
    local function allowed(d)
        return (not d.max or (S.n[d.id] or 0) < d.max) and powers.rarities[d.rarity].order >= (minOrder or 1)
    end
    for _, d in ipairs(powers.list) do
        if allowed(d) then count[d.rarity] = (count[d.rarity] or 0) + 1 end
    end
    for _, d in ipairs(powers.list) do
        if allowed(d) then
            local r = powers.rarities[d.rarity]
            -- powers of one rarity share its weight
            local w = r.weight * (1 + r.luck * luck) / count[d.rarity]
            total = total + w
            table.insert(pool, { d = d, w = w })
        end
    end
    local spin = love.math.random() * total
    for _, item in ipairs(pool) do
        spin = spin - item.w
        if spin <= 0 then return item.d end
    end
    return pool[#pool].d
end

function powers.update(dt, game)
    local S = game.powers
    S.t = S.t + dt
    powers.call(game, "update", dt)

    for i = #S.flames, 1, -1 do
        local f = S.flames[i]
        f.life = f.life - dt
        local touching = powers.nearest(game, f.x, f.y, 6) and powers.nearby(game, f.x, f.y, 6) or {}
        for _, e in ipairs(touching) do
            if (e.burnAt or 0) <= S.t then   -- burn each enemy 3 times a second at most
                e.burnAt = S.t + 0.33
                powers.damage(e, f.damage, f.x, f.y, game)
            end
        end
        if f.life <= 0 then table.remove(S.flames, i) end
    end
    for i = #S.bolts, 1, -1 do
        S.bolts[i].life = S.bolts[i].life - dt
        if S.bolts[i].life <= 0 then table.remove(S.bolts, i) end
    end
    for i = #S.waves, 1, -1 do
        local w = S.waves[i]
        w.life = w.life - dt
        w.x, w.y = w.x + w.dx * WAVE_SPEED * dt, w.y + w.dy * WAVE_SPEED * dt
        for _, e in ipairs(powers.nearby(game, w.x, w.y + 4, w.size - 1)) do
            if not w.hit[e] then
                w.hit[e] = true
                powers.damage(e, w.damage, w.x - w.dx * 20, w.y - w.dy * 20, game)
            end
        end
        if w.life <= 0 or game.room:blocksShot(w.x, w.y + 6) then
            fx.burst(w.x, w.y, { count = 5, speed = 40, up = 20, life = 0.3, size = 1, colors = { COLORS.Y, COLORS.W } })
            table.remove(S.waves, i)
        end
    end
end

------------------------------------------------------------------------
-- drawing
------------------------------------------------------------------------

-- Top-left corner at (x, y); `size` = screen pixels per icon pixel.
function powers.drawIcon(d, x, y, size, alpha)
    d.image = d.image or assets.iconImage(d.icon, COLORS)
    love.graphics.setColor(1, 1, 1, alpha or 1)
    love.graphics.draw(d.image, x, y, 0, size, size)
    love.graphics.setColor(1, 1, 1)
end

function powers.drawFloor(S)
    if #S.flames == 0 then return end
    -- burnt ground first, then all the flames together
    for _, f in ipairs(S.flames) do
        love.graphics.setColor(0.1, 0.05, 0.05, 0.3 * math.min(1, f.life * 2))
        love.graphics.ellipse("fill", math.floor(f.x), math.floor(f.y), 6, 3)
    end
    FIRE_COLORS = FIRE_COLORS or assets.fireColors(0)
    assets.startFire(S.t, FIRE_COLORS)
    for _, f in ipairs(S.flames) do
        -- pops up quickly, shrinks away at the end; higher levels burn bigger
        local grow = math.min(1, (S.t - f.born) * 7, f.life * 1.8)
        local size = 15 + math.min(9, f.damage * 1.5)
        assets.drawFlame(f.x, f.y + 2, size, size * 1.35, 0.35 + 0.6 * grow, f.seed / 10)
    end
    love.graphics.setShader()
    -- embers floating up
    for i, f in ipairs(S.flames) do
        local t = (S.t * 0.9 + f.seed) % 1
        if i % 2 == 0 and f.life > 0.3 then
            love.graphics.setColor(1, 0.85 - t * 0.4, 0.35, 1 - t)
            love.graphics.rectangle("fill", math.floor(f.x + math.sin(S.t * 4 + f.seed) * 4), math.floor(f.y - 8 - t * 18), 1, 1)
        end
    end
    love.graphics.setColor(1, 1, 1)
end

-- The Star Shield around a hero: a golden bubble while it works, and one tiny
-- star circling them when it's ready. (game.lua calls this for each player)
function powers.drawStar(S, p)
    if not S.n.star or p.dead then return end
    local x, y = math.floor(p.x + 0.5), math.floor(p.y - 7.5)
    local left = p.star or 0
    if left > 0 then
        if left < 0.7 and math.floor(left * 14) % 2 == 0 then return end      -- blinks: almost over!
        local c = COLORS.Y
        local r = 11 + math.sin(S.t * 10)
        love.graphics.setColor(c[1], c[2], c[3], 0.22)
        love.graphics.circle("fill", x, y, r)
        love.graphics.setLineStyle("rough")
        love.graphics.setColor(c[1], c[2], c[3], 0.9)
        love.graphics.circle("line", x, y, r)
        for i = 0, 2 do
            local a = S.t * 6 + i * math.pi * 2 / 3
            love.graphics.setColor(1, 1, 1)
            love.graphics.rectangle("fill", math.floor(x + math.cos(a) * r), math.floor(y + math.sin(a) * r), 2, 2)
        end
    elseif (p.starWait or 0) == 0 then
        local a = S.t * 3
        local sx, sy = math.floor(x + math.cos(a) * 10), math.floor(y + math.sin(a) * 5)
        love.graphics.setColor(COLORS.Y)
        love.graphics.rectangle("fill", sx - 1, sy, 3, 1)
        love.graphics.rectangle("fill", sx, sy - 1, 1, 3)
    end
    love.graphics.setColor(1, 1, 1)
end

function powers.drawTop(S)
    for _, b in ipairs(S.bees) do
        local x, y = math.floor(b.x), math.floor(b.y - 10 + math.sin(S.t * 9 + b.seed) * 2)
        assets.shadow(b.x, b.y, 2, 8)
        love.graphics.setColor(1, 1, 1, 0.8)
        love.graphics.rectangle("fill", x - 1, y - (math.floor(S.t * 30) % 2) - 2, 3, 2)
        love.graphics.setColor(0.12, 0.08, 0.12)
        love.graphics.rectangle("fill", x - 3, y - 1, 7, 5)
        love.graphics.setColor(COLORS.Y)
        love.graphics.rectangle("fill", x - 2, y, 2, 3)
        love.graphics.rectangle("fill", x + 1, y, 2, 3)
    end
    love.graphics.setLineStyle("rough")
    for _, w in ipairs(S.waves) do
        local a = math.atan2(w.dy, w.dx)
        if fx.pale(w.x, w.y) then        -- a dark edge, or you can't see it on snow
            love.graphics.setColor(fx.INK[1], fx.INK[2], fx.INK[3], math.min(1, w.life * 12))
            love.graphics.setLineWidth(5)
            love.graphics.arc("line", "open", w.x - w.dx * 8, w.y - w.dy * 8, w.size - 1.5, a - 0.95, a + 0.95)
        end
        for i, c in ipairs({ COLORS.Y, COLORS.W }) do
            love.graphics.setColor(c[1], c[2], c[3], math.min(1, w.life * 12))
            love.graphics.setLineWidth(4 - i)
            love.graphics.arc("line", "open", w.x - w.dx * 8, w.y - w.dy * 8, w.size - i, a - 0.9, a + 0.9)
        end
    end
    for _, b in ipairs(S.bolts) do
        if fx.pale(b.x, b.y) then
            love.graphics.setColor(fx.INK[1], fx.INK[2], fx.INK[3], math.min(1, b.life * 8))
            love.graphics.setLineWidth(5)
            love.graphics.line(b.points)
        end
        for i, c in ipairs({ COLORS.C, COLORS.W }) do
            love.graphics.setColor(c[1], c[2], c[3], math.min(1, b.life * 8))
            love.graphics.setLineWidth(i == 1 and 3 or 1)
            love.graphics.line(b.points)
        end
    end
    love.graphics.setLineWidth(1)
    love.graphics.setColor(1, 1, 1)
end

function powers.lights(S, out)
    for i, f in ipairs(S.flames) do
        if i % 3 == 1 then table.insert(out, { x = f.x, y = f.y, r = 22, color = { 1, 0.5, 0.2 }, power = 0.5 }) end
    end
    for _, b in ipairs(S.bolts) do table.insert(out, { x = b.x, y = b.y, r = 60, color = { 0.6, 0.85, 1 }, power = b.life * 4 }) end
    for _, w in ipairs(S.waves) do table.insert(out, { x = w.x, y = w.y, r = 24, color = { 1, 0.9, 0.5 }, power = 0.6 }) end
end

-- The powers you own, in columns down the left edge.
function powers.drawHud(S, top)
    love.graphics.setFont(assets.font)
    for i, id in ipairs(S.order) do
        local d = powers.byId[id]
        local rows = math.floor((176 - top) / 12)                -- then the next column starts
        local x, y = 3 + math.floor((i - 1) / rows) * 38, top + (i - 1) % rows * 12
        love.graphics.setColor(0.06, 0.05, 0.09, 0.8)
        love.graphics.rectangle("fill", x, y, 11, 11)
        powers.drawIcon(d, x + 1, y + 1, 1)
        if S.n[id] > 1 then
            love.graphics.setColor(0.06, 0.05, 0.09, 0.8)
            love.graphics.rectangle("fill", x + 11, y, assets.font:getWidth("x" .. S.n[id]) + 3, 11)
            love.graphics.setColor(0, 0, 0)
            love.graphics.print("x" .. S.n[id], x + 14, y + 1)
            love.graphics.setColor(powers.rarities[d.rarity].color)
            love.graphics.print("x" .. S.n[id], x + 13, y)
        end
    end
    love.graphics.setColor(1, 1, 1)
end

return powers
