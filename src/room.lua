-- room.lua: builds one forest clearing, draws it, and answers
-- "is this spot solid?" for collision.
local assets = require("src.assets")
local util = require("src.util")
local fx = require("src.fx")

local T = assets.T
local Room = {}
Room.__index = Room   -- lets room:method() calls find functions in Room

Room.W, Room.H = 18, 10          -- size in tiles
Room.DOOR_X = 9                  -- column of the way out, at the top

-- How much light there is before any lamps (red, green, blue).
local DAYLIGHT = { 0.74, 0.72, 0.78 }
local DUSK = { 0.56, 0.44, 0.56 }   -- boss clearings are darker

local function newProp(kind, cx, cy)
    return {
        kind = kind, tile = T[kind], cx = cx, cy = cy,
        x = cx * 16 + 8, y = cy * 16 + 15,
        hp = kind == "tree" and math.huge or 2,   -- trees can't be broken
        flash = 0, squash = util.spring(0, 500, 14), shake = 0,
    }
end

-- opts.boss = true builds a boss arena: a big dirt circle at dusk with
-- four trees to hide behind.
function Room.new(depth, opts)
    opts = opts or {}
    local self = setmetatable({}, Room)
    self.depth = depth
    self.boss = opts.boss
    self.ambient = self.boss and DUSK or DAYLIGHT
    self.tiles = {}              -- ground picture per tile
    self.solid = {}
    self.props = {}              -- solid things standing in the clearing
    self.decor = {}              -- ferns and mushrooms: you walk through them
    self.trees = {}              -- the forest wall around the clearing
    self.torches = {}
    self.fireflies = {}
    self.doorOpen = false
    self.doorAnim = 0            -- 0 = closed, 1 = fully open
    self.time = 0

    self:buildGround()
    self:buildForest()
    for _, x in ipairs({ Room.DOOR_X - 2, Room.DOOR_X + 2 }) do
        table.insert(self.torches, { x = x * 16 + 8, y = 2 * 16 + 1, seed = love.math.random() * 10 })
    end
    for _ = 1, 9 do
        table.insert(self.fireflies, { x = util.rand(24, Room.W * 16 - 24), y = util.rand(44, Room.H * 16 - 24),
            seed = love.math.random() * 100 })
    end

    if self.boss then
        for _, c in ipairs({ { 4, 4 }, { Room.W - 5, 4 }, { 4, 7 }, { Room.W - 5, 7 } }) do
            table.insert(self.props, newProp("tree", c[1], c[2]))
        end
    else
        -- obstacles: logs, barrels and beehives break, trees don't
        self:scatter(love.math.random(3, 6), function(cx, cy)
            local kind = util.choose({ "log", "log", "barrel", "hive", "tree", "tree" })
            table.insert(self.props, newProp(kind, cx, cy))
        end)
    end
    self:scatter(love.math.random(6, 10), function(cx, cy)
        if self.tiles[cy][cx] >= T.dirt and self.tiles[cy][cx] <= T.dirt + 26 then return end   -- no plants on dirt
        table.insert(self.decor, {
            tile = util.choose({ T.fern, T.fern, T.mushroom }), cx = cx, cy = cy,
            x = cx * 16 + 8 + love.math.random(-3, 3), y = cy * 16 + 13,
            squash = util.spring(0, 260, 7), touched = false,
        })
    end)
    return self
end

-- Grass, a dirt patch, and a stone path leading to the way out.
-- The ground goes past the clearing so the forest fills the screen.
function Room:buildGround()
    local W, H = Room.W, Room.H
    for y = -2, H do
        self.tiles[y], self.solid[y] = {}, {}
        for x = -2, W + 1 do
            local r = love.math.random()
            self.tiles[y][x] = (r < 0.05 and T.grassFlowers) or (r < 0.35 and T.grassTufts) or T.grass
            -- edges are solid: that's where the trees stand
            self.solid[y][x] = y <= 1 or y >= H - 1 or x <= 0 or x >= W - 1
        end
    end
    for y = -2, H - 2 do
        if love.math.random() < 0.85 then self.tiles[y][Room.DOOR_X] = T.stones end
    end
    -- the dirt patch uses 9 tiles: 4 corners, 4 edges and a middle
    local w, h = love.math.random(4, 7), love.math.random(3, 4)
    local x0, y0 = love.math.random(2, W - 2 - w), love.math.random(3, H - 1 - h)
    if self.boss then w, h, x0, y0 = 12, 5, 3, 3 end
    for y = 0, h - 1 do
        for x = 0, w - 1 do
            local col = (x == 0 and 0) or (x == w - 1 and 2) or 1
            local row = (y == 0 and 0) or (y == h - 1 and 2) or 1
            self.tiles[y0 + y][x0 + x] = T.dirt + col + row * 12
        end
    end
