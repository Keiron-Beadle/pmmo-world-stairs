-- The climb. Each client places its own stairs and climber as local models, so
-- only the climber sees them. The stairs stay put in the world and the climber
-- really travels up them, with the camera following. The player's own character
-- waits on the pad, hidden. This script judges every key press itself and tells
-- the server a few times a second which step it has reached.
-- Client scripts have no remainder operator, so n - floor(n / 2) * 2 reads the
-- lowest bit.
local run = 0
local step = 0
local col = 0 -- how many steps right of the start the current step is
local facing = 1
local failed = false
local failTime = 0
local drop = 0 -- seconds spent falling, after the moment of hanging
local left = 0
local quiet = 1
local bits = 0 -- the server's window, moved up to our own step
local coins = 0
local held = true -- stamina waits for the first jump, from the pad or off an elevator

-- Animation only.
local clock = 0
local slide = 1
local sparkle = 1
local gemmed = false -- the last pickup was a gem
local flash = 1 -- time since the last jump began, for its effects
local seen = 1 -- flash as of the last frame, to catch the moment a jump starts
local shook = false
local tries = 0 -- mistakes this run, so the server can tell a repeated report from a new one
local wasFailed = false
local spared = 0 -- halo rescues the server has granted this run
local rescue = false -- a rescue is granted and waits for the hover to end
local bless = 1 -- the second chance banner
local riding = false
local told = 0 -- seconds since the last report
local pop = false -- a pickup burst is owed
local camX = 0
local camY = 0
local look = 0 -- the climber's yaw. Its model faces right at 0 and left at pi.

local RUN = shared.RUN
local RISE = shared.RISE
local TOP = shared.GROUND + 0.16 -- the first step sits just over the pad
-- One name for each step drawn beyond the current one, and for its pickup. The
-- game shows at most 16 local models: 10 steps, up to 3 pickups and the climber.
local ahead = {}
local pickups = {}
local leads = {} -- one entry for each jump the client may be ahead of the server
-- The seven steps ahead as last laid out: x, y and pickup kind, and what they were laid out from.
local sx = {}
local sy = {}
local sp = {}
local laidStep = -1
local laidAt = -1
local laidBits = -1
local laidCoins = -1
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
table.insert(leads, 1)
table.insert(leads, 2)
table.insert(leads, 3)
table.insert(leads, 4)
table.insert(leads, 5)
table.insert(leads, 6)
table.insert(leads, 7)
table.insert(leads, 8)

-- A held key repeats, and some keyboards bounce. One press counts once: the key
-- has to come back up before it can jump again.
local jumpDown = false
local turnDown = false

