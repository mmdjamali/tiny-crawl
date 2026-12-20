-- endless.lua: ENDLESS MODE. One big forest, monsters that never stop
-- coming, and a clock. The longer you last, the harder it gets.
--
-- Difficulty follows the CLOCK, not how strong you are. That way a lucky
-- power really does put you ahead, until the forest catches up.
--
-- The HEX ISLAND mode uses this file too (E.island); its ground is in island.lua.
--
-- Everything you might want to tune is in the block right below.
local assets = require("src.assets")
local util = require("src.util")
local fx = require("src.fx")
local Enemy = require("src.enemies")
local Boss = require("src.boss")
local items = require("src.items")

local endless = {}

endless.W, endless.H = 40, 22        -- map size in tiles (a screen is 20 x 11)
endless.CHEST_GROW = 1.25            -- each chest you buy makes the next cost this much more
local MAX_ENEMIES = 70               -- at the same time
local BOSS_EVERY = 180               -- seconds
local BOSS_CALM = 45                 -- fewer monsters for this long after a boss lands
local SWARM_EVERY = 60               -- a crowd from one side, every minute
local CHESTS = 3                     -- gold chests standing around
local CHEST_WAIT = 15                -- seconds until a bought one is replaced

-- How strong monsters are: the same number as "which forest is this" in the
-- forest mode (see Enemy.new), so 1 = the first forest.
-- It climbs faster and faster, so every run ends at some point.
function endless.threat(t)
    local min = t / 60
    return 1 + 2 * min + 0.08 * min * min
end
-- Health you lose per hit. It's 1 for the first 6 minutes. Then hits get a
-- chance to take 2, which grows until all of them do at 14:00; then 3, and so
-- on. A chance instead of a sudden jump, so there's no minute that kills everybody.
function endless.hitDamage(t)
    local extra = math.max(0, (t - 360) / 480)
    local whole = math.floor(extra)
    return 1 + whole + (love.math.random() < extra - whole and 1 or 0)
end
-- New monsters per second.
function endless.rate(t) return 0.7 + t / 60 * 0.3 end

local SAVES = { endless = "best.txt", island = "best_island.txt" }
endless.best = { endless = 0, island = 0 }      -- longest run in each mode, in seconds

function endless.load()
    for mode, file in pairs(SAVES) do
        -- look before reading: in a browser, reading a missing file is a crash
        local data = love.filesystem.getInfo(file) and love.filesystem.read(file)
        endless.best[mode] = data and tonumber(data) or 0
    end
end

function endless.new(island)
    return { island = island, t = 0, kills = 0, owed = 0, bosses = 0, nextBoss = BOSS_EVERY, nextSwarm = SWARM_EVERY,
        chestT = 0, propT = 0, record = false }
end

function endless.clock(t) return string.format("%d:%02d", math.floor(t / 60), math.floor(t % 60)) end

-- A free spot just outside the screen, so monsters walk into view.
-- side: 1 left, 2 right, 3 top, 4 bottom (or nil for any)
function endless.spot(game, side, flying)
    local room = game.room
    local v = room.view
    flying = flying and room.island             -- flyers can come in over the dark
    for _ = 1, 30 do
        local s, out = side or love.math.random(4), util.rand(14, 40)
        local x, y = v.x + util.rand(0, game.W), v.y + util.rand(0, game.H)
        if s == 1 then x = v.x - out elseif s == 2 then x = v.x + game.W + out
        elseif s == 3 then y = v.y - out else y = v.y + game.H + out end
        if x > 24 and x < room.W * 16 - 24 and y > 42 and y < room.H * 16 - 24 and (flying or not room:boxHits(x, y, 6, 4)) then
            return x, y
        end
    end
    -- no ground just outside the screen? Then anywhere that isn't too close
    if room.island then return room:randomFloor(game.player.x, game.player.y, 100, 300) end
end

