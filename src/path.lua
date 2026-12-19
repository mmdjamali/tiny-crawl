-- path.lua: how monsters find their way around trees and logs.
--
-- FLOW FIELD: imagine pouring water on the hero's tile and letting it spread
-- one tile at a time. Each tile remembers how many steps the water took to
-- get there. To reach the hero from anywhere, keep stepping to a neighbour
-- with a smaller number. One field works for every monster at once, and we
-- only remake it when the hero moves to another tile or a log breaks.
local util = require("src.util")

local path = {}

local SIDES = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
local AROUND = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }

local function tileOf(x, y) return math.floor(x / 16), math.floor(y / 16) end
local function middle(cx, cy) return cx * 16 + 8, cy * 16 + 8 end

-- Can something this big slide from A to B in a straight line?
function path.clear(room, x1, y1, x2, y2, hw, hh)
    local steps = math.max(1, math.ceil(util.dist(x1, y1, x2, y2) / 4))
    for i = 1, steps do
        local t = i / steps
        if room:boxHits(util.lerp(x1, x2, t), util.lerp(y1, y2, t), hw, hh) then return false end
    end
    return true
end

local function makeField(room, sx, sy, hw, hh)
    local field = { [sy * 10000 + sx] = 0 }
    local queue, head = { { sx, sy } }, 1
    while queue[head] do
        local c = queue[head]
        head = head + 1
        local steps = field[c[2] * 10000 + c[1]]
        for _, d in ipairs(SIDES) do
            local x, y = c[1] + d[1], c[2] + d[2]
            local key = y * 10000 + x
            local mx, my = middle(x, y)
            if not field[key] and not room:boxHits(mx, my, hw, hh) then
                field[key] = steps + 1
                queue[#queue + 1] = { x, y }
            end
        end
    end
    return field
end

-- Big monsters don't fit everywhere, so each size gets its own field.
local function getField(room, x, y, hw, hh)
    local sx, sy = tileOf(x, y)
    local key = sx .. "," .. sy .. "," .. hw
    if not room.fields or room.fieldProps ~= #room.props or room.fieldCount > 40 then   -- forget old ones now and then
        room.fields, room.fieldProps, room.fieldCount = {}, #room.props, 0
    end
    if not room.fields[key] then
        room.fields[key] = makeField(room, sx, sy, hw, hh)
        room.fieldCount = room.fieldCount + 1
    end
    return room.fields[key]
end

-- Where should `e` walk right now to get to (x, y)?
-- Returns a point, and true if that point is only a stop on the way.
function path.next(room, e, x, y)
    if path.clear(room, e.x, e.y, x, y, e.hw, e.hh) then return x, y, false end
    local field = getField(room, x, y, e.hw, e.hh)
    local cx, cy = tileOf(e.x, e.y)
    local bestX, bestY
    -- walk along the field, and aim for the furthest tile we can go straight
    -- to. That cuts corners nicely instead of moving like a chess rook.
    for _ = 1, 12 do
        local here, nx, ny = field[cy * 10000 + cx] or math.huge, nil, nil
        for _, d in ipairs(AROUND) do
            local tx, ty = cx + d[1], cy + d[2]
            local steps = field[ty * 10000 + tx]
            -- no squeezing diagonally between two blocked tiles
            local open = d[1] == 0 or d[2] == 0 or (field[cy * 10000 + tx] and field[ty * 10000 + cx])
            if steps and steps < here and open then here, nx, ny = steps, tx, ty end
        end
        if not nx then break end
        cx, cy = nx, ny
        local mx, my = middle(cx, cy)
        if path.clear(room, e.x, e.y, mx, my, e.hw, e.hh) then bestX, bestY = mx, my
        elseif bestX then break end
    end
    if bestX then return bestX, bestY, true end
    -- wedged against something: get back to the middle of our own tile first
    local mx, my = middle(tileOf(e.x, e.y))
    if util.dist(e.x, e.y, mx, my) > 2 and not room:boxHits(mx, my, e.hw, e.hh) then return mx, my, true end
    return x, y, false
end

return path
