-- The climb, drawn over the whole screen. Key presses move this local copy at once
-- and the server confirms them a moment later. If the two disagree, the server wins.
-- Client scripts have no loops, so repeated shapes are written out. They have no
-- remainder operator either, so n - floor(n / 2) * 2 reads the lowest bit.
-- The game allows 64 draw calls a frame, and the busiest frames come close.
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
local clock = 0
local slide = 1
local sparkle = 1
local rush = 0
local fade = 0
local side = 0
local drift = 0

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
        side = side + facing * 2 - 1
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
    clock = clock + dt
    quiet = quiet + dt
    failTime = failTime + dt
    slide = math.min(1, slide + dt * 8)
    sparkle = math.min(1, sparkle + dt * 1.6)
    fade = math.max(0, fade - dt * 2)
    rush = math.max(0, rush - dt * 2)
    drift = drift + (side - drift) * math.min(1, dt * 6)

    local reset = false
    if game.run ~= run then
        run = game.run
        reset = true
        fade = 1
        side = 0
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

    local ahead = step - game.step
    local skip = 1
    if ahead == 1 then
        skip = 2
    elseif ahead == 2 then
        skip = 4
    elseif ahead == 3 then
        skip = 8
    elseif ahead == 4 then
        skip = 16
    end
    bits = math.floor(game.bits / skip)
    coins = math.floor(game.coins / skip)
end)

