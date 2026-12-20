-- game.lua: ties everything together — the current room, the hero,
-- monsters, items, the screens (title / playing / dead) and drawing.
local assets = require("src.assets")
local util = require("src.util")
local fx = require("src.fx")
local input = require("src.input")
local Room = require("src.room")
local Player = require("src.player")
local Enemy = require("src.enemies")
local items = require("src.items")
local arrows = require("src.arrows")
local Hud = require("src.hud")
local touch = require("src.touch")
local Boss = require("src.boss")
local shots = require("src.shots")
local crt = require("src.crt")
local powers = require("src.powers")
local roulette = require("src.roulette")
local powermenu = require("src.powermenu")
local endless = require("src.endless")
local Island = require("src.island")

local game = {}

game.W, game.H = 320, 180                  -- virtual resolution
game.OX, game.OY = 16, 18                  -- where the room is drawn on screen (the camera moves it)
game.mode = "forest"                       -- or "endless" or "island"
local IRIS_TIME = 0.45
local BOSS_EVERY = 5                       -- a boss guards every 5th floor
local BANNER_TIME = 2.6

function game.isBossFloor(depth) return depth % BOSS_EVERY == 0 end

function game.load()
    game.lightCanvas = love.graphics.newCanvas(game.W, game.H)
    game.state = "title"
    game.time = 0
    endless.load()
    game.newRun()
    game.room.props = {}   -- keep the title screen clean
end

function game.newRun()
    fx.reset()
    input.buffer = {}
    game.depth = 1
    game.gold = 0
    game.powers = powers.new()
    game.streak = { n = 0, t = 0, best = 0, pop = util.spring(0, 420, 13), heat = 0, blue = 0, flare = 0 }
    game.chestCost = 12
    game.chestQueue, game.roulette = {}, nil
    game.deathPlayed = false
    game.hud = Hud.new()
    game.endless = game.mode ~= "forest" and endless.new(game.mode == "island") or nil   -- both use the clock
    game.player = Player.new(Room.DOOR_X * 16 + 8, (Room.H - 2) * 16 + 10, assets.T.hero, input, game.hud)
    game.players = { game.player }
    if input.p2 and not game.endless then game.addPlayer2() end   -- player 2 stays in after a restart
    game.enterRoom()
end

------------------------------------------------------------------------
-- TWO PLAYERS: player 2 joins by pressing START on a second gamepad
-- (any gamepad, if player 1 is on keyboard/mouse). Same screen, shared
-- gold; each has their own health, weapon and arrows.
------------------------------------------------------------------------
function game.addPlayer2()
    local p1 = game.player
    local p2 = Player.new(p1.x + 12, p1.y, assets.T.hero2, input.p2, Hud.new())
    p2.maxHp = p2.maxHp + game.has("heart")
    p2.hp = p2.maxHp
    game.players[2] = p2
    return p2
end

function game.tryJoin(js, button)
    if button ~= "start" or input.p2 or game.endless or game.state ~= "play" then return false end
    if input.device == "pad" and input.lastPad == js then return false end   -- that's player 1's pad
    input.p2, input.p2pad = input.padController(js), js
    local p2 = game.addPlayer2()
    fx.text(p2.x, p2.y - 22, "PLAYER 2", { 0.6, 0.85, 1 })
    fx.ring(p2.x, p2.y, 20, 0.4, { 0.6, 0.85, 1 })
    assets.play("select", 0.6)
    return true
end

function game.removePlayer2()
    input.p2, input.p2pad = nil, nil
    game.players[2] = nil
end

------------------------------------------------------------------------
-- POWERS and CHESTS (the powers themselves are in powers.lua)
------------------------------------------------------------------------
function game.has(id) return game.powers.n[id] or 0 end
function game.power(hook, ...) powers.call(game, hook, ...) end

-- HIT STREAK: every hit adds one, from your weapons and your powers. Go too
-- long without hitting anything and it's gone. The clock never waits: it
-- runs between fights and during chest spins too (only menus stop it).
game.STREAK_TIME = 1
game.STREAK_LEVELS = { 25, 75, 150 }     -- on fire, blazing, inferno
function game.streakLevel()
    local level = 0
    for i, n in ipairs(game.STREAK_LEVELS) do
        if game.streak.n >= n then level = i end
    end
    return level
end
function game.addHit()
    local s = game.streak
    local before = game.streakLevel()
    s.n, s.t = s.n + 1, game.STREAK_TIME
    s.best = math.max(s.best, s.n)
    s.pop.v = math.min(60, s.pop.v + 25)
    if game.streakLevel() > before or s.n % 250 == 0 then
        assets.play("bowpower", 0.5, 0, 0.8)
        fx.shake(0.3)
        s.pop.v = 75
        s.flare = 1          -- the fire jumps up
    end
