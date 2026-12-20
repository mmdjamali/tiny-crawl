-- player.lua: the hero. Movement, sword, dash, getting hurt — and all
-- the little animation tricks that make one still sprite feel alive.
local assets = require("src.assets")
local util = require("src.util")
local fx = require("src.fx")
local input = require("src.input")
local arrows = require("src.arrows")
local shots = require("src.shots")
local powers = require("src.powers")
local items = require("src.items")

local T = assets.T
local Player = {}
Player.__index = Player

-- Tuning values. Change these and feel the difference!
local SPEED = 82
local ACCEL = 900
local FRICTION = 1100
local DASH_SPEED = 250
local DASH_TIME = 0.13
local DASH_COOLDOWN = 0.6     -- keep it above DASH_TIME + DASH_SAFE, or you could dash forever unhurt
local DASH_SAFE = 0.25       -- still unhurt for this long after a dash, so a bad landing can be fixed
local SWING_TIME = 0.2       -- full sword animation
local SWING_COOLDOWN = 0.26
local SWING_REACH = 17
local SWING_ARC = 1.9        -- radians either side of aim direction
local DRAW_TIME = 0.55       -- seconds to fully draw the bow
local QUICK_SHOT_WAIT = 0.4  -- rest after a quick tap shot...
local FULL_SHOT_WAIT = 0.12  -- ...and after a full draw, so drawing pays off
local START_ARROWS = 12

-- sprite: which hero tile to draw (player 2 is a different knight).
-- ctl: the controller to read (see input.lua); hud: this player's HUD.
function Player.new(x, y, sprite, ctl, hud)
    local self = setmetatable({}, Player)
    self.sprite = sprite or T.hero
    self.ctl = ctl or input
    self.hud = hud
    self.x, self.y = x, y          -- position of the FEET
    self.vx, self.vy = 0, 0
    self.hw, self.hh = 4, 3        -- small collision box around the feet
    self.aimX, self.aimY = 0, -1   -- direction we face/attack
    self.face = 1                  -- 1 = right, -1 = left
    self.faceScale = 1             -- animates toward `face` for a "turn" effect
    self.maxHp, self.hp = 5, 5
    self.invuln = 0
    self.flash = 0
    self.squash = util.spring(0, 420, 15)
    self.walkT = 0                 -- drives the waddle
    self.lastStep = 0
    self.idleT = 0
    self.attackT = math.huge       -- time since the swing started
    self.attackCD = 0
    self.swingDir = 1              -- alternates every swing
    self.dashT = 0
    self.dashCD = 0
    self.ghostTimer = 0
    self.dead = false
    self.deathT = 0
    -- weapons
    self.weapon = "sword"          -- "sword" or "bow"
    self.arrows = START_ARROWS
    self.charge = nil              -- nil = not drawing; 0..1 while drawing
    self.bowKick = util.spring(0, 600, 18)   -- recoil after a shot
    return self
end

function Player:center() return self.x, self.y - 6 end

function Player:isDashing() return self.dashT > 0 end

