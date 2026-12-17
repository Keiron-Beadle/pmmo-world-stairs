-- The server owns every run. Clients predict their own key presses for feel, but
-- only steps counted here reach records, coins or saves.
--
-- A run keeps a sliding window of the stairs as two bit fields, lowest bit first.
-- Bit BEHIND is the current step. In `bits` a 1 means the next step is to the
-- right. In `coins` a 1 means that step holds a pickup. 30 bits fit a view number.
local rules = {
    -- Seconds allowed on one step: (stamina_base + stamina_per_level * (level - 1)) / (1 + step / stamina_ramp)
    stamina_base = 2, stamina_per_level = 0.3, stamina_ramp = 100, max_level = 20,
    -- Upgrading from a level costs cost_base + cost_per_level * (level - 1)
    cost_base = 10, cost_per_level = 5,
    -- Pickups on every fifth step are purple gems. The client draws them that way too.
    coin_value = 1, gem_value = 5, gem_every = 5,
}

local BEHIND = 4
local WINDOW = 30
local CURRENT = 16 -- 2 ^ BEHIND
local NEWEST = 536870912 -- 2 ^ (WINDOW - 1)
local COIN_ODDS = 8
local GRACE = 0.2 -- seconds forgiven for network delay
local SKIPS = 2 -- dropped key presses forgiven at once
local BOARD_SIZE = 5

-- The stairs change color on entering each zone.
local zones = {
    {from = 0, trim = "a6e86a", name = "The Meadow"},
    {from = 100, trim = "ffd27a", name = "Above the Meadow"},
    {from = 250, trim = "ffb3c8", name = "Sunset Reach"},
    {from = 400, trim = "a9bcff", name = "The Night Stair"},
    {from = 600, trim = "8dffdc", name = "Aurora Heights"},
    {from = 800, trim = "f59dff", name = "Edge of Space"},
    {from = 1000, trim = "ffe9a0", name = "The Golden Beyond"},
}