end

-- Trees on every edge tile, nudged a little so they don't look like a grid.
function Room:buildForest()
    local W, H = Room.W, Room.H
    for y = -1, H do
        for x = -2, W + 1 do
            local path = x == Room.DOOR_X and y <= 1
            if self.solid[y][x] and not path then
                local r = love.math.random()
                local kind = (r < 0.35 and "tall") or (r < 0.85 and "tree") or "bush"
                -- tall trees at the bottom would hide the hero
                if y >= H - 1 and kind == "tall" then kind = "tree" end
                -- trees further back are darker, which makes the forest look deep
                local back = math.max(1 - y, -x, x - (W - 1), y - (H - 1), 0)
                local tree = {
                    kind = kind, gold = love.math.random() < 0.08,
                    x = x * 16 + 8 + love.math.random(-2, 2), y = y * 16 + 15 - love.math.random(0, 2),
                    shade = math.max(0.45, 1 - back * 0.2),
                }
                tree.entry = { y = tree.y, draw = function() self:drawTree(tree) end }
                table.insert(self.trees, tree)
            end
        end
    end
end

-- Call place(cx, cy) on `count` random free tiles, away from the way in and out.
function Room:scatter(count, place)
    for _ = 1, 100 do
        if count <= 0 then return end
        local cx, cy = love.math.random(2, Room.W - 3), love.math.random(3, Room.H - 3)
        local nearDoor = math.abs(cx - Room.DOOR_X) <= 1 and cy <= 4
        local nearSpawn = math.abs(cx - Room.DOOR_X) <= 2 and cy >= Room.H - 3
        local taken = self:propAt(cx, cy)
        for _, d in ipairs(self.decor) do taken = taken or (d.cx == cx and d.cy == cy) end
        if not nearDoor and not nearSpawn and not taken then
            place(cx, cy)
            count = count - 1
        end
    end
end

-- Wind: a slow wave that rolls across the clearing from left to right.
function Room:wind(x, y)
    return math.sin(self.time * 1.6 - x * 0.03 + y * 0.01) * 0.06
end

function Room:propAt(cx, cy)
    for _, p in ipairs(self.props) do
        if p.cx == cx and p.cy == cy then return p end
    end
end

-- Is the pixel (px, py) inside something solid?
function Room:isSolidAt(px, py)
    local cx, cy = math.floor(px / 16), math.floor(py / 16)
    if cy < 0 or cy >= Room.H or cx < 0 or cx >= Room.W then return true end
    if cy == 1 and cx == Room.DOOR_X and self.doorOpen then return false end
    if self.solid[cy][cx] then return true end
    return self:propAt(cx, cy) ~= nil
end

-- Does a box centered at (x, y) with half-size (hw, hh) touch anything solid?
function Room:boxHits(x, y, hw, hh)
    return self:isSolidAt(x - hw, y - hh) or self:isSolidAt(x + hw - 0.01, y - hh)
        or self:isSolidAt(x - hw, y + hh - 0.01) or self:isSolidAt(x + hw - 0.01, y + hh - 0.01)
end

-- Move an entity (needs x, y, hw, hh) and slide along walls.
-- Moving X and Y separately is the classic trick that makes sliding work.
-- Returns true/false for whether it bumped on each axis.
function Room:move(e, dx, dy)
    local hitX, hitY = false, false
    if dx ~= 0 then
        if not self:boxHits(e.x + dx, e.y, e.hw, e.hh) then
            e.x = e.x + dx
        else
            local step = util.sign(dx) * 0.5
            for _ = 1, math.ceil(math.abs(dx) * 2) do
                if self:boxHits(e.x + step, e.y, e.hw, e.hh) then break end
                e.x = e.x + step
            end
            hitX = true
        end
    end
    if dy ~= 0 then
        if not self:boxHits(e.x, e.y + dy, e.hw, e.hh) then
            e.y = e.y + dy
        else
            local step = util.sign(dy) * 0.5
            for _ = 1, math.ceil(math.abs(dy) * 2) do
                if self:boxHits(e.x, e.y + step, e.hw, e.hh) then break end
                e.y = e.y + step
            end
            hitY = true
        end
    end
    return hitX, hitY
end

-- A random walkable spot at least `minDist` from (avoidX, avoidY).
function Room:randomFloor(avoidX, avoidY, minDist)
    for _ = 1, 200 do
        local cx, cy = love.math.random(1, Room.W - 2), love.math.random(3, Room.H - 2)
        local x, y = cx * 16 + 8, cy * 16 + 12
        if not self:isSolidAt(x, y) and util.dist(x, y, avoidX, avoidY) >= minDist then
            return x, y
        end
    end
    return Room.W * 8, Room.H * 8
end

