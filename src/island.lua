-- island.lua: HEX ISLAND MODE. The ground is made of big hexagons. Step on
-- one and its clock starts; when the clock runs out it cracks and falls into
-- the dark, with everything that's still on it. New ones rise around you.
--
-- An Island is a Room: anything it doesn't do itself (drawing trees, wind,
-- sliding along walls...) it borrows from room.lua.
--
-- The ground is still made of 16x16 tiles. Each tile simply belongs to the
-- hexagon whose middle is closest, so the edges fit together perfectly.
local assets = require("src.assets")
local util = require("src.util")
local fx = require("src.fx")
local Room = require("src.room")
local items = require("src.items")

local T = assets.T
local Island = setmetatable({}, { __index = Room })
Island.__index = Island

-- TUNING
local LIFE = 30            -- seconds a hexagon lasts after you step on it
local WARN = 10            -- it cracks and shakes for this long before it falls
local WEAR = 15            -- the first cracks show this long before it falls
local FALL_TIME = 1.6      -- how long the falling itself takes
local FALL_DAMAGE = 2
local SIZE = 9             -- from the middle to a corner, in tiles
local MAX_HEXES = 4        -- one more may rise if you have nowhere safe to go
local CHEST_CHANCE = 0.65  -- how often a new hexagon has a chest

-- BIOMES
--   ground    tiles: the usual one, then two rarer ones
--   tint      colors the ground, trees and plants
--   props     solid things; plants you can walk through
--   count     how many solid things: between these two numbers (normally 5 to 8)
--   puddle    round patches on the ground: how many, and what kind (see PATCHES)
--   monsters  who lives here instead of the normal ones (see Enemy.types)
--   weather   "snow" or "sand"
--   pale      bright ground: white effects turn dark here (see fx.tone)
-- To make your own biome, copy a block, change it, and add it to BIOME_LIST.
Island.biomes = {
    forest = { ground = { T.grass, T.grassTufts, T.grassFlowers }, tint = { 1, 1, 1 },
        props = { "tree", "tree", "log", "log", "barrel", "hive" }, plants = { T.fern, T.fern, T.mushroom },
        puddles = 0, fireflies = 2, monsters = {} },
    swamp = { ground = { T.grass, T.grassTufts, T.grassFlowers }, tint = { 0.6, 0.72, 0.58 },
        props = { "tree", "tree", "tree", "log" }, plants = { T.mushroom, T.mushroom, T.fern },
        puddles = 4, puddle = "mud", fireflies = 5,
        monsters = { slime = "ooze", spider = "rat", bat = "wisp" } },
    desert = { ground = { T.sand, T.sandDots, T.sandWaves }, tint = { 1, 1, 1 },
        props = { "cactus", "cactus", "cactus", "barrel" }, plants = { T.dryBush, T.dryBush, T.skull },
        puddles = 0, fireflies = 0, weather = "sand",
        monsters = { slime = "sandy", spider = "scorpion", bat = "firebat" } },
    -- the snowy forest: lots of trees, so fights are tight
    snow = { pale = true, ground = { T.snow, T.snowDots, T.snowDots }, tint = { 1, 1, 1 }, cliff = { 0.75, 1.5, 2.3 },
        props = { "pine", "pine", "pine", "pine", "pine", "pine", "log" }, count = { 15, 20 },
        plants = { T.snowFern }, puddles = 0, fireflies = 2, weather = "snow",
        monsters = { slime = "iceslime", spider = "snowspider" } },
    -- the frozen lake: open, but you slide
    ice = { pale = true, ground = { T.snow, T.snowDots, T.snowDots }, tint = { 1, 1, 1 }, cliff = { 0.75, 1.5, 2.3 },
        props = { "pine", "pine", "pine", "boulder", "log" }, plants = { T.snowFern },
        puddles = 4, puddle = "ice", fireflies = 0, weather = "snow",
        monsters = { slime = "iceslime", spider = "snowspider", bat = "spirit" } },
}
local BIOME_LIST = { "forest", "swamp", "desert", "snow", "ice" }
local PATCHES = {
    mud = { tiles = { T.dirt + 13 }, tint = { 0.4, 0.34, 0.27 }, speed = 0.55 },      -- you walk slowly
    ice = { tiles = { T.ice, T.ice, T.iceShine }, tint = { 1, 1, 1 }, grip = 0.12 },   -- you slide
}