function Player:update(dt, game)
    self.nearChest = not self.dead and items.chestNear(game, self) or nil
    if self.dead then
        self.deathT = self.deathT + dt
        util.updateSpring(self.squash, dt)
        return
    end

    if self.hp >= self.maxHp / 2 then self.lastChance = false end     -- healed up: it works again
    self.invuln = math.max(0, self.invuln - dt)
    self.flash = math.max(0, self.flash - dt)
    self.attackCD = math.max(0, self.attackCD - dt)
    self.dashCD = math.max(0, self.dashCD - dt)
    self.attackT = self.attackT + dt
    util.updateSpring(self.squash, dt)
    util.updateSpring(self.bowKick, dt)

    local ctl = self.ctl
    local mx, my = ctl.move()
    -- AIM: mouse / right stick if in use, otherwise the walk direction
    local cx, cy = self:center()
    local ax, ay = ctl.aim(game.OX + cx, game.OY + cy)
    self.freeAim = ax ~= nil
    if ax then
        self.aimX, self.aimY = util.norm(ax, ay)
        if math.abs(self.aimX) > 0.15 then self.face = util.sign(self.aimX) end
    elseif mx ~= 0 or my ~= 0 then
        self.aimX, self.aimY = util.norm(mx, my)
        if math.abs(mx) > 0.2 then self.face = util.sign(mx) end
    end
    self.faceScale = util.damp(self.faceScale, self.face, 30, dt)

    -- DASH ----------------------------------------------------------
    if self.dashCD == 0 and ctl.consume("dash") then
        local dx, dy = mx, my
        if dx == 0 and dy == 0 then dx, dy = self.aimX, self.aimY end
        dx, dy = util.norm(dx, dy)
        self.dashT = DASH_TIME
        self.dashCD = DASH_COOLDOWN
        self.vx, self.vy = dx * DASH_SPEED, dy * DASH_SPEED
        self:cancelDraw()                       -- dashing cancels the bow
        self.squash.v = self.squash.v - 8       -- stretch thin
        fx.dust(self.x, self.y, 5, 30)
        assets.play("dash", 0.6, 0.15)
        game.power("onDash", self)
    end

    if self.dashT > 0 then
        self.dashT = self.dashT - dt
        self.ghostTimer = self.ghostTimer - dt
        if self.ghostTimer <= 0 then
            self.ghostTimer = 0.025
            fx.ghost(self.sprite, self.x, self.y, self.faceScale, 1)
        end
        if self.dashT <= 0 then
            self.vx, self.vy = self.vx * 0.35, self.vy * 0.35
            self.invuln = math.max(self.invuln, DASH_SAFE)
            self.squash.v = self.squash.v + 5   -- squash on stop
        end
    else
        -- ACCELERATION: approach the target speed instead of snapping to it
        local slow = 1
        if self.attackT < SWING_TIME then slow = 0.45 end   -- slower while swinging
        if self.charge then slow = 0.5 end                    -- and while drawing the bow
        slow = slow * game.room:speedAt(self.x, self.y)       -- and in mud
        local top = SPEED * slow * powers.speed(game.has("boots"))
        local tx, ty = mx * top, my * top
        local rate = (mx ~= 0 or my ~= 0) and ACCEL or FRICTION
        rate = rate * game.room:gripAt(self.x, self.y)        -- ice: slow to start, slow to stop
        self.vx = util.approach(self.vx, tx, rate * dt)
        self.vy = util.approach(self.vy, ty, rate * dt)
    end

    game.room:move(self, self.vx * dt, self.vy * dt)

    -- WALK ANIMATION --------------------------------------------------
    local speed = util.len(self.vx, self.vy)
    if speed > 10 and not self:isDashing() then
        self.walkT = self.walkT + dt * (speed / SPEED) * 13
        local step = math.floor(self.walkT / math.pi)
        if step ~= self.lastStep then   -- each half-wave = a foot touches down
            self.lastStep = step
            fx.dust(self.x - self.face * 2, self.y, 1, 8)
            assets.play("step", 0.12, 0.2)
        end
    else
        -- settle the waddle back to standing smoothly
        self.walkT = util.damp(self.walkT, math.floor(self.walkT / math.pi + 0.5) * math.pi, 20, dt)
    end
    self.idleT = self.idleT + dt

    -- SWAP WEAPON ------------------------------------------------------
    if ctl.consume("swap") then
        self.weapon = self.weapon == "sword" and "bow" or "sword"
        self:cancelDraw()
        self.squash.v = self.squash.v - 4
        assets.play("dash", 0.4, 0.1)
        fx.text(self.x, self.y - 22, self.weapon == "sword" and "SWORD" or "BOW", { 0.9, 0.9, 1 })
        self.hud:onSwap()
    end

    if self.weapon == "bow" then
        self:updateBow(dt, game)
        return
    end

    -- ATTACK ------------------------------------------------------------
    if self.attackCD == 0 and ctl.consume("attack") then
        self.attackT = 0
        self.attackCD = SWING_COOLDOWN
        self.swingDir = -self.swingDir
        self.swingAngle = math.atan2(self.aimY, self.aimX)
        self.hitList = {}
        -- a small lunge forward sells the weight of the swing
        self.vx = self.vx + self.aimX * 70
        self.vy = self.vy + self.aimY * 70
        self.squash.v = self.squash.v + 4
        assets.play("swing", 0.55, 0.15)
        game.power("onSwing", self)
    end
    if self.attackT > 0.02 and self.attackT < 0.13 then
        self:checkHits(game)
    end
