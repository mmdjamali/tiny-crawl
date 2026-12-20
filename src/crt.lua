-- crt.lua: an old-TV ("CRT") look, applied when the small 320x180 game
-- image is scaled up to the window.
--
-- A SHADER is a tiny program that runs on the graphics card once for
-- every pixel on screen. LÖVE shaders are written in GLSL. The `effect`
-- function below gets a screen position and returns that pixel's color.
--
-- Effects, in order:
--   curvature        the glass bulges, so the picture bends at the edges
--   sharp sampling   pixels stay crisp but without jagged edges on the curve
--   color fringing   red and blue drift apart slightly toward the edges
--   glow (bloom)     bright things bleed light into their neighbours
--   scanlines        dark gaps between rows of game pixels
--   phosphor mask    tiny red/green/blue stripes, like real TV glass
--   vignette         corners are darker
--   flicker          very faint brightness wobble
--   power-on         dot -> line -> picture, like switching on an old TV
local crt = {}

crt.enabled = true
local big               -- see crt.draw
crt.power = 0          -- 0 = off, 1 = fully on (animates)
local SETTINGS = "settings.txt"

local shader = love.graphics.newShader([[
    extern vec2 texSize;       // game resolution (320x180)
    extern vec2 outSize;       // size it's drawn at on screen
    extern number time;
    extern number power;       // power-on animation 0..1
    extern number maskStrength;

    const float PI = 3.14159265;

    // Bend the picture like curved glass.
    vec2 warp(vec2 uv) {
        vec2 c = uv * 2.0 - 1.0;
        c *= vec2(1.0 + c.y * c.y * 0.035, 1.0 + c.x * c.x * 0.05);
        return c * 0.5 + 0.5;
    }

    // "Sharp bilinear": look up the nearest game pixel, but blend over
    // ~1 screen pixel at its edges so the curved picture isn't jaggy.
    vec3 sharp(Image tex, vec2 uv) {
        vec2 p = uv * texSize;
        float s = outSize.x / texSize.x;     // screen pixels per game pixel
        // distance from the pixel's center; inside the "flat" region we
        // snap to the center, only the last screen pixel blends
        vec2 d = fract(p) - 0.5;
        float inner = 0.5 - 0.5 / s;
        vec2 f = (d - clamp(d, -inner, inner)) * s + 0.5;
        return Texel(tex, (floor(p) + f) / texSize).rgb;
    }

    vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen) {
        // POWER-ON: squash the picture into a line, then open it up
        float sx = clamp(power * 5.0, 0.003, 1.0);
        float sy = clamp((power - 0.2) / 0.8, 0.006, 1.0);
        sy = sy * sy * (3.0 - 2.0 * sy);
        uv = vec2(0.5 + (uv.x - 0.5) / sx, 0.5 + (uv.y - 0.5) / sy);

        vec2 w = warp(uv);
        if (w.x < 0.0 || w.x > 1.0 || w.y < 0.0 || w.y > 1.0) {
            return vec4(0.0, 0.0, 0.0, 1.0);
        }

        // COLOR FRINGING: red and blue sampled slightly apart, more at the edges
        float ca = (w.x - 0.5) * 0.0018;
        vec3 col;
        col.r = sharp(tex, w + vec2(ca, 0.0)).r;
        col.g = sharp(tex, w).g;
        col.b = sharp(tex, w - vec2(ca, 0.0)).b;

        // GLOW: average the neighbours and add their bright parts
        vec2 o = 1.5 / texSize;
        vec3 blur = sharp(tex, w + vec2(o.x, 0.0)) + sharp(tex, w - vec2(o.x, 0.0))
                  + sharp(tex, w + vec2(0.0, o.y)) + sharp(tex, w - vec2(0.0, o.y));
        col += max(blur * 0.25 - 0.45, 0.0) * 0.4;

        // SCANLINES: darker at the top/bottom of each game pixel row.
        // Bright pixels "bloom" over the gap, just like a real tube.
        float row = fract(w.y * texSize.y);
        float scan = 0.62 + 0.38 * sin(row * PI);
        float lum = dot(col, vec3(0.3, 0.59, 0.11));
        col *= mix(scan, 1.0, lum * 0.45);

        // PHOSPHOR MASK: repeating R / G / B columns
        float m = mod(screen.x, 3.0);
        vec3 mask = m < 1.0 ? vec3(1.0, 0.7, 0.7) : (m < 2.0 ? vec3(0.7, 1.0, 0.7) : vec3(0.7, 0.7, 1.0));
        col *= mix(vec3(1.0), mask, maskStrength);

        // VIGNETTE: darker corners, plus a soft rounded edge to the glass
        float vig = 16.0 * w.x * w.y * (1.0 - w.x) * (1.0 - w.y);
        col *= pow(vig, 0.18);
        vec2 edge = smoothstep(0.0, 0.006, w) * smoothstep(0.0, 0.006, 1.0 - w);
        col *= edge.x * edge.y;

        // brightness makeup (scanlines + mask darken things) and FLICKER
        col *= 1.2 + 0.012 * sin(time * 110.0);

        // extra bright while the tube warms up
        col *= 1.0 + (1.0 - power) * 2.5;

        return vec4(col, 1.0) * color;
    }
]])

