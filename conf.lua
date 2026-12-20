-- conf.lua runs before anything else. It configures the window and engine.
function love.conf(t)
    t.identity = "tiny-crawl"      -- name of the save folder
    t.version = love._os == "Web" and "11.4" or "11.5"      -- the web player is a bit older
    t.window.title = "Tiny Crawl"
    t.window.width = 1280          -- 4x our 320x180 game resolution
    t.window.height = 720
    t.window.minwidth = 320
    t.window.minheight = 180
    t.window.resizable = true
    t.window.vsync = 1

    -- parts of LÖVE this game doesn't use: skip loading them
    t.modules.physics = false
    t.modules.video = false

    -- phones and tablets: fill the screen
    if love._os == "Android" or love._os == "iOS" then
        t.window.fullscreen = true
        t.window.resizable = false
        t.window.usedpiscale = false   -- count real pixels, so ours stay sharp
    end
end
