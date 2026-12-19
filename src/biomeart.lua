-- biomeart.lua: pictures for the desert and the snow, made when the game
-- starts. Two ways:
--   * drawn here as text, one letter per pixel (try changing the cactus!)
--   * taken from the other sheets with new colors, like the snowy tree
-- They all go into one picture, and get tile numbers from 400 up.
local art = {}

art.ids = { sand = 400, sandDots = 401, sandWaves = 402, snow = 403, snowDots = 404, ice = 405, iceShine = 406,
    cactus = 407, boulder = 408, skull = 409, pine = 410, dryBush = 411, snowFern = 412,
    sandSlime = 413, scorpion = 414, redBat = 415, iceSlime = 416, snowSpider = 417, spirit = 418 }
local COLS, ROWS = 8, 3

local COLORS = {
    O = { 0.25, 0.15, 0.19 },                                                           -- outline
    G = { 0.33, 0.62, 0.35 }, L = { 0.55, 0.8, 0.45 },                                  -- cactus
    W = { 0.92, 0.95, 0.98 }, S = { 0.68, 0.76, 0.86 }, D = { 0.45, 0.53, 0.66 },       -- snow, stone, bone
}
art.drawings = {
    cactus = {
        "................",
        "......OOOO......",
        ".....OGGLGO.....",
        ".....OGLGGO.OO..",
        ".OO..OGGGGOOGLO.",
        "OGLO.OGLGGOOGGO.",
        "OGGO.OGGGGOOGGO.",
        "OGGOOOGGLGOGGGO.",
        "OGGGGGGGGGGGGO..",
        ".OGGGGGLGGGOO...",
        "..OOOOGGGGO.....",
        ".....OGLGGO.....",
        ".....OGGGGO.....",
        ".....OGGLGO.....",
        ".....OGGGGO.....",
        "......OOOO......",
    },
    boulder = {
        "................",
        "................",
        "................",
        "................",
        ".....OOOOOO.....",
        "...OOWWWWWWOO...",
        "..OWWWWWWWWWWO..",
        ".OWWWWSSWWWWWSO.",
        ".OSWWSSDDSWWSSO.",
        "OSSSSSDDDDSSSSDO",
        "OSSDSSSDDSSSDDDO",
        "OSDDSSSSSSSDDDDO",
        "ODDDDSSSSDDDDDDO",
        ".ODDDDDDDDDDDDO.",
        "..OOOOOOOOOOOO..",
        "................",
    },
    skull = {
        "................",
        "................",
        "................",
        "................",
        "................",
        "................",
        ".....OOOOOO.....",
        "....OWWWWWWO....",
        "...OWWWWWWWWO...",
        "...OWOOWWOOWO...",
        "...OWOOWWOOWO...",
        "...OWWWOOWWWO...",
        "....OSWWWWSO....",
        "....OWOWOWOO....",
        ".....OOOOOO.....",
        "................",
    },
}

function art.make(dungeon, town)
    local out = love.image.newImageData(COLS * 16, ROWS * 16)
    -- own random numbers: the dots should look the same every time
    local rng = love.math.newRandomGenerator(11)
    local function put(id, x, y, c, a)
        local i = id - 400
        out:setPixel(i % COLS * 16 + x, math.floor(i / COLS) * 16 + y, c[1], c[2], c[3], a or 1)
    end

    local function ground(name, base, dots, count)
        for y = 0, 15 do for x = 0, 15 do put(art.ids[name], x, y, base) end end
        for _ = 1, count do
            put(art.ids[name], rng:random(1, 14), rng:random(1, 14), dots[rng:random(#dots)])
        end
    end
    local sand, dark, light = { 0.87, 0.69, 0.43 }, { 0.78, 0.58, 0.35 }, { 0.95, 0.8, 0.55 }
    ground("sand", sand, { dark }, 2)
    ground("sandDots", sand, { dark, light }, 14)
    ground("sandWaves", sand, { light }, 2)
    for x = 2, 13 do
        local up = math.floor(math.sin(x * 0.8) + 0.5)
        put(art.ids.sandWaves, x, 5 + up, dark)
        put(art.ids.sandWaves, x, 11 - up, dark)
    end
    local snow, shade = { 0.78, 0.85, 0.93 }, { 0.68, 0.77, 0.88 }
    ground("snow", snow, { shade }, 2)
    ground("snowDots", snow, { shade, { 0.9, 0.95, 1 } }, 14)
    local ice, shine = { 0.5, 0.72, 0.88 }, { 0.78, 0.92, 1 }
    ground("ice", ice, { { 0.45, 0.66, 0.83 } }, 8)
    ground("iceShine", ice, { { 0.45, 0.66, 0.83 } }, 4)
    for i = 0, 6 do
        put(art.ids.iceShine, 4 + i, 10 - i, shine)
        if i < 4 then put(art.ids.iceShine, 8 + i, 12 - i, shine) end
    end

    for name, rows in pairs(art.drawings) do
        for y, row in ipairs(rows) do
            for x = 1, 16 do
                local c = COLORS[row:sub(x, x)]
                if c then put(art.ids[name], x - 1, y - 1, c) end
            end
        end
    end

    -- copy a tile with new colors. Dark pixels are the outline: they stay.
    local function recolor(name, sheet, tile, change)
        for y = 0, 15 do
            for x = 0, 15 do
                local r, g, b, a = sheet:getPixel(tile % 12 * 16 + x, math.floor(tile / 12) * 16 + y)
                local bright = math.max(r, g, b)
                local c = { r, g, b }
                if bright > 0.35 then c = change(bright, x, y) end
                if a > 0 then put(art.ids[name], x, y, c, a) end
            end
        end
    end
    local function paint(r, g, b)
        return function(bright) return { math.min(1, r * bright * 1.1), math.min(1, g * bright * 1.1), math.min(1, b * bright * 1.1) } end
    end
    recolor("pine", town, 28, function(bright, x, y)
        -- snow on top, with a ragged edge; green shows underneath
        if y < 8 + (x * 5 % 4) then return bright > 0.7 and { 0.95, 0.98, 1 } or { 0.76, 0.86, 0.95 } end
        return { 0.25 * bright, 0.62 * bright, 0.58 * bright }
    end)
    recolor("dryBush", town, 17, paint(0.85, 0.6, 0.35))
    recolor("snowFern", town, 17, paint(0.85, 0.95, 1.1))
    recolor("sandSlime", dungeon, 108, paint(1, 0.72, 0.35))
    recolor("iceSlime", dungeon, 108, paint(0.55, 0.85, 1.1))
    recolor("scorpion", dungeon, 122, paint(1.15, 0.8, 0.3))
    recolor("snowSpider", dungeon, 122, paint(0.95, 1.05, 1.2))
    recolor("redBat", dungeon, 120, paint(0.9, 0.35, 0.3))
    recolor("spirit", dungeon, 121, paint(0.6, 0.8, 1.1))

    local quads = {}
    for _, id in pairs(art.ids) do
        local i = id - 400
        quads[id] = love.graphics.newQuad(i % COLS * 16, math.floor(i / COLS) * 16, 16, 16, COLS * 16, ROWS * 16)
    end
    return love.graphics.newImage(out), quads
end

return art
