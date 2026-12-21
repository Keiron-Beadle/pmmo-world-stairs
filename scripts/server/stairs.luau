-- Each client plays its own run and reports how far it has climbed. The server
-- lays out the stairs, counts coins and records, and only checks that a report is
-- humanly possible. The host drops key presses beyond five a second, so judging
-- each press here failed fast climbers who had done nothing wrong.
--
-- A run keeps a sliding window of the stairs as two bit fields, lowest bit first.
-- Bit BEHIND is the current step. In `bits` a 1 means the next step is to the
-- right. In `coins` a 1 means that step holds a pickup. 30 bits fit a view number.
local rules = {
    -- Seconds allowed on one step: (stamina_base + stamina_per_level * (level - 1)) / (1 + step / stamina_ramp)
    stamina_base = 2, stamina_per_level = 0.3, stamina_ramp = 100, max_level = 20,
    -- Upgrading from a level costs cost_base + cost_per_level * (level - 1)
    cost_base = 10, cost_per_level = 5,
    -- Pickups on every fifth step are purple gems, a second currency. The client
    -- draws them that way too.
    coin_value = 1, gem_every = 5,
    -- The halo costs halo_cost gems. One mistake in halo_odds is then forgiven:
    -- the climber hovers for halo_hover seconds and is put back on their step.
    halo_cost = 10, halo_odds = 4, halo_hover = 0.7,
    -- Keys 1 to 4 at a pad buy an elevator ride to lift_every steps times the key,
    -- for lift_cost coins times the key, once the climber's best has reached it.
    -- The ride starts and ends at lift_slow steps a second.
    lift_every = 250, lift_cost = 100, lift_slow = 4,
}

local BEHIND = 4
local WINDOW = 30
local CURRENT = 16 -- 2 ^ BEHIND
local NEWEST = 536870912 -- 2 ^ (WINDOW - 1)
local COIN_ODDS = 8
local GRACE = 0.8 -- seconds a report may trail the jump it describes
local PACE = 14 -- most steps a second a report may claim
local BOARD_SIZE = 5

-- The stairs change color on entering each zone: zone 3 uses models/step3.json,
-- which repeats its trim color.
local zones = {
    {from = 0, trim = "a6e86a", name = "The Meadow"},
    {from = 100, trim = "ffd27a", name = "Above the Meadow"},
    {from = 250, trim = "ffb3c8", name = "Sunset Reach"},
    {from = 400, trim = "a9bcff", name = "The Night Stair"},
    {from = 600, trim = "8dffdc", name = "Aurora Heights"},
    {from = 800, trim = "f59dff", name = "Edge of Space"},
    {from = 1000, trim = "ffe9a0", name = "The Golden Beyond"},
}

local now = 0
local runs = {}     -- player ID -> run
local profiles = {} -- player ID -> money, level, best and what was last saved
local top = {}      -- best climbs, highest first
local outbox = {}   -- player ID -> notice
local serial = 0

-- The guide does not promise math.random, so this is a small Lehmer generator.
local seed = 1
local function random(n)
    seed = seed * 48271 % 2147483647
    return seed % n + 1
end

local function place(id, tag, x, z, yaw, width, height)
    local entity = ecs.find(id) or ecs.spawn(id)
    entity:set("Position", {x = x, z = z, yaw = yaw})
    entity:set("Bounds", {width = width, depth = 1.8, height = height})
    entity:set("Model", {id = tag})
    return entity
end

local function publish()
    local fields = {}
    for i, entry in ipairs(top) do
        fields["name" .. i], fields["score" .. i] = entry.name, entry.score
    end
    local board = ecs.find("board")
    if board then
        board:set("Board", fields)
    end
end

