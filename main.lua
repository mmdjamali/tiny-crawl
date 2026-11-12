-- main.lua: LÖVE calls these love.* functions for us.
--   love.load   -> once at start
--   love.update -> every frame (logic)
--   love.draw   -> every frame (drawing)
--
-- PIXEL-PERFECT TRICK: the whole game is drawn onto a tiny 320x180
-- canvas, then that canvas is scaled up by a whole number (4x on a
-- 1280x720 window). Every pixel stays sharp and the same size.

-- Pixel art must not be blurred when scaled. This must come first.
love.graphics.setDefaultFilter("nearest", "nearest")

local assets = require("src.assets")
local input = require("src.input")
local game = require("src.game")
local crt = require("src.crt")
local touch = require("src.touch")
local net = require("src.net")

local canvas
local scale, offsetX, offsetY = 1, 0, 0

local function updateScale()
    local ww, wh = love.graphics.getDimensions()
    -- biggest whole-number scale that fits the window
    scale = math.max(1, math.floor(math.min(ww / game.W, wh / game.H)))
    offsetX = math.floor((ww - game.W * scale) / 2)
    offsetY = math.floor((wh - game.H * scale) / 2)
    input.view.scale, input.view.x, input.view.y = scale, offsetX, offsetY
end

function love.load(args)
    love.mouse.setVisible(false)
    assets.load()
    crt.load()
    canvas = love.graphics.newCanvas(game.W, game.H)
    game.load()
    updateScale()
    if args[1] == "join" then net.join(args[2]) end   -- love . join 192.168.1.5
end

function love.resize()
    updateScale()
end

function love.update(dt)
    -- If the game hiccups (window drag, etc.), don't let one giant step
    -- launch everything through walls.
    dt = math.min(dt, 1 / 30)
    touch.update(dt, game)
    if not net.update(dt) then game.update(dt) end
    crt.update(dt)
    input.endFrame()
end

function love.draw()
    -- 1) draw the game at low resolution ("stencil" is needed for the
    --    circle transition)
    love.graphics.setCanvas({ canvas, stencil = true })
    love.graphics.clear()
    game.draw()
    love.graphics.setCanvas()

    -- 2) scale it up onto the real window, centered with black bars
    love.graphics.clear(0, 0, 0)
    love.graphics.setColor(1, 1, 1)
    crt.draw(canvas, offsetX, offsetY, scale)   -- F2 toggles the old-TV look
end

function love.keypressed(key)
    if key == "f2" then
        crt.toggle()
        return
    end
    if key == "f11" then
        love.window.setFullscreen(not love.window.getFullscreen())
        updateScale()
        return
    end
    if game.typing then return game.typeKey(key) end
    if key == "escape" and net.busy() then net.stop("left the LAN game") return end
    if key == "escape" and game.state == "title" then love.event.quit() end
    input.keypressed(key)
end

function love.textinput(t)
    if game.typing then game.typeText(t) end
end

function love.gamepadpressed(js, button)
    if game.tryJoin(js, button) then return end   -- a second controller pressed START
    input.gamepadpressed(js, button)
end

function love.gamepadaxis(js, axis, value)
    input.gamepadaxis(js, axis, value)
end

-- On phones, LÖVE also reports each touch as a mouse click
-- (`istouch` = true). We ignore those: touch.lua handles real touches.
function love.mousepressed(_, _, button, istouch)
    if istouch then return end
    input.mousepressed(button)
end

function love.touchpressed(id, x, y)
    touch.pressed(id, x, y, game)
end

function love.touchmoved(id, x, y)
    touch.moved(id, x, y)
end

function love.touchreleased(id)
    touch.released(id)
end

function love.wheelmoved(_, dy)
    input.wheelmoved(dy)
end

function love.mousemoved(_, _, dx, dy, istouch)
    if istouch then return end
    input.mousemoved(dx, dy)
end

-- A phone app sent to the background stops running: leave the LAN game
-- cleanly so the other side isn't left waiting.
function love.focus(f)
    if not f and input.isMobile and net.active then net.stop("left the LAN game") end
end

-- Pause automatically if the controller is unplugged mid-game
-- (player 2's controller instead makes player 2 leave).
function love.joystickremoved(js)
    game.onControllerLost(js)
end
