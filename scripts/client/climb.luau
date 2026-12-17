-- The climber's own view. Key presses move this local copy at once and the server
-- confirms them a moment later. If the two disagree, the server wins.
-- Client scripts have no loops, so the stairs are drawn one by one. They have no
-- remainder operator either, so n - floor(n / 2) * 2 reads the lowest bit.
local run = 0
local step = 0
local facing = 1
local failed = false
local failTime = 0
local drop = 0 -- seconds spent falling, after the moment of hanging
local left = 0
local slide = 1
local quiet = 0
local bits = 0  -- the server's window, moved up to our own step
local coins = 0

hook.Add("Input", "Stairs.press", function(key, pressed)
    local game = view.data
    if not pressed or failed or game.phase ~= "climb" or game.run ~= run then return end
    if key ~= "F" and key ~= "C" then return end
    if step - game.step > 5 then return end
    local path = math.floor(bits / 16)
    quiet = 0
    if key == "C" then facing = 1 - facing end
    if path - math.floor(path / 2) * 2 == facing then
        step = step + 1
        bits = math.floor(bits / 2)
        coins = math.floor(coins / 2)
        slide = 0
        left = game.limit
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
    slide = math.min(1, slide + dt * 9)
    failTime = failTime + dt
    local reset = false
    if game.run ~= run then
        run = game.run
        reset = true
    elseif game.phase == "fall" then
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

    bits = game.bits
    coins = game.coins
    local ahead = step - game.step
    if ahead >= 1 then bits = math.floor(bits / 2) coins = math.floor(coins / 2) end
    if ahead >= 2 then bits = math.floor(bits / 2) coins = math.floor(coins / 2) end
    if ahead >= 3 then bits = math.floor(bits / 2) coins = math.floor(coins / 2) end
    if ahead >= 4 then bits = math.floor(bits / 2) coins = math.floor(coins / 2) end
    if ahead >= 5 then bits = math.floor(bits / 2) coins = math.floor(coins / 2) end
    if ahead >= 6 then bits = math.floor(bits / 2) coins = math.floor(coins / 2) end
end)

