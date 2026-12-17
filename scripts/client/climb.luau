-- The side-on view. Key presses move this local copy at once and the server
-- confirms them a moment later. If the two disagree, the server wins.
-- Client scripts have no loops, so the stairs are drawn one by one. They have no
-- remainder operator either, so n - floor(n / 2) * 2 reads the lowest bit.
local run = 0
local step = 0
local facing = 1
local failed = false
local failTime = 0
local left = 0
local slide = 1
local quiet = 0

hook.Add("Input", "Stairs.press", function(key, pressed)
    local game = view.data
    if not pressed or failed or game.phase ~= "climb" or game.run ~= run then return end
    if key ~= "F" and key ~= "C" then return end
    local ahead = step - game.step
    if ahead < 0 or ahead > 5 then return end
    local bits = math.floor(game.bits / 16)
    if ahead >= 1 then bits = math.floor(bits / 2) end
    if ahead >= 2 then bits = math.floor(bits / 2) end
    if ahead >= 3 then bits = math.floor(bits / 2) end
    if ahead >= 4 then bits = math.floor(bits / 2) end
    if ahead >= 5 then bits = math.floor(bits / 2) end
    quiet = 0
    if key == "C" then facing = 1 - facing end
    if bits - math.floor(bits / 2) * 2 == facing then
        step = step + 1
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
end)

