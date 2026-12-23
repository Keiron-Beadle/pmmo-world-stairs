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
        net.start("at")
        net.writeUInt(run, 32)
        net.writeUInt(step, 32)
        net.writeUInt(tries, 32)
        net.writeBool(failed)
        net.send()
    end
    drop = 0
    if failed then drop = math.max(0, failTime - shared.HANG) end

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

    local q = math.floor(bits / 16)
    local k = math.floor(coins / 32)
    local past = math.floor(bits / 8)
    local came = (past - q * 2) * 2 - 1 -- the way the last jump went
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
    local gem = (math.floor(step / 5) + 1) * 5 - step -- steps up to the next gem spot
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
    for i, name in ipairs(ahead) do
        local half = math.floor(q / 2)
        x = x + ((q - half * 2) * 2 - 1) * RUN
        y = y + RISE
        q = half
        half = math.floor(k / 2)
        scene.model(name, game.model, x, y, z, 0)
        if k > half * 2 then
            scene.model(pickups[i], (i == gem or i == gem + 5) and "gem" or "coin", x, y + 0.7, z, clock * 3)
        end
        k = half
    end
end)

-- The screen. Widgets are made once here and updated in Present.
local white = "#f1f3f5"
local gold = "#ffe14a"
local purple = "#d38cff"
local grey = "#a9b2bd"
local edge = "#8fa8ff40"
local dark = "#0a0d1ee0"
local glass = {kind = "linear", angle = math.pi, stops = {{color = "#252d5ce8"}, {color = "#10142bf0"}}}
local root = ui.node(ui.hud(), {width = ui.percent(100), height = ui.percent(100)})
-- A mistake glows red around the edges of the screen and fades.
local jolt = ui.node(root, {positionType = "absolute", top = ui.px(0), left = ui.px(0), width = ui.percent(100), height = ui.percent(100), innerShadow = true, innerShadowColor = "#ff3b30c0", innerShadowBlur = ui.px(140), innerShadowSpread = ui.px(20), opacity = 0, transition = 0.2, easing = "easeOut"})

local stats = ui.node(root, {positionType = "absolute", top = ui.px(16), left = ui.px(16), flexDirection = "column", paddingX = ui.px(16), paddingY = ui.px(12), gap = ui.px(6), backgroundGradient = glass, borderWidth = ui.px(1), borderColor = edge, borderRadius = ui.px(12), boxShadow = true, boxShadowColor = "#00000060", boxShadowY = ui.px(4), boxShadowBlur = ui.px(14)})
local purse = ui.node(stats, {gap = ui.px(24)})
local coinsText = ui.text(purse, {fontSize = 20, fontWeight = 800, color = gold})
local gemsText = ui.text(purse, {fontSize = 20, fontWeight = 800, color = purple})
local bestText = ui.text(purse, {fontSize = 20, fontWeight = 800, color = white})
local staminaText = ui.text(stats, {fontSize = 13, color = grey})
local recordText = ui.text(stats, {fontSize = 13, color = "#7be36b"})

