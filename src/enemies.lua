-- enemies.lua: every monster shares the code in Enemy, and each type
-- adds its own movement in `behaviors`. To add a monster: add a type
-- below and a behavior function.
local assets = require("src.assets")
local util = require("src.util")
local fx = require("src.fx")
local input = require("src.input")
local path = require("src.path")

local T = assets.T
local Enemy = {}
Enemy.__index = Enemy

Enemy.types = {
    slime  = { tile = T.slime,  hp = 3, hw = 5, hh = 3, colors = { { 0.35, 0.85, 0.5 }, { 0.2, 0.6, 0.35 } }, gold = 1 },
    bat    = { tile = T.bat,    hp = 1, hw = 4, hh = 3, colors = { { 0.55, 0.35, 0.3 }, { 0.35, 0.2, 0.2 } }, gold = 1, flying = true },
    spider = { tile = T.spider, hp = 2, hw = 5, hh = 3, colors = { { 0.6, 0.2, 0.25 }, { 0.3, 0.1, 0.15 } }, gold = 2 },
    ghost  = { tile = T.ghost,  hp = 3, hw = 5, hh = 3, colors = { { 0.9, 0.9, 1 }, { 0.6, 0.65, 0.8 } }, gold = 3, flying = true },
    -- SWAMP versions: same brain as a normal monster, different looks.
    -- ooze: breaks into two little ones when it dies
    ooze   = { brain = "slime", tile = T.slime, tint = { 1, 0.72, 0.35 }, hp = 3, hw = 5, hh = 3, splits = true,
        colors = { { 0.4, 0.6, 0.2 }, { 0.25, 0.4, 0.15 } }, gold = 1 },
    rat    = { brain = "spider", tile = 123, hp = 2, hw = 5, hh = 3, colors = { { 0.6, 0.4, 0.3 }, { 0.35, 0.2, 0.15 } }, gold = 2 },
    -- DESERT: everything is faster. speed multiplies how quickly it moves
    sandy    = { brain = "slime", tile = T.sandSlime, hp = 3, hw = 5, hh = 3, speed = 1.3,
        colors = { { 0.95, 0.7, 0.35 }, { 0.7, 0.45, 0.2 } }, gold = 1 },
    scorpion = { brain = "spider", tile = T.scorpion, hp = 2, hw = 5, hh = 3, speed = 1.35,
        colors = { { 0.95, 0.7, 0.25 }, { 0.5, 0.3, 0.1 } }, gold = 2 },
    firebat  = { brain = "bat", tile = T.redBat, hp = 1, hw = 4, hh = 3, speed = 1.25,
        colors = { { 0.85, 0.3, 0.25 }, { 0.5, 0.15, 0.15 } }, gold = 1, flying = true },
    -- SNOW: slow and tough, but spirits come in packs
    iceslime   = { brain = "slime", tile = T.iceSlime, hp = 5, hw = 5, hh = 3, speed = 0.85,
        colors = { { 0.6, 0.85, 1 }, { 0.4, 0.6, 0.85 } }, gold = 2 },
    snowspider = { brain = "spider", tile = T.snowSpider, hp = 3, hw = 5, hh = 3, speed = 0.9,
        colors = { { 0.85, 0.92, 1 }, { 0.5, 0.6, 0.75 } }, gold = 2 },
    spirit     = { brain = "ghost", tile = T.spirit, hp = 1, hw = 5, hh = 3, pack = 3,
        colors = { { 0.6, 0.8, 1 }, { 0.4, 0.55, 0.9 } }, gold = 1, flying = true },
    wisp   = { brain = "ghost", tile = T.ghost, tint = { 0.5, 1, 0.6 }, hp = 2, hw = 5, hh = 3,
        colors = { { 0.6, 1, 0.6 }, { 0.3, 0.7, 0.4 } }, gold = 2, flying = true },
}

local SPAWN_TIME = 0.7