end

-- Stop drawing the bow without shooting (and silence the creak).
function Player:cancelDraw()
    self.charge = nil
    if type(self.creak) == "userdata" then self.creak:stop() end
    self.creak = nil
end

-- BOW: hold attack to draw, release to fire.
function Player:updateBow(dt, game)
    if not self.charge then
        if self.attackCD == 0 and self.ctl.consume("attack") then
            if self.arrows > 0 then
                self.charge = 0
                self.fullFlashDone = false
                self.creak = nil
            else
                -- empty quiver: shake the bow and say so
                self.bowKick.v = self.bowKick.v + 15
                fx.text(self.x, self.y - 22, "NO ARROWS", { 1, 0.5, 0.5 })
                assets.play("select", 0.3, 0)
                self.attackCD = 0.3
            end
        end
        return
    end

    self.charge = math.min(1, self.charge + dt / DRAW_TIME)
    -- the bow creaks only if you're really drawing (not on quick taps)
    if not self.creak and self.charge > 0.18 then
        self.creak = assets.play("bowdraw", 0.45, 0.04) or true
    end
    if self.charge >= 1 and not self.fullFlashDone then
        -- FULL DRAW: a ping of light tells you it's ready
        self.fullFlashDone = true
        local cx, cy = self:center()
        fx.ring(cx + self.aimX * 6, cy + self.aimY * 6, 10, 0.25, { 1, 0.95, 0.6 })
        fx.burst(cx + self.aimX * 6, self.y, { z = 6, count = 5, speed = 25, up = 25, life = 0.3,
            colors = { { 1, 1, 0.7 } }, size = 1 })
        assets.play("bowready", 0.5, 0.03)
    end

    if not self.ctl.isDown("attack") then
        -- RELEASE
        local power = self.charge
        self.charge = nil
        if type(self.creak) == "userdata" then self.creak:stop() end
        self.creak = nil
        self.attackCD = util.lerp(QUICK_SHOT_WAIT, FULL_SHOT_WAIT, power)
        self.arrows = self.arrows - 1
        local cx = self.x + self.aimX * 6
        local cy = self.y + self.aimY * 6
        table.insert(game.arrows, arrows.new(cx, cy, self.aimX, self.aimY, power))
        game.power("onShoot", self, power)
        -- recoil: the bow snaps back, the hero gets pushed a little
        self.bowKick.v = self.bowKick.v - 40
        self.vx = self.vx - self.aimX * 40 * (0.5 + power)
        self.vy = self.vy - self.aimY * 40 * (0.5 + power)
        self.squash.v = self.squash.v + 3
        fx.shake(0.08 + power * 0.12)
        -- quick shots: a small "thwip" that gets fuller the longer you drew.
        -- full draw: its own big layered sound.
        if power >= 1 then
            assets.play("bowpower", 0.6, 0.04)
        else
            assets.play("bowshoot", 0.3 + 0.3 * power, 0.05, 0.85 + 0.25 * power)
        end
        self.hud:onArrows()
    end
end

-- Current sword angle. Uses an ease so the swing starts fast and settles.
function Player:swordAngle()
    local t = util.clamp(self.attackT / (SWING_TIME * 0.6), 0, 1)
    local e = util.ease.outCubic(t)
    local from = self.swingAngle - SWING_ARC * self.swingDir
    local to = self.swingAngle + SWING_ARC * self.swingDir
    return util.lerp(from, to, e), from