hook.Add("Draw", "Stairs.climb", function()
    local game = view.data
    if not game.run or game.run ~= run then return end
    local w = view.width
    local h = view.height
    local cx = w / 2
    local cy = h * 0.68
    local wave = math.abs(clock - math.floor(clock / 2) * 2 - 1)
    local air = slide * (1 - slide) * 4
    local way = facing * 2 - 1
    local trim = game.trim
    local beat = math.floor(clock * 16)
    beat = beat - math.floor(beat / 2) * 2
    local alt = step - 1 + slide
    if failed then
        local fall = math.min(1, drop / math.min(shared.FALL_MAX, shared.FALL_BASE + shared.FALL_PER_STEP * step))
        alt = step * (1 - fall * fall)
    end

    -- A dome of light rises from the horizon. The server blends its colors by height.
    local low = game.sky3
    draw.rect(0, 0, w, h, game.sky1)
    draw.circle(cx, h * 1.3, h * 1.24, game.sky2 .. "58")
    draw.circle(cx, h * 1.3, h * 1.1, game.sky2 .. "70")
    draw.circle(cx, h * 1.3, h * 0.96, game.sky2 .. "90")
    draw.circle(cx, h * 1.3, h * 0.82, low .. "50")
    draw.circle(cx, h * 1.3, h * 0.68, low .. "68")
    draw.circle(cx, h * 1.3, h * 0.54, low .. "88")

    -- The sun sets on the way up, then the moon rises.
    local orb = h * (0.28 + alt * 0.003)
    local tone = "fff1b8"
    if alt >= 300 then
        orb = h * math.max(0.26, 1.16 - (alt - 300) * 0.006)
        tone = "eaf0ff"
    end
    draw.circle(w * 0.78, orb, 88 + wave * 8, tone .. "30")
    draw.circle(w * 0.78, orb, 50, tone)

    -- Two clouds drift by, tinted by the horizon.
    local tall = h + 260
    local c = alt * 9 + h * 0.45
    c = c - math.floor(c / tall) * tall - 110
    local x = w * 0.16 - drift * 9 + wave * 14
    draw.circle(x, c, 40, low .. "d0")
    draw.circle(x + 46, c - 16, 52, low .. "d0")
    draw.circle(x + 98, c + 4, 34, low .. "d0")
    c = alt * 13 + h * 0.95
    c = c - math.floor(c / tall) * tall - 110
    x = w * 0.82 - drift * 14 - wave * 18
    draw.circle(x, c, 52, low .. "e8")
    draw.circle(x - 58, c + 12, 36, low .. "e8")
    draw.circle(x + 54, c + 14, 32, low .. "e8")

    if alt < 130 then
        -- Hills, bushes and grass sink away as the goat climbs.
        local ground = cy + 11 + alt * 46
        draw.circle(w * 0.12 - drift * 3, h * 1.06 + alt * 4, h * 0.5, "78b8ac")
        draw.circle(w * 0.9 - drift * 3, h * 1.1 + alt * 4, h * 0.56, "6aab9c")
        draw.circle(w * 0.5 - drift * 5, h * 1.28 + alt * 7, h * 0.66, "559a77")
        draw.circle(w * 0.2, ground, 46, "3f8a4e")
        draw.circle(w * 0.74, ground, 62, "3f8a4e")
        draw.rect(0, ground, w, h, "5cab4f")
        draw.rect(0, ground, w, 12, "8fdc6a")
    else
        -- Stars drift down behind a sea of clouds.
        local a = alt * 2.2 + h * 0.1
        a = a - math.floor(a / h) * h
        local b = alt * 1.4 + h * 0.6
        b = b - math.floor(b / h) * h
        draw.circle(w * 0.09, a, 2 + wave, "ffffff")
        draw.circle(w * 0.33, b, 3 - wave, "fff2c4")
        draw.circle(w * 0.64, a, 3 - wave, "cfe4ff")
        draw.circle(w * 0.91, b, 2 + wave, "ffffff")
        draw.circle(w * 0.2, h * 1.16, h * 0.3, low .. "a0")
        draw.circle(w * 0.52, h * 1.24, h * 0.36, low .. "c0")
        draw.circle(w * 0.84, h * 1.15, h * 0.3, low .. "a0")
    end

    if drop > 0 then
        -- Stairs streak upwards on the way down.
        local f = h + 400 - drop * 900
        f = f - math.floor(f / 800) * 800 - 40
        draw.rect(cx - 170, f, 72, 11, trim)
        draw.rect(cx + 120, f + 110, 72, 11, trim)
        draw.rect(cx - 60, f + 330, 72, 11, trim)
        draw.rect(cx + 60, f + 520, 72, 11, trim)
    else
        local q = math.floor(bits / 16)
        local k = math.floor(coins / 32)
        local b1 = math.floor(bits / 8)
        local s1 = (b1 - q * 2) * 2 - 1
        local gem = (math.floor(step / 5) + 1) * 5 - step -- steps up to the next gem spot
        local ease = (1 - slide) * (1 - slide)
        local y = cy - ease * 46
        local half = 0
        x = cx + ease * s1 * 74
        if failed then x = x + beat * 8 - 4 end
        if step >= 1 then draw.rect(x - s1 * 74 - 34, y + 46, 68, 11, trim .. "90") end
        draw.rect(x - 38, y, 76, 14, trim)
        draw.rect(x - 38, y, 76, 6, "ffffff")
        half = math.floor(q / 2)
        x = x + ((q - half * 2) * 2 - 1) * 74
        y = y - 46
        q = half
        draw.rect(x - 34, y, 68, 12, trim)
        draw.rect(x - 34, y + 5, 68, 7, "00000058")
        half = math.floor(k / 2)
        if k > half * 2 then
            draw.circle(x, y - 24, 22 + wave * 4, "ffffff38")
            draw.circle(x, y - 24, 11, gem == 1 and "f07cff" or "ffd92e")
        end
        k = half
        half = math.floor(q / 2)
        x = x + ((q - half * 2) * 2 - 1) * 74
        y = y - 46
        q = half
        draw.rect(x - 34, y, 68, 12, trim)
        draw.rect(x - 34, y + 5, 68, 7, "00000058")
        half = math.floor(k / 2)
        if k > half * 2 then
            draw.circle(x, y - 24, 22 + wave * 4, "ffffff38")
            draw.circle(x, y - 24, 11, gem == 2 and "f07cff" or "ffd92e")
        end
        k = half
        half = math.floor(q / 2)
        x = x + ((q - half * 2) * 2 - 1) * 74
        y = y - 46
        q = half
        draw.rect(x - 34, y, 68, 12, trim)
        draw.rect(x - 34, y + 5, 68, 7, "00000058")
        half = math.floor(k / 2)
        if k > half * 2 then
            draw.circle(x, y - 24, 22 + wave * 4, "ffffff38")
            draw.circle(x, y - 24, 11, gem == 3 and "f07cff" or "ffd92e")
        end
        k = half
        half = math.floor(q / 2)
        x = x + ((q - half * 2) * 2 - 1) * 74
        y = y - 46
        q = half
        draw.rect(x - 34, y, 68, 8, trim)
        half = math.floor(k / 2)
        if k > half * 2 then
            draw.circle(x, y - 24, 22 + wave * 4, "ffffff38")
            draw.circle(x, y - 24, 11, gem == 4 and "f07cff" or "ffd92e")
        end
        k = half
        half = math.floor(q / 2)
        x = x + ((q - half * 2) * 2 - 1) * 74
        y = y - 46
        q = half
        draw.rect(x - 34, y, 68, 8, trim)
        half = math.floor(k / 2)
        if k > half * 2 then
            draw.circle(x, y - 24, 22 + wave * 4, "ffffff38")
            draw.circle(x, y - 24, 11, gem == 5 and "f07cff" or "ffd92e")
        end
        k = half
        half = math.floor(q / 2)
        x = x + ((q - half * 2) * 2 - 1) * 74
        y = y - 46
        q = half
        draw.rect(x - 34, y, 68, 8, trim)
        half = math.floor(k / 2)
        if k > half * 2 then
            draw.circle(x, y - 24, 22 + wave * 4, "ffffff38")
            draw.circle(x, y - 24, 11, gem == 1 and "f07cff" or "ffd92e")
        end
        k = half
        half = math.floor(q / 2)
        x = x + ((q - half * 2) * 2 - 1) * 74
        y = y - 46
        draw.rect(x - 34, y, 68, 8, trim)
        half = math.floor(k / 2)
        if k > half * 2 then
            draw.circle(x, y - 24, 22 + wave * 4, "ffffff38")
            draw.circle(x, y - 24, 11, gem == 2 and "f07cff" or "ffd92e")
        end
    end

    -- A burst for a pickup, or dust from the jump.
    if sparkle < 1 and not failed then
        local out = 24 + sparkle * 50
        draw.text(cx - 18, cy - 100 - sparkle * 40, "+ coins", 22, "ffe14a")
        draw.circle(cx - out, cy - 36 - sparkle * 22, 6 - sparkle * 5, "ffe14a")
        draw.circle(cx + out, cy - 40 - sparkle * 18, 6 - sparkle * 5, "ffe14a")
    elseif slide < 1 and not failed then
        draw.circle(cx - way * 60 - slide * 24, cy + 40, 11 - slide * 9, "ffffffa0")
        draw.circle(cx - way * 60 + slide * 24, cy + 40, 11 - slide * 9, "ffffffa0")
    end

    -- The goat stretches in the air and breathes on the ground.
    local kick = air * 9
    x = cx
    c = cy - air * 26
    if failed then
        x = cx + way * 48
        c = cy - 26
        kick = beat * 11
    end
    local neck = c - air * 5 - wave * 2
    draw.rect(x - 20 - kick, c - 18, 9, 18, "5f4f4d")
    draw.rect(x + 11 + kick, c - 18, 9, 18, "5f4f4d")
    draw.circle(x - way * 28, c - 42, 7, "ffffff")
    draw.circle(x - way * 9, c - 32, 20, "e6ddd6")
    draw.circle(x + way * 8, c - 34, 20, "fffaf3")
    draw.rect(x - 18 - way * (6 + air * 10), neck - 54, 36, 9, "e8483f")
    draw.circle(x + way * 10, neck - 73, 8, "b98a52")
    draw.circle(x + way * 2, neck - 81, 5, "d6a969")
    draw.circle(x + way * 18, neck - 60, 16, "fffaf3")
    draw.circle(x + way * 32, neck - 54, 9, "f5c6b6")
    draw.circle(x + way * 22, neck - 64, failed and 6 or 3.5, "2a2230")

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
    if step < 6 or failed then
        draw.rect(cx - 236, h - 52, 472, 36, "14102cb0")
        draw.text(cx - 214, h - 28, "[F]  Jump ahead      [C]  Turn and jump      [X]  Get off", 16, "ffffff")
    elseif rush > 0 then
        draw.text(cx - 110, h - 28, "Too fast! Ease off a little", 18, "ffd92e")
    end

    -- A red jolt on a miss, and a soft flash when a climb begins.
    if failed and drop == 0 then
        draw.rect(0, 0, w, h, "ff3b3030")
    elseif fade > 0 then
        draw.rect(0, 0, w, h, fade > 0.5 and "ffffff90" or "ffffff38")
    end
end)
