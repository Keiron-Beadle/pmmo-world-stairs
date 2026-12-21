-- The lobby: the halo and the shop. The screen itself is ui/, fed by climb.luau.
-- The halo floats over the player's own head, in the lobby and on the stairs.
-- It is a local model, so other players do not see it.
hook.Add("Render", "Stairs.halo", function(dt)
    local game = view.data
    local me = view.player
    if not game.halo or not me then return end
    if game.run and not game.body then return end -- a goat is climbing in their place
    scene.model("halo", "halo", me.x, me.y + 1.15, me.z, 0)
end)

hook.Add("Input", "Stairs.shop", function(key, pressed)
    if key ~= "E" or not pressed or view.data.run then return end
    local target = view.target
    if target and target.Shop and target.distance <= shared.REACH then ui.send("menu", {name = "shop"}) end
end)

ui.receive("shop.buy", function(order)
    if order.item == "stamina" or order.item == "halo" then
        net.start(order.item)
        net.send()
    end
end)

ui.receive("menu.close", function()
    ui.send("menu", {name = ""})
end)