-- The island floats in the middle of an enormous empty map, so you can walk
-- for ages in any direction.
Island.W, Island.H = 10000, 10000
Island.DOOR_X = false
local MIDDLE = 5000

------------------------------------------------------------------------
-- HEXAGON MATH. Every hexagon has two coordinates: q (column) and r (row,
-- slanted). Read "Red Blob Games hexagonal grids" to learn how it works.
------------------------------------------------------------------------
local SIDES = { { 1, 0 }, { 1, -1 }, { 0, -1 }, { -1, 0 }, { -1, 1 }, { 0, 1 } }
local ROOT3 = math.sqrt(3)

local function hexKey(q, r) return q .. "," .. r end
local function tileKey(x, y) return y * 10000 + x end
local function hexDist(a, b)
    local dq, dr = a.q - b.q, a.r - b.r
    return (math.abs(dq) + math.abs(dr) + math.abs(dq + dr)) / 2
end
-- the middle of a hexagon, in tiles
local function hexMiddle(q, r) return MIDDLE + 1.5 * SIZE * q, MIDDLE + ROOT3 * SIZE * (r + q / 2) end
-- which hexagon does this tile belong to?
local function hexOfTile(tx, ty)
    local x, y = tx + 0.5 - MIDDLE, ty + 0.5 - MIDDLE
    local q = 2 / 3 * x / SIZE
    local r = (-x / 3 + ROOT3 / 3 * y) / SIZE
    local s = -q - r
    local rq, rr, rs = math.floor(q + 0.5), math.floor(r + 0.5), math.floor(s + 0.5)
    local dq, dr, ds = math.abs(rq - q), math.abs(rr - r), math.abs(rs - s)
    if dq > dr and dq > ds then rq = -rr - rs elseif dr > ds then rr = -rq - rs end
    return rq, rr
end

------------------------------------------------------------------------
-- BUILDING
------------------------------------------------------------------------
function Island.new()
    local self = setmetatable({}, Island)
    self.endless, self.island = true, true
    self.ambient = { 0.74, 0.72, 0.78 }
    self.view = { x = MIDDLE * 16 - 160, y = MIDDLE * 16 - 90 }
    self.props, self.decor, self.trees, self.torches, self.fireflies = {}, {}, {}, {}, {}
    self.breakables = 0
    self.doorAnim, self.time = 0, 0
    self.hexes = {}        -- list of hexagons that exist
    self.byKey = {}        -- the same ones, found by "q,r"
    self.cells = {}        -- every tile you can stand on
    self.gone = {}         -- when each place lost its hexagon
    self.fallers = {}      -- things dropping into the dark
    self.newChests = {}
    self.riseT, self.fell = 0, 0
    self:finishRise(self:addHex(0, 0, "forest"), true)
    for i = 1, #SIDES, 2 do self:finishRise(self:addHex(SIDES[i][1], SIDES[i][2])) end     -- every other side
    return self
end

