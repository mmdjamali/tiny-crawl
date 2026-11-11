-- touch.lua: on-screen controls for phones and tablets.
--
--   LEFT half of the screen   a floating joystick: put your thumb down
--                             anywhere and it appears under it
--   ATTACK (big button)       tap = auto-aim at the nearest enemy
--                             drag = aim by hand, release to fire
--   DASH, SWAP, PAUSE         small buttons
--
-- Touch positions come in window pixels; we convert them to game pixels
-- (320x180) so everything lines up with what's drawn.
-- The controls only show while you're actually using touch.
local assets = require("src.assets")
local util = require("src.util")
local input = require("src.input")
local Hud = require("src.hud")

local touch = {}

local W, H = 320, 180
local STICK_RADIUS = 18
local DRAG_TO_AIM = 7          -- pixels you must drag the attack button to aim by hand
local AUTO_AIM_RANGE = 150

local buttons = {
    attack = { x = W - 36, y = H - 36, r = 16 },
    dash   = { x = W - 70, y = H - 20, r = 11 },
    swap   = { x = W - 22, y = H - 74, r = 9 },
    pause  = { x = W - 12, y = 26, r = 7 },
}
for _, b in pairs(buttons) do
    b.press = util.spring(0, 600, 16)   -- squish when pressed
    b.held = false
end

local owners = {}      -- touch id -> "stick" or a button name
local stick = nil      -- { bx, by, x, y } base + knob position
local aimDrag = nil    -- manual aim vector while dragging attack
local aimHoldT = 0     -- keep the manual aim briefly after release
touch.target = nil     -- enemy chosen by auto-aim (for the marker)
touch.menu = {}        -- tap areas on the pause screen (filled by draw)

local function toGame(x, y)
    local v = input.view
    return (x - v.x) / v.scale, (y - v.y) / v.scale
end

local function hit(b, x, y)
    return util.dist(x, y, b.x, b.y) <= b.r + 6    -- a bit bigger than drawn: fat fingers!
end

local function inRect(r, x, y)
    return r and x >= r.x and x <= r.x + r.w and y >= r.y and y <= r.y + r.h
end

function touch.visible(game)
    return input.device == "touch" and game.state == "play"
end

------------------------------------------------------------------------
-- events
------------------------------------------------------------------------
function touch.pressed(id, wx, wy, game)
    input.device, input.mode = "touch", "touch"
    local x, y = toGame(wx, wy)

    if game.state == "paused" then
        if inRect(touch.menu.crt, x, y) then
            touch.onCrtToggle()
        else
            input.trigger("pause")    -- tap anywhere else to resume
        end
        return
    elseif game.state ~= "play" then
        input.trigger("start")        -- title / game over: tap to continue
        return
    end

    for name, b in pairs(buttons) do
        if hit(b, x, y) then
            owners[id] = name
            b.held = true
            b.press.v = b.press.v + 12
            input.trigger(name)
            if name == "attack" then aimDrag = nil end
            return
        end
    end
    -- left side (including the black bar on wide phones): joystick
    if x < W * 0.55 then
        owners[id] = "stick"
        stick = { bx = x, by = y, x = x, y = y }
    end
end

function touch.moved(id, wx, wy)
    local x, y = toGame(wx, wy)
    local owner = owners[id]
    if owner == "stick" and stick then
        stick.x, stick.y = x, y
        -- if the thumb slides past the edge, the base follows it
        local dx, dy = x - stick.bx, y - stick.by
        local d = util.len(dx, dy)
        if d > STICK_RADIUS then
            stick.bx = x - dx / d * STICK_RADIUS
            stick.by = y - dy / d * STICK_RADIUS
        end
    elseif owner == "attack" then
        local b = buttons.attack
        local dx, dy = x - b.x, y - b.y
        if util.len(dx, dy) > DRAG_TO_AIM then aimDrag = { dx, dy } end
    end
end

function touch.released(id)
    local owner = owners[id]
    owners[id] = nil
    if owner == "stick" then
        stick = nil
    elseif owner and buttons[owner] then
        buttons[owner].held = false
        if owner == "attack" and aimDrag then aimHoldT = 0.12 end
    end
end

