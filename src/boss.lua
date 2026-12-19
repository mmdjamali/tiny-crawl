-- boss.lua: a big monster that guards every 5th floor.
--
-- A boss has the same "shape" as a normal enemy (x, y, hw, hp, hurt,
-- canBeHit, ...) so swords, arrows and touch auto-aim work on it
-- without changes. What's different is the brain: a STATE MACHINE.
-- It walks for a bit, picks an attack, plays a WIND-UP (the warning
-- that lets you react), does the attack, then RECOVERS (your chance
-- to hit back). At half health it gets angry: faster, more attacks.
local assets = require("src.assets")
local util = require("src.util")
local fx = require("src.fx")
local input = require("src.input")
local shots = require("src.shots")
local Enemy = require("src.enemies")
local path = require("src.path")

local Boss = {}
Boss.__index = Boss

-- The room's walkable floor in pixels (walls are around it). Boss.new sets
-- the other two, since rooms come in different sizes.
local MIN_X, MIN_Y = 16, 32
local MAX_X, MAX_Y

Boss.types = {
    cyclops = {
        name = "GRUK", title = "THE CYCLOPS", tile = 109,
        hp = 55, speed = 26,
        attacks = { "charge", "slam" },
        rage = { "charge", "slam", "slam" },
        colors = { { 0.95, 0.7, 0.45 }, { 0.7, 0.45, 0.3 } },
        shot = "red", light = { 1, 0.5, 0.3 },
    },
    crab = {
        name = "KRAKKA", title = "THE RED CRAB", tile = 110,
        hp = 130, speed = 34,
        attacks = { "volley", "charge", "scuttle" },
        rage = { "volley", "charge", "scuttle", "volley" },
        colors = { { 0.95, 0.3, 0.25 }, { 0.6, 0.15, 0.15 } },
        shot = "blue", light = { 0.4, 0.7, 1 },
    },
    shaman = {
        name = "MORVETH", title = "THE HOLLOW SHAMAN", tile = 111,
        hp = 240, speed = 22, floats = true,
        attacks = { "nova", "summon", "teleport" },
        rage = { "nova", "teleport", "summon", "nova" },
        colors = { { 0.75, 0.6, 1 }, { 0.45, 0.3, 0.7 } },
        shot = "purple", light = { 0.75, 0.45, 1 },
    },
}
Boss.order = { "cyclops", "crab", "shaman" }