end

function Player:checkHits(game)
    local cx, cy = self:center()
    local function inArc(tx, ty, radius)
        local d = util.dist(cx, cy, tx, ty)
        if d > SWING_REACH + radius then return false end
        local a = math.atan2(ty - cy, tx - cx)
        return d < 6 or math.abs(util.angleDiff(self.swingAngle, a)) < 1.7
    end
    for _, e in ipairs(game.enemies) do
        if not self.hitList[e] and e:canBeHit() then
            local ex, ey = e:center()
            if inArc(ex, ey, e.hw + 2) then
                self.hitList[e] = true
                local kx, ky = util.norm(ex - cx, ey - cy)
                e:hurt((1 + 0.5 * game.has("blade")) * game.streakDamage(), kx, ky, game)
                game.power("onHit", e)
            end
        end
    end
    if game.shots then shots.slash(game.shots, inArc) end
    for _, p in ipairs(game.room.props) do
        if not self.hitList[p] and inArc(p.x, p.y - 6, 6) then
            self.hitList[p] = true
            if game.room:hitProp(p) then game:onPropBroken(p) end
        end
    end
end

-- LAST CHANCE: damage that would kill you from 2 health or more leaves you at
-- 1 instead. Until you're back at half health it won't save you again, but
-- monsters drop more potions (see game:onEnemyKilled).
function Player:loseHealth(n)
    if n >= self.hp and self.hp >= 2 and not self.lastChance then
        self.hp, self.lastChance = 1, true
        fx.text(self.x, self.y - 34, "LAST CHANCE!", { 1, 0.9, 0.4 })
        fx.ring(self.x, self.y, 30, 0.5, { 1, 0.9, 0.4 })
    else
        self.hp = math.max(0, self.hp - n)
    end
end

function Player:hurt(fromX, fromY, game)
    if self.invuln > 0 or (self.star or 0) > 0 or self:isDashing() or self.dead then return end
    if powers.block(game, self) then return end
    self:loseHealth(game.hitDamage())
    self.invuln = 1.0
    self.flash = 0.12
    local kx, ky = util.norm(self.x - fromX, self.y - fromY)
    self.vx, self.vy = kx * 200, ky * 200
    self.squash.v = self.squash.v + 9
    fx.freeze(0.09)
    fx.shake(0.55)
    self.ctl.rumble(0.8, 0.25)
    fx.burst(self.x, self.y - 6, { count = 10, speed = 50, colors = { { 0.85, 0.15, 0.2 }, { 0.6, 0.1, 0.15 } }, stain = true })
    assets.play("hurt", 0.8)
    self.hud:onHurt()
    game.power("onHurt", self)
    if self.hp <= 0 and not powers.revive(game, self) then
        self.dead = true
        self.vx, self.vy = 0, 0
        fx.freeze(0.25)
        fx.shake(0.8)
        fx.ring(self.x, self.y, 30, 0.5, { 1, 0.3, 0.3 })
    end
end

-- The ground fell away under you (hex island): back on your feet at (x, y).
function Player:fallInto(x, y, damage, game)
    self.x, self.y = x, y
    self:loseHealth(damage)
    self.vx, self.vy, self.dashT = 0, 0, 0
    self.invuln, self.flash = 1.5, 0.12
    self:cancelDraw()
    self.squash.v = self.squash.v + 14
    fx.shake(0.6)
    fx.text(x, y - 24, "-" .. damage, { 1, 0.4, 0.4 })
    fx.ring(x, y, 24, 0.4, { 1, 0.5, 0.4 })
    fx.dust(x, y, 8, 35)
    self.ctl.rumble(0.8, 0.3)
    assets.play("hurt", 0.8)
    self.hud:onHurt()
    if self.hp <= 0 and not powers.revive(game, self) then self.dead = true end
end