------------------------------------------------------------------------
-- every frame: feed the input module
------------------------------------------------------------------------
function touch.update(dt, game)
    for _, b in pairs(buttons) do util.updateSpring(b.press, dt) end

    -- movement from the joystick
    if stick then
        local dx, dy = (stick.x - stick.bx) / STICK_RADIUS, (stick.y - stick.by) / STICK_RADIUS
        local l = util.len(dx, dy)
        if l < 0.15 then dx, dy = 0, 0 elseif l > 1 then dx, dy = dx / l, dy / l end
        input.touchMoveX, input.touchMoveY = dx, dy
    else
        input.touchMoveX, input.touchMoveY = 0, 0
    end
    input.touchAttackDown = buttons.attack.held

    -- aiming: manual drag wins; otherwise lock on to the nearest enemy
    aimHoldT = math.max(0, aimHoldT - dt)
    if not buttons.attack.held and aimHoldT == 0 then aimDrag = nil end
    touch.target = nil
    if aimDrag then
        input.touchAimX, input.touchAimY = aimDrag[1], aimDrag[2]
    else
        input.touchAimX, input.touchAimY = nil, nil
        local p = game.player
        if p and game.enemies then
            local best, bestD = nil, AUTO_AIM_RANGE
            for _, e in ipairs(game.enemies) do
                if e:canBeHit() then
                    local d = util.dist(p.x, p.y, e.x, e.y)
                    if d < bestD then best, bestD = e, d end
                end
            end
            if best then
                touch.target = best
                input.touchAimX, input.touchAimY = best.x - p.x, (best.y - best.z) - p.y
            end
        end
    end

    if game.state ~= "play" then
        -- don't leave buttons "stuck" when a menu opens
        for _, b in pairs(buttons) do b.held = false end
        owners, stick = {}, nil
    end
end

------------------------------------------------------------------------
-- drawing (in game pixels, on top of the HUD)
------------------------------------------------------------------------

-- Small pixel icons. # = white
local ICONS = {
    dash = {
        "#..#...",
        ".#..#..",
        "..#..#.",
        ".#..#..",
        "#..#...",
    },
    swap = {
        "..#....",
        ".######",
        "..#....",
        ".......",
        "....#..",
        "######.",
        "....#..",
    },
    pause = {
        "##.##",
        "##.##",
        "##.##",
        "##.##",
    },
}

local function drawPixels(icon, cx, cy, alpha)
    local h, w = #icon, #icon[1]
    local ox, oy = math.floor(cx - w / 2 + 0.5), math.floor(cy - h / 2 + 0.5)
    love.graphics.setColor(1, 1, 1, alpha)
    for row = 1, h do
        for col = 1, w do
            if icon[row]:sub(col, col) == "#" then
                love.graphics.rectangle("fill", ox + col - 1, oy + row - 1, 1, 1)
            end
        end
    end
end

local function drawButton(b, alpha)
    local r = b.r - math.max(0, b.press.x) * 0.15     -- shrink a little when pressed
    local x, y = b.x, b.y
    love.graphics.setColor(0.05, 0.03, 0.08, 0.45 * alpha)
    love.graphics.circle("fill", x, y, r)
    love.graphics.setLineStyle("rough")
    love.graphics.setLineWidth(1)
    love.graphics.setColor(1, 1, 1, (b.held and 0.9 or 0.45) * alpha)
    love.graphics.circle("line", x, y, r)
    return x, y
end

