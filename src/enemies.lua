-- enemies.lua: every monster shares the code in Enemy, and each type
-- adds its own movement in `behaviors`. To add a monster: add a type
-- below and a behavior function.
local assets = require("src.assets")
local util = require("src.util")
local fx = require("src.fx")
local input = require("src.input")

local T = assets.T
local Enemy = {}
Enemy.__index = Enemy

Enemy.types = {
    slime  = { tile = T.slime,  hp = 3, hw = 5, hh = 3, colors = { { 0.35, 0.85, 0.5 }, { 0.2, 0.6, 0.35 } }, gold = 1 },
    bat    = { tile = T.bat,    hp = 1, hw = 4, hh = 3, colors = { { 0.55, 0.35, 0.3 }, { 0.35, 0.2, 0.2 } }, gold = 1, flying = true },
    spider = { tile = T.spider, hp = 2, hw = 5, hh = 3, colors = { { 0.6, 0.2, 0.25 }, { 0.3, 0.1, 0.15 } }, gold = 2 },
    ghost  = { tile = T.ghost,  hp = 3, hw = 5, hh = 3, colors = { { 0.9, 0.9, 1 }, { 0.6, 0.65, 0.8 } }, gold = 3, flying = true },
}

local SPAWN_TIME = 0.7

-- depth: how far into the run we are. You collect powers the whole way, so
-- monster health grows slowly at first and faster later on. They also get
-- 2% faster each forest (40% at most).
function Enemy.new(kind, x, y, depth)
    depth = depth or 1
    local def = Enemy.types[kind]
    local self = setmetatable({}, Enemy)
    self.kind, self.def = kind, def
    self.x, self.y = x, y
    self.z = def.flying and 8 or 0
    self.vx, self.vy, self.vz = 0, 0, 0
    self.kx, self.ky = 0, 0         -- knockback velocity
    self.hw, self.hh = def.hw, def.hh
    self.hp = math.floor(def.hp * (1 + 0.15 * (depth - 1)) + 0.02 * depth * depth)
    self.speedMul = math.min(1.4, 1 + 0.02 * (depth - 1))
    self.flash = 0
    self.squash = util.spring(0, 380, 12)
    self.spawnT = 0                 -- spawn animation timer
    self.state, self.timer = "idle", util.rand(0.3, 0.9)
    self.t = love.math.random() * 10
    self.face = 1
    self.dead = false
    self.dyingT = nil
    return self
end

function Enemy:center() return self.x, self.y - 6 - self.z end
function Enemy:spawned() return self.spawnT >= SPAWN_TIME end
function Enemy:canBeHit() return self:spawned() and not self.dyingT end

-- Each behavior sets self.vx/vy (and z for jumpers) toward the player.
local behaviors = {}

-- Slime: waits, squishes down (anticipation!), then hops at you.
function behaviors.slime(self, dt, player)
    self.timer = self.timer - dt
    if self.state == "idle" then
        self.vx, self.vy = 0, 0
        -- the last 0.3s before a jump: squash down to "load the spring"
        self.squash.target = self.timer < 0.3 and 0.5 or 0
        if self.timer <= 0 then
            local dx, dy = util.norm(player.x - self.x + util.rand(-12, 12), player.y - self.y + util.rand(-12, 12))
            self.vx, self.vy = dx * 75, dy * 75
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

-- Bat: flutters toward you on a wobbly path.
function behaviors.bat(self, dt, player)
    local dx, dy = player.x - self.x, player.y - 6 - self.y
    local nx, ny = util.norm(dx, dy)
    -- add a sideways wobble so it zig-zags
    local wob = math.sin(self.t * 4) * 0.9
    local tx, ty = nx - ny * wob, ny + nx * wob
    self.vx = util.approach(self.vx, tx * 55, 200 * dt)
    self.vy = util.approach(self.vy, ty * 55, 200 * dt)
    self.z = 9 + math.sin(self.t * 6) * 2
end

-- Spider: freezes, then skitters fast in bursts.
function behaviors.spider(self, dt, player)
    self.timer = self.timer - dt
    if self.state == "idle" then
        self.vx = util.approach(self.vx, 0, 600 * dt)
        self.vy = util.approach(self.vy, 0, 600 * dt)
        if self.timer <= 0 then
            local a = math.atan2(player.y - self.y, player.x - self.x) + util.rand(-0.7, 0.7)
            self.vx, self.vy = math.cos(a) * 120, math.sin(a) * 120
            self.state, self.timer = "run", util.rand(0.2, 0.35)
        end
    elseif self.timer <= 0 then
        self.state, self.timer = "idle", util.rand(0.35, 0.8)
    end
end

-- Ghost: slow and floaty, ignores obstacles, fades in and out.
function behaviors.ghost(self, dt, player)
    local nx, ny = util.norm(player.x - self.x, player.y - self.y)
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

    behaviors[self.kind](self, dt, game.target(self.x, self.y))

    -- knockback fades out quickly
    local k = math.exp(-10 * dt)
    self.kx, self.ky = self.kx * k, self.ky * k

    local dx, dy = (self.vx * self.speedMul + self.kx) * dt, (self.vy * self.speedMul + self.ky) * dt
    if self.kind == "ghost" then
        -- ghosts float through props but stay in the room
        self.x = util.clamp(self.x + dx, 20, 18 * 16 - 20)
        self.y = util.clamp(self.y + dy, 40, 10 * 16 - 20)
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
    if not self.quiet then fx.damage(self, self.x, self.y - 18 - self.z, damage) end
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
end

function Enemy:collectDrawables(list)
    table.insert(list, { y = self.y, draw = function() self:draw() end })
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
    love.graphics.setColor(1, 1, 1, alpha)
    local flash = (self.flash > 0 or self.dyingT) and 1 or 0
    assets.drawFlash(flash, self.def.tile, x, math.floor(y - self.z + 0.5), r, sx, sy)
    love.graphics.setColor(1, 1, 1, 1)
end

return Enemy