function crt.load()
    -- look before reading: in a browser, reading a missing file is a crash
    local data = love.filesystem.getInfo(SETTINGS) and love.filesystem.read(SETTINGS)
    local system = love.system.getOS()
    -- phones: off by default (it's a heavy shader), can be turned on in pause
    if system == "Android" or system == "iOS" then crt.enabled = false end
    if data then crt.enabled = data:find("crt=on") ~= nil end
    crt.power = 0
end

local function save()
    pcall(love.filesystem.write, SETTINGS, "crt=" .. (crt.enabled and "on" or "off") .. "\n")
end

function crt.toggle()
    crt.enabled = not crt.enabled
    crt.power = 0          -- replay the power-on animation
    save()
end

function crt.update(dt)
    crt.power = math.min(1, crt.power + dt / 0.6)
end

-- Draw the game canvas to the screen, with or without the CRT look.
function crt.draw(canvas, x, y, scale)
    if not crt.enabled then
        canvas:setFilter("nearest", "nearest")
        local n = math.ceil(scale)
        if n == scale then
            love.graphics.draw(canvas, x, y, 0, scale, scale)
            return
        end
        -- At 5.5x some pixels would be 5 wide and others 6. So we go up to 6x
        -- first, then shrink that a little: only the edges get blended.
        local w, h = canvas:getDimensions()
        if not big or big:getWidth() ~= w * n then
            if big then big:release() end
            big = love.graphics.newCanvas(w * n, h * n)
            big:setFilter("linear", "linear")
        end
        love.graphics.setCanvas(big)
        love.graphics.setBlendMode("replace", "premultiplied")
        love.graphics.draw(canvas, 0, 0, 0, n, n)
        love.graphics.setBlendMode("alpha")
        love.graphics.setCanvas()
        love.graphics.draw(big, x, y, 0, scale / n, scale / n)
        return
    end
    local w, h = canvas:getDimensions()
    -- smooth filtering is needed for the "sharp" sampling trick above
    canvas:setFilter("linear", "linear")
    shader:send("texSize", { w, h })
    shader:send("outSize", { w * scale, h * scale })
    shader:send("time", love.timer.getTime())
    shader:send("power", crt.power)
    -- the RGB stripes need enough screen pixels, or they make ugly patterns
    shader:send("maskStrength", scale >= 3 and 0.18 or 0)
    love.graphics.setShader(shader)
    love.graphics.draw(canvas, x, y, 0, scale, scale)
    love.graphics.setShader()
end

return crt