-- depth: how far into the run we are. You collect powers the whole way, so
-- monster health grows slowly at first and faster later on. They also get
-- 2% faster each forest (40% at most).
function Enemy.new(kind, x, y, depth)
    depth = depth or 1
    local def = Enemy.types[kind]
    local self = setmetatable({}, Enemy)
    self.kind, self.def = def.brain or kind, def
    self.type, self.scale = kind, 1
    self.x, self.y = x, y
    self.z = def.flying and 8 or 0
    self.vx, self.vy, self.vz = 0, 0, 0
    self.kx, self.ky = 0, 0         -- knockback velocity
    self.hw, self.hh = def.hw, def.hh
    self.hp = math.floor(def.hp * (1 + 0.15 * (depth - 1)) + 0.02 * depth * depth)
    self.maxHp = self.hp
    self.speedMul = math.min(1.4, 1 + 0.02 * (depth - 1)) * (def.speed or 1)
    self.flash = 0
    self.squash = util.spring(0, 380, 12)
    self.spawnT = 0                 -- spawn animation timer
    self.state, self.timer = "idle", util.rand(0.3, 0.9)
    self.t = love.math.random() * 10
    self.face = 1
    self.flank = util.rand(-26, 26)   -- which side this one likes to come from
    self.dead = false
    self.dyingT = nil
    return self
end

function Enemy:center() return self.x, self.y - 6 - self.z end
function Enemy:spawned() return self.spawnT >= SPAWN_TIME end
function Enemy:canBeHit() return self:spawned() and not self.dyingT end

-- Where does this monster want to go? Returns x, y, and true if that's only
-- a stop on the way around something.
function Enemy:goal(game)
    if game.allDead() then
        -- you're down: lose interest and wander around
        local now = game.room.time
        if not self.wanderX or now > self.wanderUntil or util.dist(self.x, self.y, self.wanderX, self.wanderY) < 8 then
            self.wanderUntil = now + util.rand(1.5, 3)
            self.wanderX, self.wanderY = game.room:randomFloor(self.x, self.y, 30, game.room.endless and 120 or nil)
        end
        if self.def.flying then return self.wanderX, self.wanderY, false end
        return path.next(game.room, self, self.wanderX, self.wanderY)
    end
    local p = game.target(self.x, self.y)
    local dx, dy = p.x - self.x, p.y - self.y
    local d = util.len(dx, dy)
    -- from far away, aim a bit to one side of the hero. Everyone picks their
    -- own side, so a group spreads out and surrounds you.
    local gx, gy = p.x, p.y
    if d > 45 then
        local side = self.flank * math.min(1, (d - 45) / 50)
        gx, gy = p.x - dy / d * side, p.y + dx / d * side
        if game.room:boxHits(gx, gy, self.hw, self.hh) then gx, gy = p.x, p.y end
    end
    if self.def.flying then return gx, gy, false end
    -- on the big map everybody shares the route to the hero: a separate one
    -- to every monster's own side would be a lot of work for the computer
    if game.room.endless and not path.clear(game.room, self.x, self.y, gx, gy, self.hw, self.hh) then gx, gy = p.x, p.y end
    return path.next(game.room, self, gx, gy)
end

-- Each behavior sets self.vx/vy (and z for jumpers) toward its goal.
local behaviors = {}

-- Slime: waits, squishes down (anticipation!), then hops at you.
function behaviors.slime(self, dt, game)
    self.timer = self.timer - dt
    if self.state == "idle" then
        self.vx, self.vy = 0, 0
        -- the last 0.3s before a jump: squash down to "load the spring"
        self.squash.target = self.timer < 0.3 and 0.5 or 0
        if self.timer <= 0 then
            local gx, gy, stop = self:goal(game)
            local miss = stop and 2 or 12         -- careful around corners, sloppy when pouncing
            local ox, oy = gx - self.x + util.rand(-miss, miss), gy - self.y + util.rand(-miss, miss)
            local dx, dy = util.norm(ox, oy)
            -- a jump lasts 0.46s: land on the stop instead of flying past it
            local speed = stop and util.clamp(util.len(ox, oy) / 0.46, 25, 75) or 75
            self.vx, self.vy = dx * speed, dy * speed
            self.vz = 110
            self.state = "jump"
            self.squash.target = 0
            self.squash.v = self.squash.v - 14   -- stretch upward
        end
    elseif self.state == "jump" then
        self.vz = self.vz - 480 * dt
        self.z = self.z + self.vz * dt
        if self.z <= 0 then
            self.z, self.vz = 0, 0
            self.state, self.timer = "idle", util.rand(0.5, 1.0)
            self.squash.v = self.squash.v + 12   -- splat
            fx.dust(self.x, self.y, 4, 20)
            assets.play("land", 0.25, 0.25)
        end
    end
end