hook.Add("Draw", "Stairs.climb", function()
    local game = view.data
    if not game.run or game.run ~= run then return end
    local w = view.width
    local h = view.height
    local cx = w / 2
    local cy = h * 0.66
    local glow = "ffe08a"

    -- Time spent falling, after the moment of hanging in the air.
    local drop = 0
    local shown = step
    if failed then
        drop = math.max(0, failTime - shared.HANG)
        local fall = math.min(shared.FALL_MAX, shared.FALL_BASE + shared.FALL_PER_STEP * step)
        shown = math.ceil(step * math.max(0, 1 - drop / fall))
        if drop == 0 then
            local beat = math.floor(failTime * 24)
            cx = cx + ((beat - math.floor(beat / 2) * 2) * 2 - 1) * 5
        end
    end

    draw.rect(0, 0, w, h, "202b52")
    draw.rect(0, h * 0.45, w, h * 0.55, "3a3f6b")
    draw.circle(w * 0.2, h * 0.95, h * 0.3, "6d4a5c")
    draw.circle(w * 0.55, h * 1.05, h * 0.36, "5c4259")
    draw.circle(w * 0.88, h * 0.95, h * 0.28, "7a5150")
    draw.rect(0, h * 0.86, w, h * 0.14, "1b2547")

    -- The window starts four steps below the server's step. Move it up to ours.
    local bits = game.bits
    local coins = game.coins
    local ahead = step - game.step
    if ahead >= 1 then bits = math.floor(bits / 2) coins = math.floor(coins / 2) end
    if ahead >= 2 then bits = math.floor(bits / 2) coins = math.floor(coins / 2) end
    if ahead >= 3 then bits = math.floor(bits / 2) coins = math.floor(coins / 2) end
    if ahead >= 4 then bits = math.floor(bits / 2) coins = math.floor(coins / 2) end
    if ahead >= 5 then bits = math.floor(bits / 2) coins = math.floor(coins / 2) end
    if ahead >= 6 then bits = math.floor(bits / 2) coins = math.floor(coins / 2) end

    -- Slide the stairs under the climber after each jump.
    local q = math.floor(bits / 16)
    local b1 = math.floor(bits / 8)
    local b2 = math.floor(bits / 4)
    local b3 = math.floor(bits / 2)
    local s1 = (b1 - q * 2) * 2 - 1
    local s2 = (b2 - b1 * 2) * 2 - 1
    local s3 = (b3 - b2 * 2) * 2 - 1
    local s4 = (bits - b3 * 2) * 2 - 1
    local behind = 1 - slide
    local ox = cx + behind * s1 * 74
    local oy = cy - behind * 46 - drop * drop * 900

    if step < 8 then draw.rect(0, oy + step * 46 + 8, w, h, "2c3a35") end
    draw.rect(ox - 34, oy, 68, 8, "fff6d8")
    if step >= 1 then draw.rect(ox - s1 * 74 - 34, oy + 46, 68, 8, glow) end
    if step >= 2 then draw.rect(ox - (s1 + s2) * 74 - 34, oy + 92, 68, 8, glow) end
    if step >= 3 then draw.rect(ox - (s1 + s2 + s3) * 74 - 34, oy + 138, 68, 8, glow) end
    if step >= 4 then draw.rect(ox - (s1 + s2 + s3 + s4) * 74 - 34, oy + 184, 68, 8, glow) end

    local k = math.floor(coins / 32)
    local n = step + 1
    local x = ox + ((q - math.floor(q / 2) * 2) * 2 - 1) * 74
    local y = oy - 46
    draw.rect(x - 34, y, 68, 8, glow)
    if k > math.floor(k / 2) * 2 then draw.circle(x, y - 18, 11, n == math.floor(n / shared.GEM_EVERY) * shared.GEM_EVERY and "e04fff" or "ffe14a") end
    q = math.floor(q / 2)
    k = math.floor(k / 2)
    n = n + 1
    x = x + ((q - math.floor(q / 2) * 2) * 2 - 1) * 74
    y = y - 46
    draw.rect(x - 34, y, 68, 8, glow)
    if k > math.floor(k / 2) * 2 then draw.circle(x, y - 18, 11, n == math.floor(n / shared.GEM_EVERY) * shared.GEM_EVERY and "e04fff" or "ffe14a") end
    q = math.floor(q / 2)
    k = math.floor(k / 2)
    n = n + 1
    x = x + ((q - math.floor(q / 2) * 2) * 2 - 1) * 74
    y = y - 46
    draw.rect(x - 34, y, 68, 8, glow)
    if k > math.floor(k / 2) * 2 then draw.circle(x, y - 18, 11, n == math.floor(n / shared.GEM_EVERY) * shared.GEM_EVERY and "e04fff" or "ffe14a") end
    q = math.floor(q / 2)
    k = math.floor(k / 2)
    n = n + 1
    x = x + ((q - math.floor(q / 2) * 2) * 2 - 1) * 74
    y = y - 46
    draw.rect(x - 34, y, 68, 8, glow)
    if k > math.floor(k / 2) * 2 then draw.circle(x, y - 18, 11, n == math.floor(n / shared.GEM_EVERY) * shared.GEM_EVERY and "e04fff" or "ffe14a") end
    q = math.floor(q / 2)
    k = math.floor(k / 2)
    n = n + 1
    x = x + ((q - math.floor(q / 2) * 2) * 2 - 1) * 74
    y = y - 46
    draw.rect(x - 34, y, 68, 8, glow)
    if k > math.floor(k / 2) * 2 then draw.circle(x, y - 18, 11, n == math.floor(n / shared.GEM_EVERY) * shared.GEM_EVERY and "e04fff" or "ffe14a") end
    q = math.floor(q / 2)
    k = math.floor(k / 2)
    n = n + 1
    x = x + ((q - math.floor(q / 2) * 2) * 2 - 1) * 74
    y = y - 46
    draw.rect(x - 34, y, 68, 8, glow)
    if k > math.floor(k / 2) * 2 then draw.circle(x, y - 18, 11, n == math.floor(n / shared.GEM_EVERY) * shared.GEM_EVERY and "e04fff" or "ffe14a") end
    q = math.floor(q / 2)
    k = math.floor(k / 2)
    n = n + 1
    x = x + ((q - math.floor(q / 2) * 2) * 2 - 1) * 74
    y = y - 46
    draw.rect(x - 34, y, 68, 8, glow)
    if k > math.floor(k / 2) * 2 then draw.circle(x, y - 18, 11, n == math.floor(n / shared.GEM_EVERY) * shared.GEM_EVERY and "e04fff" or "ffe14a") end

    -- The climber, hopping while the stairs slide. A failed jump hangs over the gap.
    local way = facing * 2 - 1
    local px = cx
    local py = cy - slide * (1 - slide) * 90
    if failed then
        px = cx + way * 50
        py = cy - 30 + math.min(drop * 60, 30)
    end
    draw.rect(px - 11, py - 14, 8, 14, "2b3050")
    draw.rect(px + 3, py - 14, 8, 14, "2b3050")
    draw.rect(px - 13, py - 40, 26, 28, "4fb3ff")
    draw.circle(px, py - 50, 13, "f0c29a")
    draw.circle(px + way * 6, py - 52, 3, "1a1a24")
    draw.rect(px + way * 16 - 8, py - 34, 16, 7, "f0c29a")

    -- Stamina, step count and help.
    local share = 1
    if step > 0 then share = math.clamp(left / game.limit, 0, 1) end
    draw.rect(w / 2 - 152, 64, 304, 20, "10142bed")
    draw.rect(w / 2 - 148, 68, 296 * share, 12, share < 0.35 and "ff5a4f" or "7be36b")
    draw.text(w / 2 - 58, 56, "Stamina level " .. game.level, 15, "f1f3f5")
    draw.text(w / 2 - 20, 136, "" .. shown, 44, "ffffff")
    if failed and drop == 0 then
        draw.rect(0, 0, w, h, "ff3b3038")
        draw.text(w / 2 - 44, 170, "Missed!", 24, "ff8a80")
    end
    draw.rect(w / 2 - 240, h - 46, 480, 32, "10142bed")
    draw.text(w / 2 - 222, h - 24, "[F]  Jump ahead      [C]  Turn and jump      [X]  Get off", 16, "ffe08a")
end)