function Room:openDoor()
    if self.doorOpen then return end
    self.doorOpen = true
    self.doorOpening = true
    assets.play("door", 0.8)
    fx.shake(0.25)
end

-- Damage a breakable prop. Returns true if it broke.
function Room:hitProp(p, dirX, dirY)
    if p.hp == math.huge then
        p.shake = 0.15
        assets.play("thud", 0.5, 0.2)
        return false
    end
    p.hp = p.hp - 1
    p.flash = 0.1
    p.squash.v = p.squash.v + 6
    p.shake = 0.15
    assets.play("thud", 0.7, 0.15)
    if p.hp <= 0 then
        for i, other in ipairs(self.props) do
            if other == p then table.remove(self.props, i) break end
        end
        fx.burst(p.x, p.y - 6, { count = 18, speed = 70, up = 80,
            colors = { { 0.55, 0.33, 0.2 }, { 0.75, 0.5, 0.3 }, { 0.4, 0.24, 0.16 } }, size = 2, stain = true })
        fx.dust(p.x, p.y, 6, 30)
        fx.shake(0.2)
        return true
    end
    return false
end

-- `players` is used so plants rustle when someone walks through them.
function Room:update(dt, players)
    self.time = self.time + dt
    if self.doorOpening then
        self.doorAnim = math.min(1, self.doorAnim + dt * 2.2)
        -- leaves fly off while the bushes pull apart
        if love.math.random() < 0.6 then
            fx.burst(Room.DOOR_X * 16 + util.rand(2, 14), 2 * 16, { count = 1, speed = 40, up = 60,
                gravity = 160, life = 0.9, colors = { { 0.5, 0.8, 0.4 }, { 0.28, 0.62, 0.32 } } })
        end
        if self.doorAnim >= 1 then self.doorOpening = false end
    end
    for _, p in ipairs(self.props) do
        util.updateSpring(p.squash, dt)
        p.flash = math.max(0, p.flash - dt)
        p.shake = math.max(0, p.shake - dt)
    end
    for _, d in ipairs(self.decor) do
        util.updateSpring(d.squash, dt)
        local near = false
        for _, p in ipairs(players or {}) do
            near = near or (not p.dead and math.abs(p.x - d.x) < 8 and math.abs(p.y - d.y) < 6)
        end
        if near and not d.touched then d.squash.v = d.squash.v + 9 end
        d.touched = near
    end
    -- a leaf drifts down now and then
    if love.math.random() < dt * 1.5 then
        fx.particle({ x = util.rand(0, Room.W * 16), y = util.rand(40, Room.H * 16), z = 50,
            vx = util.rand(8, 18), vz = util.rand(-16, -11), drag = 0.1, life = 4.5, size = 2,
            color = util.choose({ { 0.5, 0.8, 0.4 }, { 0.95, 0.65, 0.25 } }) })
    end
    -- torch embers
    for _, t in ipairs(self.torches) do
        if love.math.random() < dt * 6 then
            fx.particle({ x = t.x + util.rand(-1, 1), y = t.y, z = 16,
                vx = util.rand(-4, 4), vz = util.rand(10, 20), life = util.rand(0.3, 0.7),
                size = 1, color = util.choose({ { 1, 0.8, 0.3 }, { 1, 0.5, 0.2 } }), drag = 1 })
        end
    end
end

-- The ground. Drawn first, under everything. It never changes, so all its
-- tiles go into a SpriteBatch: one draw call instead of almost 300.
-- Shadows of things that stand still are drawn here too. Switching between
-- shapes and pictures is slow, so it's better to do all the shadows together.
function Room:drawTiles()
    if not self.ground then
        self.ground = love.graphics.newSpriteBatch(assets.townSheet, 300, "static")
        for y = -2, Room.H do
            for x = -2, Room.W + 1 do self.ground:add(assets.quads[self.tiles[y][x]], x * 16, y * 16) end
        end
    end
    love.graphics.draw(self.ground)
    for _, t in ipairs(self.trees) do assets.shadow(t.x, t.y, 7) end
    for _, t in ipairs(self.torches) do assets.shadow(t.x, t.y, 3) end
    for _, p in ipairs(self.props) do assets.shadow(p.x, p.y, 6) end
end

function Room:drawTree(t)
    local lean = self:wind(t.x, t.y)
    love.graphics.setColor(t.shade, t.shade, t.shade)
    if t.kind == "tall" then
        -- both halves share the same feet, so they lean as one tree
        assets.draw(t.gold and T.tallTopGold or T.tallTop, t.x, t.y, 0, 1, 1, 8, 32, lean)
        assets.draw(t.gold and T.tallBottomGold or T.tallBottom, t.x, t.y, 0, 1, 1, 8, 16, lean)
    elseif t.kind == "bush" then
        assets.draw(T.bush, t.x, t.y, 0, 1, 1, 8, 16, lean)
    else
        assets.draw(t.gold and T.treeGold or T.tree, t.x, t.y, 0, 1, 1, 8, 16, lean)
    end
    love.graphics.setColor(1, 1, 1)
