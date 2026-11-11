-- room.lua: builds one dungeon room, draws it, and answers
-- "is this spot solid?" for collision.
local assets = require("src.assets")
local util = require("src.util")
local fx = require("src.fx")

local T = assets.T
local Room = {}
Room.__index = Room   -- lets room:method() calls find functions in Room

Room.W, Room.H = 18, 10          -- size in tiles
Room.DOOR_X = 9                  -- door column in the top wall

-- opts.boss = true builds a boss arena: an open floor with four
-- tombstones to hide behind, and red torches.
function Room.new(depth, opts)
    opts = opts or {}
    local self = setmetatable({}, Room)
    self.depth = depth
    self.boss = opts.boss
    self.tiles = {}
    self.solid = {}
    self.props = {}
    self.torches = {}
    self.doorOpen = false
    self.doorAnim = 0            -- 0 = closed, 1 = fully open
    self.time = 0

    local W, H = Room.W, Room.H
    for y = 0, H - 1 do
        self.tiles[y], self.solid[y] = {}, {}
        for x = 0, W - 1 do
            local t, solid = T.floor, false
            if y == 0 then
                t = (x == 0 and T.wallTL) or (x == W - 1 and T.wallTR) or T.wallT
                solid = true
            elseif y == H - 1 then
                t = (x == 0 and T.wallBL) or (x == W - 1 and T.wallBR) or T.wallB
                solid = true
            elseif x == 0 then
                t, solid = T.wallL, true
            elseif x == W - 1 then
                t, solid = T.wallR, true
            elseif y == 1 then
                -- the brick "face" of the top wall
                t, solid = T.brick, true
                if love.math.random() < 0.12 then t = T.brickGrate end
            elseif y == 2 then
                -- floor right under the wall is darker (shadow)
                t = love.math.random() < 0.5 and T.floorShadow or T.floorShadow2
            else
                local r = love.math.random()
                t = (r < 0.08 and T.floorRubble) or (r < 0.3 and T.floorDots) or T.floor
            end
            self.tiles[y][x] = t
            self.solid[y][x] = solid
        end
    end

    -- door
    self.tiles[1][Room.DOOR_X] = T.doorOpen   -- drawn under the sliding door

    -- banners and torches on the wall, either side of the door
    for _, x in ipairs({ 4, W - 5 }) do
        self.tiles[1][x] = T.banner
    end
    for _, x in ipairs({ 2, 7, W - 8, W - 3 }) do
        table.insert(self.torches, { x = x * 16 + 8, y = 1 * 16 + 9, seed = love.math.random() * 10 })
    end

    if self.boss then
        for _, c in ipairs({ { 4, 4 }, { W - 5, 4 }, { 4, 7 }, { W - 5, 7 } }) do
            table.insert(self.props, {
                kind = "tomb", tile = T.tomb, cx = c[1], cy = c[2],
                x = c[1] * 16 + 8, y = c[2] * 16 + 15, hp = math.huge,
                flash = 0, squash = util.spring(0, 500, 14), shake = 0,
            })
        end
        return self
    end

    -- obstacles: barrels and crates break, tombstones don't
    local count = love.math.random(2, 5)
    local tries = 0
    while count > 0 and tries < 100 do
        tries = tries + 1
        local cx, cy = love.math.random(2, W - 3), love.math.random(3, H - 3)
        local nearDoor = math.abs(cx - Room.DOOR_X) <= 1 and cy <= 4
        local nearSpawn = math.abs(cx - Room.DOOR_X) <= 2 and cy >= H - 3
        if not nearDoor and not nearSpawn and not self:propAt(cx, cy) then
            local kind = util.choose({ "barrel", "barrel", "crate", "tomb" })
            table.insert(self.props, {
                kind = kind, tile = T[kind], cx = cx, cy = cy,
                x = cx * 16 + 8, y = cy * 16 + 15,
                hp = kind == "tomb" and math.huge or 2,
                flash = 0, squash = util.spring(0, 500, 14), shake = 0,
            })
            count = count - 1
        end
    end
    return self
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

