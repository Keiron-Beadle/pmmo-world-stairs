-- The server owns every run. Clients predict their own key presses for feel, but
-- only steps counted here reach records, coins or saves.
--
-- A run keeps a sliding window of the stairs as two bit fields, lowest bit first.
-- Bit BEHIND is the current step. In `bits` a 1 means the next step is to the
-- right. In `coins` a 1 means that step holds a pickup. 30 bits fit a view number.
local BEHIND = 4
local WINDOW = 30
local CURRENT = 16 -- 2 ^ BEHIND
local NEWEST = 536870912 -- 2 ^ (WINDOW - 1)
local COIN_ODDS = 10
local GRACE = 0.2 -- seconds forgiven for network delay
local BOARD_SIZE = 5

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

hook.Add("Start", "Stairs.setup", function()
    seed = math.floor(ecs.now()) % 2147483646 + 1
    for i = 1, 4 do
        place("pad" .. i, "pad", i * 4 - 10, -5, 0, 1.8, 1.3):set("Pad", {number = i})
    end
    place("shop", "shop", 12, 2, 0, 2.4, 2.4):set("Shop", {open = true})
    local saved = place("board", "board", -12, 2, 0, 4.4, 2.4):get("Board")
    if not saved then return end
    for i = 1, BOARD_SIZE do
        local name, score = saved["name" .. i], saved["score" .. i]
        if name and score then top[#top + 1] = {name = name, score = score} end
    end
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
    local fields = {}
    for i, entry in ipairs(top) do
        fields["name" .. i], fields["score" .. i] = entry.name, entry.score
    end
    local board = ecs.find("board")
    if board then board:set("Board", fields) end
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
    local full = shared.STAMINA_BASE + shared.STAMINA_PER_LEVEL * (run.profile.level - 1)
    return full / (1 + run.step / shared.STAMINA_RAMP)
end

local function newRun(profile)
    serial = serial + 1
    local run = {
        serial = serial, profile = profile, phase = "climb", step = 0, facing = 1,
        bits = 0, coins = 0, record = top[1] and top[1].score or 0,
    }
    local bit = 1
    for i = 0, WINDOW - 1 do
        if random(2) == 1 then run.bits = run.bits + bit end
        if i > BEHIND + 4 and random(COIN_ODDS) == 1 then run.coins = run.coins + bit end
        bit = bit * 2
    end
    return run
end

local function fail(run)
    local fall = math.min(shared.FALL_MAX, shared.FALL_BASE + shared.FALL_PER_STEP * run.step)
    run.phase = "fall"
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
    run.coins = math.floor(run.coins / 2) + (random(COIN_ODDS) == 1 and NEWEST or 0)
    run.deadline = now + math.ceil((limit(run) + GRACE) * HZ)
    local profile = run.profile
    profile.best = math.max(profile.best, run.step)
    if math.floor(run.coins / CURRENT) % 2 == 1 then
        local gem = run.step % shared.GEM_EVERY == 0
        profile.money = math.min(1000000000, profile.money + (gem and shared.GEM_VALUE or shared.COIN_VALUE))
    end
end

input.bind("E", shared.REACH)
input.bind("F")
input.bind("C")
input.bind("X")

hook.Add("Input", "Stairs.keys", function(player, key, entity)
    local run = runs[player.id]
    if key == "E" then
        if not run and entity and entity:has("Pad") then runs[player.id] = newRun(load(player)) end
        return
    end
    if not run then return end
    if key == "X" then
        runs[player.id] = nil
        save(player)
    elseif run.phase == "climb" then
        if key == "C" then run.facing = 1 - run.facing end
        if math.floor(run.bits / CURRENT) % 2 == run.facing then climb(run) else fail(run) end
    end
end)

hook.Add("MenuAction", "Stairs.shop", function(player, action)
    if action ~= "stamina" or runs[player.id] then return end
    local profile = load(player)
    local cost = shared.COST_BASE + shared.COST_PER_LEVEL * (profile.level - 1)
    if profile.level >= shared.MAX_LEVEL or profile.money < cost then return end
    profile.money = profile.money - cost
    profile.level = profile.level + 1
    save(player)
end)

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
        player.view = {
            phase = run and run.phase or "idle",
            money = profile and profile.money or 0,
            level = profile and profile.level or 1,
            best = profile and profile.best or 0,
            record = top[1] and top[1].score or 0,
            holder = top[1] and top[1].name or "",
            run = run and run.serial, step = run and run.step, facing = run and run.facing,
            bits = run and run.bits, coins = run and run.coins, limit = run and limit(run),
        }
        if run and (run.step > 0 or run.phase == "fall") then climbing = true end
    end
    for id in pairs(profiles) do
        if not present[id] then
            profiles[id], runs[id], outbox[id] = nil, nil, nil
        end
    end
    return climbing -- a live update would cut off everyone mid-climb
end)
