-- util.lua: small math helpers used everywhere.
-- In Lua a "module" is just a file that returns a table.
local util = {}

function util.lerp(a, b, t) return a + (b - a) * t end
function util.clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end
function util.len(x, y) return math.sqrt(x * x + y * y) end
function util.dist(x1, y1, x2, y2) return util.len(x2 - x1, y2 - y1) end
function util.rand(a, b) return a + love.math.random() * (b - a) end
function util.choose(list) return list[love.math.random(#list)] end
function util.sign(x) return x > 0 and 1 or (x < 0 and -1 or 0) end

-- An entry for the y-sorted draw list (see drawWorld in game.lua). Each thing
-- makes its entry once and reuses it: building new ones for everything 60
-- times a second only creates garbage for Lua to clean up.
function util.drawEntry(thing, y)
    local e = thing.entry
    if not e then
        e = { draw = function() thing:draw() end }
        thing.entry = e
    end
    e.y = y
    return e
end

-- Damage as shown to the player: 10 times the real number, because a
-- "15" feels better than a "1.5".
function util.showDamage(x) return math.floor(x * 10 + 0.5) end

-- Returns a unit vector (length 1) pointing the same way as (x, y).
function util.norm(x, y)
    local l = util.len(x, y)
    if l == 0 then return 0, 0 end
    return x / l, y / l
end

-- Move a number toward a target by at most `step`. Great for acceleration.
function util.approach(a, b, step)
    if a < b then return math.min(a + step, b) end
    return math.max(a - step, b)
end

-- Smoothly follow a target, independent of frame rate.
-- Higher `speed` = snappier.
function util.damp(a, b, speed, dt)
    return util.lerp(a, b, 1 - math.exp(-speed * dt))
end

-- Shortest signed difference between two angles (radians).
function util.angleDiff(a, b)
    local d = (b - a + math.pi) % (2 * math.pi) - math.pi
    return d
end

-- Easing curves: take t from 0..1, return a shaped 0..1.
-- They make motion feel natural instead of robotic.
util.ease = {
    outQuad  = function(t) return 1 - (1 - t) * (1 - t) end,
    outCubic = function(t) return 1 - (1 - t) ^ 3 end,
    inQuad   = function(t) return t * t end,
    outBack  = function(t)                -- overshoots a bit, then settles
        local c1 = 1.70158
        local c3 = c1 + 1
        return 1 + c3 * (t - 1) ^ 3 + c1 * (t - 1) ^ 2
    end,
}

-- A spring is a value that always wants to return to `target`.
-- Kick it (spring.v = spring.v + something) and it wobbles back.
-- We use springs for squash & stretch: it's what makes things feel bouncy.
function util.spring(target, stiffness, damping)
    return { x = target, v = 0, target = target, k = stiffness or 380, d = damping or 16 }
end

function util.updateSpring(s, dt)
    local force = -s.k * (s.x - s.target) - s.d * s.v
    s.v = s.v + force * dt
    s.x = s.x + s.v * dt
end

return util