function Player:heal(amount)
    if self.hp >= self.maxHp then return false end
    self.hp = math.min(self.maxHp, self.hp + amount)
    self.squash.v = self.squash.v - 5
    return true
end

function Player:collectDrawables(list)
    table.insert(list, util.drawEntry(self, self.y))
end

function Player:draw()
    local x, y = math.floor(self.x + 0.5), math.floor(self.y + 0.5)

    if self.dead then
        -- tip over sideways and fade to grey
        local t = util.ease.outBack(math.min(1, self.deathT * 2.5))
        assets.shadow(x, y, 6)
        love.graphics.setColor(1, 1 - t * 0.4, 1 - t * 0.4)
        assets.draw(self.sprite, x, y, t * math.pi / 2 * self.face, self.face, 1)
        love.graphics.setColor(1, 1, 1)
        return
    end

    -- Blink while invulnerable (skip drawing every other few frames).
    if self.invuln > 0 and self.flash <= 0 and math.floor(self.invuln * 20) % 2 == 0 then
        assets.shadow(x, y, 5)
        return
    end

    local swinging = self.attackT < SWING_TIME
    -- WADDLE: tilt left/right and hop a little as the legs move
    local wave = math.sin(self.walkT)
    local tilt = wave * 0.14
    local hop = math.abs(wave) * 2
    -- BREATHING: tiny vertical stretch when standing still
    local breathe = math.sin(self.idleT * 3) * 0.035
    local s = self.squash.x * 0.06
    local sx = (1 + s) * self.faceScale
    local sy = 1 - s + breathe

    assets.shadow(x, y, 5)

    -- Sword behind the body when aiming up, in front otherwise.
    local swordBehind = self.aimY < -0.3
    if swinging and swordBehind then self:drawSword() end
    if self.weapon == "bow" and swordBehind then self:drawBow() end

    local flash = self.flash > 0 and 1 or 0
    assets.drawFlash(flash, self.sprite, x, math.floor(y - hop + 0.5), tilt, sx, sy)

    if swinging and not swordBehind then self:drawSword() end
    if self.weapon == "bow" and not swordBehind then self:drawBow() end

    -- aim indicator: three dots that show where the next swing goes
    if self.freeAim and not swinging and not self.charge then
        local cx, cy = self:center()
        local c = fx.tone(self.x, self.y, { 1, 1, 1 })
        love.graphics.setColor(c[1], c[2], c[3], 0.5)
        for i = 0, 2 do
            local d = 11 + i * 3
            love.graphics.rectangle("fill", math.floor(cx + self.aimX * d), math.floor(cy + self.aimY * d), 1, 1)
        end
        love.graphics.setColor(1, 1, 1, 1)
    end
end

function Player:drawSword()
    local cx, cy = self:center()
    local angle, from = self:swordAngle()
    local t = self.attackT / SWING_TIME

    -- Slash trail: a fan of triangles between the start and current angle.
    local alpha = (1 - t) * 0.9
    if alpha > 0 then
        local steps = 8
        local verts = {}
        for i = 0, steps do
            local a = util.lerp(from, angle, i / steps)
            -- trail is thin at the old end, thick at the blade
            local inner = SWING_REACH - 2 - (i / steps) * 6
            table.insert(verts, { cx + math.cos(a) * inner, cy + math.sin(a) * inner })
            table.insert(verts, { cx + math.cos(a) * (SWING_REACH + 2), cy + math.sin(a) * (SWING_REACH + 2) })
        end
        local c = fx.tone(self.x, self.y, { 1, 1, 1 })
        love.graphics.setColor(c[1], c[2], c[3], alpha)
        for i = 1, #verts - 2, 2 do
            local a, b, c, d = verts[i], verts[i + 1], verts[i + 2], verts[i + 3]
            love.graphics.polygon("fill", a[1], a[2], b[1], b[2], d[1], d[2], c[1], c[2])
        end
        love.graphics.setColor(1, 1, 1, 1)
    end

    -- The sword sprite points up, so rotate it by +90° to match the angle.
    -- Origin near the hilt so it swings around the hand.
    local hand = 4
    assets.draw(T.sword, cx + math.cos(angle) * hand, cy + math.sin(angle) * hand,
        angle + math.pi / 2, 1, 1, 8, 14)