-- Bat: flutters toward you on a wobbly path, over trees and logs.
function behaviors.bat(self, dt, game)
    local gx, gy = self:goal(game)
    local dx, dy = gx - self.x, gy - 6 - self.y
    local nx, ny = util.norm(dx, dy)
    -- add a sideways wobble so it zig-zags
    local wob = math.sin(self.t * 4) * 0.9
    local tx, ty = nx - ny * wob, ny + nx * wob
    self.vx = util.approach(self.vx, tx * 55, 200 * dt)
    self.vy = util.approach(self.vy, ty * 55, 200 * dt)
    self.z = 9 + math.sin(self.t * 6) * 2
end

-- Spider: freezes, then skitters fast in bursts.
function behaviors.spider(self, dt, game)
    self.timer = self.timer - dt
    if self.state == "idle" then
        self.vx = util.approach(self.vx, 0, 600 * dt)
        self.vy = util.approach(self.vy, 0, 600 * dt)
        if self.timer <= 0 then
            local gx, gy, stop = self:goal(game)
            local miss = stop and 0.1 or 0.7
            local a = math.atan2(gy - self.y, gx - self.x) + util.rand(-miss, miss)
            self.vx, self.vy = math.cos(a) * 120, math.sin(a) * 120
            self.state, self.timer = "run", util.rand(0.2, 0.35)
            if stop then self.timer = util.clamp(util.dist(self.x, self.y, gx, gy) / 120, 0.08, 0.35) end
        end
    elseif self.timer <= 0 then
        self.state, self.timer = "idle", util.rand(0.35, 0.8)
    end
end

-- Ghost: slow and floaty, ignores obstacles, fades in and out.
function behaviors.ghost(self, dt, game)
    local gx, gy = self:goal(game)
    local nx, ny = util.norm(gx - self.x, gy - self.y)
    self.vx = util.damp(self.vx, nx * 28, 2, dt)
    self.vy = util.damp(self.vy, ny * 28, 2, dt)
    self.z = 6 + math.sin(self.t * 2) * 3
end

function Enemy:update(dt, game)
    self.t = self.t + dt
    self.flash = math.max(0, self.flash - dt)
    util.updateSpring(self.squash, dt)

    if not self:spawned() then
        self.spawnT = self.spawnT + dt
        if self:spawned() then
            -- POP into existence
            self.squash.v = self.squash.v - 10
            fx.burst(self.x, self.y - 4, { count = 8, speed = 40, up = 40, colors = { { 0.75, 0.6, 1 }, { 1, 1, 1 } }, life = 0.4 })
            fx.ring(self.x, self.y, 14, 0.3, { 0.75, 0.6, 1 })
        end
        return
    end

    if self.dyingT then
        self.dyingT = self.dyingT + dt
        if self.dyingT > 0.1 then self:die(game) end
        return
    end

    behaviors[self.kind](self, dt, game)

    -- FROST EDGE: cold monsters move slower
    local speed = self.speedMul
    if self.coldT then
        speed = speed * self.cold
        self.coldT = self.coldT - dt
        if self.coldT <= 0 then self.coldT = nil end
    end

    -- knockback fades out quickly
    local k = math.exp(-10 * dt)
    self.kx, self.ky = self.kx * k, self.ky * k

    local dx, dy = (self.vx * speed + self.kx) * dt, (self.vy * speed + self.ky) * dt
    if self.def.flying then
        -- flyers pass over props but stay in the clearing
        self.x = util.clamp(self.x + dx, 20, game.room.W * 16 - 20)
        self.y = util.clamp(self.y + dy, 40, game.room.H * 16 - 20)
    else
        local hitX, hitY = game.room:move(self, dx, dy)
        if hitX then self.vx, self.kx = -self.vx * 0.5, -self.kx * 0.5 end
        if hitY then self.vy, self.ky = -self.vy * 0.5, -self.ky * 0.5 end
    end
    if math.abs(self.vx) > 5 then self.face = util.sign(self.vx) end

    -- touching a player hurts them
    for _, p in ipairs(game.players) do
        if self.z < 10 and util.dist(self.x, self.y, p.x, p.y) < self.hw + 5 then
            p:hurt(self.x, self.y, game)
        end
    end
end

