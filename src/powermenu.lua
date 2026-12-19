-- powermenu.lua: the POWERS screen. Pauses the game and shows every power:
-- the ones you own are lit up, the others are dim.
local assets = require("src.assets")
local input = require("src.input")
local util = require("src.util")
local powers = require("src.powers")
local roulette = require("src.roulette")

local menu = { sel = 1 }

local COLS, STEP = 9, 30        -- icons per row, pixels between them
local LEFT, TOP, HALF = 40, 46, 12

-- Center of slot number i.
local function slotPos(i)
    return LEFT + (i - 1) % COLS * STEP, TOP + math.floor((i - 1) / COLS) * STEP
end

-- Which slot is at (x, y)? nil if none. Used by the mouse and by touch.
function menu.slotAt(x, y)
    for i = 1, #powers.list do
        local sx, sy = slotPos(i)
        if math.abs(x - sx) <= HALF + 3 and math.abs(y - sy) <= HALF + 3 then return i end
    end
end

function menu.open(game)
    menu.from = game.state          -- go back here when closing (play or paused)
    game.state = "powers"
    input.buffer = {}
    -- start on the newest power you won
    local newest = game.powers.order[#game.powers.order]
    for i, d in ipairs(powers.list) do
        if d.id == newest then menu.sel = i end
    end
    assets.play("select", 0.4)
end

function menu.close(game)
    game.state = menu.from
    input.buffer = {}
    assets.play("select", 0.3, 0, 0.8)
end

function menu.update(game)
    local before, n = menu.sel, #powers.list
    if input.consume("left") then menu.sel = (menu.sel - 2) % n + 1 end
    if input.consume("right") then menu.sel = menu.sel % n + 1 end
    if input.consume("up") then menu.sel = (menu.sel - 1 - COLS) % n + 1 end
    if input.consume("down") then menu.sel = (menu.sel - 1 + COLS) % n + 1 end

    local over = input.mode == "mouse" and menu.slotAt(input.mouseX, input.mouseY)
    if over then menu.sel = over end
    if menu.sel ~= before then assets.play("select", 0.2) end

    -- read them all first: one click can count as two actions
    local press = false
    for _, a in ipairs({ "attack", "start" }) do press = input.consume(a) or press end
    local close = false
    for _, a in ipairs({ "powers", "pause", "dash" }) do close = input.consume(a) or close end
    if close or (press and not over) then menu.close(game) end
end

function menu.draw(game)
    local S, p = game.powers, game.player
    local center = roulette.center
    love.graphics.setColor(0.03, 0.02, 0.06, 0.88)
    love.graphics.rectangle("fill", 0, 0, 320, 180)
    center("POWERS", 8, assets.bigFont, { 1, 0.85, 0.45 })

    for i, d in ipairs(powers.list) do
        local x, y = slotPos(i)
        local owned = S.n[d.id] or 0
        roulette.slot(d, x, y, 2, owned > 0 and 1 or 0.2)
        if i == menu.sel then
            -- white corners that breathe in and out
            local r = HALF + 3 + math.floor(math.sin(love.timer.getTime() * 6) + 0.5)
            love.graphics.setColor(1, 1, 1)
            for sx = -1, 1, 2 do
                for sy = -1, 1, 2 do
                    love.graphics.rectangle("fill", x + sx * r - (sx > 0 and 4 or 0), y + sy * r - (sy > 0 and 1 or 0), 4, 1)
                    love.graphics.rectangle("fill", x + sx * r - (sx > 0 and 1 or 0), y + sy * r - (sy > 0 and 4 or 0), 1, 4)
                end
            end
        end
        if owned > 1 then
            local str = "x" .. owned
            local w = assets.font:getWidth(str)
            love.graphics.setFont(assets.font)
            love.graphics.setColor(0.05, 0.03, 0.08, 0.9)
            love.graphics.rectangle("fill", x + HALF - w, y + HALF - 7, w + 2, 9)
            love.graphics.setColor(1, 0.95, 0.7)
            love.graphics.print(str, x + HALF - w + 1, y + HALF - 8)
        end
    end

    -- details of the selected power
    local d = powers.list[menu.sel]
    local owned = S.n[d.id] or 0
    local color = powers.rarities[d.rarity].color
    center(d.name, 96, assets.bigFont, color)
    center(d.rarity .. ": " .. d.desc, 115, assets.font, { 0.85, 0.83, 0.92 })
    if owned > 0 then
        center("level " .. owned .. ": " .. d.now(owned, S), 126, assets.font, { 1, 0.9, 0.5 })
    else
        center("not found yet this run", 126, assets.font, { 0.5, 0.47, 0.6 })
    end

    -- how you're doing
    center(("health %d/%d    sword %d    speed %d%%"):format(p.hp, p.maxHp, util.showDamage(1 + 0.5 * game.has("blade")),
        math.floor(100 * powers.speed(game.has("boots")) + 0.5)), 142, assets.font, { 0.6, 0.85, 0.65 })
    center(("gold %d    next gold chest %d"):format(game.gold, game.chestCost), 152, assets.font, { 1, 0.85, 0.4 })
    center(input.device == "touch" and "tap outside to close" or input.label("powers") .. " to close", 166,
        assets.font, { 0.55, 0.5, 0.65 })
    love.graphics.setColor(1, 1, 1)
end

return menu