local board = ui.node(root, {positionType = "absolute", top = ui.px(16), right = ui.px(16), width = ui.px(290), flexDirection = "column", padding = ui.px(12), gap = ui.px(4), backgroundGradient = glass, borderWidth = ui.px(1), borderColor = edge, borderRadius = ui.px(12), boxShadow = true, boxShadowColor = "#00000060", boxShadowY = ui.px(4), boxShadowBlur = ui.px(14)})
ui.text(board, {text = "TOP CLIMBS", fontSize = 15, fontWeight = 800, color = gold})
local none = ui.text(board, {text = "No climbs yet. Be the first!", fontSize = 14, color = white})
local row1 = ui.node(board, {justifyContent = "spaceBetween", paddingX = ui.px(8), paddingY = ui.px(4), borderRadius = ui.px(6), backgroundColor = "#ffe14a24"})
local n1 = ui.text(row1, {width = ui.px(180), textOverflow = "ellipsis", fontSize = 14, color = gold})
local s1 = ui.text(row1, {fontSize = 14, fontWeight = 800, color = gold})
local row2 = ui.node(board, {justifyContent = "spaceBetween", paddingX = ui.px(8), paddingY = ui.px(4), borderRadius = ui.px(6), backgroundColor = "#ffffff0a"})
local n2 = ui.text(row2, {width = ui.px(180), textOverflow = "ellipsis", fontSize = 14, color = white})
local s2 = ui.text(row2, {fontSize = 14, fontWeight = 800, color = white})
local row3 = ui.node(board, {justifyContent = "spaceBetween", paddingX = ui.px(8), paddingY = ui.px(4), borderRadius = ui.px(6), backgroundColor = "#ffffff0a"})
local n3 = ui.text(row3, {width = ui.px(180), textOverflow = "ellipsis", fontSize = 14, color = white})
local s3 = ui.text(row3, {fontSize = 14, fontWeight = 800, color = white})
local row4 = ui.node(board, {justifyContent = "spaceBetween", paddingX = ui.px(8), paddingY = ui.px(4), borderRadius = ui.px(6), backgroundColor = "#ffffff0a"})
local n4 = ui.text(row4, {width = ui.px(180), textOverflow = "ellipsis", fontSize = 14, color = white})
local s4 = ui.text(row4, {fontSize = 14, fontWeight = 800, color = white})
local row5 = ui.node(board, {justifyContent = "spaceBetween", paddingX = ui.px(8), paddingY = ui.px(4), borderRadius = ui.px(6), backgroundColor = "#ffffff0a"})
local n5 = ui.text(row5, {width = ui.px(180), textOverflow = "ellipsis", fontSize = 14, color = white})
local s5 = ui.text(row5, {fontSize = 14, fontWeight = 800, color = white})

-- The step count sits inside a ring of stamina. The ring has no transition: a
-- jump refills it at once and it must never show more time than is left.
local climb = ui.node(root, {positionType = "absolute", top = ui.px(12), left = ui.percent(50), translateX = ui.percent(-50), width = ui.px(140), height = ui.px(140), justifyContent = "center", alignItems = "center", backgroundGradient = glass, borderRadius = ui.px(70), boxShadow = true, boxShadowColor = "#00000060", boxShadowY = ui.px(4), boxShadowBlur = ui.px(14)})
local bar = ui.meter(climb, {positionType = "absolute", top = ui.px(0), left = ui.px(0), width = ui.px(140), height = ui.px(140), direction = "clockwise", strokeWidth = ui.px(10), value = 1, maximum = 1, color = "#8df06a", trackColor = "#ffffff1f"})
local countText = ui.text(climb, {fontSize = 44, fontWeight = 800, color = white, textShadow = true, textShadowColor = "#000000a0", textShadowY = ui.px(2), transition = 0.1, easing = "easeOut"})
local gain = ui.text(root, {positionType = "absolute", left = ui.percent(50), translateX = ui.percent(-50), top = ui.percent(62), fontSize = 34, fontWeight = 800, color = gold, textShadow = true, textShadowColor = "#000000c0", textShadowX = ui.px(2), textShadowY = ui.px(2)})
local banner = ui.text(root, {positionType = "absolute", left = ui.percent(50), translateX = ui.percent(-50), top = ui.percent(28), fontSize = 46, fontWeight = 800, color = "#ffe680", textShadow = true, textShadowColor = "#000000c0", textShadowX = ui.px(2), textShadowY = ui.px(3)})
local hint = ui.text(root, {positionType = "absolute", left = ui.percent(50), translateX = ui.percent(-50), bottom = ui.px(16), fontSize = 16, paddingX = ui.px(18), paddingY = ui.px(10), color = white, backgroundColor = dark, borderWidth = ui.px(1), borderColor = edge, borderRadius = ui.px(12)})
local prompt = ui.node(root, {positionType = "absolute", left = ui.percent(50), translateX = ui.percent(-50), top = ui.percent(54), flexDirection = "column", paddingX = ui.px(18), paddingY = ui.px(12), gap = ui.px(6), backgroundGradient = glass, borderWidth = ui.px(1), borderColor = edge, borderRadius = ui.px(12)})
local action = ui.text(prompt, {fontSize = 17, fontWeight = 700, color = white})
local lift1 = ui.text(prompt, {fontSize = 13, color = gold})
local lift2 = ui.text(prompt, {fontSize = 13, color = gold})
local lift3 = ui.text(prompt, {fontSize = 13, color = gold})
local lift4 = ui.text(prompt, {fontSize = 13, color = gold})

