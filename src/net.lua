-- net.lua: two players over LAN, in LOCKSTEP.
--
-- Both computers run the exact same game. Every 1/60 s tick each side
-- sends the other its buttons for that tick, and nobody steps the game
-- until it has both players' buttons. Same random seed + same buttons
-- + same fixed step = same game on both screens. Inputs are sent DELAY
-- ticks ahead so the network trip (a few ms on LAN) is hidden.
--
-- Finding each other: the host shouts "tinycrawl" on the LAN every
-- second (UDP broadcast); the joiner listens and connects to whoever
-- shouted. `love . join 192.168.1.5` skips the search.
--
-- ponytail: no desync recovery. Same OS/CPU on both sides stays in
-- sync; if it ever drifts, add a periodic checksum + host snapshot.
local enet = require("enet")
local socket = require("socket")
local input = require("src.input")

local net = {}
local PORT, FIND_PORT = 22122, 22123
local STEP, DELAY = 1 / 60, 3
local ACTIONS = { "up", "down", "left", "right", "attack", "dash", "start", "pause", "swap" }

net.active = false   -- in a networked run
net.status = nil     -- text shown on the title screen

local host, peer, finder, isHost, findT
local tick, acc, pend, mine, theirs, game

-- A frame is one tick of one player's buttons. It travels as text and
-- BOTH sides use the decoded text, so rounding is identical everywhere.
local function encode()
    local d, p = {}, {}
    for _, a in ipairs(ACTIONS) do
        if input.isDown(a) then d[#d + 1] = a end
        if pend[a] then p[#p + 1] = a end
    end
    pend = {}
    local mx, my = input.move()
    local ax, ay = 0, 0
    local mode = input.mode == "mouse" and "m" or "s"
    if mode == "m" then
        ax, ay = input.mouseX, input.mouseY
    else
        local x, y = input.aim(0, 0)
        if x then ax, ay = x, y else mode = "n" end
    end
    return string.format("%s;%s;%.3f;%.3f;%.3f;%.3f;%s",
        table.concat(d, ","), table.concat(p, ","), mx, my, ax, ay, mode)
end

local function decode(s)
    local d, p, mx, my, ax, ay, mode = s:match("^(.-);(.-);(.-);(.-);(.-);(.-);(.-)$")
    local f = { d = {}, p = {}, mx = tonumber(mx), my = tonumber(my), ax = tonumber(ax), ay = tonumber(ay), mode = mode }
    for a in d:gmatch("[^,]+") do f.d[a] = true end
    for a in p:gmatch("[^,]+") do f.p[#f.p + 1] = a end
    return f
end
local EMPTY = ";;0;0;0;0;n"

-- A controller (same shape as input.padController) fed by frames.
local function controller(isLocal)
    local c = { buffer = {}, f = decode(EMPTY) }
    function c.apply(f)
        for a, t in pairs(c.buffer) do c.buffer[a] = t - STEP end
        c.f = f
        for _, a in ipairs(f.p) do c.buffer[a] = 0.15 end
    end
    function c.isDown(a) return c.f.d[a] == true end
    function c.consume(a)
        if c.buffer[a] and c.buffer[a] > 0 then c.buffer[a] = nil return true end
        return false
    end
    function c.move() return c.f.mx, c.f.my end
    function c.aim(fx, fy)
        local f = c.f
        if f.mode == "m" then
            local dx, dy = f.ax - fx, f.ay - fy
            if dx * dx + dy * dy > 4 then return dx, dy end
        elseif f.mode == "s" then
            return f.ax, f.ay
        end
    end
    function c.rumble(s, d) if isLocal then input.rumble(s, d) end end
    return c
end

local function begin(seed)
    net.active, net.status = true, nil
    tick, acc, pend, mine, theirs = 0, 0, {}, {}, {}
    for t = 0, DELAY - 1 do mine[t], theirs[t] = decode(EMPTY), decode(EMPTY) end
    net.ctl = { controller(isHost), controller(not isHost) }
    input.p2, input.p2pad = nil, nil
    love.math.setRandomSeed(seed)
    game.time = 0
    game.newRun()
    game.state = "play"
    game.iris = { phase = "in", t = 0 }
end

function net.stop(msg)
    if peer then peer:disconnect_now() end
    if host then host:destroy() end
    if finder then finder:close() end
    host, peer, finder = nil, nil, nil
    local was = net.active
    net.active, net.status = false, msg
    if was then
        game.state = "title"
        game.newRun()
        game.room.props = {}
    end
end

function net.host(g)
    game = g
    net.stop()
    host = enet.host_create("*:" .. PORT, 1)
    if not host then net.status = "can't host: port " .. PORT .. " busy" return end
    isHost, findT = true, 0
    finder = socket.udp()
    finder:setoption("broadcast", true)
    net.status = "hosting... waiting for player 2 (Esc cancels)"
end

function net.join(g, ip)
    game = g
    net.stop()
    host = enet.host_create(nil, 1)
    isHost = false
    if ip then
        peer = host:connect(ip .. ":" .. PORT)
        net.status = "joining " .. ip .. "..."
    else
        finder = socket.udp()
        finder:settimeout(0)
        if not finder:setsockname("*", FIND_PORT) then net.status = "can't search: port busy" return end
        net.status = "looking for a game on the LAN... (Esc cancels)"
    end
end

function net.busy() return host ~= nil end

-- Called every frame instead of game.update while hosting/joining/playing.
-- Returns false when the caller should run game.update itself (lobby).
function net.update(dt)
    -- host: shout; joiner: listen
    if finder and isHost then
        findT = findT - dt
        if findT <= 0 then findT = 1 finder:sendto("tinycrawl", "255.255.255.255", FIND_PORT) end
    elseif finder then
        local msg, ip = finder:receivefrom()
        if msg == "tinycrawl" and not peer then
            peer = host:connect(ip .. ":" .. PORT)
            net.status = "joining " .. ip .. "..."
        end
    end

    local ev = host:service(0)
    while ev do
        if ev.type == "connect" and isHost then
            peer = ev.peer
            local seed = os.time()
            peer:send("S" .. seed)
            if finder then finder:close() finder = nil end
            begin(seed)
        elseif ev.type == "receive" then
            local seed = ev.data:match("^S(%d+)$")
            if seed then
                if finder then finder:close() finder = nil end
                begin(tonumber(seed))
            else
                local t, rest = ev.data:match("^(%d+)|(.*)$")
                if t then theirs[tonumber(t)] = decode(rest) end
            end
        elseif ev.type == "disconnect" then
            net.stop("player 2 left")
            return false
        end
        if not host then return false end
        ev = host:service(0)
    end
    if not net.active then return false end

    for a in pairs(input.pressed) do pend[a] = true end
    acc = math.min(acc + dt, STEP * 8)
    while acc >= STEP do
        local ahead = tick + DELAY
        if not mine[ahead] then
            local s = encode()
            mine[ahead] = decode(s)
            peer:send(ahead .. "|" .. s)
        end
        if not theirs[tick] then break end   -- wait for the other side
        local a, b = mine[tick], theirs[tick]
        if not isHost then a, b = b, a end   -- player 1 is always the host
        net.ctl[1].apply(a)
        net.ctl[2].apply(b)
        mine[tick], theirs[tick] = nil, nil
        game.update(STEP)
        if not net.active then break end
        tick, acc = tick + 1, acc - STEP
    end
    return true
end

return net