function Room:update(dt)
    self.time = self.time + dt
    if self.doorOpening then
        self.doorAnim = math.min(1, self.doorAnim + dt * 2.2)
        -- dust falls while the door grinds up into the ceiling
        if love.math.random() < 0.5 then
            fx.dust(Room.DOOR_X * 16 + util.rand(2, 14), 2 * 16 + 1, 1, 10)
        end
        if self.doorAnim >= 1 then self.doorOpening = false end
    end
    for _, p in ipairs(self.props) do
        util.updateSpring(p.squash, dt)
        p.flash = math.max(0, p.flash - dt)
        p.shake = math.max(0, p.shake - dt)
    end
    -- torch embers
    for _, t in ipairs(self.torches) do
        if love.math.random() < dt * 6 then
            fx.particle({ x = t.x + util.rand(-1, 1), y = t.y - 3, z = 0,
                vx = util.rand(-4, 4), vz = util.rand(10, 20), life = util.rand(0.3, 0.7),
                size = 1, color = util.choose({ { 1, 0.8, 0.3 }, { 1, 0.5, 0.2 } }), drag = 1 })
        end
    end
end

-- Floor and walls. Drawn first.
function Room:drawTiles()
    for y = 0, Room.H - 1 do
        for x = 0, Room.W - 1 do
            love.graphics.draw(assets.sheet, assets.quads[self.tiles[y][x]], x * 16, y * 16)
        end
    end
    -- the door slides up: we draw only the lower part of the door, shrinking
    if self.doorAnim < 1 then
        local h = math.floor(16 * (1 - util.ease.inQuad(self.doorAnim)) + 0.5)
        local q = assets.quads[T.doorClosed]
        local qx, qy = q:getViewport()
        self.doorQuad = self.doorQuad or love.graphics.newQuad(0, 0, 16, 16, assets.sheet:getDimensions())
        self.doorQuad:setViewport(qx, qy + 16 - h, 16, h)
        if h > 0 then love.graphics.draw(assets.sheet, self.doorQuad, Room.DOOR_X * 16, 16 + 16 - h) end
    end
    -- torches: a tiny bracket and a flickering 3-color flame
    for _, t in ipairs(self.torches) do
        local f = love.math.noise(self.time * 8, t.seed)
        love.graphics.setColor(0.25, 0.2, 0.2)
        love.graphics.rectangle("fill", t.x - 1, t.y, 3, 4)
        love.graphics.setColor(1, 0.45, 0.15)
        love.graphics.rectangle("fill", t.x - 2, t.y - 3 - math.floor(f * 2), 5, 4 + math.floor(f * 2))
        love.graphics.setColor(1, 0.8, 0.3)
        love.graphics.rectangle("fill", t.x - 1, t.y - 2 - math.floor(f * 2), 3, 3)
        love.graphics.setColor(1, 1, 0.85)
        love.graphics.rectangle("fill", t.x, t.y - 1, 1, 1)
    end
    love.graphics.setColor(1, 1, 1)
end

-- Props get sorted in with characters by their y, so the hero can walk
-- behind a barrel. Each returns a {y, draw} entry.
function Room:collectDrawables(list)
    for _, p in ipairs(self.props) do
        table.insert(list, { y = p.y, draw = function()
            assets.shadow(p.x, p.y, 6)
            local s = p.squash.x * 0.15
            local sx = p.shake > 0 and math.floor(math.sin(p.shake * 120) * 1.5 + 0.5) or 0
            assets.drawFlash(p.flash > 0 and 1 or 0, p.tile, p.x + sx, p.y + 1, 0, 1 + s, 1 - s)
        end })
    end
end

-- Positions that should glow in the lighting pass.
function Room:lights()
    local list = {}
    for _, t in ipairs(self.torches) do
        local f = love.math.noise(self.time * 4, t.seed)
        local color = self.boss and { 1, 0.5, 0.35 } or { 1, 0.7, 0.4 }
        table.insert(list, { x = t.x, y = t.y, r = 52 + f * 8, color = color, power = 0.9 })
    end
    if self.doorAnim > 0 then
        -- a red glow warns you that a boss waits behind this door
        local color = self.nextIsBoss and { 1, 0.25, 0.2 } or { 0.6, 0.7, 1 }
        table.insert(list, { x = Room.DOOR_X * 16 + 8, y = 24, r = 40 * self.doorAnim, color = color, power = 0.8 })
    end
    return list
end

return Room