function Island:addHex(q, r, biomeName)
    if not biomeName then       -- never the same one twice in a row, so you see them all
        repeat biomeName = util.choose(BIOME_LIST) until biomeName ~= self.lastBiome
    end
    self.lastBiome = biomeName
    local biome = Island.biomes[biomeName]
    local h = { q = q, r = r, biomeName = biomeName, biome = biome, state = "rising", t = 0, tiles = {} }
    local mx, my = hexMiddle(q, r)
    h.x, h.y = mx * 16, my * 16
    local puddles, patch = {}, PATCHES[biome.puddle]
    for _ = 1, biome.puddles do
        table.insert(puddles, { x = mx + util.rand(-6, 6), y = my + util.rand(-5, 5), r = util.rand(1.3, 2.4) })
    end
    for y = math.floor(my - SIZE), math.ceil(my + SIZE) do
        for x = math.floor(mx - SIZE - 1), math.ceil(mx + SIZE + 1) do
            local tq, tr = hexOfTile(x, y)
            if tq == q and tr == r then
                local n = love.math.random()
                local t = { x = x, y = y, hex = h, tint = biome.tint,
                    tile = biome.ground[(n < 0.05 and 3) or (n < 0.35 and 2) or 1] }
                for _, p in ipairs(puddles) do
                    if util.dist(x + 0.5, y + 0.5, p.x, p.y) < p.r then
                        t.patch, t[biome.puddle] = patch, true        -- t.mud or t.ice
                        t.tile, t.tint = util.choose(patch.tiles), patch.tint
                    end
                end
                table.insert(h.tiles, t)
            end
        end
    end
    table.insert(self.hexes, h)
    self.byKey[hexKey(q, r)] = h
    return h
end

-- The hexagon has arrived: now you can walk on it, and things grow on it.
function Island:finishRise(h, empty)
    h.state = "solid"
    for _, t in ipairs(h.tiles) do self.cells[tileKey(t.x, t.y)] = t end
    self:ground(h)
    self.fields = nil                -- monsters need to find new routes

    local used = {}
    local function place(count, f)
        for _ = 1, count * 8 do
            if count <= 0 then return end
            local t = util.choose(h.tiles)
            -- not at the very edge, so you can always cross over
            local inside = util.dist(t.x * 16 + 8, t.y * 16 + 8, h.x, h.y) < SIZE * 16 * 0.72
            local nearStart = empty and util.dist(t.x * 16 + 8, t.y * 16 + 8, h.x, h.y) < 44
            if inside and not used[t] and not nearStart then
                used[t] = true
                count = count - 1
                f(t)
            end
        end
    end
    local tint = h.biome.tint
    local count = h.biome.count or { 5, 8 }
    place(love.math.random(count[1], count[2]), function(t)
        local p = Room.newProp(util.choose(h.biome.props), t.x, t.y)
        p.tint, p.squash.v = tint, 12
        table.insert(self.props, p)
    end)
    if not empty and love.math.random() < CHEST_CHANCE then
        place(1, function(t) table.insert(self.newChests, { x = t.x * 16 + 8, y = t.y * 16 + 13 }) end)
    end
    place(5, function(t)
        if t.patch then return end
        local d = { tile = util.choose(h.biome.plants), cx = t.x, cy = t.y, tint = tint,
            x = t.x * 16 + 8 + love.math.random(-3, 3), y = t.y * 16 + 13, squash = util.spring(0, 260, 7) }
        d.draw = function() self:drawDecor(d) end
        table.insert(self.decor, d)
    end)
    place(2, function(t)
        local torch = { x = t.x * 16 + 8, y = t.y * 16 + 13, cx = t.x, cy = t.y, seed = love.math.random() * 10 }
        torch.draw = function() self:drawTorch(torch) end
        table.insert(self.torches, torch)
    end)
    place(h.biome.fireflies, function(t)
        table.insert(self.fireflies, { x = t.x * 16, y = t.y * 16, cx = t.x, cy = t.y, seed = love.math.random() * 100 })
    end)
end

------------------------------------------------------------------------
-- QUESTIONS other files ask about the ground
------------------------------------------------------------------------
function Island:cellAt(px, py) return self.cells[tileKey(math.floor(px / 16), math.floor(py / 16))] end

-- You can't walk off the edge: the dark counts as a wall.
function Island:isSolidAt(px, py)
    return not self:cellAt(px, py) or self:propAt(math.floor(px / 16), math.floor(py / 16)) ~= nil
end
-- ...but arrows fly over it
function Island:blocksShot(px, py) return self:propAt(math.floor(px / 16), math.floor(py / 16)) ~= nil end