end

-- The bow is drawn with lines: a curved limb plus a string that pulls
-- back as you draw. It floats on the aim side of the hero.
function Player:drawBow()
    local cx, cy = self:center()
    local angle = math.atan2(self.aimY, self.aimX)
    local ax, ay = math.cos(angle), math.sin(angle)
    local px, py = -ay, ax                       -- perpendicular
    local charge = self.charge or 0
    local kick = self.bowKick.x * 0.06           -- recoil wobble
    local dist = 9 - charge * 1.5 + kick
    local bx, by = cx + ax * dist, cy + ay * dist   -- bow grip

    -- limb: a curve bending forward, a bit more when drawn.
    -- We plot it pixel by pixel: first a dark outline, then the wood,
    -- so it reads clearly on any floor.
    local bend = 2.5 + charge * 1.5
    local pixels = {}
    for i = -10, 10 do
        local t = i / 10
        local fwd = (1 - t * t) * bend
        table.insert(pixels, { math.floor(bx + px * t * 7 + ax * fwd + 0.5), math.floor(by + py * t * 7 + ay * fwd + 0.5), t })
    end
    local tipA, tipB = pixels[1], pixels[#pixels]
    local pull = charge * 5
    local nx, ny = math.floor(bx - ax * pull + 0.5), math.floor(by - ay * pull + 0.5)

    love.graphics.setLineStyle("rough")
    love.graphics.setLineWidth(1)
    -- string first so the wood sits on top of its ends
    love.graphics.setColor(0.95, 0.92, 0.85, 0.9)
    love.graphics.line(tipA[1] + 0.5, tipA[2] + 0.5, nx + 0.5, ny + 0.5, tipB[1] + 0.5, tipB[2] + 0.5)
    love.graphics.setColor(0.12, 0.07, 0.1)
    for _, p in ipairs(pixels) do love.graphics.rectangle("fill", p[1] - 1, p[2] - 1, 3, 3) end
    for _, p in ipairs(pixels) do
        -- lighter wood in the middle, darker at the tips
        if math.abs(p[3]) < 0.5 then love.graphics.setColor(0.78, 0.52, 0.28) else love.graphics.setColor(0.55, 0.34, 0.18) end
        love.graphics.rectangle("fill", p[1], p[2], 1, 1)
    end
    -- leather grip
    love.graphics.setColor(0.35, 0.2, 0.25)
    love.graphics.rectangle("fill", pixels[11][1], pixels[11][2], 1, 1)

    -- the nocked arrow while drawing; it shakes a little at full power
    if self.charge then
        local jitter = charge >= 1 and math.sin(self.idleT * 60) * 0.4 or 0
        local tipD = 10 - pull
        arrows.drawShape(nx + ax * (tipD + 1) + px * jitter, ny + ay * (tipD + 1) + py * jitter, angle, 1, charge >= 1)
        -- draw-meter: a tiny bar just below the health bar
        local w = 10
        love.graphics.setColor(0, 0, 0, 0.6)
        love.graphics.rectangle("fill", math.floor(self.x - w / 2) - 1, math.floor(self.y + 8), w + 2, 3)
        if charge >= 1 then love.graphics.setColor(1, 0.95, 0.5) else love.graphics.setColor(0.8, 0.8, 0.85) end
        love.graphics.rectangle("fill", math.floor(self.x - w / 2), math.floor(self.y + 9), math.floor(w * charge + 0.5), 1)
    end
    love.graphics.setColor(1, 1, 1)
end

function Player:light()
    local cx, cy = self:center()
    return { x = cx, y = cy, r = 70, color = { 1, 0.9, 0.75 }, power = 0.8 }
end

return Player