function touch.draw(game)
    if game.state == "paused" and input.device == "touch" then
        touch.drawPauseMenu(game)
        return
    end
    if not touch.visible(game) then return end
    local p = game.player

    -- auto-aim marker: four corner brackets around the target
    if touch.target and not aimDrag then
        local e = touch.target
        local x = math.floor(game.OX + e.x + 0.5)
        local y = math.floor(game.OY + e.y - 7 - e.z + 0.5)
        local s = 8 + math.floor(math.sin(game.time * 8) + 0.5)
        love.graphics.setColor(1, 0.9, 0.5, 0.8)
        for _, c in ipairs({ { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } }) do
            local cx, cy = x + c[1] * s, y + c[2] * s
            love.graphics.rectangle("fill", cx - (c[1] > 0 and 2 or 0), cy, 3, 1)
            love.graphics.rectangle("fill", cx, cy - (c[2] > 0 and 2 or 0), 1, 3)
        end
    end

    -- joystick: a faint hint where it usually goes, or the real one
    love.graphics.setLineStyle("rough")
    love.graphics.setLineWidth(1)
    if stick then
        love.graphics.setColor(0.05, 0.03, 0.08, 0.35)
        love.graphics.circle("fill", stick.bx, stick.by, STICK_RADIUS + 3)
        love.graphics.setColor(1, 1, 1, 0.4)
        love.graphics.circle("line", stick.bx, stick.by, STICK_RADIUS + 3)
        local dx, dy = stick.x - stick.bx, stick.y - stick.by
        local d = util.len(dx, dy)
        if d > STICK_RADIUS then dx, dy = dx / d * STICK_RADIUS, dy / d * STICK_RADIUS end
        love.graphics.setColor(1, 1, 1, 0.75)
        love.graphics.circle("fill", stick.bx + dx, stick.by + dy, 7)
    else
        love.graphics.setColor(1, 1, 1, 0.15)
        love.graphics.circle("line", 44, H - 40, STICK_RADIUS + 3)
        love.graphics.circle("fill", 44, H - 40, 5)
    end

    -- attack shows your current weapon
    local ax, ay = drawButton(buttons.attack, 1)
    if p.weapon == "sword" then
        love.graphics.setColor(1, 1, 1, 0.9)
        assets.draw(assets.T.sword, ax, ay, math.pi / 4, 1, 1, 8, 8)
    else
        Hud.drawIcon(Hud.BOW_ICON, ax - 5, ay - 5, 0.9)
        -- arrow count on the button
        love.graphics.setFont(assets.font)
        local s = tostring(p.arrows)
        love.graphics.setColor(1, 1, 1, 0.8)
        love.graphics.print(s, math.floor(ax - assets.font:getWidth(s) / 2), ay + 5)
    end
    -- draw progress ring around attack while the bow is drawing
    if p.charge then
        love.graphics.setColor(1, 0.9, 0.5, 0.9)
        love.graphics.setLineWidth(2)
        love.graphics.arc("line", "open", ax, ay, buttons.attack.r + 2, -math.pi / 2, -math.pi / 2 + p.charge * math.pi * 2)
        love.graphics.setLineWidth(1)
    end
    -- manual aim: a line showing the drag direction
    if aimDrag then
        local nx, ny = util.norm(aimDrag[1], aimDrag[2])
        love.graphics.setColor(1, 0.9, 0.5, 0.8)
        for i = 0, 4 do
            love.graphics.rectangle("fill", math.floor(ax + nx * (buttons.attack.r + 4 + i * 3)), math.floor(ay + ny * (buttons.attack.r + 4 + i * 3)), 1, 1)
        end
    end

    local dx, dy = drawButton(buttons.dash, 1)
    drawPixels(ICONS.dash, dx, dy, p.dashCD > 0 and 0.35 or 0.9)
    local sx, sy = drawButton(buttons.swap, 1)
    drawPixels(ICONS.swap, sx, sy, 0.9)
    local px, py = drawButton(buttons.pause, 0.8)
    drawPixels(ICONS.pause, px, py, 0.8)
    love.graphics.setColor(1, 1, 1)
end

-- Big tap targets on the pause screen (a keyboard user has F2).
function touch.drawPauseMenu(game)
    local crt = touch.crtState and touch.crtState() or false
    local r = { x = W / 2 - 50, y = 122, w = 100, h = 16 }
    touch.menu.crt = r
    love.graphics.setColor(0.1, 0.07, 0.14, 0.9)
    love.graphics.rectangle("fill", r.x, r.y, r.w, r.h)
    love.graphics.setColor(1, 0.9, 0.5)
    love.graphics.rectangle("line", r.x + 0.5, r.y + 0.5, r.w - 1, r.h - 1)
    love.graphics.setFont(assets.font)
    local label = "TV EFFECT: " .. (crt and "ON" or "OFF")
    love.graphics.print(label, math.floor(W / 2 - assets.font:getWidth(label) / 2), r.y + 4)
    love.graphics.setColor(1, 1, 1)
end

return touch