local function spawn(game, kind, side)
    if #game.enemies >= MAX_ENEMIES then return end
    local x, y = endless.spot(game, side, Enemy.types[kind].flying)
    if not x then return end
    if game.room.island then kind = game.room:localKind(kind, x, y) end
    local pack = Enemy.types[kind].pack or 1         -- some kinds come in groups
    game.endless.owed = game.endless.owed - (pack - 1)      -- a group costs as much as that many monsters
    for i = 1, pack do
        table.insert(game.enemies, Enemy.new(kind, x + (i - 1) * 12, y + (i - 1) % 2 * 8, endless.threat(game.endless.t)))
    end
end

local function note(E, text) E.note, E.noteT = text, 2.5 end

local function updateMonsters(E, dt, game, bossAlive)
    local calm = bossAlive and E.t - E.bossAt < BOSS_CALM
    -- "owed" collects parts of a monster until there's a whole one
    E.owed = E.owed + endless.rate(E.t) * (calm and 0.5 or 1) * dt
    while E.owed >= 1 do
        E.owed = E.owed - 1
        spawn(game, game.pickEnemy(endless.threat(E.t)))
    end
    if E.t >= E.nextSwarm then
        E.nextSwarm = E.nextSwarm + SWARM_EVERY
        if not calm and E.nextBoss - E.t > 5 then
            local side = love.math.random(4)
            for _ = 1, 8 + math.floor(E.t / 60) * 2 do
                spawn(game, util.choose({ "bat", "slime", "spider" }), side)
            end
            note(E, "THEY'RE COMING!")
            assets.play("roarShort", 0.4, 0.1, 1.4)
        end
    end
    -- ran away from it? It finds a way around and shows up ahead of you
    for _, e in ipairs(game.enemies) do
        if not e.isBoss and not e.dyingT and util.dist(e.x, e.y, game.player.x, game.player.y) > 290 then
            local x, y = endless.spot(game, nil, e.def.flying)
            if x then e.x, e.y = x, y end
        end
    end
end

local function updateBoss(E, game, bossAlive)
    if E.t < E.nextBoss or bossAlive then return end
    E.bosses, E.bossAt = E.bosses + 1, E.t
    E.nextBoss = math.max(E.nextBoss + BOSS_EVERY, E.t + 60)
    local kind, loop = Boss.forDepth(E.bosses * 5)
    local p = game.player
    local x, y = game.room:randomFloor(p.x, p.y, 50, 80)
    game.boss = Boss.new(kind, x, y, loop, game.room)
    table.insert(game.enemies, game.boss)
end

local function updateChests(E, dt, game)
    local p, forSale = game.player, 0
    for i = #game.chests, 1, -1 do
        local c = game.chests[i]
        if c.cost then forSale = forSale + 1 end
        if c.state == "open" and not game.visible(c.x, c.y) then table.remove(game.chests, i) end
    end
    if forSale >= CHESTS then return end
    E.chestT = E.chestT - dt
    if E.chestT > 0 then return end
    local x, y = game.room:randomFloor(p.x, p.y, 110)
    for _, c in ipairs(game.chests) do
        if util.dist(c.x, c.y, x, y) < 100 then return end      -- too close to another: try again next frame
    end
    table.insert(game.chests, items.chest(x, y, { cost = game.chestCost }))
    E.chestT = E.t < 1 and 0 or CHEST_WAIT      -- the first ones are there right away
end

