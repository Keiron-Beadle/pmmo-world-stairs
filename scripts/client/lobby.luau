local ink = "10142bed"
local white = "f1f3f5"
local gold = "ffe14a"

-- The stats card, in the lobby and on the stairs: three columns with a small
-- label over each number, then stamina and the record. Numbers arrive as text.
hook.Add("Draw", "Stairs.stats", function()
    local game = view.data
    if not game.nCoins then return end
    -- The game allows client scripts 2 ms a frame, and a climb needs most of it,
    -- so on the stairs the card shrinks to the two numbers that change.
    if game.run then
        if view.width < 760 then return end -- no room beside the step counter
        draw.rect(16, 92, 190, 34, ink)
        draw.text(28, 116, game.nCoins, 18, gold)
        draw.text(110, 116, game.nGems, 18, "d38cff")
        return
    end
    local x = 16
    local y = 92
    draw.rect(x, y, 312, 104, ink)
    draw.rect(x, y, 312, 3, gold)
    draw.circle(x + 20, y + 24, 5, gold)
    draw.text(x + 32, y + 28, "COINS", 11, "a9b2bd")
    draw.text(x + 14, y + 56, game.nCoins, 24, gold)
    draw.circle(x + 124, y + 24, 5, "d38cff")
    draw.text(x + 136, y + 28, "GEMS", 11, "a9b2bd")
    draw.text(x + 118, y + 56, game.nGems, 24, "d38cff")
    draw.text(x + 222, y + 28, "YOUR BEST", 11, "a9b2bd")
    draw.text(x + 222, y + 56, game.nBest, 24, white)
    draw.rect(x + 14, y + 68, 284, 1, "ffffff30")
    draw.text(x + 14, y + 90, game.stamina, 12, "a9b2bd")
    draw.text(x + 124, y + 90, game.record, 12, "7be36b")
end)

-- The halo floats over the player's own head, in the lobby and on the stairs.
-- It is a local model, so other players do not see it.
hook.Add("Render", "Stairs.halo", function(dt)
    local game = view.data
    local me = view.player
    if not game.halo or not me then return end
    if game.run and not game.body then return end -- a goat is climbing in their place
    scene.model("halo", "halo", me.x, me.y + 1.15, me.z, 0)
end)

hook.Add("Draw", "Stairs.prompt", function()
    local target = view.target
    if view.data.run or not target or target.distance > shared.REACH then return end
    local text = "[E]   Climb the stairs"
    if target.Shop then
        text = "[E]   Open the shop"
    elseif not target.Pad then
        return
    end
    draw.rect(view.width / 2 - 110, view.height / 2 + 30, 220, 36, ink)
    draw.text(view.width / 2 - 94, view.height / 2 + 54, text, 15, white)
    local game = view.data
    if not target.Pad or not game.lift1 then return end
    draw.rect(view.width / 2 - 110, view.height / 2 + 70, 220, 100, ink)
    draw.text(view.width / 2 - 94, view.height / 2 + 92, game.lift1, 13, gold)
    draw.text(view.width / 2 - 94, view.height / 2 + 114, game.lift2 or "", 13, gold)
    draw.text(view.width / 2 - 94, view.height / 2 + 136, game.lift3 or "", 13, gold)
    draw.text(view.width / 2 - 94, view.height / 2 + 158, game.lift4 or "", 13, gold)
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
    local y = view.height / 2 - 166
    draw.rect(0, 0, view.width, view.height, "07150fca")
    draw.rect(x, y, 340, 332, ink)
    draw.text(x + 24, y + 42, game.stamina or "", 24, white)
    draw.text(x + 24, y + 70, "More time on every step.", 15, "a9b2bd")
    draw.text(x + 24, y + 98, "Coins  " .. (game.nCoins or ""), 16, gold)
    draw.text(x + 180, y + 98, "Gems  " .. (game.nGems or ""), 16, "d38cff")
    draw.button("stamina", x + 24, y + 120, 292, 44, game.offer or "", "92e5ad", "16281f", game.affordable == true)
    draw.text(x + 24, y + 196, "Halo: a 1 in 4 chance to survive a mistake.", 15, "a9b2bd")
    draw.button("halo", x + 24, y + 212, 292, 44, game.haloOffer or "", "d9b8ff", "16281f", game.haloOk == true)
    draw.button("close", x + 24, y + 268, 292, 40, "Close", "304b3a", "fff3d7", true)
end)

hook.Add("Click", "Stairs.shop", function(menu, button)
    if menu ~= "shop" then return end
    if button == "stamina" then net.send("stamina") end
    if button == "halo" then net.send("halo") end
    if button == "close" then ui.close() end
end)

hook.Add("DrawWorld", "Stairs.signs", function(entity)
    if entity.distance > 14 or view.data.run then return end -- signs cost script time every frame
    if entity.Lines then
        -- World panels always face the camera, so the sign is a board on one
        -- post that reads as turning towards whoever looks at it.
        local lines = entity.Lines
        draw.billboard(2.05, 3)
        draw.rect(0, 0, 320, 96, ink)
        draw.rect(0, 0, 320, 19, "2a2f55")
        draw.rect(0, 19, 320, 2, gold)
        draw.text(10, 15, "TOP CLIMBS", 13, gold)
        draw.text(262, 15, "STEPS", 11, "a9b2bd")
        if not lines.n1 then draw.text(10, 58, "No climbs yet. Be the first!", 14, white) end
        draw.rect(0, 36, 320, 15, "ffffff10")
        draw.rect(0, 66, 320, 15, "ffffff10")
        draw.text(10, 33, lines.n1 or "", 13, gold)
        draw.text(262, 33, lines.s1 or "", 13, gold)
        draw.text(10, 48, lines.n2 or "", 13, white)
        draw.text(262, 48, lines.s2 or "", 13, white)
        draw.text(10, 63, lines.n3 or "", 13, white)
        draw.text(262, 63, lines.s3 or "", 13, white)
        draw.text(10, 78, lines.n4 or "", 13, white)
        draw.text(262, 78, lines.s4 or "", 13, white)
        draw.text(10, 93, lines.n5 or "", 13, white)
        draw.text(262, 93, lines.s5 or "", 13, white)
    elseif entity.Shop then
        draw.billboard(3, 2)
        draw.rect(8, 8, 304, 80, ink)
        draw.text(58, 58, "UPGRADE SHOP", 28, gold)
    end
end)
