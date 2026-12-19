-- input.lua: keyboard, mouse and gamepad in one place, so the rest of the
-- game asks "is attack pressed?" instead of caring which button it was.
--
-- AIM MODES: the game figures out how you're playing from what you last
-- touched:
--   "move"  keyboard only: you attack in the direction you walk
--   "mouse" keyboard + mouse: you attack toward the cursor
--   "pad"   gamepad: right stick aims, otherwise the walk direction
--   "touch" phone: on-screen controls (see touch.lua) with auto-aim
local input = {}

local system = love.system.getOS()
input.isMobile = system == "Android" or system == "iOS"

local keys = {
    up = { "w", "up" }, down = { "s", "down" },
    left = { "a", "left" }, right = { "d", "right" },
    attack = { "j", "x", "space" },
    dash = { "k", "c", "lshift" },
    start = { "return", "space" },
    pause = { "escape", "p" },
    swap = { "q", "tab", "l" },
    powers = { "e", "i" },
    use = { "f" },            -- open a chest
}
local buttons = {
    attack = { "x", "rightshoulder" },
    dash = { "a", "b", "leftshoulder" },
    start = { "a", "start" },
    pause = { "start" },
    powers = { "back" },
    swap = { "y" },
    use = { "y" },            -- next to a chest, Y opens it instead of swapping
    -- for menus
    up = { "dpup" }, down = { "dpdown" }, left = { "dpleft" }, right = { "dpright" },
}
local mouseButtons = { [1] = { "attack", "start" }, [2] = { "dash" } }

local DEADZONE = 0.25
local AIM_DEADZONE = 0.4

input.pressed = {}   -- actions pressed THIS frame
input.buffer = {}    -- remembers presses for a moment (input buffering)
input.mode = input.isMobile and "touch" or "move"
input.device = input.isMobile and "touch" or "keyboard"   -- "keyboard", "pad" or "touch"
-- filled in every frame by touch.lua
input.touchMoveX, input.touchMoveY = 0, 0
input.touchAttackDown = false
input.touchAimX, input.touchAimY = nil, nil
input.mouseX, input.mouseY = 0, 0           -- in game (320x180) pixels
input.view = { scale = 1, x = 0, y = 0 }    -- set by main.lua

local triggerHeld = { triggerleft = false, triggerright = false }

local function trigger(action)
    input.pressed[action] = true
    input.buffer[action] = 0.15   -- a press counts for 0.15s, so early presses aren't lost
end
input.trigger = trigger   -- touch.lua presses buttons through this

local function anyKey(list)
    for _, k in ipairs(list) do
        if love.keyboard.isDown(k) then return true end
    end
    return false
end

input.p2 = nil        -- player 2's controller, once they join (see input.padController)
input.p2pad = nil     -- the gamepad player 2 owns; player 1 ignores it
input.lastPad = nil   -- the gamepad player 1 used last

-- Player 1's gamepads: every connected one except player 2's.
local function gamepads()
    local list = {}
    for _, js in ipairs(love.joystick.getJoysticks()) do
        if js:isGamepad() and js ~= input.p2pad then table.insert(list, js) end
    end
    return list
end

-- Applies a deadzone and rescales so the stick still reaches 1.0.
local function stick(js, ax, ay, dz)
    local x, y = js:getGamepadAxis(ax), js:getGamepadAxis(ay)
    local l = math.sqrt(x * x + y * y)
    if l < dz then return 0, 0 end
    local s = math.min(1, (l - dz) / (1 - dz)) / l
    return x * s, y * s
end

-- One gamepad's view of the controls (shared by player 1 and player 2).
local function padDown(js, action)
    for _, b in ipairs(buttons[action] or {}) do
        if js:isGamepadDown(b) then return true end
    end
    return action == "attack" and js:getGamepadAxis("triggerright") > 0.5
end