-- Sky colors by height: top, middle and horizon as red, green, blue.
local skies = {
    {0, 63, 140, 214, 150, 208, 240, 255, 232, 190},
    {120, 70, 110, 200, 240, 180, 150, 255, 214, 140},
    {260, 58, 44, 120, 206, 84, 122, 255, 150, 84},
    {400, 12, 16, 54, 40, 42, 112, 112, 80, 164},
    {600, 6, 12, 36, 14, 78, 98, 70, 214, 164},
    {800, 5, 3, 16, 36, 14, 72, 150, 50, 150},
    {1000, 24, 4, 30, 112, 24, 70, 255, 184, 70},
}
local digits = {"0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "a", "b", "c", "d", "e", "f"}

local function skyColor(height, channel)
    local low, high = skies[1], skies[#skies]
    for i = 1, #skies - 1 do
        if height >= skies[i][1] and height < skies[i + 1][1] then low, high = skies[i], skies[i + 1] end
    end
    if height >= high[1] then low = high end
    local share = low == high and 0 or (height - low[1]) / (high[1] - low[1])
    local text = ""
    for i = channel, channel + 2 do
        local value = math.floor(low[i] + (high[i] - low[i]) * share)
        text = text .. digits[math.floor(value / 16) + 1] .. digits[value % 16 + 1]
    end
    return text
end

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
    local fields, lines = {}, {}
    for i, entry in ipairs(top) do
        fields["name" .. i], fields["score" .. i] = entry.name, entry.score
        lines["line" .. i] = i .. "   " .. entry.name .. "   " .. entry.score
    end
    local board = ecs.find("board")
    if board then
        board:set("Board", fields)
        board:set("Lines", lines)
    end
end

hook.Add("Start", "Stairs.setup", function()
    seed = math.floor(ecs.now()) % 2147483646 + 1
    for i = 1, 4 do
        place("pad" .. i, "pad", i * 4 - 10, -5, 0, 1.8, 1.3):set("Pad", {number = i})
    end
    -- An earlier version left these behind in world storage.
    for _, rail in ipairs(ecs.query({"Rail"})) do rail:despawn() end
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
        profile = {name = nameOf(player), money = 0, level = 1, best = 0, saved = {}}
        profiles[player.id] = profile
        for _, key in ipairs({"money", "level", "best"}) do
            profile[key] = player:read(key) or profile[key]
            profile.saved[key] = profile[key]
        end
    end
    return profile
end

local function save(player)
    local profile = load(player)
    for _, key in ipairs({"money", "level", "best"}) do
        if profile[key] ~= profile.saved[key] then
            player:save(key, profile[key])
            profile.saved[key] = profile[key]
        end
    end
    if profile.best > 0 then submit(profile.name, profile.best) end
end

hook.Add("Join", "Stairs.load", function(player)
    -- Join repeats when a signed-in profile is restored. Start over from what it
    -- holds, or a guest's empty wallet could be saved on top of it.
    runs[player.id], profiles[player.id] = nil, nil
    load(player)
end)
hook.Add("Tick", "Stairs.save", save)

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
    run.sky1, run.sky2, run.sky3 = skyColor(run.step, 2), skyColor(run.step, 5), skyColor(run.step, 8)
    for _, zone in ipairs(zones) do
        if run.step >= zone.from then run.zone = zone end
    end
end

local function newRun(profile)
    serial = serial + 1
    local run = {
        serial = serial, profile = profile, phase = "climb", step = 0, facing = 1,
        bits = 0, coins = 0, recent = {0, 0, 0, 0, 0}, record = top[1] and top[1].score or 0,
    }
    local bit = 1
    for i = 0, WINDOW - 1 do
        if random(2) == 1 then run.bits = run.bits + bit end
        if i > BEHIND + 4 and pickup(run.coins, bit) then run.coins = run.coins + bit end
        bit = bit * 2
    end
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

local function climb(run)
    run.step = run.step + 1
    run.bits = math.floor(run.bits / 2) + (random(2) - 1) * NEWEST
    run.coins = math.floor(run.coins / 2)
    if pickup(run.coins, NEWEST) then run.coins = run.coins + NEWEST end
    paint(run)
    run.deadline = now + math.ceil((limit(run) + GRACE) * HZ)
    local profile = run.profile
    profile.best = math.max(profile.best, run.step)
    if math.floor(run.coins / CURRENT) % 2 == 1 then
        local gem = run.step % rules.gem_every == 0
        profile.money = math.min(1000000000, profile.money + (gem and rules.gem_value or rules.coin_value))
    end
end

local function nextWay(bits)
    return math.floor(bits / CURRENT) % 2
end

-- The host drops key presses beyond five a second and never says so. The climber
-- has already seen those jumps, so their next key answers a later step. At that
-- pace, a key that is wrong here but right up to SKIPS steps on counts for them all.
local function press(run, key)
    local recent = run.recent
    local crowded = recent[1] and now - recent[1] <= 1.35 * HZ
    for i = 1, 4 do recent[i] = recent[i + 1] end
    recent[5] = now

    local from, bits = run.facing, run.bits
    for skipped = 0, crowded and SKIPS or 0 do
        local facing = key == "C" and 1 - from or from
        if nextWay(bits) == facing then
            for _ = 0, skipped do climb(run) end
            run.facing = facing
            return
        end
        from, bits = nextWay(bits), math.floor(bits / 2)
    end
    if key == "C" then run.facing = 1 - run.facing end
    fail(run)
end

input.bind("E", shared.REACH)
input.bind("F")
input.bind("C")
input.bind("X")

hook.Add("Input", "Stairs.keys", function(player, key, entity)
    local run = runs[player.id]
    if key == "E" then
        if not run and entity and entity:has("Pad") then
            runs[player.id] = newRun(load(player))
        end
        return
    end
    if not run then return end
    if key == "X" then
        runs[player.id] = nil
        save(player)
    elseif run.phase == "climb" then
        local zone = run.zone
        press(run, key)
        if run.zone ~= zone then outbox[player.id] = "You reached " .. run.zone.name .. "!" end
    end
end)

hook.Add("MenuAction", "Stairs.shop", function(player, action)
    if action ~= "stamina" or runs[player.id] then return end
    local profile = load(player)
    if not canUpgrade(profile) then return end
    profile.money = profile.money - upgradeCost(profile)
    profile.level = profile.level + 1
    save(player)
end)

-- Clients print every number with a decimal point, so anything shown as text is
-- sent as text.
local function viewOf(profile, run)
    local leader = top[1]
    local wallet = "Coins  " .. profile.money .. "      Your best  " .. profile.best
    local record = leader and "Record  " .. leader.score .. "  " .. leader.name or "No record yet"
    local stamina = "Stamina level " .. profile.level
    if not run then
        local full = profile.level >= rules.max_level
        return {
            wallet = wallet, record = record, stamina = stamina,
            offer = full and "Fully upgraded" or "Upgrade for " .. upgradeCost(profile) .. " coins",
            affordable = canUpgrade(profile),
        }
    end
    local count = run.step
    if run.phase == "fall" then
        local share = math.min(1, (run.endsAt - now) / HZ / run.fall)
        count = math.ceil(run.step * share)
    end
    return {
        run = run.serial, step = run.step, facing = run.facing, trim = run.zone.trim,
        limit = run.phase == "fall" and 0 or limit(run),
        bits = run.bits, coins = run.coins, count = "" .. count,
        stats = stamina .. "      " .. wallet .. "      " .. record,
        sky1 = run.sky1, sky2 = run.sky2, sky3 = run.sky3,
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

        if run and run.phase == "climb" and run.deadline and now >= run.deadline then fail(run) end
        if run and run.phase == "fall" and now >= run.endsAt then
            run = newRun(profile)
            runs[id] = run
        end

        player.occlude = true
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