end

-- Two bushes block the way out. When the clearing is safe they pull apart.
function Room:drawGate()
    local x, y = Room.DOOR_X * 16 + 8, 2 * 16
    local open = util.ease.outBack(self.doorAnim)
    local shake = self.doorOpening and math.sin(self.time * 60) * 0.08 or 0
    for side = -1, 1, 2 do
        assets.draw(T.bush, math.floor(x + side * (4 + open * 9) + 0.5), y, shake, 1 - open * 0.25, 1 - open * 0.25,
            8, 16, self:wind(x, y))
    end
end

-- A torch on a wooden post, with a flickering 3-color flame.
function Room:drawTorch(t)
    local f = love.math.noise(self.time * 8, t.seed)
    local x, y = t.x, t.y - 13
    assets.draw(T.post, x, t.y + 2)
    love.graphics.setColor(1, 0.45, 0.15)
    love.graphics.rectangle("fill", x - 2, y - 3 - math.floor(f * 2), 5, 4 + math.floor(f * 2))
    love.graphics.setColor(1, 0.8, 0.3)
    love.graphics.rectangle("fill", x - 1, y - 2 - math.floor(f * 2), 3, 3)
    love.graphics.setColor(1, 1, 0.85)
    love.graphics.rectangle("fill", x, y - 1, 1, 1)
    love.graphics.setColor(1, 1, 1)
end

-- Where a firefly is now, and how bright (0..1). Smooth noise makes it
-- wander instead of jittering.
function Room:firefly(f)
    local t = self.time * 0.25
    local x = f.x + (love.math.noise(t, f.seed) - 0.5) * 60
    local y = f.y + (love.math.noise(f.seed, t) - 0.5) * 40
    return math.floor(x), math.floor(y), math.max(0, math.sin(self.time * 1.7 + f.seed))
end

function Room:drawFireflies()
    for _, f in ipairs(self.fireflies) do
        local x, y, glow = self:firefly(f)
        love.graphics.setColor(1, 1, 0.55, glow)
        love.graphics.rectangle("fill", x, y, 1, 1)
    end
    love.graphics.setColor(1, 1, 1)
end

-- Props get sorted in with characters by their y, so the hero can walk
-- behind a barrel. Each returns a {y, draw} entry.
function Room:collectDrawables(list)
    for _, t in ipairs(self.trees) do table.insert(list, t.entry) end
    if not self.gate then
        self.gate = { y = 2 * 16, draw = function() self:drawGate() end }
        for _, t in ipairs(self.torches) do t.draw = function() self:drawTorch(t) end end
        for _, d in ipairs(self.decor) do d.draw = function() self:drawDecor(d) end end
    end
    table.insert(list, self.gate)
    for _, t in ipairs(self.torches) do table.insert(list, t) end
    for _, d in ipairs(self.decor) do table.insert(list, d) end
    for _, p in ipairs(self.props) do
        p.draw = p.draw or function() self:drawProp(p) end
        table.insert(list, p)
    end
end

function Room:drawDecor(d)
    local s = d.squash.x * 0.5
    assets.draw(d.tile, d.x, d.y + 1, 0, 1 + s, 1 - s, 8, 16, self:wind(d.x, d.y) * 2)
end

function Room:drawProp(p)
    local s = p.squash.x * 0.15
    local sx = p.shake > 0 and math.floor(math.sin(p.shake * 120) * 1.5 + 0.5) or 0
    assets.drawFlash(p.flash > 0 and 1 or 0, p.tile, p.x + sx, p.y + 1, 0, 1 + s, 1 - s)
end

-- Positions that should glow in the lighting pass.
function Room:lights()
    local list = {}
    for _, t in ipairs(self.torches) do
        local f = love.math.noise(self.time * 4, t.seed)
        local color = self.boss and { 1, 0.5, 0.35 } or { 1, 0.7, 0.4 }
        table.insert(list, { x = t.x, y = t.y - 14, r = 44 + f * 6, color = color, power = 0.6 })
    end
    for _, f in ipairs(self.fireflies) do
        local x, y, glow = self:firefly(f)
        table.insert(list, { x = x, y = y, r = 12, color = { 0.9, 1, 0.4 }, power = 0.5 * glow })
    end
    if self.doorAnim > 0 then
        -- a red glow warns you that a boss waits in the next clearing
        local color = self.nextIsBoss and { 1, 0.25, 0.2 } or { 0.6, 0.7, 1 }
        table.insert(list, { x = Room.DOOR_X * 16 + 8, y = 24, r = 40 * self.doorAnim, color = color, power = 0.8 })
    end
    return list
end

return Room