-- soft = damage from a power: less push, no screen freeze, no interrupting.
function Enemy:hurt(damage, dirX, dirY, game, soft)
    self.hp = self.hp - damage
    if not self.quiet then
        fx.damage(self, self.x, self.y - 18 - self.z, damage)
        game.addHit()
    end
    self.flash = 0.1
    local push = soft and 60 or 190
    self.kx, self.ky = dirX * push, dirY * push
    self.squash.v = self.squash.v + 10
    -- spiders/slimes get interrupted by hits. If one is already waiting, a
    -- hit doesn't restart its timer, or fast swings would freeze it forever.
    if not soft and self.kind ~= "bat" and self.kind ~= "ghost" then
        if self.state ~= "idle" then self.state, self.timer = "idle", 0.5 end
        self.vx, self.vy = 0, 0
        if self.kind == "slime" then self.z, self.vz = 0, 0 end
    end
    local cx, cy = self:center()
    fx.burst(cx + dirX * 4, self.y, { z = 6 + self.z, count = 6, speed = 70, up = 50, colors = self.def.colors, stain = true })
    if not soft then
        fx.freeze(0.055)
        fx.shake(0.18)
        input.rumble(0.3, 0.08)
    end
    assets.play("hit", soft and 0.3 or 0.6, 0.15)
    if self.hp <= 0 then
        self.dyingT = 0     -- short white "pop" before vanishing
        if not soft then fx.freeze(0.08) end
        fx.shake(0.25)
    end
end

function Enemy:die(game)
    self.dead = true
    local cx, cy = self:center()
    fx.burst(self.x, self.y, { z = 6 + self.z, count = 22, speed = 80, up = 90, colors = self.def.colors, size = 2, stain = true })
    fx.ring(self.x, self.y, 20, 0.35)
    assets.play("kill", 0.7, 0.15)
    game:onEnemyKilled(self, cx, cy)
    if self.def.splits and self.scale == 1 then
        for side = -1, 1, 2 do
            local e = Enemy.new(self.type, self.x, self.y)
            e.hp, e.speedMul = math.max(1, math.floor(self.maxHp * 0.35)), self.speedMul
            e.scale, e.hw, e.hh = 0.65, 3, 2
            e.spawnT, e.kx = SPAWN_TIME, side * 130
            table.insert(game.enemies, e)
        end
    end
end

function Enemy:collectDrawables(list)
    table.insert(list, util.drawEntry(self, self.y))
end

function Enemy:draw()
    local x, y = math.floor(self.x + 0.5), math.floor(self.y + 0.5)

    if not self:spawned() then
        -- spawn marker: a shrinking purple circle on the floor
        local t = self.spawnT / SPAWN_TIME
        love.graphics.setColor(0.75, 0.6, 1, 0.3 + 0.5 * t)
        love.graphics.ellipse("line", x, y, 10 * (1 - t) + 3, (10 * (1 - t) + 3) * 0.6)
        love.graphics.setColor(1, 1, 1)
        return
    end

    assets.shadow(x, y, 5, self.z)

    local s = self.squash.x * 0.08
    local sx, sy = (1 + s) * self.face, 1 - s
    local r = 0

    if self.kind == "bat" then
        sy = sy * (0.8 + math.abs(math.sin(self.t * 22)) * 0.3)   -- wing flap
    elseif self.kind == "spider" and self.state == "run" then
        r = math.sin(self.t * 50) * 0.12                          -- scuttle jitter
    elseif self.kind == "slime" and self.state == "idle" then
        sx = sx * (1 + math.sin(self.t * 5) * 0.04)               -- jiggle
    end

    if self.dyingT then
        local t = self.dyingT / 0.1
        sx, sy = sx * (1 + t * 0.5), sy * (1 + t * 0.5)
    end

    local alpha = 1
    if self.kind == "ghost" then alpha = 0.55 + math.sin(self.t * 3) * 0.25 end
    local tint = self.coldT and { 0.5, 0.75, 1 } or self.def.tint       -- cold = blue
    if tint then love.graphics.setColor(tint[1], tint[2], tint[3], alpha) else love.graphics.setColor(1, 1, 1, alpha) end
    sx, sy = sx * self.scale, sy * self.scale
    local flash = (self.flash > 0 or self.dyingT) and 1 or 0
    assets.drawFlash(flash, self.def.tile, x, math.floor(y - self.z + 0.5), r, sx, sy)
    love.graphics.setColor(1, 1, 1, 1)
end

return Enemy