end
function game.updateStreak(dt)
    local s = game.streak
    util.updateSpring(s.pop, dt)
    s.t = s.t - dt
    if s.t <= 0 then s.n = 0 end
    -- the fire follows the streak smoothly: it grows with every hit, turns
    -- blue at the last level, and burns out when you lose it
    local first, last = game.STREAK_LEVELS[1], game.STREAK_LEVELS[3]
    local want = s.n >= first and math.min(1, 0.4 + (s.n - first) / (last - first) * 0.6) or 0
    s.heat = util.damp(s.heat, want, 4, dt)
    s.blue = util.damp(s.blue, s.n >= last and 1 or 0, 3, dt)
    s.flare = math.max(0, s.flare - dt * 2)
end

function game.dropCoin(x, y) table.insert(game.pickups, items.pickup("coin", x, y)) end

-- Each chest you buy makes the next one cost half as much again.
function game.payChest(chest)
    game.gold = game.gold - chest.cost
    chest.cost, chest.paid = nil, true
    game.chestCost = math.floor(game.chestCost * (game.endless and endless.CHEST_GROW or 1.5))
    for _, c in ipairs(game.chests) do if c.cost then c.cost = game.chestCost end end
    game.hud:onGold()
    assets.play("coins", 0.6)
end

-- Chests wait in line, so two opening at once can't lose a prize.
function game.openChest(chest) table.insert(game.chestQueue, { min = chest.min }) end

-- The living player closest to (x, y); monsters chase this one.
-- Falls back to player 1 so callers always get someone.
function game.target(x, y)
    local best, bestD = nil, math.huge
    for _, p in ipairs(game.players) do
        local d = util.dist(x, y, p.x, p.y)
        if not p.dead and d < bestD then best, bestD = p, d end
    end
    return best or game.player
end

function game.allDead()
    for _, p in ipairs(game.players) do
        if not p.dead then return false end
    end
    return true
end

-- Which monsters can appear on each floor. Deeper = more and nastier.
function game.pickEnemy(depth)
    local pool = { "slime", "slime", "bat" }
    if depth >= 2 then table.insert(pool, "spider") end
    if depth >= 3 then table.insert(pool, "bat") end
    if depth >= 4 then table.insert(pool, "ghost") end
    if depth >= 5 then table.insert(pool, "spider") end
    return util.choose(pool)
end