hook.Add("Start", "Stairs.setup", function()
    seed = math.floor(ecs.now()) % 2147483646 + 1
    for i = 1, 4 do
        place("pad" .. i, "pad", i * 4 - 10, shared.PAD_Z, 0, 1.8, 1.3):set("Pad", {number = i})
    end
    -- An earlier version left these behind in world storage.
    for _, rail in ipairs(ecs.query({"Rail"})) do rail:despawn() end
    for _, stage in ipairs(ecs.query({"Stage"})) do
        if stage:has("Pad") then stage:remove("Stage") else stage:despawn() end
    end
    place("shop", "shop", 12, 2, 0, 2.4, 2.4):set("Shop", {open = true})
    local saved = place("board", "board", -12, 2, 0, 4.4, 2.4):get("Board")
    if not saved then return end
    for i = 1, BOARD_SIZE do
        local name, score = saved["name" .. i], tonumber(saved["score" .. i] or "")
        if name and score then top[#top + 1] = {name = name, score = score} end
    end
    publish()
end)

local function nameOf(player)
    return #player.name <= 28 and player.name or "Player " .. player.id
end

local function submit(name, score)
    local mine
    for _, entry in ipairs(top) do
        if entry.name == name then mine = entry end
    end
    if mine then
        if score <= mine.score then return end
        mine.score = score
    else
        if #top == BOARD_SIZE then
            if score <= top[BOARD_SIZE].score then return end
            top[BOARD_SIZE] = nil
        end
        top[#top + 1] = {name = name, score = score}
    end
    for i = #top, 2, -1 do
        if top[i].score > top[i - 1].score then top[i], top[i - 1] = top[i - 1], top[i] end
    end
    publish()
end

-- Progress loads and saves only inside player callbacks, where these methods exist.
local function load(player)
    local profile = profiles[player.id]
    if not profile then
        profile = {name = nameOf(player), money = 0, level = 1, best = 0, gems = 0, halo = 0, saved = {}}
        profiles[player.id] = profile
        for _, key in ipairs({"money", "level", "best", "gems", "halo"}) do
            profile[key] = player:read(key) or profile[key]
            profile.saved[key] = profile[key]
        end
    end
    return profile
end

local function save(player)
    local profile = load(player)
    for _, key in ipairs({"money", "level", "best", "gems", "halo"}) do
        if profile[key] ~= profile.saved[key] then
            player:save(key, profile[key])
            profile.saved[key] = profile[key]
        end
    end
    if profile.best > 0 then submit(profile.name, profile.best) end
end

-- A signed-in profile arrives after the player joins. Start over from what it
-- holds, or a guest's empty wallet could be saved on top of it.
local function restore(player)
    runs[player.id], profiles[player.id] = nil, nil
    load(player)
end
hook.Add("Join", "Stairs.load", restore)
hook.Add("ProfileReady", "Stairs.load", restore)
hook.Add("Tick", "Stairs.save", save)

-- Holds a climber's real character in the air on their current step. Teleports
-- exist only inside player callbacks, so a short timer keeps this going through
-- elevator rides and falls. If the game refuses the spot (too high, or past the
-- edge of the field), profile.body goes false and the client draws a goat instead.
local function seat(player)
    local run = runs[player.id]
    if not run then return end
    player:freeze(true, true) -- hold position and facing, so the mouse cannot turn them
    local share = 1
    if run.phase == "fall" then share = math.max(0, math.min(1, (run.endsAt - now) / HZ / run.fall)) end
    local x = run.pad * 4 - 10 + run.col * shared.RUN * share
    local y = shared.GROUND + 0.96 + math.ceil(run.step * share) * shared.RISE -- by eye: 1.06 left the feet floating
    -- After a mistake they hang in the air on the wrong side, before the fall or
    -- before a halo puts them back.
    if run.hover and now < run.hover or run.phase == "fall" and share == 1 then
        x = x - (math.floor(run.bits / 16) % 2 * 2 - 1) * shared.RUN * 0.6
        y = y + 0.5
    end
    local yaw = run.facing == 1 and -1.5708 or 1.5708 -- a quarter turn: right is east
    -- Each teleport jolts that player's camera, so send one only on a move.
    if x ~= run.x or y ~= run.y or yaw ~= run.yaw then
        run.x, run.y, run.yaw = x, y, yaw
        run.profile.body = player:teleport({x = x, y = y, z = shared.PAD_Z}, yaw) == true
    end
    player:timer("seat", 0.1)
end
hook.Add("Tick", "Stairs.seat", seat)
hook.Add("Timer", "Stairs.seat", function(player, id)
    if id == "seat" then seat(player) end
end)

local function limit(run)
    local full = rules.stamina_base + rules.stamina_per_level * (run.profile.level - 1)
    return full / (1 + run.step / rules.stamina_ramp)
end

local function upgradeCost(profile)
    return rules.cost_base + rules.cost_per_level * (profile.level - 1)
end

local function canUpgrade(profile)
    return profile.level < rules.max_level and profile.money >= upgradeCost(profile)
end

-- A pickup needs two empty steps before it, which also caps how many are drawn.
local function pickup(coins, newest)
    local recent = math.floor(coins / (newest / 4))
    return recent == 0 and random(COIN_ODDS) == 1
end

local function paint(run)
    for i, zone in ipairs(zones) do
        if run.step >= zone.from then run.zone, run.model = zone, "step" .. i end
    end
end

local function newRun(profile, pad)
    serial = serial + 1
    local run = {
        serial = serial, profile = profile, pad = pad, phase = "climb", step = 0, facing = 1,
        bits = 0, coins = 0, col = 0, earned = 0, gems = 0, try = 0, spared = 0, heard = now, record = top[1] and top[1].score or 0,
    }
    local bit = 1
    for i = 0, WINDOW - 1 do
        if random(2) == 1 then run.bits = run.bits + bit end
        if i > BEHIND + 4 and pickup(run.coins, bit) then run.coins = run.coins + bit end
        bit = bit * 2
    end
    run.facing = math.floor(run.bits / CURRENT) % 2 -- start out facing the first step
    paint(run)
    return run
end

local function fail(run)
    local fall = math.min(shared.FALL_MAX, shared.FALL_BASE + shared.FALL_PER_STEP * run.step)
    run.phase, run.fall = "fall", fall
    run.endsAt = now + math.ceil((shared.HANG + fall) * HZ)
    if run.step > run.record then
        for id in pairs(profiles) do
            outbox[id] = run.profile.name .. " set a new record: " .. run.step .. " steps!"
        end
    end
end

local function nextWay(bits)
    return math.floor(bits / CURRENT) % 2
end

local function climb(run, riding)
    run.step = run.step + 1
    run.col = run.col + nextWay(run.bits) * 2 - 1
    run.bits = math.floor(run.bits / 2) + (random(2) - 1) * NEWEST
    run.coins = math.floor(run.coins / 2)
    if pickup(run.coins, NEWEST) then run.coins = run.coins + NEWEST end
    paint(run)
    run.deadline = now + math.ceil((limit(run) + GRACE) * HZ)
    local profile = run.profile
    profile.best = math.max(profile.best, run.step)
    if not riding and math.floor(run.coins / CURRENT) % 2 == 1 then
        if run.step % rules.gem_every == 0 then
            profile.gems = math.min(1000000000, profile.gems + 1)
            run.gems = run.gems + 1
        else
            profile.money = math.min(1000000000, profile.money + rules.coin_value)
            run.earned = run.earned + rules.coin_value
        end
    end
end

input.bind("E", shared.REACH)
input.bind("X")
for floor = 1, 4 do input.bind("" .. floor, shared.REACH) end

-- An elevator plays the stairs by itself: slowly at first, fastest half way,
-- slowly again at the end. Nothing is collected on the way up.
local function ride(run)
    local share = run.step / run.goal
    local fastest = 30 + run.goal / 12.5
    run.rode = run.rode + (rules.lift_slow + (fastest - rules.lift_slow) * 4 * share * (1 - share)) / HZ
    local jumps = math.min(math.floor(run.rode), run.goal - run.step)
    run.rode = run.rode - jumps
    for _ = 1, jumps do
        run.facing = nextWay(run.bits)
        climb(run, true)
    end
    if run.step >= run.goal then
        run.phase, run.deadline, run.heard = "climb", nil, now -- stamina waits for the first jump
    end
end

hook.Add("Input", "Stairs.keys", function(player, key, entity)
    local run = runs[player.id]
    local floor = tonumber(key)
    if key == "E" or floor then
        if not run and entity and entity:has("Pad") then
            local pad = entity:get("Pad").number
            for _, other in pairs(runs) do
                if other.pad == pad then
                    outbox[player.id] = "That pad is taken. Try another."
                    return
                end
            end
            local profile = load(player)
            if floor then
                local goal, cost = floor * rules.lift_every, floor * rules.lift_cost
                if profile.best < goal then
                    outbox[player.id] = "Climb " .. goal .. " steps to unlock that elevator."
                    return
                elseif profile.money < cost then
                    outbox[player.id] = "That elevator costs " .. cost .. " coins."
                    return
                end
                profile.money = profile.money - cost
                save(player)
            end
            run = newRun(profile, pad)
            run.place = true -- stand them on the pad, facing away from the camera
            if floor then run.phase, run.goal, run.rode = "ride", floor * rules.lift_every, 0 end
            runs[player.id] = run
            seat(player)
        end
        return
    end
    if not run then return end
    if key == "X" then
        runs[player.id] = nil
        save(player)
        player:freeze(false)
        player:teleport({x = run.pad * 4 - 10, z = shared.PAD_Z + 2.5}) -- back to the ground
    end
end)

-- A climber's screen says which step it has reached, and whether it then fell.
local function report(bits, player)
    if bits ~= 97 then return end -- three 32-bit numbers and a flag
    local data = {run = net.readUInt(32), step = net.readUInt(32), try = net.readUInt(32), fail = net.readBool()}
    local run = runs[player.id]
    if not run or run.phase ~= "climb" or data.run ~= run.serial then return end
    local jumps = math.floor((tonumber(data.step) or 0) - run.step)
    local allowed = 2 + math.floor((now - run.heard) / HZ * PACE)
    local zone = run.zone
    for _ = 1, math.min(jumps, allowed) do
        run.facing = nextWay(run.bits)
        climb(run)
    end
    run.heard = now
    if run.zone ~= zone then outbox[player.id] = "You reached " .. run.zone.name .. "!" end
    -- Each mistake is numbered, so a repeated report of one is not judged twice.
    local try = tonumber(data.try) or 0
    if data.fail and jumps <= allowed and try > run.try then
        run.try = try
        if run.profile.halo == 1 and random(rules.halo_odds) == 1 then
            run.spared = run.spared + 1
            run.deadline = nil -- stamina waits for the next jump
            run.hover = now + math.ceil(rules.halo_hover * HZ)
        else
            fail(run)
        end
    end
    seat(player)
end
-- Named messages allow 30 a second. Request is the slower fallback for a game
-- build without them.
net.receive("at", report)
hook.Add("Request", "Stairs.report", function(player, action, data)
    if action == "at" then report(player, data) end
end)

local function shop(player, action)
    if runs[player.id] then return end
    local profile = load(player)
    if action == "halo" and profile.halo == 0 and profile.gems >= rules.halo_cost then
        profile.gems = profile.gems - rules.halo_cost
        profile.halo = 1
        save(player)
    end
    if action ~= "stamina" then return end
    if not canUpgrade(profile) then return end
    profile.money = profile.money - upgradeCost(profile)
    profile.level = profile.level + 1
    save(player)
end
net.receive("stamina", function(bits, player) shop(player, "stamina") end)
net.receive("halo", function(bits, player) shop(player, "halo") end)
hook.Add("Request", "Stairs.shop", shop)

-- Clients print every number with a decimal point, so anything shown as text is
-- sent as text.
local function viewOf(profile, run)
    local leader = top[1]
    local wallet = "Coins  " .. profile.money .. "    Gems  " .. profile.gems .. "    Your best  " .. profile.best
    local record = leader and "Record  " .. leader.score .. "  " .. leader.name or "No record yet"
    local stamina = "Stamina level " .. profile.level
    if not run then
        local full = profile.level >= rules.max_level
        local idle = {
            wallet = wallet, record = record, stamina = stamina,
            nCoins = "" .. profile.money, nGems = "" .. profile.gems, nBest = "" .. profile.best,
            offer = full and "Fully upgraded" or "Upgrade for " .. upgradeCost(profile) .. " coins",
            affordable = canUpgrade(profile), halo = profile.halo == 1,
            haloOffer = profile.halo == 1 and "Halo owned" or "Halo for " .. rules.halo_cost .. " gems",
            haloOk = profile.halo == 0 and profile.gems >= rules.halo_cost,
        }
        -- The top climbs, for the list on screen in the lobby. Numbers go as text.
        for i, entry in ipairs(top) do
            idle["n" .. i], idle["s" .. i] = i .. "   " .. entry.name, "" .. entry.score
        end
        for floor = 1, 4 do
            local goal = floor * rules.lift_every
            if profile.best >= goal then
                idle["lift" .. floor] = "[" .. floor .. "]   Elevator to " .. goal .. "   " .. floor * rules.lift_cost .. " coins"
            end
        end
        return idle
    end
    local count = run.step
    if run.phase == "fall" then
        local share = math.min(1, (run.endsAt - now) / HZ / run.fall)
        count = math.ceil(run.step * share)
    end
    return {
        run = run.serial, step = run.step, facing = run.facing, model = run.model,
        limit = run.phase == "fall" and 0 or limit(run),
        bits = run.bits, coins = run.coins, count = "" .. count,
        wallet = wallet, record = record, stamina = stamina,
        nCoins = "" .. profile.money, nGems = "" .. profile.gems, nBest = "" .. profile.best,
        px = run.pad * 4 - 10, col = run.col, ride = run.phase == "ride",
        gain = "COINS  +" .. run.earned, gems = "GEMS  +" .. run.gems, body = profile.body == true,
        halo = profile.halo == 1, spared = run.spared,
    }
end

hook.Add("Step", "Stairs.runs", function(tick, players)
    now = tick
    random(2) -- keep the sequence moving so each run depends on when it starts
    local present, climbing = {}, nil
    for _, player in ipairs(players) do
        local id = player.id
        local profile, run = profiles[id], runs[id]
        present[id] = true

        if run and run.phase == "ride" then ride(run) end
        if run and run.phase == "climb" and run.deadline and now >= run.deadline then fail(run) end
        if run and run.phase == "fall" and now >= run.endsAt then
            run = newRun(profile, run.pad)
            runs[id] = run
        end

        if run and run.place then
            player.reset, player.yaw, run.place = "pad" .. run.pad, 0, nil
            run.x = nil -- the reset faces them north, so the next seat() must turn them to the stairs
        end
        player.occlude = true
        -- The client does not call input.lock: that also silences its own key listener.
        player.movement_locked = run ~= nil
        player.suffix = run and "   " .. run.step .. " steps" or ""
        player.notice = outbox[id]
        outbox[id] = nil
        if profile then player.view = viewOf(profile, run) end
        if run and (run.step > 0 or run.phase == "fall") then climbing = true end
    end
    for id in pairs(profiles) do
        if not present[id] then
            profiles[id], runs[id], outbox[id] = nil, nil, nil
        end
    end
    return climbing -- a live update would cut off everyone mid-climb
end)
