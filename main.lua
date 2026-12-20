-- main.lua: LÖVE calls these love.* functions for us.
--   love.load   -> once at start
--   love.update -> every frame (logic)
--   love.draw   -> every frame (drawing)
--
-- PIXEL ART TRICK: the whole game is drawn onto a tiny 320x180 canvas, then
-- that canvas is scaled up to fill the window (4x on a 1280x720 window).
-- Every pixel stays sharp and the same size.

-- Pixel art must not be blurred when scaled. This must come first.
love.graphics.setDefaultFilter("nearest", "nearest")

local assets = require("src.assets")
local input = require("src.input")
local game = require("src.game")
local crt = require("src.crt")
local touch = require("src.touch")

local canvas
local scale, offsetX, offsetY = 1, 0, 0

local function updateScale()
    local ww, wh = love.graphics.getDimensions()
    -- as big as fits the window (crt.lua keeps the pixels sharp)
    scale = math.max(1, math.min(ww / game.W, wh / game.H))
    offsetX = math.floor((ww - game.W * scale) / 2)
    offsetY = math.floor((wh - game.H * scale) / 2)
    input.view.scale, input.view.x, input.view.y = scale, offsetX, offsetY
end

function love.load()
    love.mouse.setVisible(false)
    assets.load()
    crt.load()
    canvas = love.graphics.newCanvas(game.W, game.H)
    game.load()
    updateScale()
end

function love.resize()
    updateScale()
end

function love.update(dt)
    -- If the game hiccups (window drag, etc.), don't let one giant step
    -- launch everything through walls.
    dt = math.min(dt, 1 / 30)
    touch.update(dt, game)
    game.update(dt)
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
    if key == "escape" and game.state == "title" and love.system.getOS() ~= "Web" then love.event.quit() end
    input.keypressed(key)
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

-- Pause when you switch to another app on a phone.
function love.focus(focused)
    if not focused and input.isMobile then game.pause() end
end

-- Pause automatically if the controller is unplugged mid-game
-- (player 2's controller instead makes player 2 leave).
function love.joystickremoved(js)
    game.onControllerLost(js)
end