function game.enterRoom()
    fx.reset()
    game.room = game.mode == "island" and Island.new() or Room.new(game.depth, { boss = not game.endless and game.isBossFloor(game.depth),
        endless = game.endless and { endless.W, endless.H } })
    game.room.nextIsBoss = game.isBossFloor(game.depth + 1)
    game.boss = nil
    game.banner = nil
    game.shots = {}
    game.enemies = {}
    game.pickups = {}
    game.chests = {}
    game.arrows = {}
    game.cleared = false
    game.clearTimer = 0
    game.spawnTimer = 0.5        -- short calm before monsters appear
    game.spawned = false
    powers.enterRoom(game)
    if not game.endless and game.depth >= 2 and not game.room.boss and love.math.random() < 0.7 then
        game.room:scatter(1, function(cx, cy)
            table.insert(game.chests, items.chest(cx * 16 + 8, cy * 16 + 13, { cost = game.chestCost }))
        end)
    end
    for i, p in ipairs(game.players) do
        p.x, p.y = Room.DOOR_X * 16 + 8 + (#game.players > 1 and (i * 2 - 3) * 10 or 0), (Room.H - 2) * 16 + 10
        p.vx, p.vy = 0, -40
        p.aimX, p.aimY = 0, -1
        if p.dead then
            -- a fallen partner gets back up in the next room
            p.dead, p.deathT, p.hp, p.invuln = false, 0, 2, 1
        end
    end
    if game.endless then
        local p = game.player
        p.x, p.y = game.room.W * 8, game.room.H * 8
        p.vy = 0
        game.spawned = true
        table.insert(game.chests, items.chest(p.x, p.y - 26))     -- a free one to start with
    end
    game.updateCamera()
end

-- THE CAMERA. A clearing fits on the screen, so there it never moves. On the
-- big map it glides after the hero and stops at the edge of the forest.
-- Call it without dt to jump straight there.
function game.updateCamera(dt)
    if not game.endless then
        game.OX, game.OY = 16, 18
    else
        local p, room = game.player, game.room
        local x = util.clamp(game.W / 2 - p.x, game.W - room.W * 16 - 16, 16)
        local y = util.clamp(game.H / 2 + 4 - p.y, game.H - room.H * 16 - 2, 18)
        game.camX = dt and util.damp(game.camX, x, 9, dt) or x
        game.camY = dt and util.damp(game.camY, y, 9, dt) or y
        game.OX, game.OY = math.floor(game.camX + 0.5), math.floor(game.camY + 0.5)
    end
    game.room.view.x, game.room.view.y = -game.OX, -game.OY
end
-- How much health one hit takes from a hero.
function game.hitDamage() return game.endless and endless.hitDamage(game.endless.t) or 1 end
function game.visible(x, y) return game.room:inView(x, y) end

function game.spawnEnemies()
    game.spawned = true
    if game.room.boss then return game.spawnBoss() end
    local count = math.min(2 + game.depth, 14)
    for i = 1, count do
        local x, y = game.room:randomFloor(game.player.x, game.player.y, 70)
        local e = Enemy.new(game.pickEnemy(game.depth), x, y, game.depth)
        e.spawnT = -i * 0.08     -- stagger them so they pop in one by one
        table.insert(game.enemies, e)
    end
end

-- The boss drops in at the middle of the room.
function game.spawnBoss()
    local kind, loop = Boss.forDepth(game.depth)
    game.boss = Boss.new(kind, Room.W * 8, 4 * 16 + 12, loop, game.room)
    if #game.players > 1 then   -- two heroes hit twice as often
        local b = game.boss
        b.maxHp = math.floor(b.maxHp * 1.5)
        b.hp, b.shownHp = b.maxHp, b.maxHp
    end
    table.insert(game.enemies, game.boss)
end

-- Called when the boss hits the floor: show its name.
function game.onBossLanded(boss)
    game.banner = { t = 0, name = boss.def.name, title = boss.def.title }
    boss.barT = 0
end

function game:onBossKilled(b)
    -- its minions vanish with it
    for _, e in ipairs(game.enemies) do
        if e.minion and not e.dead and not e.dyingT then
            e.quiet = true   -- no "990" over each of them
            e:hurt(99, 0, -1, game)
        end
    end
    local loot = 18 + love.math.random(0, 6)
    for _ = 1, loot do
        local c = items.pickup("coin", b.x, b.y - 4)
        c.vx, c.vy, c.vz = c.vx * 1.6, c.vy * 1.6, c.vz * 1.3
        table.insert(game.pickups, c)
    end
    for _ = 1, 2 do table.insert(game.pickups, items.pickup("potion", b.x, b.y - 4)) end
    for _ = 1, 6 do table.insert(game.arrows, arrows.loose(b.x, b.y - 6)) end
    if game.endless then
        game.endless.kills = game.endless.kills + 1
        table.insert(game.chests, items.chest(b.x, b.y, { min = 2 }))
    end
    game.banner = { t = 0, name = "VICTORY", title = b.def.name .. " is defeated", win = true }
end

-- Gently push overlapping monsters apart so they don't stack up.
function game.separateEnemies(dt)
    local list = game.enemies
    for i = 1, #list do
        for j = i + 1, #list do
            local a, b = list[i], list[j]
            local dx, dy = b.x - a.x, b.y - a.y
            local d = util.len(dx, dy)
            local minD = a.hw + b.hw + 2
            if d < minD and a:spawned() and b:spawned() then
                local nx, ny = util.norm(dx, dy)
                if d == 0 then nx, ny = 1, 0 end
                local push = (minD - d) * 0.5 * math.min(1, dt * 12)
                -- bosses are heavy: the small ones get shoved, not the boss
                local wa, wb = a.heavy and 0 or 1, b.heavy and 0 or 1
                if a.heavy and b.heavy then wa, wb = 1, 1 end
                game.room:move(a, -nx * push * wa * (2 - wb), -ny * push * wa * (2 - wb))
                game.room:move(b, nx * push * wb * (2 - wa), ny * push * wb * (2 - wa))
            end
        end
    end
end

-- Called by enemies/props so drops happen in one place.
function game:onEnemyKilled(e, x, y)
    if game.endless then game.endless.kills = game.endless.kills + 1 end
    game.power("onKill", e)
    if game.streakLevel() > 0 then game.dropCoin(e.x, e.y - 2) end   -- on fire: a bonus coin
    for _ = 1, e.def.gold + love.math.random(0, 1) do
        table.insert(game.pickups, items.pickup("coin", e.x, e.y - 2))
    end
    local low = false
    for _, p in ipairs(game.players) do low = low or (not p.dead and p.hp <= 2) end
    local potionChance = low and 0.2 or 0.05
    if love.math.random() < potionChance then
        table.insert(game.pickups, items.pickup("potion", e.x, e.y - 2))
    end
end

function game:onPropBroken(p)
    if love.math.random() < 0.35 then
        for _ = 1, love.math.random(1, 2) do table.insert(game.arrows, arrows.loose(p.x, p.y - 4)) end
    end
    if love.math.random() < 0.6 then
        for _ = 1, love.math.random(1, 3) do
            table.insert(game.pickups, items.pickup("coin", p.x, p.y - 4))
        end
    end
    if love.math.random() < 0.1 then
        table.insert(game.pickups, items.pickup("potion", p.x, p.y - 4))
    end
end

-- Is the fight already won? Enemies playing their death animation count as
-- beaten, and a boss takes its minions with it.
function game.fightWon()
    if not game.spawned or game.endless then return false end   -- an endless fight is never won
    if game.boss then return game.boss.dead or game.boss.dyingT ~= nil end
    for _, e in ipairs(game.enemies) do
        if not e.dead and not e.dyingT then return false end
    end
    return true
end

-- CLOSE CALL: you and the last enemy went down together (a Thorn Coat or
-- your bees can do that). You won the fight, so you get back up, barely.
function game.closeCall()
    for _, p in ipairs(game.players) do
        p.dead, p.deathT, p.hp, p.invuln = false, 0, 1, 1.5
        p.hud:onHeal()
        p.squash.v = p.squash.v - 14
        fx.text(p.x, p.y - 24, "CLOSE CALL!", { 1, 0.9, 0.4 })
        fx.ring(p.x, p.y, 40, 0.6, { 1, 0.9, 0.4 })
        fx.burst(p.x, p.y, { count = 24, speed = 70, up = 100, colors = { { 1, 0.9, 0.4 }, { 1, 1, 1 } } })
    end
    fx.shake(0.4)
    assets.music.death:stop()
    game.deathPlayed = false
    assets.play("win2", 0.5, 0)
end

local function removeDead(list)
    for i = #list, 1, -1 do
        if list[i].dead then table.remove(list, i) end
    end
end

-- PAUSE MENU: rows are picked with up/down + attack/start, or tapped.
local function setPaused(on)
    game.state = on and "paused" or "play"
    game.menuSel = 1
    input.buffer = {}   -- drop stale presses so the menu doesn't jump
    assets.play("select", 0.4)
end

local MENU = {
    { label = function() return "RESUME" end, run = function() setPaused(false) end },
    { label = function() return "POWERS" end, run = function() powermenu.open(game) end },
    { label = function() return "TV EFFECT: " .. (crt.enabled and "ON" or "OFF") end, run = crt.toggle },
    { label = function() return "RESTART RUN" end, run = function()
        game.newRun()
        game.state = "play"
        game.iris = { phase = "in", t = 0 }
    end },
    { label = function() return "QUIT TO TITLE" end, run = function()
        game.state = "title"
        game.mode = "forest"
        game.newRun()
        game.room.props = {}
    end },
}
game.menuRects = {}   -- filled by draw; touch.lua taps against it
game.menuSel = 1

-- TITLE MENU: pick a mode.
local function startRun(mode)
    assets.jingle("start", 0.5)
    game.mode = mode
    game.newRun()
    game.state = "play"
    game.iris = { phase = "in", t = 0 }
end
local TITLE_MENU = {
    { label = function()
        return "HEX ISLAND" .. (endless.best.island > 0 and "   BEST " .. endless.clock(endless.best.island) or "")
    end, run = function() startRun("island") end },
    { label = function()
        return "ENDLESS" .. (endless.best.endless > 0 and "   BEST " .. endless.clock(endless.best.endless) or "")
    end, run = function() startRun("endless") end },
    { label = function() return "FOREST RUN" end, run = function() startRun("forest") end },
}
local function currentMenu() return game.state == "title" and TITLE_MENU or MENU end

-- Mouse over a menu row selects it. Returns false if the mouse is in use
-- but not over any row, so a click on empty space does nothing (keys
-- still work: the caller only checks this while the button is held).
local function mouseMenu()
    if input.mode ~= "mouse" then return true end
    for i, r in ipairs(game.menuRects) do
        local mx, my = input.mouseX, input.mouseY
        if mx >= r.x and mx < r.x + r.w and my >= r.y and my < r.y + r.h then
            game.menuSel = i
            return true
        end
    end
    return false
end

function game.menuActivate(i)
    game.menuSel = i
    assets.play("select", 0.5)
    currentMenu()[i].run()
end

function game.update(dt)
    game.time = game.time + dt
    input.update(dt)

    if game.state == "title" then
        game.room:update(dt)
        fx.update(dt)
        local n = #TITLE_MENU
        game.menuSel = util.clamp(game.menuSel, 1, n)
        if input.consume("up") then game.menuSel = (game.menuSel - 2) % n + 1 end
        if input.consume("down") then game.menuSel = game.menuSel % n + 1 end
        local onRow = mouseMenu()
        local a, b = input.consume("start"), input.consume("attack")
        if (a or b) and (onRow or not love.mouse.isDown(1)) then game.menuActivate(game.menuSel) end
        return
    end

    if game.state == "powers" then
        powermenu.update(game)
        return
    end
    if game.state == "play" and input.consume("powers") then
        powermenu.open(game)
        return
    end

    -- pause / unpause (Esc, P, or START on a controller)
    if input.consume("pause") or (input.p2 and input.p2.consume("pause")) then
        if game.state == "play" then
            setPaused(true)
        elseif game.state == "paused" then
            setPaused(false)
        end
    end
    if game.state == "paused" then
        if input.consume("up") then game.menuSel = (game.menuSel - 2) % #MENU + 1 end
        if input.consume("down") then game.menuSel = game.menuSel % #MENU + 1 end
        -- Space/click fire both "start" and "attack": consume both or it toggles twice
        local onRow = mouseMenu()
        local a, b = input.consume("start"), input.consume("attack")
        if (a or b) and (onRow or not love.mouse.isDown(1)) then
            game.menuActivate(game.menuSel)
        end
        return
    end

    game.updateStreak(dt)   -- up here, so chest spins and hit freezes don't stop it

    -- only take the press when you're dead, or the chest screen never gets it
    local restart = game.state == "dead" and input.consume("start")
    if game.state == "dead" and restart then
        assets.play("select", 0.6)
        game.newRun()
        game.state = "play"
        game.iris = { phase = "in", t = 0 }
        return
    end

    -- opening a chest pauses everything else
    if game.state == "play" and #game.chestQueue > 0 then
        for _, p in ipairs(game.players) do p:cancelDraw() end
        game.roulette = roulette.start(game, table.remove(game.chestQueue, 1).min)
        game.state = "chest"
    end
    if game.state == "chest" then
        if roulette.update(game.roulette, dt, game) then
            game.roulette = nil
            game.state = "play"
            -- a moment of safety, since you may have opened it mid-fight
            for _, p in ipairs(game.players) do p.invuln = math.max(p.invuln, 0.6) end
        end
        return
    end

    -- HIT-STOP: freeze gameplay for a few frames after big hits
    if fx.hitstop > 0 then
        fx.hitstop = fx.hitstop - dt
        return
    end

    -- iris (circle) transition between rooms
    if game.iris then
        game.iris.t = game.iris.t + dt
        if game.iris.t >= IRIS_TIME then
            if game.iris.phase == "out" then
                game.depth = game.depth + 1
                game.enterRoom()
                game.iris = { phase = "in", t = 0 }
            else
                game.iris = nil
            end
        end
        if game.iris and game.iris.phase == "out" then
            fx.update(dt)
            return
        end
    end

    for _, p in ipairs(game.players) do p:update(dt, game) end
    game.updateCamera(dt)
    game.room:update(dt, game.players)
    for _, e in ipairs(game.enemies) do e:update(dt, game) end
    powers.update(dt, game)
    game.separateEnemies(dt)
    for _, it in ipairs(game.pickups) do it:update(dt, game) end
    for _, c in ipairs(game.chests) do c:update(dt, game) end
    for _, a in ipairs(game.arrows) do a:update(dt, game) end
    for _, s in ipairs(game.shots) do s:update(dt, game) end
    removeDead(game.enemies)
    removeDead(game.shots)
    if game.boss then
        if game.boss.barT then game.boss.barT = game.boss.barT + dt end
        if game.boss.dead then game.boss.goneT = (game.boss.goneT or 0) + dt end
    end
    if game.banner then
        game.banner.t = game.banner.t + dt
        if game.banner.t > BANNER_TIME then game.banner = nil end
    end
    removeDead(game.pickups)
    removeDead(game.arrows)
    fx.update(dt)
    for _, p in ipairs(game.players) do p.hud:update(dt, game, p) end

    if game.endless then
        endless.update(dt, game)
    elseif not game.spawned then
        game.spawnTimer = game.spawnTimer - dt
        if game.spawnTimer <= 0 then game.spawnEnemies() end
    elseif not game.cleared and #game.enemies == 0 then
        game.cleared = true
        game.clearTimer = 0
        assets.jingle("clear", 0.45)
    end

    if game.cleared then
        game.clearTimer = game.clearTimer + dt
        if game.clearTimer > 0.6 and not game.room.doorOpen then
            game.room:openDoor()
            table.insert(game.chests, items.chest(Room.W * 8, Room.H * 8 + 4,
                { min = game.room.boss and 2 or nil }))
        end
        -- walk through the open door to go deeper (either player can)
        local p
        for _, q in ipairs(game.players) do
            if not q.dead and q.y < 30 and math.abs(q.x - (Room.DOOR_X * 16 + 8)) < 8 then p = q end
        end
        if game.room.doorAnim >= 1 and p and not game.iris then
            game.iris = { phase = "out", t = 0 }
            assets.play("door", 0.4, 0.2)
            -- leaving the room: you automatically gather your arrows
            local n = 0
            for _, a in ipairs(game.arrows) do
                if a.state ~= "flying" then n = n + 1 end
            end
            if n > 0 then
                p.arrows = p.arrows + n
                fx.text(p.x, p.y - 22, "+" .. n .. " ARROWS", { 0.85, 0.75, 0.6 })
            end
        end
    end

    -- only while you're still falling (about a second). Once YOU FELL is on
    -- screen the run is over, or your bees would win every boss fight for you
    if game.state == "play" and game.allDead() and game.fightWon() then game.closeCall() end

    -- game over only when everyone is down
    if game.allDead() and game.state == "play" then
        local t = math.huge
        for _, p in ipairs(game.players) do t = math.min(t, p.deathT) end
        if t > 0.01 and not game.deathPlayed then
            game.deathPlayed = true
            assets.jingle("death", 0.5)
        end
        if t > 1.2 then
            game.state = "dead"
            if game.endless then endless.finish(game) end
        end
    end
end

function game.pause() if game.state == "play" then setPaused(true) end end

function game.onControllerLost(js)
    if js and js == input.p2pad then return game.removePlayer2() end
    if game.state == "play" then setPaused(true) end
end

------------------------------------------------------------------------
-- DRAWING
------------------------------------------------------------------------

-- Lighting: start from a dark "ambient" image, add glowing circles where
-- the lights are, then MULTIPLY the scene by it. Dark areas get darker,
-- lit areas keep their color.
local function drawLighting(lights)
    love.graphics.push("all")
    love.graphics.setCanvas(game.lightCanvas)
    local ambient = game.room.ambient
    love.graphics.clear(ambient[1], ambient[2], ambient[3], 1)
    love.graphics.setBlendMode("add")
    local gw = assets.glow:getWidth()
    for _, l in ipairs(lights) do
        local x, y = game.OX + l.x - l.r, game.OY + l.y - l.r
        if x < game.W and y < game.H and x + l.r * 2 > 0 and y + l.r * 2 > 0 then   -- skip lights off screen
            local s = l.r * 2 / gw
            love.graphics.setColor(l.color[1] * l.power, l.color[2] * l.power, l.color[3] * l.power, 1)
            love.graphics.draw(assets.glow, x, y, 0, s, s)
        end
    end
    love.graphics.pop()

    love.graphics.push("all")
    love.graphics.origin()
    love.graphics.setBlendMode("multiply", "premultiplied")
    love.graphics.draw(game.lightCanvas, 0, 0)
    love.graphics.pop()
end

local function drawWorld()
    local room = game.room
    love.graphics.push()
    -- round the shake so pixels stay on the grid
    love.graphics.translate(game.OX + math.floor(fx.shakeX + 0.5), game.OY + math.floor(fx.shakeY + 0.5))

    room:drawTiles()
    fx.drawFloor()
    powers.drawFloor(game.powers)
    if game.boss and not game.boss.dead then game.boss:drawFloor() end

    -- Y-SORT: things lower on screen are drawn later (in front).
    local list = {}
    room:collectDrawables(list)
    if game.state ~= "title" then
        for _, p in ipairs(game.players) do p:collectDrawables(list) end
    end
    for _, e in ipairs(game.enemies) do if e.isBoss or game.visible(e.x, e.y) then e:collectDrawables(list) end end
    for _, it in ipairs(game.pickups) do if game.visible(it.x, it.y) then it:collectDrawables(list) end end
    for _, c in ipairs(game.chests) do c:collectDrawables(list) end
    for _, a in ipairs(game.arrows) do a:collectDrawables(list) end
    for _, s in ipairs(game.shots) do s:collectDrawables(list) end
    table.sort(list, function(a, b) return a.y < b.y end)
    for _, d in ipairs(list) do d.draw() end

    room:drawFireflies()
    powers.drawTop(game.powers)
    if game.state ~= "title" then
        for _, p in ipairs(game.players) do powers.drawStar(game.powers, p) end
    end
    fx.drawTop()
    love.graphics.pop()

    -- lights
    local lights = room:lights()
    if game.state ~= "title" then
        for i, p in ipairs(game.players) do
            local pl = p:light()
            pl.r = pl.r + love.math.noise(game.time * 3, i) * 6
            table.insert(lights, pl)
        end
    end
    for _, it in ipairs(game.pickups) do
        if it.kind == "potion" then table.insert(lights, { x = it.x, y = it.y - 6, r = 18, color = { 1, 0.3, 0.35 }, power = 0.6 }) end
    end
    for _, e in ipairs(game.enemies) do
        if e.kind == "ghost" and e:spawned() then
            table.insert(lights, { x = e.x, y = e.y - 8 - e.z, r = 26, color = { 0.5, 0.6, 1 }, power = 0.5 })
        end
    end
    arrows.lights(game.arrows, lights)
    shots.lights(game.shots, lights)
    powers.lights(game.powers, lights)
    for _, c in ipairs(game.chests) do
        if c.cost then table.insert(lights, { x = c.x, y = c.y - 6, r = 30, color = { 1, 0.8, 0.3 }, power = 0.5 }) end
    end
    if game.boss and not game.boss.dead then game.boss:lights(lights) end
    drawLighting(lights)

    -- health bars go on after the lighting, so they stay bright in the dark
    if game.state ~= "title" then
        love.graphics.push()
        love.graphics.translate(game.OX + math.floor(fx.shakeX + 0.5), game.OY + math.floor(fx.shakeY + 0.5))
        for _, p in ipairs(game.players) do p.hud:drawHealth(p) end
        for _, p in ipairs(game.players) do
            if p.nearChest and game.state == "play" then
                -- a second player on this computer always has a gamepad
                p.nearChest:drawPrompt(game, p.ctl == input.p2 and "Y" or input.label("use"))
                break
            end
        end
        fx.drawNumbers()
        love.graphics.pop()
    end
end

-- Text with a 1px dark drop shadow.
local function shadowText(str, x, y, font, color)
    love.graphics.setFont(font)
    love.graphics.setColor(0.08, 0.05, 0.1)
    love.graphics.print(str, x + 1, y + 1)
    love.graphics.setColor(color or { 1, 1, 1 })
    love.graphics.print(str, x, y)
    love.graphics.setColor(1, 1, 1)
end

local function centerText(str, y, font, color)
    shadowText(str, math.floor(game.W / 2 - font:getWidth(str) / 2), y, font, color)
end

-- A column of menu buttons; remembers their rects for touch taps.
local function drawMenu(items, y0, w, step)
    game.menuRects = {}
    for i, item in ipairs(items) do
        local y = y0 + (i - 1) * step
        local r = { x = game.W / 2 - w / 2, y = y, w = w, h = step - 3 }
        game.menuRects[i] = r
        local sel = i == game.menuSel and input.device ~= "touch"
        love.graphics.setColor(0.1, 0.07, 0.14, 0.9)
        love.graphics.rectangle("fill", r.x, r.y, r.w, r.h)
        love.graphics.setColor(sel and { 1, 0.9, 0.5 } or { 0.45, 0.4, 0.55 })
        love.graphics.rectangle("line", r.x + 0.5, r.y + 0.5, r.w - 1, r.h - 1)
        centerText(item.label(), y + math.floor((step - 3) / 2) - 4, assets.font, sel and { 1, 0.9, 0.5 } or { 0.8, 0.75, 0.9 })
    end
end

local function drawTitle()
    love.graphics.setColor(0.05, 0.03, 0.08, 0.55)
    love.graphics.rectangle("fill", 0, 0, game.W, game.H)
    -- each letter bobs on its own wave
    local title = "TINY CRAWL"
    local font = assets.bigFont
    local total = font:getWidth(title)
    local x = math.floor(game.W / 2 - total / 2)
    for i = 1, #title do
        local ch = title:sub(i, i)
        local y = 24 + math.floor(math.sin(game.time * 3 + i * 0.5) * 3 + 0.5)
        shadowText(ch, x, y, font, { 1, 0.85, 0.5 })
        x = x + font:getWidth(ch)
    end
    drawMenu(TITLE_MENU, 74, 150, 21)
    local controls
    if input.device == "touch" then
        controls = { "left side: move    right side: attack, dash, swap", "tap ATTACK to auto-aim, drag it to aim yourself" }
    elseif input.device == "pad" then
        controls = { "move L-STICK  aim R-STICK  attack X/RT", "dash A/LT   swap weapon Y" }
    elseif input.mode == "mouse" then
        controls = { "move WASD   aim MOUSE   attack CLICK", "dash R-CLICK   swap weapon WHEEL/Q" }
    else
        controls = { "move WASD   attack J   dash K", "swap weapon Q   (or use the mouse)" }
    end
    centerText(controls[1], 150, assets.font, { 0.6, 0.55, 0.7 })
    centerText(controls[2], 161, assets.font, { 0.6, 0.55, 0.7 })
end

-- Boss name card: black bars slide in like a movie, the name slams in.
local function drawBanner()
    local b = game.banner
    if not b then return end
    local inT = util.clamp(b.t / 0.35, 0, 1)
    local outT = util.clamp((b.t - (BANNER_TIME - 0.4)) / 0.4, 0, 1)
    local bars = util.ease.outCubic(inT) * (1 - util.ease.inQuad(outT))
    local barH = math.floor(16 * bars + 0.5)
    love.graphics.setColor(0.02, 0.01, 0.03, 0.9)
    love.graphics.rectangle("fill", 0, 0, game.W, barH)
    love.graphics.rectangle("fill", 0, game.H - barH, game.W, barH)

    local alpha = 1 - outT
    local font = assets.bigFont
    -- a dark strip behind the text so it reads over any room
    local stripH = math.floor(36 * util.ease.outCubic(util.clamp((b.t - 0.1) / 0.3, 0, 1)) * (1 - outT) + 0.5)
    love.graphics.setColor(0.02, 0.01, 0.03, 0.65)
    love.graphics.rectangle("fill", 0, 112 - math.floor(stripH / 2), game.W, stripH)
    -- the name drops in from above and bounces (outBack)
    local nameT = util.ease.outBack(util.clamp((b.t - 0.15) / 0.4, 0, 1))
    local ny = math.floor(-20 + (98 + 20) * nameT + 0.5)
    local color = b.win and { 1, 0.9, 0.45, alpha } or { 1, 0.4, 0.35, alpha }
    local x = math.floor(game.W / 2 - font:getWidth(b.name) / 2)
    love.graphics.setFont(font)
    love.graphics.setColor(0.08, 0.05, 0.1, alpha)
    love.graphics.print(b.name, x + 1, ny + 1)
    love.graphics.setColor(color)
    love.graphics.print(b.name, x, ny)
    -- the title slides in from the side a moment later
    local titleT = util.ease.outCubic(util.clamp((b.t - 0.4) / 0.4, 0, 1))
    if titleT > 0 then
        local tf = assets.font
        local tx = math.floor(game.W / 2 - tf:getWidth(b.title) / 2 + (1 - titleT) * 60)
        love.graphics.setFont(tf)
        love.graphics.setColor(0.08, 0.05, 0.1, alpha * titleT)
        love.graphics.print(b.title, tx + 1, ny + 21)
        love.graphics.setColor(0.9, 0.85, 0.8, alpha * titleT)
        love.graphics.print(b.title, tx, ny + 20)
    end
    love.graphics.setColor(1, 1, 1)
end

local function drawIris()
    local iris = game.iris
    if not iris then return end
    local t = util.clamp(iris.t / IRIS_TIME, 0, 1)
    local maxR = 220
    local r = iris.phase == "out" and maxR * (1 - util.ease.inQuad(t)) or maxR * util.ease.outCubic(t)
    local cx = game.OX + game.player.x
    local cy = game.OY + game.player.y - 6
    -- stencil: mark the circle, then paint black everywhere else
    love.graphics.stencil(function() love.graphics.circle("fill", cx, cy, r) end, "replace", 1)
    love.graphics.setStencilTest("equal", 0)
    love.graphics.setColor(0.03, 0.02, 0.05)
    love.graphics.rectangle("fill", 0, 0, game.W, game.H)
    love.graphics.setStencilTest()
    love.graphics.setColor(1, 1, 1)
end

-- A small pixel crosshair that follows the mouse.
local function drawCursor()
    if input.mode ~= "mouse" or not love.window.hasMouseFocus() then return end
    local x, y = math.floor(input.mouseX), math.floor(input.mouseY)
    local pulse = (game.player.attackT or 1) < 0.1 and 1 or 0   -- kicks out when you swing
    local g = 2 + pulse
    for _, c in ipairs({ { 0.1, 0.05, 0.1, 1, 1 }, { 1, 1, 1, 0, 0 } }) do
        love.graphics.setColor(c[1], c[2], c[3])
        local o = c[4]   -- first pass draws a dark outline offset by 1px
        love.graphics.rectangle("fill", x - g - 2 + o, y + o, 2, 1)
        love.graphics.rectangle("fill", x + g + 1 + o, y + o, 2, 1)
        love.graphics.rectangle("fill", x + o, y - g - 2 + o, 1, 2)
        love.graphics.rectangle("fill", x + o, y + g + 1 + o, 1, 2)
    end
    love.graphics.setColor(1, 1, 1)
end

function game.draw()
    love.graphics.clear(assets.voidColor)
    drawWorld()

    if game.state == "title" then
        drawTitle()
        drawCursor()
        return
    end

    drawIris()
    -- fade the treetops behind the weapons and gold so they're easy to read
    for y = 0, 17 do
        love.graphics.setColor(0.04, 0.07, 0.06, 0.75 * (1 - y / 18))
        love.graphics.rectangle("fill", 0, y, game.W, 1)
    end
    love.graphics.setColor(1, 1, 1)
    game.hud:draw(game, game.W, game.H)
    local p2 = game.players[2]
    if p2 then p2.hud:draw(game, game.W, game.H, p2, 15) end
    powers.drawHud(game.powers, p2 and 33 or 19)
    if game.endless then endless.drawPointers(game) end
    drawBanner()

    if game.cleared and game.room.doorAnim >= 1 and not game.iris then
        -- bouncing arrow over the open door
        local ax = game.OX + Room.DOOR_X * 16 + 8
        local ay = game.OY + 4 + math.floor(math.abs(math.sin(game.time * 5)) * -3)
        love.graphics.setColor(1, 0.9, 0.5)
        love.graphics.polygon("fill", ax - 3, ay, ax + 3, ay, ax, ay - 3)
        love.graphics.setColor(1, 1, 1)
    end

    if game.state == "paused" then
        love.graphics.setColor(0, 0, 0, 0.6)
        love.graphics.rectangle("fill", 0, 0, game.W, game.H)
        centerText("PAUSED", 36, assets.bigFont)
        drawMenu(MENU, 62, 110, 19)
        if input.device ~= "touch" then
            centerText("F11  fullscreen", 164, assets.font, { 0.55, 0.5, 0.65 })
        end
    elseif game.state == "powers" then
        powermenu.draw(game)
    elseif game.state == "dead" then
        love.graphics.setColor(0.05, 0, 0.03, 0.7)
        love.graphics.rectangle("fill", 0, 0, game.W, game.H)
        centerText("YOU FELL", 60, assets.bigFont, { 1, 0.4, 0.4 })
        local E = game.endless
        if E then
            centerText("you lasted " .. endless.clock(E.t) .. "   kills " .. E.kills, 88, assets.font, { 0.9, 0.85, 0.7 })
            centerText(E.record and "NEW RECORD!" or "best " .. endless.clock(endless.best[game.mode]), 138, assets.font,
                E.record and { 1, 0.9, 0.4 } or { 0.6, 0.55, 0.7 })
        else
            centerText("forest " .. game.depth .. "   gold " .. game.gold, 88, assets.font, { 0.9, 0.85, 0.7 })
        end
        if game.streak.best > 1 then
            centerText("best streak: " .. game.streak.best .. " hits", 100, assets.font, { 1, 0.65, 0.3 })
        end
        if math.floor(game.time * 2) % 2 == 0 then
            centerText("press " .. input.label("start") .. " to try again", 120, assets.font)
        end
    end
    if game.roulette then roulette.draw(game.roulette, input.label("start") .. " to continue") end
    touch.draw(game)
    drawCursor()
end

return game