-- Keeps the big map tidy and stocked.
local function updateWorld(E, dt, game)
    local p, room = game.player, game.room
    for _, a in ipairs(game.arrows) do      -- arrows you left behind come back by themselves
        local lost
        if a.state == "flying" then lost = room.island and not game.visible(a.x, a.y)
        else lost = a.t > 10 or (a.t > 2 and not game.visible(a.x, a.y)) or (room.island and not room:cellAt(a.x, a.y)) end
        if lost and a.magic then a.dead = true
        elseif lost and not a.dead then
            a.dead = true
            p.arrows = p.arrows + 1
            p.hud:onArrows()
        end
    end
    for _, it in ipairs(game.pickups) do
        if it.age > 30 and not game.visible(it.x, it.y) then it.dead = true end
    end
    -- broken logs and barrels grow back where you can't see it
    E.propT = E.propT + dt
    if E.propT > 6 then
        E.propT = 0
        room:regrow(function(x, y)
            if game.visible(x, y) then return false end
            for _, e in ipairs(game.enemies) do if util.dist(e.x, e.y, x, y) < 30 then return false end end
            for _, c in ipairs(game.chests) do if util.dist(c.x, c.y, x, y) < 30 then return false end end
            return true
        end)
    end
    -- evening falls during the first 10 minutes
    local night = math.min(1, E.t / 600)
    room.ambient = { 0.74 - 0.26 * night, 0.72 - 0.3 * night, 0.78 - 0.16 * night }
end

function endless.update(dt, game)
    local E = game.endless
    if E.noteT then
        E.noteT = E.noteT - dt
        if E.noteT <= 0 then E.note, E.noteT = nil, nil end
    end
    if E.island then game.room:tick(dt, game) end
    if game.allDead() then return end       -- the clock stops when you do
    E.t = E.t + dt
    local bossAlive = game.boss and not (game.boss.dead and (game.boss.goneT or 0) > 1)
    if E.island then E.nextBoss = math.huge else updateBoss(E, game, bossAlive) end     -- no bosses on the island yet
    updateMonsters(E, dt, game, bossAlive)
    if not E.island then updateChests(E, dt, game) end                                   -- island chests rise with the ground
    updateWorld(E, dt, game)
end

-- Game over: was that your longest run?
function endless.finish(game)
    local E = game.endless
    if E.t <= endless.best[game.mode] then return end
    E.record, endless.best[game.mode] = true, E.t
    pcall(love.filesystem.write, SAVES[game.mode], tostring(E.t))
end

-- Little arrows at the edge of the screen that point at things you can't see.
local function pointer(game, x, y, color)
    local sx, sy = game.OX + x, game.OY + y - 6
    if sx > 4 and sx < game.W - 4 and sy > 18 and sy < game.H - 4 then return end
    local a = math.atan2(sy - game.H / 2, sx - game.W / 2)
    local px, py = util.clamp(sx, 9, game.W - 9), util.clamp(sy, math.abs(sx - game.W / 2) < 75 and 60 or 26, game.H - 9)      -- not over the clock
    local bob = math.sin(game.time * 6) * 1.5
    px, py = px + math.cos(a) * bob, py + math.sin(a) * bob
    for _, k in ipairs({ { 7, { 0.06, 0.04, 0.08 } }, { 5, color } }) do
        local r = k[1]
        love.graphics.setColor(k[2])
        love.graphics.polygon("fill", px + math.cos(a) * r, py + math.sin(a) * r,
            px + math.cos(a + 2.4) * r, py + math.sin(a + 2.4) * r, px + math.cos(a - 2.4) * r, py + math.sin(a - 2.4) * r)
    end
    love.graphics.setColor(1, 1, 1)
end

function endless.drawPointers(game)
    for _, c in ipairs(game.chests) do
        -- the island has chests everywhere, so there only the ones you can open
        if c.state == "closed" and (not game.room.island or not c.cost or game.gold >= c.cost) then
            local can = not c.cost or game.gold >= c.cost
            pointer(game, c.x, c.y, can and { 1, 0.85, 0.3 } or { 0.5, 0.45, 0.4 })
        end
    end
    local safe = game.room.escape                  -- green: ground that will hold
    if safe then pointer(game, safe.x, safe.y, { 0.4, 1, 0.5 }) end
    if game.boss and not game.boss.dead then pointer(game, game.boss.x, game.boss.y, { 1, 0.3, 0.25 }) end
end

return endless