-- Which boss guards this floor: 5 -> cyclops, 10 -> crab, 15 -> shaman,
-- then they come back with more health.
function Boss.forDepth(depth)
    local n = math.floor(depth / 5)
    local kind = Boss.order[(n - 1) % #Boss.order + 1]
    local loop = math.floor((n - 1) / #Boss.order)
    return kind, loop
end

function Boss.new(kind, x, y, loop, room)
    MAX_X, MAX_Y = room.W * 16 - 16, (room.H - 1) * 16
    local def = Boss.types[kind]
    local self = setmetatable({}, Boss)
    self.kind, self.bossKind, self.def = "boss", kind, def
    self.isBoss, self.heavy, self.tall = true, true, true
    self.x, self.y, self.z = x, y, 150
    self.vx, self.vy, self.vz = 0, 0, 0
    self.kx, self.ky = 0, 0
    self.hw, self.hh = 9, 4
    self.maxHp = math.floor(def.hp * (1 + 3 * (loop or 0)))   -- 4x health the second time, 7x the third
    self.hp = self.maxHp
    self.shownHp = self.hp                 -- the white "damage trail" on the health bar
    self.speedMul = 1 + 0.15 * (loop or 0)
    self.flash = 0
    self.squash = util.spring(0, 300, 10)
    self.t = 0
    self.face = 1
    self.alpha = 1
    self.state, self.timer, self.stateT = "intro", 0, 0
    self.hazards = {}                      -- expanding shockwave rings
    self.dead = false
    return self
end

function Boss:center() return self.x, self.y - 14 - self.z end
function Boss:spawned() return self.state ~= "intro" end
function Boss:canBeHit()
    return self.state ~= "intro" and self.state ~= "introRoar" and not self.dyingT and not self.hidden
end

------------------------------------------------------------------------
-- helpers
------------------------------------------------------------------------

local function setState(self, state, time)
    self.state, self.timer = state, time or 0
    self.stateT = 0
end

local function clampToFloor(x, y, hw, hh)
    return util.clamp(x, MIN_X + hw + 2, MAX_X - hw - 2), util.clamp(y, MIN_Y + hh + 4, MAX_Y - hh - 2)
end

-- If we ended up overlapping a tombstone, step out of it.
local function unstick(self, room)
    if not room:boxHits(self.x, self.y, self.hw, self.hh) then return end
    for r = 4, 80, 4 do
        for i = 0, 11 do
            local a = i / 12 * math.pi * 2
            local nx, ny = clampToFloor(self.x + math.cos(a) * r, self.y + math.sin(a) * r, self.hw, self.hh)
            if not room:boxHits(nx, ny, self.hw, self.hh) then
                self.x, self.y = nx, ny
                return
            end
        end
    end
end

function Boss:aimAt(p)
    return util.norm(p.x - self.x, p.y - self.y)
end

function Boss:pickAttack()
    local list = self.rage and self.def.rage or self.def.attacks
    local choice
    for _ = 1, 4 do
        choice = util.choose(list)
        if choice ~= self.lastAttack then break end
    end
    self.lastAttack = choice
    return choice
end

-- how long wind-ups last; shorter when enraged
function Boss:wind(t) return self.rage and t * 0.7 or t end

------------------------------------------------------------------------
-- attacks: each one is a few states. "start" sets things up.
------------------------------------------------------------------------

local start = {}

function start.charge(self, game)
    self.chargeX, self.chargeY = self:aimAt(game.target(self.x, self.y))
    setState(self, "chargeWind", self:wind(0.8))
    self.squash.target = 0.6
    assets.play("roarShort", 0.45, 0.1)
end

function start.slam(self, game)
    setState(self, "slamWind", self:wind(0.45))
    self.squash.target = 0.8
    self.slams = self.rage and 2 or 1
end

function start.volley(self, game)
    setState(self, "volleyWind", self:wind(0.6))
    self.squash.target = 0.4
    self.volleys = self.rage and 2 or 1
end

function start.scuttle(self, game)
    local nx, ny = self:aimAt(game.target(self.x, self.y))
    local side = util.choose({ -1, 1 })
    self.chargeX, self.chargeY = -ny * side, nx * side   -- sideways, like a crab!
    setState(self, "scuttle", 0.9)
end

function start.nova(self, game)
    setState(self, "novaWind", self:wind(0.8))
    self.novas = self.rage and 2 or 1
end

function start.summon(self, game)
    local minions = 0
    for _, e in ipairs(game.enemies) do
        if e.minion and not e.dead then minions = minions + 1 end
    end
    if minions >= 3 then return start.nova(self, game) end
    setState(self, "summonWind", self:wind(0.9))
    self.squash.target = -0.5
end

function start.teleport(self, game)
    setState(self, "fadeOut", 0.35)
    assets.play("dash", 0.4, 0.1, 0.6)
end

------------------------------------------------------------------------
-- update
------------------------------------------------------------------------

function Boss:update(dt, game)
    self.t = self.t + dt
    self.stateT = (self.stateT or 0) + dt
    self.flash = math.max(0, self.flash - dt)
    util.updateSpring(self.squash, dt)
    self.shownHp = util.approach(self.shownHp, self.hp, (self.rage and 14 or 9) * dt)
    self:updateHazards(dt, game)

    if self.dyingT then return self:updateDying(dt, game) end

    local p = game.target(self.x, self.y)
    local room = game.room
    if math.abs(p.x - self.x) > 3 and self.state ~= "charging" and self.state ~= "scuttle" then
        self.face = util.sign(p.x - self.x)
    end
    self.timer = self.timer - dt
    local s = self.state
    local speed = self.def.speed * self.speedMul * (self.rage and 1.3 or 1)
    if self.coldT then                 -- Frost Edge
        speed = speed * self.cold
        self.coldT = self.coldT - dt
        if self.coldT <= 0 then self.coldT = nil end
    end

    if s == "intro" then
        -- 0.9s: a growing shadow on the floor. Then it falls from above.
        if self.stateT > 0.9 then
            self.vz = self.vz - 700 * dt
            self.z = self.z + self.vz * dt
            if self.z <= 0 then
                self.z, self.vz = 0, 0
                self.squash.v = self.squash.v + 22
                fx.shake(0.75)
                fx.freeze(0.1)
                fx.ring(self.x, self.y, 50, 0.5, { 1, 0.9, 0.7 })
                fx.dust(self.x, self.y, 18, 60)
                input.rumble(0.8, 0.3)
                assets.play("thud", 0.9, 0.05, 0.6)
                assets.play("land", 0.8, 0.05, 0.5)
                setState(self, "introRoar", 1.1)
                game.onBossLanded(self)
            end
        end
        return
    elseif s == "introRoar" then
        if self.stateT > 0.25 and not self.roared then
            self.roared = true
            assets.play("roar", 0.7, 0.05)
            self.squash.v = self.squash.v - 16
            fx.shake(0.4)
            fx.ring(self.x, self.y - 14, 30, 0.4, self.def.light)
        end
        if self.timer <= 0 then setState(self, "walk", 0.8) end
        return
    end

    -- default: no movement unless a state sets it
    local vx, vy = 0, 0

    if s == "walk" then
        self.squash.target = 0
        if game.allDead() then
            -- won: one last roar, then stand there looking proud
            if not self.gloated then
                self.gloated = true
                assets.play("roar", 0.6, 0.05)
                self.squash.v = self.squash.v - 16
                fx.ring(self.x, self.y - 14, 30, 0.4, self.def.light)
            end
            self.timer = math.max(self.timer, 0.5)   -- no more attacks
            p = self                                  -- nobody to walk to
        else
            self.gloated = false
        end
        local nx, ny = self:aimAt(p)
        if p ~= self and self.bossKind ~= "shaman" then
            -- walk around trees (charging into them is still its own fault)
            local gx, gy = path.next(room, self, p.x, p.y)
            nx, ny = util.norm(gx - self.x, gy - self.y)
        end
        local d = util.dist(self.x, self.y, p.x, p.y)
        if self.bossKind == "shaman" then
            -- keeps its distance, drifting around you
            local want = d < 70 and -1 or (d > 120 and 1 or 0)
            vx = (nx * want - ny * 0.6) * speed
            vy = (ny * want + nx * 0.6) * speed
        elseif self.bossKind == "crab" then
            local side = math.sin(self.t * 1.7) > 0 and 1 or -1
            vx = (nx * 0.6 - ny * side) * speed
            vy = (ny * 0.6 + nx * side) * speed
        else
            vx, vy = nx * speed, ny * speed
        end
        if self.timer <= 0 then start[self:pickAttack()](self, game) end

    elseif s == "recover" then
        self.squash.target = 0
        if self.timer <= 0 then setState(self, "walk", util.rand(0.6, 1.2) * (self.rage and 0.6 or 1)) end

    elseif s == "stunned" then
        self.squash.target = 0.3
        if self.timer <= 0 then setState(self, "walk", 0.5) end

    -- CHARGE: aim (you can still dodge the last moment), then rush.
    elseif s == "chargeWind" then
        if self.timer > 0.25 then self.chargeX, self.chargeY = self:aimAt(p) end
        if self.timer <= 0 then
            setState(self, "charging", 1.4)
            self.squash.target = -0.3
            self.squash.v = self.squash.v - 12
            assets.play("dash", 0.6, 0.05, 0.55)
        end
    elseif s == "charging" then
        local cs = (self.rage and 235 or 200) * self.speedMul
        vx, vy = self.chargeX * cs, self.chargeY * cs
        if math.abs(self.chargeX) > 0.2 then self.face = util.sign(self.chargeX) end
        if love.math.random() < dt * 25 then fx.dust(self.x, self.y, 1, 25) end
        if love.math.random() < dt * 9 then fx.ghost(self.def.tile, self.x, self.y, 2 * self.face, 2) end
        if self.timer <= 0 then setState(self, "recover", 0.5) end

    -- SLAM: leap to where you are, land with a shockwave.
    elseif s == "slamWind" then
        if self.timer <= 0 then
            self.fromX, self.fromY = self.x, self.y
            self.toX, self.toY = clampToFloor(p.x, p.y, self.hw, self.hh)
            setState(self, "slamAir", self.rage and 0.6 or 0.75)
            self.airTime = self.timer
            self.squash.target = -0.4
            self.squash.v = self.squash.v - 15
            assets.play("dash", 0.5, 0.05, 0.5)
        end
    elseif s == "slamAir" then
        local t = 1 - math.max(0, self.timer) / self.airTime
        self.x = util.lerp(self.fromX, self.toX, util.ease.outQuad(t))
        self.y = util.lerp(self.fromY, self.toY, util.ease.outQuad(t))
        self.z = math.sin(t * math.pi) * 70
        if self.timer <= 0 then
            self.z = 0
            unstick(self, room)
            self.squash.target = 0
            self.squash.v = self.squash.v + 20
            fx.shake(0.6)
            fx.freeze(0.07)
            fx.dust(self.x, self.y, 14, 55)
            input.rumble(0.7, 0.25)
            assets.play("thud", 0.9, 0.05, 0.55)
            assets.play("land", 0.7, 0.05, 0.5)
            table.insert(self.hazards, { x = self.x, y = self.y, r = 6, speed = 115, max = 150 })
            self.slams = self.slams - 1
            if self.slams > 0 then
                setState(self, "slamWind", 0.35)
                self.squash.target = 0.8
            else
                setState(self, "recover", self:wind(0.9))
            end
        end

    -- VOLLEY: a fan of orbs aimed at you.
    elseif s == "volleyWind" then
        if self.timer <= 0 then
            local nx, ny = self:aimAt(p)
            local base = math.atan2(ny, nx)
            local count = self.rage and 7 or 5
            local spread = self.rage and 1.2 or 0.9
            local cx, cy = self.x, self.y - 2
            for i = 1, count do
                local a = base + (i - (count + 1) / 2) * spread / (count - 1)
                table.insert(game.shots, shots.new(cx + math.cos(a) * 10, cy + math.sin(a) * 6,
                    math.cos(a), math.sin(a), { speed = 70, accel = 30, color = self.def.shot }))
            end
            assets.play("orb", 0.4, 0.1)
            self.squash.v = self.squash.v - 10
            self.volleys = self.volleys - 1
            if self.volleys > 0 then
                setState(self, "volleyWind", 0.4)
                self.squash.target = 0.4
            else
                setState(self, "recover", 0.7)
            end
        end

    elseif s == "scuttle" then
        local cs = 120 * self.speedMul
        vx, vy = self.chargeX * cs, self.chargeY * cs
        if love.math.random() < dt * 20 then fx.dust(self.x, self.y, 1, 15) end
        if self.timer <= 0 then
            -- end a scuttle by spitting at you
            start.volley(self, game)
            self.timer = 0.25
        end

    -- NOVA: a ring of orbs in every direction.
    elseif s == "novaWind" then
        self.z = util.approach(self.z, 14, 40 * dt)
        -- sparks get sucked in: a "charging up" tell
        if love.math.random() < dt * 40 then
            local a = love.math.random() * math.pi * 2
            fx.particle({ x = self.x + math.cos(a) * 26, y = self.y + math.sin(a) * 16, z = self.z + 14,
                vx = -math.cos(a) * 70, vy = -math.sin(a) * 45, life = 0.35, size = 1,
                color = shots.colors[self.def.shot][2], drag = 0 })
        end
        if self.timer <= 0 then
            local count = self.rage and 14 or 10
            local offset = (self.novas % 2) * math.pi / count
            for i = 1, count do
                local a = i / count * math.pi * 2 + offset
                table.insert(game.shots, shots.new(self.x + math.cos(a) * 8, self.y + math.sin(a) * 5,
                    math.cos(a), math.sin(a), { speed = 55, accel = 20, color = self.def.shot }))
            end
            assets.play("orb", 0.45, 0.1, 0.8)
            fx.ring(self.x, self.y, 24, 0.3, self.def.light)
            self.squash.v = self.squash.v - 12
            self.novas = self.novas - 1
            if self.novas > 0 then
                setState(self, "novaWind", 0.45)
            else
                setState(self, "recover", 0.8)
            end
        end

    elseif s == "summonWind" then
        if self.timer <= 0 then
            for _ = 1, self.rage and 3 or 2 do
                local x, y = room:randomFloor(p.x, p.y, 50, room.endless and 120 or nil)
                local e = Enemy.new(util.choose({ "bat", "slime", "bat" }), x, y)
                e.minion = true
                table.insert(game.enemies, e)
            end
            assets.play("roarShort", 0.5, 0.1, 1.3)
            self.squash.target = 0
            self.squash.v = self.squash.v + 12
            setState(self, "recover", 0.8)
        end

    -- TELEPORT: fade out, pop up somewhere else.
    elseif s == "fadeOut" then
        self.alpha = math.max(0, self.timer / 0.35)
        if self.timer <= 0 then
            self.hidden = true
            self.alpha = 0
            fx.burst(self.x, self.y - 10, { count = 14, speed = 50, up = 40, colors = self.def.colors, gravity = 0, life = 0.5 })
            local x, y = room:randomFloor(p.x, p.y, 90, room.endless and 130 or nil)
            self.x, self.y = clampToFloor(x, y, self.hw, self.hh)
            unstick(self, room)
            setState(self, "fadeIn", 0.4)
        end
    elseif s == "fadeIn" then
        self.alpha = 1 - math.max(0, self.timer / 0.4)
        if self.timer <= 0.2 then self.hidden = false end
        if self.timer <= 0 then
            self.alpha = 1
            fx.ring(self.x, self.y, 20, 0.3, self.def.light)
            if self.rage then start.nova(self, game) else setState(self, "recover", 0.3) end
        end

    elseif s == "roar" then
        -- getting angry: a short pause with a big roar
        self.squash.target = -0.3
        if self.timer <= 0 then setState(self, "walk", 0.3) end
    end

    -- floating bosses bob up and down
    if self.def.floats and s ~= "novaWind" and s ~= "slamAir" then
        self.z = util.approach(self.z, 5 + math.sin(self.t * 2.5) * 2, 30 * dt)
    end

    -- move (slamAir moves itself)
    if s ~= "slamAir" then
        local k = math.exp(-10 * dt)
        self.kx, self.ky = self.kx * k, self.ky * k
        local hitX, hitY = room:move(self, (vx + self.kx) * dt, (vy + self.ky) * dt)
        if (hitX or hitY) and self.state == "charging" then
            -- BONK! ran into a wall: stunned for a moment, rocks fall
            setState(self, "stunned", self.rage and 1.0 or 1.4)
            self.squash.v = self.squash.v + 18
            fx.shake(0.65)
            fx.freeze(0.08)
            input.rumble(0.7, 0.2)
            assets.play("thud", 0.9, 0.05, 0.6)
            for _ = 1, 10 do
                fx.particle({ x = self.x + util.rand(-60, 60), y = self.y + util.rand(-30, 30), z = util.rand(60, 110),
                    vz = 0, gravity = 300, life = 1.2, size = love.math.random(1, 2),
                    color = util.choose({ { 0.5, 0.45, 0.5 }, { 0.35, 0.3, 0.38 } }), stain = true })
            end
        elseif (hitX or hitY) and self.state == "scuttle" then
            if hitX then self.chargeX = -self.chargeX end
            if hitY then self.chargeY = -self.chargeY end
        end
    end

    -- touching it hurts
    for _, q in ipairs(game.players) do
        if not self.hidden and self.z < 10 and util.dist(self.x, self.y, q.x, q.y) < self.hw + 5 then
            q:hurt(self.x, self.y, game)
        end
    end
end

-- Shockwaves: rings on the floor that grow outward. Dash through them!
-- The floor is seen at an angle, so rings are squashed ellipses (0.6).
function Boss:updateHazards(dt, game)
    -- keep our own hold on the list: a Thorn Coat can kill the boss in the
    -- middle of this loop, and dying swaps self.hazards for an empty one
    local list = self.hazards
    for i = #list, 1, -1 do
        local h = list[i]
        h.r = h.r + h.speed * dt
        h.speed = h.speed * math.exp(-0.6 * dt)
        for _, p in ipairs(game.players) do
            local dx, dy = p.x - h.x, (p.y - h.y) / 0.6
            if math.abs(math.sqrt(dx * dx + dy * dy) - h.r) < 5 and not p.dead then
                p:hurt(h.x, h.y, game)
            end
        end
        -- crumbs of stone kicked up along the ring
        if love.math.random() < dt * 30 then
            local a = love.math.random() * math.pi * 2
            fx.particle({ x = h.x + math.cos(a) * h.r, y = h.y + math.sin(a) * h.r * 0.6, z = 1,
                vz = util.rand(20, 50), gravity = 250, life = 0.4, size = 1,
                color = util.choose({ { 0.75, 0.65, 0.55 }, { 0.5, 0.45, 0.45 } }) })
        end
        if h.r > h.max then table.remove(list, i) end
    end
end

------------------------------------------------------------------------
-- getting hit, getting angry, dying
------------------------------------------------------------------------

function Boss:hurt(damage, dirX, dirY, game, soft)
    if not self:canBeHit() then return end
    self.hp = self.hp - damage
    fx.damage(self, self.x, self.y - 36 - self.z, damage)
    game.addHit()
    self.flash = 0.08
    self.kx, self.ky = dirX * 30, dirY * 30       -- bosses barely budge
    self.squash.v = self.squash.v + 5
    local cx, cy = self:center()
    fx.burst(cx + dirX * 6, self.y, { z = 12 + self.z, count = 5, speed = 70, up = 50, colors = self.def.colors, stain = true })
    if not soft then
        fx.freeze(0.035)
        fx.shake(0.1)
        input.rumble(0.25, 0.06)
    end
    assets.play("hit", soft and 0.3 or 0.6, 0.15, 0.85)

    if self.hp <= 0 then
        self.dyingT = 0
        self.hazards = {}
        for _, s in ipairs(game.shots) do s:pop() end
        fx.freeze(0.25)
        fx.shake(0.6)
        assets.play("roar", 0.75, 0, 0.75)
    elseif not self.rage and self.hp <= self.maxHp / 2 then
        self.rage = true
        self.hidden, self.alpha, self.z = false, 1, self.def.floats and self.z or 0
        unstick(self, game.room)
        setState(self, "roar", 1.0)
        assets.play("roar", 0.75, 0, 1.1)
        fx.shake(0.5)
        fx.ring(self.x, self.y, 40, 0.5, { 1, 0.3, 0.3 })
        fx.ring(self.x, self.y, 25, 0.35, { 1, 0.6, 0.4 })
        fx.text(self.x, self.y - 40, "ENRAGED!", { 1, 0.8, 0.7 })
    end
end

local DEATH_TIME = 1.6

function Boss:updateDying(dt, game)
    local before = self.dyingT
    self.dyingT = self.dyingT + dt
    -- small explosions all over the body, faster and faster
    local step = self.dyingT < 1 and 0.14 or 0.08
    if math.floor(self.dyingT / step) ~= math.floor(before / step) then
        local x, y = self.x + util.rand(-10, 10), self.y
        fx.burst(x, y, { z = util.rand(4, 26), count = 8, speed = 60, up = 60, colors = self.def.colors, stain = true })
        fx.ring(x, y, 12, 0.2, { 1, 1, 1 })
        fx.shake(0.15)
        assets.play("hit", 0.4, 0.2, 0.7)
    end
    if self.dyingT >= DEATH_TIME then
        self.dead = true
        fx.burst(self.x, self.y, { z = 14, count = 45, speed = 120, up = 120, colors = self.def.colors, size = 2, stain = true })
        fx.burst(self.x, self.y, { z = 14, count = 15, speed = 90, up = 80, colors = { { 1, 1, 1 }, { 1, 0.9, 0.6 } }, life = 0.5 })
        fx.ring(self.x, self.y, 60, 0.6, { 1, 0.95, 0.8 })
        fx.ring(self.x, self.y, 35, 0.4, self.def.light)
        fx.freeze(0.15)
        fx.shake(0.9)
        input.rumble(1, 0.4)
        assets.play("kill", 0.9, 0, 0.6)
        game:onBossKilled(self)
    end
end

------------------------------------------------------------------------
-- drawing
------------------------------------------------------------------------

-- Warnings painted on the floor (drawn under everyone).
function Boss:drawFloor()
    local blink = math.floor(self.t * 16) % 2 == 0
    if self.state == "intro" then
        -- shadow of something big, falling
        local t = util.clamp(self.stateT / 1.1, 0, 1)
        love.graphics.setColor(0, 0, 0, 0.45 * t)
        love.graphics.ellipse("fill", self.x, self.y, 14 * t, 6 * t)
    elseif self.state == "chargeWind" then
        -- dashed line showing where it's going to run
        local a = 0.25 + (blink and 0.25 or 0)
        love.graphics.setColor(1, 0.25, 0.2, a)
        for i = 1, 16 do
            local d = i * 12 - (self.t * 60) % 12
            local x, y = self.x + self.chargeX * d, self.y + self.chargeY * d
            if x < MIN_X or x > MAX_X or y < MIN_Y or y > MAX_Y then break end
            love.graphics.rectangle("fill", math.floor(x) - 1, math.floor(y) - 1, 3, 3)
        end
    elseif self.state == "slamAir" then
        -- target marker where it will land
        local t = 1 - math.max(0, self.timer) / self.airTime
        local r = 22 * (1 - t) + 8
        love.graphics.setColor(1, 0.3, 0.2, 0.3 + t * 0.4)
        love.graphics.setLineWidth(1)
        love.graphics.ellipse("line", self.toX, self.toY, r, r * 0.6)
        love.graphics.setColor(0, 0, 0, 0.2 + t * 0.3)
        love.graphics.ellipse("fill", self.toX, self.toY, 12 * t, 5 * t)
    end
    -- shockwaves: a thick bright ring with a dark edge
    for _, h in ipairs(self.hazards) do
        local fade = 1 - h.r / h.max
        love.graphics.setLineWidth(3)
        love.graphics.setColor(0.3, 0.15, 0.1, 0.5 * fade)
        love.graphics.ellipse("line", h.x, h.y + 1, h.r, h.r * 0.6)
        love.graphics.setColor(1, 0.75, 0.45, fade)
        love.graphics.ellipse("line", h.x, h.y, h.r, h.r * 0.6)
    end
    love.graphics.setLineWidth(1)
    love.graphics.setColor(1, 1, 1)
end

function Boss:collectDrawables(list)
    table.insert(list, util.drawEntry(self, self.y))
end

function Boss:draw()
    if self.state == "intro" and self.stateT < 0.9 then return end
    local x, y = self.x, self.y
    -- shake in place during wind-ups and while dying
    if self.state:find("Wind") or self.state == "roar" or self.dyingT then
        x = x + love.math.random(-1, 1)
    end
    x, y = math.floor(x + 0.5), math.floor(y + 0.5)

    if self.alpha > 0.3 then assets.shadow(x, y, 11, self.z) end

    local s = self.squash.x * 0.06
    local sx, sy = 2 * (1 + s) * self.face, 2 * (1 - s)
    -- slow breathing so it never looks frozen
    sy = sy * (1 + math.sin(self.t * 3) * 0.025)

    local r, g, b = 1, 1, 1
    if self.rage then
        -- angry: a red pulse
        local p = 0.5 + 0.5 * math.sin(self.t * 8)
        g, b = 0.7 + 0.3 * (1 - p), 0.65 + 0.35 * (1 - p)
    end
    love.graphics.setColor(r, g, b, self.alpha)

    local flash = 0
    if self.flash > 0 then flash = 1 end
    if self.dyingT then flash = math.floor(self.dyingT * 20) % 2 == 0 and 0.9 or 0.2 end
    if self.state:find("Wind") and math.floor(self.t * 12) % 2 == 0 then flash = math.max(flash, 0.35) end
    assets.drawFlash(flash, self.def.tile, x, math.floor(y - self.z + 0.5), 0, sx, sy)

    -- dizzy stars after hitting a wall
    if self.state == "stunned" then
        for i = 0, 2 do
            local a = self.t * 5 + i * math.pi * 2 / 3
            local px = x + math.cos(a) * 10
            local py = y - 36 + math.sin(a) * 3
            love.graphics.setColor(1, 0.95, 0.5)
            love.graphics.rectangle("fill", math.floor(px), math.floor(py) - 1, 1, 3)
            love.graphics.rectangle("fill", math.floor(px) - 1, math.floor(py), 3, 1)
        end
    end
    love.graphics.setColor(1, 1, 1, 1)
end

function Boss:lights(out)
    if self.alpha < 0.3 or (self.state == "intro" and self.stateT < 0.9) then return end
    local c = self.def.light
    local power = 0.45
    if self.state:find("Wind") then power = 0.8 end
    if self.rage then c = { 1, 0.45, 0.35 } end
    table.insert(out, { x = self.x, y = self.y - 16 - self.z, r = 40, color = c, power = power })
end

return Boss