hook.Add("Input", "Stairs.press", function(key, pressed)
    local game = view.data
    -- Space jumps and Shift turns. F and C still work.
    local turn = key == "C" or key == "Shift"
    if not turn and key ~= "F" and key ~= "Space" then return end
    local was = jumpDown
    if turn then
        was = turnDown
        turnDown = pressed
    else
        jumpDown = pressed
    end
    if not pressed or was then return end
    if failed or not game.run or game.ride or game.limit == 0 or game.run ~= run then return end
    if step - game.step > 7 then return end -- the stairs are only known so far ahead
    local path = math.floor(bits / 16)
    quiet = 0
    if turn then facing = 1 - facing end
    if path - math.floor(path / 2) * 2 == facing then
        step = step + 1
        col = col + facing * 2 - 1
        bits = math.floor(bits / 2)
        coins = math.floor(coins / 2)
        slide = 0
        flash = 0
        held = false
        left = game.limit
        local here = math.floor(coins / 16)
        if here > math.floor(here / 2) * 2 then
            sparkle = 0
            pop = true
            gemmed = step == math.floor(step / 5) * 5
            audio.play(gemmed and "gem" or "coin")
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
    slide = math.min(1, slide + dt * 7)
    sparkle = math.min(1, sparkle + dt * 1.1)
    flash = math.min(1, flash + dt * 2.5)
    told = told + dt

    local reset = false
    local landed = false -- the server counted a jump this client never predicted
    if game.run ~= run then
        if run == 0 then
            camX = 0
            camY = 0
        end
        run = game.run
        tries = 0
        spared = game.spared
        rescue = false
        reset = true
        held = true
        audio.play("start")
    elseif game.ride then
        -- The sparks, flash and jump sound pulse five times a second on the way up.
        if game.step > step and flash > 0.5 then
            flash = 0
            audio.play("jump")
        end
        reset = true
        held = true
        riding = true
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
        landed = not riding -- the last steps of an elevator ride are not a jump
    elseif failed and failTime > 1.5 then -- the server never heard of this fall
        reset = true
    elseif not failed and quiet > 1.5 and (step ~= game.step or facing ~= game.facing) then
        reset = true
    end
    if not game.ride then riding = false end
    if reset then
        step = game.step
        facing = game.facing
        failed = false
        left = game.limit
        slide = 1
    end
    -- The same hop, sparks, sound and pickup as a predicted jump, in case this
    -- client's key listener did not see the press.
    if landed then
        slide = 0
        flash = 0
        held = false
        local here = math.floor(game.coins / 16)
        if here > math.floor(here / 2) * 2 then
            sparkle = 0
            pop = true
            gemmed = step == math.floor(step / 5) * 5
            audio.play(gemmed and "gem" or "coin")
        else
            audio.play("jump")
        end
    end
    if not held and not failed then
        left = math.max(0, left - dt)
        if left == 0 then -- out of stamina
            failed = true
            failTime = 0
            audio.play("fail")
        end
    end
    if failed and not wasFailed then tries = tries + 1 end
    wasFailed = failed
    -- A halo forgave this mistake: hover a moment, chime, and stand back on the
    -- step with stamina waiting for the next jump.
    bless = math.min(1, bless + dt * 0.7)
    if game.spared ~= spared then
        spared = game.spared
        rescue = failed
    end
    if rescue and failTime >= 0.7 then
        rescue = false
        failed = false
        wasFailed = false
        held = true
        step = game.step
        facing = game.facing
        left = game.limit
        slide = 1
        bless = 0
        audio.play("save")
    end
    -- Report each jump at once, and again until the server agrees. Named messages
    -- allow 30 a second.
    if told >= 0.05 and not rescue and not game.ride and game.limit ~= 0 and (step > game.step or failed) then
        told = 0
        net.send("at", {run = run, step = step, fail = failed, try = tries})
    end
    drop = 0
    if failed then drop = math.max(0, failTime - shared.HANG) end

    -- The game allows client scripts 2 ms a frame, and laying out the stairs is
    -- most of the work, so do it only when a step or the server's window changes.
    if step == laidStep and game.step == laidAt and game.bits == laidBits and game.coins == laidCoins then return end
    laidStep = step
    laidAt = game.step
    laidBits = game.bits
    laidCoins = game.coins
    -- Move the server's window and position up by the jumps it has not confirmed.
    local lead = step - game.step
    local skip = 1
    local way = math.floor(game.bits / 16)
    col = game.col
    for i, _ in ipairs(leads) do
        local half = math.floor(way / 2)
        if i <= lead then
            col = col + (way - half * 2) * 2 - 1
            skip = skip * 2
        end
        way = half
    end
    bits = math.floor(game.bits / skip)
    coins = math.floor(game.coins / skip)
    -- Where each of the seven steps ahead goes, and what sits on it.
    local q = math.floor(bits / 16)
    local k = math.floor(coins / 32)
    local gem = (math.floor(step / 5) + 1) * 5 - step -- steps up to the next gem spot
    local x = game.px + col * RUN
    local y = TOP + step * RISE
    table.clear(sx)
    table.clear(sy)
    table.clear(sp)
    for i, _ in ipairs(ahead) do
        local half = math.floor(q / 2)
        x = x + ((q - half * 2) * 2 - 1) * RUN
        y = y + RISE
        q = half
        half = math.floor(k / 2)
        local kind = 0 -- nothing, 1 for a coin, 2 for a gem
        if k > half * 2 then
            kind = 1
            if i == gem or i == gem + 5 then kind = 2 end
        end
        k = half
        table.insert(sx, x)
        table.insert(sy, y)
        table.insert(sp, kind)
    end
end)