-- Three panels stacked on the pad make one tall canvas, 40 pixels to a unit.
-- Steps rise one unit at a time, so the one two above clears the climber's head.
-- Each call draws the steps that cross its own panel.
hook.Add("DrawWorld", "Stairs.steps", function(entity)
    local game = view.data
    local rail = entity.Rail
    if not rail or not game.run or game.run ~= run or rail.pad ~= game.pad then return end
    draw.billboard(rail.strip * 2.4 + 1, 8)
    local feet = 88 + rail.strip * 96
    local glow = "ffd35c"
    local core = "fffbe8"

    if drop > 0 then
        -- Steps rush past on the way down.
        local travel = drop * 400
        travel = travel - math.floor(travel / 280) * 280
        local f = feet - travel
        if f > -8 and f < 104 then draw.rect(110, f, 32, 5, glow) end
        f = f - 56
        if f < feet - 280 then f = f + 280 end
        if f > -8 and f < 104 then draw.rect(178, f, 32, 5, glow) end
        f = f - 56
        if f < feet - 280 then f = f + 280 end
        if f > -8 and f < 104 then draw.rect(212, f, 32, 5, glow) end
        f = f - 56
        if f < feet - 280 then f = f + 280 end
        if f > -8 and f < 104 then draw.rect(178, f, 32, 5, glow) end
        f = f - 56
        if f < feet - 280 then f = f + 280 end
        if f > -8 and f < 104 then draw.rect(76, f, 32, 5, glow) end
        return
    end

    -- Slide the stairs under the climber after each jump, and shake on a miss.
    local q = math.floor(bits / 16)
    local k = math.floor(coins / 32)
    local n = step + 1
    local came = math.floor(bits / 8) - q * 2
    local x = 160 + (1 - slide) * (came * 2 - 1) * 34
    local y = feet - (1 - slide) * 40
    if failed then
        local beat = math.floor(failTime * 24)
        x = x + (beat - math.floor(beat / 2) * 2) * 4 - 2
        glow = "ff5a4f"
    end
    if y > -8 and y < 104 then
        draw.rect(x - 16, y, 32, 6, glow)
        draw.rect(x - 13, y + 1, 26, 3, core)
    end
    x = x + ((q - math.floor(q / 2) * 2) * 2 - 1) * 34
    y = y - 40
    if y > -8 and y < 104 and x > 15 and x < 305 then
        draw.rect(x - 16, y, 32, 6, glow)
        draw.rect(x - 13, y + 1, 26, 3, core)
    end
    if k > math.floor(k / 2) * 2 and y > 2 and y < 122 then
        draw.circle(x, y - 12, 6, n == math.floor(n / shared.GEM_EVERY) * shared.GEM_EVERY and "e04fff" or "ffe14a")
    end
    q = math.floor(q / 2)
    k = math.floor(k / 2)
    n = n + 1
    x = x + ((q - math.floor(q / 2) * 2) * 2 - 1) * 34
    y = y - 40
    if y > -8 and y < 104 and x > 15 and x < 305 then
        draw.rect(x - 16, y, 32, 6, glow)
        draw.rect(x - 13, y + 1, 26, 3, core)
    end
    if k > math.floor(k / 2) * 2 and y > 2 and y < 122 then
        draw.circle(x, y - 12, 6, n == math.floor(n / shared.GEM_EVERY) * shared.GEM_EVERY and "e04fff" or "ffe14a")
    end
    q = math.floor(q / 2)
    k = math.floor(k / 2)
    n = n + 1
    x = x + ((q - math.floor(q / 2) * 2) * 2 - 1) * 34
    y = y - 40
    if y > -8 and y < 104 and x > 15 and x < 305 then
        draw.rect(x - 16, y, 32, 6, glow)
        draw.rect(x - 13, y + 1, 26, 3, core)
    end
    if k > math.floor(k / 2) * 2 and y > 2 and y < 122 then
        draw.circle(x, y - 12, 6, n == math.floor(n / shared.GEM_EVERY) * shared.GEM_EVERY and "e04fff" or "ffe14a")
    end
    q = math.floor(q / 2)
    k = math.floor(k / 2)
    n = n + 1
    x = x + ((q - math.floor(q / 2) * 2) * 2 - 1) * 34
    y = y - 40
    if y > -8 and y < 104 and x > 15 and x < 305 then
        draw.rect(x - 16, y, 32, 6, glow)
        draw.rect(x - 13, y + 1, 26, 3, core)
    end
    if k > math.floor(k / 2) * 2 and y > 2 and y < 122 then
        draw.circle(x, y - 12, 6, n == math.floor(n / shared.GEM_EVERY) * shared.GEM_EVERY and "e04fff" or "ffe14a")
    end
    q = math.floor(q / 2)
    k = math.floor(k / 2)
    n = n + 1
    x = x + ((q - math.floor(q / 2) * 2) * 2 - 1) * 34
    y = y - 40
    if y > -8 and y < 104 and x > 15 and x < 305 then
        draw.rect(x - 16, y, 32, 6, glow)
        draw.rect(x - 13, y + 1, 26, 3, core)
    end
    if k > math.floor(k / 2) * 2 and y > 2 and y < 122 then
        draw.circle(x, y - 12, 6, n == math.floor(n / shared.GEM_EVERY) * shared.GEM_EVERY and "e04fff" or "ffe14a")
    end
    q = math.floor(q / 2)
    k = math.floor(k / 2)
    n = n + 1
    x = x + ((q - math.floor(q / 2) * 2) * 2 - 1) * 34
    y = y - 40
    if y > -8 and y < 104 and x > 15 and x < 305 then
        draw.rect(x - 16, y, 32, 6, glow)
        draw.rect(x - 13, y + 1, 26, 3, core)
    end
    if k > math.floor(k / 2) * 2 and y > 2 and y < 122 then
        draw.circle(x, y - 12, 6, n == math.floor(n / shared.GEM_EVERY) * shared.GEM_EVERY and "e04fff" or "ffe14a")
    end
    q = math.floor(q / 2)
    k = math.floor(k / 2)
    n = n + 1
    x = x + ((q - math.floor(q / 2) * 2) * 2 - 1) * 34
    y = y - 40
    if y > -8 and y < 104 and x > 15 and x < 305 then
        draw.rect(x - 16, y, 32, 6, glow)
        draw.rect(x - 13, y + 1, 26, 3, core)
    end
    if k > math.floor(k / 2) * 2 and y > 2 and y < 122 then
        draw.circle(x, y - 12, 6, n == math.floor(n / shared.GEM_EVERY) * shared.GEM_EVERY and "e04fff" or "ffe14a")
    end

    -- Which way the climber faces.
    if rail.strip == 0 then
        draw.text(facing == 1 and 182 or 122, 82, facing == 1 and ">" or "<", 28, "ffffff")
    end
end)

hook.Add("Draw", "Stairs.climb", function()
    local game = view.data
    if not game.run or game.run ~= run then return end
    local w = view.width
    local h = view.height
    local share = 1
    if step > 0 then share = math.clamp(left / game.limit, 0, 1) end
    if failed and drop == 0 then
        draw.rect(0, 0, w, h, "ff3b3038")
        draw.text(w / 2 - 44, 170, "Missed!", 24, "ff8a80")
    end
    local y = h - 154
    draw.rect(w / 2 - 160, y, 320, 100, "10142bb8")
    draw.text(w / 2 - 58, y + 20, game.stamina, 15, "f1f3f5")
    draw.rect(w / 2 - 148, y + 28, 296, 12, "05070fff")
    draw.rect(w / 2 - 148, y + 28, 296 * share, 12, share < 0.35 and "ff5a4f" or "7be36b")
    draw.text(w / 2 - 20, y + 86, game.count, 44, "ffffff")
    if facing == 1 then
        draw.text(w / 2 + 100, y + 84, ">", 40, "ffd35c")
    else
        draw.text(w / 2 - 124, y + 84, "<", 40, "ffd35c")
    end
    draw.rect(w / 2 - 240, h - 46, 480, 32, "10142bed")
    draw.text(w / 2 - 222, h - 24, "[F]  Jump ahead      [C]  Turn and jump      [X]  Get off", 16, "ffe08a")
end)
