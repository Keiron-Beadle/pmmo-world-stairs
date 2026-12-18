-- The climb. Your own character stands on a pad with the camera behind them, and
-- the stairs are world panels that slide down past them. Key presses move this
-- local copy at once and the server confirms them a moment later. If the two
-- disagree, the server wins. Client scripts have no remainder operator, so
-- n - floor(n / 2) * 2 reads the lowest bit.
local run = 0
local step = 0
local facing = 1
local failed = false
local failTime = 0
local drop = 0 -- seconds spent falling, after the moment of hanging
local left = 0
local quiet = 0
local bits = 0 -- the server's window, moved up to our own step
local coins = 0

-- Animation only.
local slide = 1
local sparkle = 1
local rush = 0

-- Panels are 320 pixels across 8 metres, so 40 pixels is a metre.
local RUN = 36
local RISE = 24
local ahead = {} -- one entry for each step drawn beyond the current one
table.insert(ahead, 1)
table.insert(ahead, 2)
table.insert(ahead, 3)
table.insert(ahead, 4)
table.insert(ahead, 5)
table.insert(ahead, 6)
table.insert(ahead, 7)

hook.Add("Input", "Stairs.press", function(key, pressed)
    local game = view.data
    if not pressed or failed or not game.run or game.limit == 0 or game.run ~= run then return end
    if key ~= "F" and key ~= "C" then return end
    if step - game.step > 3 then return end
    local path = math.floor(bits / 16)
    if quiet < 0.19 then rush = 1 end -- the host drops presses beyond five a second
    quiet = 0
    if key == "C" then facing = 1 - facing end
    if path - math.floor(path / 2) * 2 == facing then
        step = step + 1
        bits = math.floor(bits / 2)
        coins = math.floor(coins / 2)
        slide = 0
        left = game.limit
        local here = math.floor(coins / 16)
        if here > math.floor(here / 2) * 2 then sparkle = 0 end
    else
        failed = true
        failTime = 0
    end
end)

hook.Add("Update", "Stairs.sync", function(dt)
    local game = view.data
    if not game.run then
        run = 0
        return
    end
    quiet = quiet + dt
    failTime = failTime + dt
    slide = math.min(1, slide + dt * 8)
    sparkle = math.min(1, sparkle + dt * 1.6)
    rush = math.max(0, rush - dt * 2)

    local reset = false
    if game.run ~= run then
        run = game.run
        reset = true
    elseif game.limit == 0 then -- falling
        if not failed then
            failed = true
            failTime = 0
        end
        step = game.step
        facing = game.facing
    elseif game.step > step then
        reset = true
    elseif quiet > 0.8 and (failed or step ~= game.step or facing ~= game.facing) then
        reset = true
    end
    if reset then
        step = game.step
        facing = game.facing
        failed = false
        left = game.limit
        slide = 1
    end
    if step > 0 and not failed then left = math.max(0, left - dt) end
    drop = 0
    if failed then drop = math.max(0, failTime - shared.HANG) end

    local lead = step - game.step
    local skip = 1
    if lead == 1 then
        skip = 2
    elseif lead == 2 then
        skip = 4
    elseif lead == 3 then
        skip = 8
    elseif lead == 4 then
        skip = 16
    end
    bits = math.floor(game.bits / skip)
    coins = math.floor(game.coins / skip)
end)

-- The camera sits behind the climber and dips on each jump, which reads as a hop.
hook.Add("Render", "Stairs.camera", function(dt)
    local game = view.data
    if not game.run then return end
    input.lock()
    camera.set(game.px, 2.2 - slide * (1 - slide) * 0.8, game.pz, 0, 0, 8, 0)
end)

-- Each pad has a low and a high panel. Only your own pad's panels show your stairs.
hook.Add("DrawWorld", "Stairs.steps", function(entity)
    local stage = entity.Stage
    local game = view.data
    if not stage or not game.run or game.run ~= run or stage.pad ~= game.pad or drop > 0 then return end
    draw.billboard(0.7 + stage.row * 2.4, 8)
    local trim = game.trim
    local q = math.floor(bits / 16)
    local k = math.floor(coins / 32)
    local came = (math.floor(bits / 8) - q * 2) * 2 - 1
    local gem = (math.floor(step / 5) + 1) * 5 - step -- steps up to the next gem spot
    local ease = (1 - slide) * (1 - slide)
    local x = 160 + ease * came * RUN
    local y = 76 + stage.row * 96 - ease * RISE -- the climber's feet
    if failed then x = x + math.sin(failTime * 40) * 3 end
    draw.rect(x - 17, y, 34, 8, trim)
    draw.rect(x - 17, y, 34, 3, "ffffff")
    for i, _ in ipairs(ahead) do
        local half = math.floor(q / 2)
        x = x + ((q - half * 2) * 2 - 1) * RUN
        y = y - RISE
        q = half
        half = math.floor(k / 2)
        if y > -8 and y < 96 then
            draw.rect(x - 15, y, 30, 7, trim)
            draw.rect(x - 15, y + 3, 30, 4, "00000058")
            if k > half * 2 then
                draw.circle(x, y - 10, 6, (i == gem or i == gem + 5) and "f07cff" or "ffd92e")
            end
        end
        k = half
    end
end)

hook.Add("Draw", "Stairs.climb", function()
    local game = view.data
    if not game.run or game.run ~= run then return end
    local w = view.width
    local h = view.height
    local cx = w / 2

    if sparkle < 1 and not failed then
        draw.text(cx - 34, h * 0.5 - sparkle * 40, "+ coins", 22, "ffe14a")
    end

    -- Step count, stamina and help.
    local wide = 16
    if step >= 10 then wide = 32 end
    if step >= 100 then wide = 48 end
    if step >= 1000 then wide = 64 end
    local share = 1
    if step > 0 and not failed then share = math.clamp(left / game.limit, 0, 1) end
    draw.text(cx - wide + 3, 69, game.count, 58, "00000050")
    draw.text(cx - wide, 66, game.count, 58, "ffffff")
    draw.rect(cx - 154, 82, 308, 18, "14102cb0")
    draw.rect(cx - 150, 86, 300 * share, 10, share < 0.35 and "ff5a4f" or "8df06a")
    draw.text(18, 134, game.stats, 16, "ffffff")
    if drop > 0 then
        draw.text(cx - 52, h * 0.3, "Falling!", 30, "ff8a80")
    elseif step < 6 or failed then
        draw.rect(cx - 236, h - 52, 472, 36, "14102cb0")
        draw.text(cx - 214, h - 28, "[F]  Jump ahead      [C]  Turn and jump      [X]  Get off", 16, "ffffff")
    elseif rush > 0 then
        draw.text(cx - 110, h - 28, "Too fast! Ease off a little", 18, "ffd92e")
    end

    -- A red jolt on a miss.
    if failed and drop == 0 then draw.rect(0, 0, w, h, "ff3b3030") end
end)
