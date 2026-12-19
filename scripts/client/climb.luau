-- The climb. Your own character stands on a pad with the camera behind them and
-- hops on the spot. The stairs are models that only this client places, and they
-- slide down past the climber. Key presses move this local copy at once and the
-- server confirms them a moment later. If the two disagree, the server wins.
-- Client scripts have no remainder operator, so n - floor(n / 2) * 2 reads the
-- lowest bit.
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
local pop = false -- a pickup burst is owed

-- Metres between steps, sideways and up. Two steps up must clear the climber's head.
local RUN = 1.2
local RISE = 1.1
local TOP = 0.16 -- the step underfoot sits just over the pad
-- One name for each step drawn beyond the current one, and for its pickup. The
-- game shows at most 16 local models: 8 steps and up to 3 pickups.
local ahead = {}
local pickups = {}
table.insert(ahead, "step1")
table.insert(ahead, "step2")
table.insert(ahead, "step3")
table.insert(ahead, "step4")
table.insert(ahead, "step5")
table.insert(ahead, "step6")
table.insert(ahead, "step7")
table.insert(pickups, "pickup1")
table.insert(pickups, "pickup2")
table.insert(pickups, "pickup3")
table.insert(pickups, "pickup4")
table.insert(pickups, "pickup5")
table.insert(pickups, "pickup6")
table.insert(pickups, "pickup7")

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
        if here > math.floor(here / 2) * 2 then
            sparkle = 0
            pop = true
            audio.play(step == math.floor(step / 5) * 5 and "gem" or "coin")
        else
            audio.play("jump")
        end
    else
        failed = true
        failTime = 0
        audio.play("fail")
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
    rush = math.max(0, rush - dt * 2)

    local reset = false
    if game.run ~= run then
        run = game.run
        reset = true
        audio.play("start")
    elseif game.limit == 0 then -- falling
        if not failed then
            failed = true
            failTime = 0
            audio.play("fail")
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

hook.Add("Render", "Stairs.scene", function(dt)
    local game = view.data
    if not game.run then return end
    input.lock()
    camera.set(game.px, 3.4, game.pz, 0, 0, 11, 0)
    if game.run ~= run then return end

    local z = game.pz
    if pop then
        pop = false
        scene.burst(game.px, 1.4, z, "ffd92e")
    end
    local q = math.floor(bits / 16)
    local k = math.floor(coins / 32)
    local came = (math.floor(bits / 8) - q * 2) * 2 - 1
    local gem = (math.floor(step / 5) + 1) * 5 - step -- steps up to the next gem spot
    local ease = (1 - slide) * (1 - slide)
    local x = game.px + ease * came * RUN
    local y = TOP + ease * RISE - drop * drop * 14 -- the stairs drop away on a fall
    if failed then x = x + math.sin(failTime * 40) * 0.05 end
    scene.model("step0", game.model, x, y, z, 0)
    for i, name in ipairs(ahead) do
        local half = math.floor(q / 2)
        x = x + ((q - half * 2) * 2 - 1) * RUN
        y = y + RISE
        q = half
        half = math.floor(k / 2)
        scene.model(name, game.model, x, y, z, 0)
        if k > half * 2 then
            scene.model(pickups[i], (i == gem or i == gem + 5) and "gem" or "coin", x, y + 0.6, z, clock * 3)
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
