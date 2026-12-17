local ink = "10142bed"
local white = "f1f3f5"
local gold = "ffe14a"

hook.Add("Draw", "Stairs.stats", function()
    local game = view.data
    if not game.phase then return end
    draw.rect(16, 86, 250, 84, ink)
    draw.text(28, 108, "Coins  " .. game.money, 17, gold)
    draw.text(28, 132, "Your best  " .. game.best, 15, white)
    draw.text(28, 156, "Record  " .. game.record .. "  " .. game.holder, 13, "7be36b")
end)

hook.Add("Draw", "Stairs.prompt", function()
    local target = view.target
    if view.data.run or not target or target.distance > shared.REACH then return end
    local text = "[E]   Climb the stairs"
    if target.Shop then
        text = "[E]   Upgrade stamina"
    elseif not target.Pad then
        return
    end
    draw.rect(view.width / 2 - 110, view.height / 2 + 30, 220, 36, ink)
    draw.text(view.width / 2 - 94, view.height / 2 + 54, text, 15, white)
end)

hook.Add("Input", "Stairs.shop", function(key, pressed)
    if key ~= "E" or not pressed or view.data.run then return end
    local target = view.target
    if target and target.Shop and target.distance <= shared.REACH then ui.open("shop") end
end)

hook.Add("DrawMenu", "Stairs.shop", function(menu)
    if menu ~= "shop" then return end
    local game = view.data
    local x = view.width / 2 - 170
    local y = view.height / 2 - 120
    local level = game.level or 1
    local money = game.money or 0
    local cost = shared.COST_BASE + shared.COST_PER_LEVEL * (level - 1)
    local label = "Upgrade for " .. cost .. " coins"
    if level >= shared.MAX_LEVEL then label = "Fully upgraded" end
    draw.rect(0, 0, view.width, view.height, "07150fca")
    draw.rect(x, y, 340, 240, ink)
    draw.text(x + 24, y + 42, "Stamina level " .. level, 24, white)
    draw.text(x + 24, y + 70, "More time on every step.", 15, "a9b2bd")
    draw.text(x + 24, y + 98, "You have " .. money .. " coins", 16, gold)
    draw.button("stamina", x + 24, y + 120, 292, 44, label, "92e5ad", "16281f", level < shared.MAX_LEVEL and money >= cost)
    draw.button("close", x + 24, y + 176, 292, 40, "Close", "304b3a", "fff3d7", true)
end)

hook.Add("Click", "Stairs.shop", function(menu, button)
    if menu ~= "shop" then return end
    if button == "stamina" then ui.send("stamina") end
    if button == "close" then ui.close() end
end)

hook.Add("DrawWorld", "Stairs.signs", function(entity)
    if entity.distance > 18 then return end
    if entity.Board then
        local board = entity.Board
        draw.billboard(2, 4.4)
        draw.rect(0, 0, 320, 96, ink)
        draw.text(10, 17, "1   " .. board.name1 .. "   " .. board.score1, 14, gold)
        if board.name2 then draw.text(10, 35, "2   " .. board.name2 .. "   " .. board.score2, 14, white) end
        if board.name3 then draw.text(10, 53, "3   " .. board.name3 .. "   " .. board.score3, 14, white) end
        if board.name4 then draw.text(10, 71, "4   " .. board.name4 .. "   " .. board.score4, 14, white) end
        if board.name5 then draw.text(10, 89, "5   " .. board.name5 .. "   " .. board.score5, 14, white) end
    elseif entity.Shop then
        draw.billboard(3, 2)
        draw.rect(8, 8, 304, 80, ink)
        draw.text(58, 58, "STAMINA SHOP", 28, gold)
    end
end)