local function padMove(js)
    local x, y = 0, 0
    if js:isGamepadDown("dpleft") then x = x - 1 end
    if js:isGamepadDown("dpright") then x = x + 1 end
    if js:isGamepadDown("dpup") then y = y - 1 end
    if js:isGamepadDown("dpdown") then y = y + 1 end
    local sx, sy = stick(js, "leftx", "lefty", DEADZONE)
    if sx ~= 0 or sy ~= 0 then x, y = sx, sy end
    return x, y
end

local function consumeFrom(buffer, action)
    if buffer[action] and buffer[action] > 0 then
        buffer[action] = nil
        return true
    end
    return false
end

local function normalized(x, y)
    local l = math.sqrt(x * x + y * y)
    if l > 1 then return x / l, y / l end
    return x, y
end

-- A CONTROLLER is what a Player reads its buttons from. It answers
-- isDown / consume / move / aim / rumble. Player 1's controller is this
-- module itself (keyboard, mouse, touch, and any free gamepad); player 2
-- gets one built around a single gamepad. A network player could be
-- one more controller of the same shape.
function input.padController(js)
    local c = { js = js, buffer = {} }
    local held = { triggerleft = false, triggerright = false }
    local function trig(action) c.buffer[action] = 0.15 end

    function c.press(button)
        for action, list in pairs(buttons) do
            for _, b in ipairs(list) do
                if b == button then trig(action) end
            end
        end
    end
    function c.axis(axis, value)
        if held[axis] == nil then return end
        local down = value > 0.5
        if down and not held[axis] then trig(axis == "triggerright" and "attack" or "dash") end
        held[axis] = down
    end
    function c.update(dt)
        for action, t in pairs(c.buffer) do c.buffer[action] = t - dt end
    end
    function c.isDown(action) return padDown(js, action) end
    function c.consume(action) return consumeFrom(c.buffer, action) end
    function c.move() return normalized(padMove(js)) end
    function c.aim()
        local x, y = stick(js, "rightx", "righty", AIM_DEADZONE)
        if x ~= 0 or y ~= 0 then return x, y end
    end
    function c.rumble(strength, duration)
        if js:isVibrationSupported() then js:setVibration(strength, strength, duration) end
    end
    return c
end

------------------------------------------------------------------------
-- events (called from main.lua)
------------------------------------------------------------------------
function input.keypressed(key)
    -- Android's BACK button arrives as "escape": it shouldn't hide the touch controls
    if not (input.isMobile and key == "escape") then input.device = "keyboard" end
    for action, list in pairs(keys) do
        for _, k in ipairs(list) do
            if k == key then
                trigger(action)
                -- pressing the keyboard attack/dash means "no mouse"
                if (action == "attack" or action == "dash") then input.mode = "move" end
            end
        end
    end
end

function input.gamepadpressed(js, button)
    if js and js == input.p2pad then return input.p2.press(button) end
    input.device, input.mode = "pad", "pad"
    input.lastPad = js
    for action, list in pairs(buttons) do
        for _, b in ipairs(list) do
            if b == button then trigger(action) end
        end
    end
end

-- Triggers are analog axes, so we turn them into button presses.
function input.gamepadaxis(js, axis, value)
    if js and js == input.p2pad then return input.p2.axis(axis, value) end
    if triggerHeld[axis] == nil then
        if math.abs(value) > 0.5 then input.device, input.mode = "pad", "pad" end
        return
    end
    local down = value > 0.5
    if down and not triggerHeld[axis] then
        input.device, input.mode = "pad", "pad"
        trigger(axis == "triggerright" and "attack" or "dash")
    end
    triggerHeld[axis] = down
end

function input.mousepressed(button)
    input.device, input.mode = "keyboard", "mouse"
    for _, action in ipairs(mouseButtons[button] or {}) do trigger(action) end
end

-- Mouse wheel swaps weapons.
function input.wheelmoved(dy)
    if dy ~= 0 then
        input.device, input.mode = "keyboard", "mouse"
        trigger("swap")
    end
end

