-- assets.lua: loads the sprite sheet, sounds, fonts and shaders once.
local assets = {}

assets.TILE = 16

-- Tile numbers inside assets/dungeon.png (12 columns x 11 rows, counted
-- left-to-right, top-to-bottom starting at 0). Naming them keeps the
-- rest of the code readable.
assets.T = {
    -- walls
    wallTL = 1, wallT = 2, wallTR = 3,
    wallL = 13, wallR = 15,
    wallBL = 25, wallB = 26, wallBR = 27,
    brick = 40, brickGrate = 28, banner = 29,
    doorClosed = 45, doorOpen = 9,
    -- floor
    floor = 48, floorDots = 49, floorRubble = 42,
    floorShadow = 50, floorShadow2 = 51,
    -- props
    barrel = 82, crate = 63, tomb = 65, cross = 64,
    chest = 89, chestOpen = 91,
    -- characters
    hero = 96,
    slime = 108, bat = 120, ghost = 121, spider = 122,
    -- items
    sword = 104, potion = 115,
}

function assets.load()
    -- Sprite sheet + one "quad" (a rectangle inside the image) per tile.
    assets.sheet = love.graphics.newImage("assets/dungeon.png")
    local sw, sh = assets.sheet:getDimensions()
    assets.quads = {}
    for i = 0, 131 do
        local cx, cy = i % 12, math.floor(i / 12)
        assets.quads[i] = love.graphics.newQuad(cx * 16, cy * 16, 16, 16, sw, sh)
    end

    -- Read the "void" color from tile 0 so the background matches the walls.
    local data = love.image.newImageData("assets/dungeon.png")
    assets.voidColor = { data:getPixel(4, 4) }

    -- Sounds: every folder in assets/sfx is a group; we pick a random
    -- file from the group each time so repeated sounds don't get boring.
    assets.sfx = {}
    for _, group in ipairs(love.filesystem.getDirectoryItems("assets/sfx")) do
        local list = {}
        for _, file in ipairs(love.filesystem.getDirectoryItems("assets/sfx/" .. group)) do
            table.insert(list, love.audio.newSource("assets/sfx/" .. group .. "/" .. file, "static"))
        end
        assets.sfx[group] = list
    end

    assets.music = {}
    for _, name in ipairs({ "start", "clear", "death" }) do
        assets.music[name] = love.audio.newSource("assets/music/" .. name .. ".ogg", "static")
    end

    assets.font = love.graphics.newFont(8, "mono")
    assets.bigFont = love.graphics.newFont(16, "mono")

    -- Shader that turns a sprite white. Used for the "hit flash".
    assets.flashShader = love.graphics.newShader([[
        extern number amount;
        vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen) {
            vec4 px = Texel(tex, uv) * color;
            px.rgb = mix(px.rgb, vec3(1.0), amount);
            return px;
        }
    ]])

    -- A soft round glow texture used for lights.
    local size = 64
    local glow = love.image.newImageData(size, size)
    glow:mapPixel(function(x, y)
        local dx, dy = (x + 0.5) / size * 2 - 1, (y + 0.5) / size * 2 - 1
        local d = math.min(1, math.sqrt(dx * dx + dy * dy))
        local a = (1 - d) ^ 2
        return a, a, a, 1
    end)
    assets.glow = love.graphics.newImage(glow)
    assets.glow:setFilter("linear", "linear")
end

-- Play a random sound from a group with a slightly random pitch.
function assets.play(name, volume, pitchVariation)
    local list = assets.sfx[name]
    if not list or #list == 0 then return end
    local src = list[love.math.random(#list)]:clone()
    src:setVolume(volume or 1)
    src:setPitch(1 + (love.math.random() * 2 - 1) * (pitchVariation or 0.1))
    src:play()
end

function assets.jingle(name, volume)
    local src = assets.music[name]
    src:stop()
    src:setVolume(volume or 0.6)
    src:play()
end

-- Draw a tile. By default its origin is the bottom-center, which is where
-- a character's feet are. Scaling then squashes "into the floor".
function assets.draw(id, x, y, r, sx, sy, ox, oy)
    love.graphics.draw(assets.sheet, assets.quads[id], x, y, r or 0, sx or 1, sy or 1, ox or 8, oy or 16)
end

-- Draw a tile with a white flash on top (amount 0..1).
function assets.drawFlash(amount, ...)
    if amount > 0 then
        love.graphics.setShader(assets.flashShader)
        assets.flashShader:send("amount", amount)
        assets.draw(...)
        love.graphics.setShader()
    else
        assets.draw(...)
    end
end

-- Soft blob shadow under a character. `z` is height above the floor.
function assets.shadow(x, y, w, z)
    local s = 1 / (1 + (z or 0) * 0.04)
    love.graphics.setColor(0, 0, 0, 0.35 * s)
    love.graphics.ellipse("fill", math.floor(x + 0.5), math.floor(y + 0.5), w * s, w * 0.4 * s)
    love.graphics.setColor(1, 1, 1, 1)
end

return assets