function Island:speedAt(px, py)
    local c = self:cellAt(px, py)
    return c and c.patch and c.patch.speed or 1
end
function Island:gripAt(px, py)
    local c = self:cellAt(px, py)
    return c and c.patch and c.patch.grip or 1
end

function Island:paleAt(px, py)
    local c = self:cellAt(px, py)
    return c ~= nil and c.hex.biome.pale == true
end

-- The swamp has its own version of some monsters.
function Island:localKind(kind, x, y)
    local h = self.byKey[hexKey(hexOfTile(math.floor(x / 16), math.floor(y / 16)))]
    return h and h.biome.monsters[kind] or kind
end

local function isSafe(h) return h.state == "solid" and not h.cracking and (h.life or LIFE) > WARN + 5 end

-- The closest good hexagon next to this one (`except` doesn't count).
function Island:escapeFrom(h, x, y, except)
    local best, bestD = nil, math.huge
    for _, d in ipairs(SIDES) do
        local n = self.byKey[hexKey(h.q + d[1], h.r + d[2])]
        if n and n ~= except and isSafe(n) then
            local dist = util.dist(x or h.x, y or h.y, n.x, n.y)
            if dist < bestD then best, bestD = n, dist end
        end
    end
    return best
end

-- No good one? Then the one next door that will hold the longest.
function Island:lastResort(h)
    local best
    for _, d in ipairs(SIDES) do
        local n = self.byKey[hexKey(h.q + d[1], h.r + d[2])]
        if n and n.state == "solid" and not n.cracking and (not best or (n.life or LIFE) > (best.life or LIFE)) then best = n end
    end
    return best
end

function Island:randomFloor(avoidX, avoidY, minDist, maxDist)
    for _ = 1, 200 do
        local t = util.choose(util.choose(self.hexes).tiles)
        local x, y = t.x * 16 + 8, t.y * 16 + 10
        local d = util.dist(x, y, avoidX, avoidY)
        if d >= minDist and d <= (maxDist or math.huge) and not self:boxHits(x, y, 6, 4) then return x, y end
    end
    return self:safeSpot(avoidX, avoidY)
end

-- The closest spot on ground that will hold for a while.
function Island:safeSpot(x, y)
    local bx, by, bestD = x, y, math.huge
    for pass = 1, 2 do                       -- pass 2: anything is better than nothing
        for _, h in ipairs(self.hexes) do
            if isSafe(h) or (pass == 2 and h.state == "solid") then
                for _, t in ipairs(h.tiles) do
                    local cx, cy = t.x * 16 + 8, t.y * 16 + 8
                    local d = util.dist(x, y, cx, cy)
                    if d < bestD and not self:isSolidAt(cx, cy) and not self:boxHits(cx, cy, 14, 14) then bx, by, bestD = cx, cy, d end
                end
            end
        end
        if bestD < math.huge then break end
    end
    return bx, by
end

------------------------------------------------------------------------
-- EVERY FRAME (called by endless.lua)
------------------------------------------------------------------------
function Island:tick(dt, game)
    for i = #self.fallers, 1, -1 do
        local f = self.fallers[i]
        f.t = f.t + dt
        if f.t > 0.7 then table.remove(self.fallers, i) end
    end
    for _, c in ipairs(self.newChests) do
        table.insert(game.chests, items.chest(c.x, c.y, { standing = true }))
    end
    self.newChests = {}
    if game.allDead() then return end        -- the world holds its breath

    local p = game.player
    local cell = self:cellAt(p.x, p.y)
    local here = cell and cell.hex or self.here
    self.here = here
    if here.state == "solid" and not here.life then here.life = LIFE end

    for i = #self.hexes, 1, -1 do
        local h = self.hexes[i]
        h.t = h.t + dt
        if h.state == "rising" then
            if h.t > 1.1 then
                self:finishRise(h)
                assets.play("thud", 0.35, 0.1, 0.8)
            end
        elseif h.state == "solid" then self:countDown(h, dt, game)
        elseif h.state == "falling" then self:crumble(h, i, game) end
    end
    self:riseMore(dt)
    self:cactuses(game)
    self:weather(dt, here.biome.weather)
    self:catchFalling(game)
    self.escape = here.cracking and (self:escapeFrom(here, p.x, p.y) or self:lastResort(here)) or nil
end

function Island:countDown(h, dt, game)
    local far = hexDist(h, self.here) >= 2
    if not h.life then
        if not far then return end           -- nobody has been here: it waits for you
        h.life = WARN + util.rand(0, 6)      -- you went another way: it won't stay long
    end
    -- The only clock you get to see: cracks spread and the ground gets darker
    if not h.cracks then self:makeCracks(h) end
    h.wear = util.approach(h.wear or 0, util.clamp(1 - h.life / WEAR, 0, 1), dt * 0.5)
    -- FAIRNESS: it never starts to crack while there's nowhere to go
    if not h.cracking and h.life - dt <= WARN + 5 and not far then
        if not self:escapeFrom(h) then return end
        -- ...and it waits while it's your only way out
        if h ~= self.here and self.here.cracking and not self:escapeFrom(self.here, nil, nil, h) then return end
    end
    h.life = h.life - dt
    if not h.cracking and h.life <= WARN then
        h.cracking = true
        if h == self.here then
            game.endless.note, game.endless.noteT = "THE GROUND IS BREAKING!", 2.5
            fx.shake(0.5)
        end
        if not far then assets.play("thud", 0.7, 0.1, 0.5) end
    end
    if h.cracking and h == self.here and love.math.random() < dt * (3 + (WARN - h.life) * 0.5) then
        fx.shake(0.12)
        fx.dust(h.x + util.rand(-110, 110), h.y + util.rand(-90, 90), 3, 20)
    end
    if h.life <= 0 then
        h.state, h.t, h.dropped, self.fell = "falling", 0, 0, 0
        -- the far side goes first, so you can still outrun it
        local to = self:escapeFrom(h, game.player.x, game.player.y)
        local tx, ty = to and to.x or h.x, to and to.y or h.y
        for _, t in ipairs(h.tiles) do t.order = util.dist(t.x * 16, t.y * 16, tx, ty) + love.math.random() * 40 end
        table.sort(h.tiles, function(a, b) return a.order > b.order end)
        if not far then
            fx.shake(0.6)
            assets.play("door", 0.8, 0, 0.6)
        end
    end
end

-- Drop some more tiles. h.tiles is sorted: first ones fall first.
function Island:crumble(h, index, game)
    local want = math.min(#h.tiles, math.floor(h.t / FALL_TIME * #h.tiles))
    if want - h.dropped < 12 and want < #h.tiles then return end      -- in handfuls, not one by one
    for i = h.dropped + 1, want do
        local t = h.tiles[i]
        self.cells[tileKey(t.x, t.y)] = nil
        self:addFaller(t.tile, t.x * 16 + 8, t.y * 16 + 16, t.tint)
    end
    h.dropped = want
    self.fields, self.gridOf = nil, nil
    self:dropThings(game)
    if want < #h.tiles then
        self:ground(h)
        return
    end
    self.gone[hexKey(h.q, h.r)] = self.time
    self.byKey[hexKey(h.q, h.r)] = nil
    table.remove(self.hexes, index)
    if self.fell >= 3 then
        game.endless.note, game.endless.noteT = self.fell .. " MONSTERS FELL!", 2.5
        assets.play("win2", 0.4, 0)
    end
end

function Island:addFaller(tile, x, y, tint, sx)
    table.insert(self.fallers, { tile = tile, x = x, y = y, tint = tint or { 1, 1, 1 }, sx = sx or 1, t = 0 })
end

-- Everything that stood on a tile that's gone now goes down with it.
function Island:dropThings(game)
    local function filter(list, f)
        for i = #list, 1, -1 do
            local it = list[i]
            local key = it.cx and tileKey(it.cx, it.cy) or tileKey(math.floor(it.x / 16), math.floor(it.y / 16))
            if not self.cells[key] and (not f or f(it) ~= false) then table.remove(list, i) end
        end
    end
    filter(self.props, function(p) self:addFaller(p.tile, p.x, p.y, p.tint) end)
    filter(self.decor, function(d) self:addFaller(d.tile, d.x, d.y, d.tint) end)
    filter(self.torches)
    filter(self.fireflies)
    filter(fx.stains)
    filter(game.powers.flames)
    filter(game.pickups, function(it) return it.z < 3 end)          -- lost! be faster next time
    filter(game.chests, function(c)
        if c.state == "wiggle" or c.z > 3 then return false end     -- already opening: let it finish
        self:addFaller(c.state == "open" and T.chestOpen or T.chest, c.x, c.y)
    end)
end

-- CACTUS: hurts you when you touch it, and monsters that get knocked into it.
function Island:cactuses(game)
    local function touching(e, c)
        return math.abs(e.x - (c.cx * 16 + 8)) < 9 + e.hw and math.abs(e.y - (c.cy * 16 + 8)) < 9 + e.hh
    end
    for _, c in ipairs(self.props) do
        if c.kind == "cactus" then
            for _, p in ipairs(game.players) do
                if touching(p, c) then
                    local before = p.hp
                    p:hurt(c.x, c.cy * 16 + 8, game)
                    if p.hp < before then c.squash.v = c.squash.v + 12 end
                end
            end
            for _, e in ipairs(game.enemies) do
                local flying = math.abs(e.kx) + math.abs(e.ky) > 50         -- it was just knocked away
                if flying and not e.isBoss and e:canBeHit() and (e.cactusAt or 0) <= self.time and touching(e, c) then
                    e.cactusAt = self.time + 0.4
                    c.squash.v = c.squash.v + 12
                    e:hurt(1 + math.floor(game.endless.t / 120), 0, 0, game, true)      -- keeps up with their health
                end
            end
        end
    end
end

function Island:weather(dt, kind)
    self.noLeaves = kind ~= nil
    local v = self.view
    if kind == "snow" and love.math.random() < dt * 22 then
        fx.particle({ x = v.x + util.rand(0, 350), y = v.y + util.rand(20, 200), z = 55, vx = util.rand(-16, -6), vz = -21,
            life = 2.5, size = 1, drag = 0.1, color = { 1, 1, 1 } })
    elseif kind == "sand" and love.math.random() < dt * 16 then
        fx.particle({ x = v.x + util.rand(-40, 280), y = v.y + util.rand(0, 190), z = util.rand(2, 14), vx = util.rand(90, 150),
            life = 1.1, size = 1, drag = 0.1, color = { 1, 0.88, 0.62 } })
    end
end

-- If the ground next to someone disappears, their toes may hang over the
-- edge. Pull them back onto their own tile, or they couldn't move at all.
local function toesIn(room, e)
    if not room:boxHits(e.x, e.y, e.hw, e.hh) then return end
    local cx, cy = math.floor(e.x / 16) * 16, math.floor(e.y / 16) * 16
    e.x = util.clamp(e.x, cx + e.hw, cx + 16 - e.hw)
    e.y = util.clamp(e.y, cy + e.hh, cy + 16 - e.hh)
end

function Island:catchFalling(game)
    local p = game.player
    for _, e in ipairs(game.enemies) do
        if not e.def.flying and not e.dead and not e.dyingT and e.z < 2 then
            if self:cellAt(e.x, e.y) then toesIn(self, e)
            else
                -- counts as a kill, and the coins jump over to you
                e.dead = true
                self.fell = self.fell + 1
                game.endless.kills = game.endless.kills + 1
                self:addFaller(e.def.tile, e.x, e.y, e.def.tint, e.face)
                for _ = 1, e.def.gold do game.dropCoin(p.x, p.y - 2) end
            end
        end
    end
    -- coins from a bat that died over the dark
    for _, it in ipairs(game.pickups) do
        if not self:cellAt(it.x, it.y) then
            it.x, it.y, it.z, it.vz, it.age = p.x, p.y - 2, 6, 90, 0
            it.vx, it.vy = util.rand(-40, 40), util.rand(-30, 30)
        end
    end
    if self:cellAt(p.x, p.y) then toesIn(self, p)
    else
        self:addFaller(p.sprite, p.x, p.y, nil, p.face)
        game.endless.falls = (game.endless.falls or 0) + 1
        local x, y = self:safeSpot(p.x, p.y)
        p:fallInto(x, y, FALL_DAMAGE, game)
    end
end

-- New hexagons rise next to the one you're on.
function Island:riseMore(dt)
    self.riseT = self.riseT - dt
    local here = self.here
    if self.riseT > 0 or (#self.hexes >= MAX_HEXES and self:escapeFrom(here)) then return end
    self.riseT = 1.2
    local fresh, any = {}, {}
    for _, d in ipairs(SIDES) do
        local q, r = here.q + d[1], here.r + d[2]
        local key = hexKey(q, r)
        if not self.byKey[key] then
            table.insert(any, { q, r })
            if not self.gone[key] or self.time - self.gone[key] > 20 then table.insert(fresh, { q, r }) end
        end
    end
    -- a place that just fell stays empty for a while, unless you're stuck
    local list = (#fresh > 0 and fresh) or (not self:escapeFrom(here) and any) or {}
    if #list > 0 then
        local at = util.choose(list)
        self:addHex(at[1], at[2])
    end
end

------------------------------------------------------------------------
-- DRAWING
------------------------------------------------------------------------

-- The tiles of one hexagon as two pictures: its grass, and the brown cliff
-- you see below its edge. Positions are measured from the hexagon's middle.
function Island:ground(h)
    h.grass = h.grass or love.graphics.newSpriteBatch(assets.sheetFor(h.biome.ground[1]), #h.tiles)
    h.cliff = h.cliff or love.graphics.newSpriteBatch(assets.white, 200)
    h.edge = h.edge or love.graphics.newSpriteBatch(assets.white, 200)
    h.grass:clear()
    h.cliff:clear()
    h.edge:clear()
    h.left, h.top = math.floor(h.x), math.floor(h.y)
    for i = (h.dropped or 0) + 1, #h.tiles do
        local t = h.tiles[i]
        local x, y = t.x * 16 - h.left, t.y * 16 - h.top
        h.grass:setColor(t.tint)
        h.grass:add(assets.quads[t.tile], x, y)
        -- a line around the hexagon, so you can tell where the next one starts:
        -- dark at the bottom and the sides, light at the top
        local function other(dx, dy)
            local c = self.cells[tileKey(t.x + dx, t.y + dy)]
            return not c or c.hex ~= h
        end
        h.edge:setColor(0.04, 0.08, 0.06, 0.55)
        if other(-1, 0) then h.edge:add(x, y, 0, 1, 16) end
        if other(1, 0) then h.edge:add(x + 15, y, 0, 1, 16) end
        if other(0, 1) then h.edge:add(x, y + 14, 0, 16, 2) end
        h.edge:setColor(1, 1, 0.8, 0.3)
        if other(0, -1) then h.edge:add(x, y, 0, 16, 1) end
        if other(0, 1) then
            for row, shade in ipairs({ 0.5, 0.36, 0.22 }) do
                local k = h.biome.cliff or { 1, 1, 1 }
                h.cliff:setColor(shade * k[1], shade * 0.62 * k[2], shade * 0.45 * k[3])
                h.cliff:add(x, y + 16 + (row - 1) * 4, 0, 16, 4)
            end
        end
    end
end

-- Little dark cracks, in random order, so we can show more and more of them.
function Island:makeCracks(h)
    local list = {}
    for _, t in ipairs(h.tiles) do
        for _ = 1, 2 do table.insert(list, { t.x * 16 - h.left + love.math.random(1, 10), t.y * 16 - h.top + love.math.random(2, 12) }) end
    end
    for i = #list, 2, -1 do
        local j = love.math.random(i)
        list[i], list[j] = list[j], list[i]
    end
    h.cracks = love.graphics.newSpriteBatch(assets.white, #list * 3)
    h.cracks:setColor(0.12, 0.07, 0.08)
    for i, c in ipairs(list) do
        local flip = i % 2 == 0 and 1 or -1
        h.cracks:add(c[1], c[2], 0, 3, 1)
        h.cracks:add(c[1] + 2 * flip, c[2] + 1, 0, 2, 1)
        h.cracks:add(c[1] + 3 * flip, c[2] + 2, 0, 1, 2)
    end
    h.crackCount = #list
end

local function onScreen(v, h)
    return math.abs(h.x - v.x - 160) < 160 + SIZE * 16 + 20 and math.abs(h.y - v.y - 90) < 90 + SIZE * 16 + 50
end

function Island:drawTiles()
    local g = love.graphics
    local function shakeOf(h)
        if not h.cracking then return 0 end
        return math.floor((love.math.noise(self.time * 14, h.q * 7 + h.r) - 0.5) * (1 + (1 - math.max(0, h.life) / WARN) * 3) + 0.5)
    end
    for _, h in ipairs(self.hexes) do
        if h.cliff and onScreen(self.view, h) then g.draw(h.cliff, h.left + shakeOf(h), h.top) end
    end
    -- falling things are drawn under the ground that's still there
    for _, f in ipairs(self.fallers) do
        local k = f.t / 0.7
        local s = 1 - k * 0.5
        local dark = 1 - k * 0.7
        g.setColor(f.tint[1] * dark, f.tint[2] * dark, f.tint[3] * dark, 1 - k * k)
        assets.draw(f.tile, f.x, f.y + k * k * 90, k * 0.6 * f.sx, s * f.sx, s)
    end
    for _, h in ipairs(self.hexes) do
        if onScreen(self.view, h) then
            if h.state == "rising" then
                -- tiles fly up one after the other, starting in the middle
                for _, t in ipairs(h.tiles) do
                    local d = util.dist(t.x * 16, t.y * 16, h.x, h.y) / (SIZE * 16)
                    local k = util.clamp((h.t - d * 0.6) / 0.45, 0, 1)
                    if k > 0 then
                        local e = util.ease.outCubic(k)
                        g.setColor(t.tint[1] * e, t.tint[2] * e, t.tint[3] * e, e)
                        assets.draw(t.tile, t.x * 16 + 8, t.y * 16 + 16 + math.floor((1 - e) * 40), 0, e, e)
                    end
                end
            else
                -- it blinks darker while it breaks, faster and faster
                local c, wear = 1, h.wear or 0
                if h.cracking then
                    local k = 1 - math.max(0, h.life) / WARN
                    c = 1 - (0.12 + 0.2 * k) * (0.5 + 0.5 * math.sin(self.time * (4 + k * 10)))
                end
                local dim = 1 - 0.25 * wear
                g.setColor(dim, c * dim, c * dim)
                g.draw(h.grass, h.left + shakeOf(h), h.top)
                g.draw(h.edge, h.left + shakeOf(h), h.top)
                if h.cracks and wear > 0 and h.state == "solid" then
                    h.cracks:setDrawRange(1, math.max(1, math.floor(h.crackCount * wear)) * 3)
                    g.setColor(1, 1, 1)
                    g.draw(h.cracks, h.left + shakeOf(h), h.top)
                end
            end
        end
    end
    g.setColor(1, 1, 1)
    for _, t in ipairs(self.torches) do if self:inView(t.x, t.y) then assets.shadow(t.x, t.y, 3) end end
    for _, p in ipairs(self.props) do if self:inView(p.x, p.y) then assets.shadow(p.x, p.y, 6) end end
    g.setColor(1, 1, 1)
end

return Island