-- Is an action's button being HELD right now? (The bow needs this:
-- hold to draw, release to shoot.)
function input.isDown(action)
    if keys[action] and anyKey(keys[action]) then return true end
    -- ponytail: on touch, LÖVE fakes a mouse that stays "down" while the first
    -- finger (the joystick) is held, so the bow never saw the release. Skip it.
    if input.device ~= "touch" then
        if action == "attack" and love.mouse.isDown(1) then return true end
        if action == "dash" and love.mouse.isDown(2) then return true end
    end
    if action == "attack" and input.touchAttackDown then return true end
    for _, js in ipairs(gamepads()) do
        if padDown(js, action) then return true end
    end
    return false
end

function input.mousemoved(dx, dy)
    if math.abs(dx) + math.abs(dy) > 2 then
        input.device, input.mode = "keyboard", "mouse"
    end
end

------------------------------------------------------------------------
-- queries
------------------------------------------------------------------------

-- Movement direction. Diagonals are normalized so they aren't faster.
function input.move()
    local x, y = 0, 0
    if anyKey(keys.left) then x = x - 1 end
    if anyKey(keys.right) then x = x + 1 end
    if anyKey(keys.up) then y = y - 1 end
    if anyKey(keys.down) then y = y + 1 end
    for _, js in ipairs(gamepads()) do
        local px, py = padMove(js)
        if px ~= 0 or py ~= 0 then x, y = px, py end
    end
    if input.touchMoveX ~= 0 or input.touchMoveY ~= 0 then
        x, y = input.touchMoveX, input.touchMoveY
    end
    return normalized(x, y)
end

-- Aim direction from the mouse or right stick, or nil if neither is
-- in use (the player then aims where they walk).
-- (fromX, fromY) is the player's position on the 320x180 screen.
function input.aim(fromX, fromY)
    if input.mode == "mouse" then
        local dx, dy = input.mouseX - fromX, input.mouseY - fromY
        if dx * dx + dy * dy > 4 then return dx, dy end
    elseif input.mode == "touch" then
        if input.touchAimX then return input.touchAimX, input.touchAimY end
    elseif input.mode == "pad" then
        for _, js in ipairs(gamepads()) do
            local x, y = stick(js, "rightx", "righty", AIM_DEADZONE)
            if x ~= 0 or y ~= 0 then return x, y end
        end
    end
    return nil
end

-- Use a buffered press (returns true once, then forgets it).
function input.consume(action)
    return consumeFrom(input.buffer, action)
end

-- Controller rumble. Strength 0..1, duration in seconds.
function input.rumble(strength, duration)
    if input.device == "touch" and input.isMobile then
        love.system.vibrate(duration * 0.5 * strength)   -- the phone buzzes instead
        return
    end
    if input.device ~= "pad" then return end
    for _, js in ipairs(gamepads()) do
        if js:isVibrationSupported() then js:setVibration(strength, strength, duration) end
    end
end

-- Button names for on-screen prompts.
function input.label(action)
    if input.device == "touch" then return "TAP" end
    if input.device == "pad" then
        return ({ start = "A", attack = "X", dash = "A", pause = "START", swap = "Y", powers = "BACK", use = "Y" })[action]
    end
    if (action == "attack" or action == "start") and input.mode == "mouse" then return "CLICK" end
    if action == "dash" and input.mode == "mouse" then return "RIGHT CLICK" end
    if action == "swap" and input.mode == "mouse" then return "WHEEL" end
    return ({ start = "SPACE", attack = "J", dash = "K", pause = "ESC", swap = "Q", powers = "E", use = "F" })[action]
end

function input.update(dt)
    for action, t in pairs(input.buffer) do
        input.buffer[action] = t - dt
    end
    if input.p2 then input.p2.update(dt) end
    -- mouse position: window pixels -> game pixels
    local mx, my = love.mouse.getPosition()
    input.mouseX = (mx - input.view.x) / input.view.scale
    input.mouseY = (my - input.view.y) / input.view.scale
end

function input.endFrame()
    input.pressed = {}
end

return input