hook.Add("Present", "Stairs.hud", function()
    local game = view.data
    local target = view.target
    local climbing = game.run == run
    local share = 1
    local hintText = ""
    local promptText = ""
    local pad = false
    if climbing then
        if not held and not failed and game.limit > 0 then share = math.clamp(left / game.limit, 0, 1) end
        if game.ride then
            hintText = "Riding the elevator..."
        elseif held and step > 0 then
            hintText = "Jump when you are ready:  [Space]  or  [Shift]"
        elseif step < 6 or failed then
            hintText = "[Space]  Jump ahead      [Shift]  Turn and jump      [X]  Get off"
        end
    elseif target and target.distance <= shared.REACH then
        if target.Shop then
            promptText = "[E]   Open the shop"
        elseif target.Pad then
            promptText = "[E]   Climb the stairs"
            pad = true
        end
    end
    local lobby = not climbing

    stats.visible = game.nCoins ~= nil
    coinsText.text = "COINS  " .. (game.nCoins or "")
    gemsText.text = "GEMS  " .. (game.nGems or "")
    bestText.text = "BEST  " .. (game.nBest or "")
    bestText.visible = lobby
    staminaText.text = game.stamina or ""
    staminaText.visible = lobby
    recordText.text = game.record or ""
    recordText.visible = lobby

    board.visible = lobby and game.nCoins ~= nil
    none.visible = game.n1 == nil
    row1.visible = game.n1 ~= nil
    n1.text = game.n1 or ""
    s1.text = game.s1 or ""
    row2.visible = game.n2 ~= nil
    n2.text = game.n2 or ""
    s2.text = game.s2 or ""
    row3.visible = game.n3 ~= nil
    n3.text = game.n3 or ""
    s3.text = game.s3 or ""
    row4.visible = game.n4 ~= nil
    n4.text = game.n4 or ""
    s4.text = game.s4 or ""
    row5.visible = game.n5 ~= nil
    n5.text = game.n5 or ""
    s5.text = game.s5 or ""

    climb.visible = climbing
    countText.text = game.count or ""
    bar.value = share
    bar.color = share < 0.35 and "#ff5a4f" or "#8df06a"
    countText.scale = flash < 0.25 and 1.2 or 1 -- each jump bumps the number
    -- The pick-up total drifts up and goes; sparkle runs 0 to 1 in under a second.
    gain.visible = climbing and sparkle < 1 and not failed
    gain.text = (gemmed and game.gems or game.gain) or ""
    gain.color = gemmed and purple or gold
    gain.top = ui.percent(62 - sparkle * 5)
    banner.visible = climbing and (drop > 0 or bless < 1)
    banner.text = drop > 0 and "Falling!" or "Second chance!"
    banner.color = drop > 0 and "#ff8a80" or "#ffe680"
    hint.visible = hintText ~= ""
    hint.text = hintText
    jolt.opacity = climbing and failed and drop == 0 and 1 or 0

    prompt.visible = promptText ~= ""
    action.text = promptText
    lift1.text = pad and game.lift1 or ""
    lift2.text = pad and game.lift2 or ""
    lift3.text = pad and game.lift3 or ""
    lift4.text = pad and game.lift4 or ""
    lift1.visible = lift1.text ~= ""
    lift2.visible = lift2.text ~= ""
    lift3.visible = lift3.text ~= ""
    lift4.visible = lift4.text ~= ""
end)