hook.Add("Render", "Stairs.scene", function(dt)
    local game = view.data
    if not game.run then return end
    -- The server stands the real character on the steps when the game lets it.
    -- Otherwise everyone is hidden and a goat climbs in its place.
    if not game.body then scene.hidePlayers() end
    local z = shared.PAD_Z
    if game.run ~= run then
        camera.set(game.px, TOP + 2.2, z, 0, 0, 8.5, 0)
        return
    end

    local past = math.floor(bits / 8)
    local came = (past - math.floor(bits / 16) * 2) * 2 - 1 -- the way the last jump went
    local air = 1 - slide
    local way = facing * 2 - 1

    -- The climber hops from the last step to this one. On a miss it leaps the
    -- wrong way, hangs, and falls back to the pad.
    local x = (col - came * air) * RUN
    local y = (step - air) * RISE + slide * air * 2.4
    if failed then
        local fall = math.min(1, drop / math.min(shared.FALL_MAX, shared.FALL_BASE + shared.FALL_PER_STEP * step))
        x = (col + way * math.min(0.6, failTime * 4)) * RUN * (1 - fall)
        y = step * RISE * (1 - fall * fall) + math.max(0, 0.5 - failTime * 2)
    end
    local turn = 0
    if way < 0 then turn = 3.1416 end
    look = look + (turn - look) * math.min(1, dt * 14)
    -- On an elevator the server jumps several steps at a time, so the climber
    -- glides after it and the camera stays on the climber.
    local follow = math.min(1, dt * (game.ride and 20 or 8))
    camX = camX + (x - camX) * follow
    camY = camY + (y - camY) * follow
    if game.ride then
        x = camX
        y = camY
    end
    if not game.body then scene.model("climber", "goat", game.px + x, TOP + y, z, look) end
    if pop then
        pop = false
        scene.particles({x = game.px + x, y = TOP + y + 1, z = z}, {color = gemmed and "d38cff" or "ffd92e", size = 0.14, lifetime = 0.7, amount = 24, speed = 4})
    end
    local fresh = flash < seen -- a jump began this frame
    seen = flash
    -- A jump throws out a shell of sparks with no gravity, a flash of light, and
    -- a streak that follows the climber through the hop.
    if fresh then
        scene.light({x = game.px + x, y = TOP + y + 0.6, z = z}, {color = "8fc0ff", size = 5, lifetime = 0.25, energy = 2})
        scene.particles({x = game.px + x, y = TOP + y + 0.6, z = z}, {color = "b8d4ff", size = 0.08, lifetime = 0.3, amount = 28, speed = 3.5, gravity = 0})
    end
    if game.ride or slide < 1 then scene.trail("climber", {x = game.px + x, y = TOP + y + 0.5, z = z}, {color = "8fc0ff", size = 0.3, lifetime = 0.5}) end
    if failed and not shook then camera.shake(0.3, 0.35) end
    shook = failed
    camera.set(game.px + camX, TOP + camY + 2.2, z, 0, 0, 8.5, 0)
    if drop > 0 then return end

    -- The step underfoot, two behind it and seven ahead.
    x = game.px + col * RUN
    y = TOP + step * RISE
    scene.model("step0", game.model, x, y, z, 0)
    if step >= 1 then
        scene.model("back1", game.model, x - came * RUN, y - RISE, z, 0)
        -- Sparks on the step just left.
        local bx = x - came * RUN
        local by = y - RISE
        if fresh then scene.particles({x = bx, y = by + 0.3, z = z}, {color = "6fa8ff", size = 0.12, lifetime = 0.5, amount = 14, speed = 2.5}) end
    end
    if step >= 2 then
        local older = math.floor(bits / 4)
        scene.model("back2", game.model, x - (came + (older - past * 2) * 2 - 1) * RUN, y - RISE * 2, z, 0)
    end
    if #sx < 7 then return end
    local spin = clock * 3
    for i, name in ipairs(ahead) do
        scene.model(name, game.model, sx[i], sy[i], z, 0)
        if sp[i] > 0 then scene.model(pickups[i], sp[i] == 2 and "gem" or "coin", sx[i], sy[i] + 0.7, z, spin) end
    end
end)

hook.Add("Draw", "Stairs.climb", function()
    local game = view.data
    if not game.run or game.run ~= run then return end
    local w = view.width
    local h = view.height
    local cx = w / 2

    if sparkle < 1 and not failed then
        draw.opacity(1 - sparkle * sparkle)
        local gain = gemmed and game.gems or game.gain
        draw.text(cx - 97, h * 0.66 - sparkle * 30 + 3, gain, 34, "00000080")
        draw.text(cx - 100, h * 0.66 - sparkle * 30, gain, 34, gemmed and "d38cff" or "ffe14a")
        draw.opacity(1)
    end

    -- Step count, stamina and help.
    local wide = 16
    if step >= 10 then wide = 32 end
    if step >= 100 then wide = 48 end
    if step >= 1000 then wide = 64 end
    local share = 1
    if not held and not failed then share = math.clamp(left / game.limit, 0, 1) end
    local top = 0 -- narrow screens have the game's own panels along the top
    if w < 760 then top = 68 end
    draw.text(cx - wide + 3, top + 69, game.count, 58, "00000050")
    draw.text(cx - wide, top + 66, game.count, 58, "ffffff")
    draw.rect(cx - 154, top + 82, 308, 18, "14102cb0")
    draw.rect(cx - 150, top + 86, 300 * share, 10, share < 0.35 and "ff5a4f" or "8df06a")
    if bless < 1 then
        draw.opacity(1 - bless * bless)
        draw.text(cx - 118, h * 0.3, "Second chance!", 34, "ffe680")
        draw.opacity(1)
    end
    if drop > 0 then
        draw.text(cx - 52, h * 0.3, "Falling!", 30, "ff8a80")
    elseif game.ride then
        draw.text(cx - 96, h - 28, "Riding the elevator...", 18, "ffd92e")
    elseif held and step > 0 then
        draw.text(cx - 180, h - 28, "Jump when you are ready:  [Space]  or  [Shift]", 18, "ffd92e")
    elseif step < 6 or failed then
        draw.rect(cx - 236, h - 52, 472, 36, "14102cb0")
        draw.text(cx - 240, h - 28, "[Space]  Jump ahead      [Shift]  Turn and jump      [X]  Get off", 16, "ffffff")
    end

    -- A red jolt on a miss.
    if failed and drop == 0 then draw.rect(0, 0, w, h, "ff3b3030") end
end)
