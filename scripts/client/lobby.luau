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

-- The shop: a menu opened with E at the stall. The server decides every purchase.
local shop = ui.menu("shop", {width = ui.px(340), flexDirection = "column", padding = ui.px(24), gap = ui.px(10), backgroundColor = "#10142bed", borderRadius = ui.px(6)})
local level = ui.text(shop, {fontSize = 24, color = "#f1f3f5"})
ui.text(shop, {text = "More time on every step.", fontSize = 15, color = "#a9b2bd"})
local wallet = ui.text(shop, {fontSize = 15, color = "#ffe14a"})
local staminaBuy = ui.button(shop, {padding = ui.px(12), label = "Upgrade stamina", justifyContent = "center", backgroundColor = "#92e5ad", hoverColor = "#b4f0c8"})
local staminaOffer = ui.text(staminaBuy, {fontSize = 16, color = "#16281f"})
ui.text(shop, {text = "Halo: a 1 in 4 chance to survive a mistake.", fontSize = 15, color = "#a9b2bd"})
local haloBuy = ui.button(shop, {padding = ui.px(12), label = "Buy the halo", justifyContent = "center", backgroundColor = "#d9b8ff", hoverColor = "#e8d3ff"})
local haloOffer = ui.text(haloBuy, {fontSize = 16, color = "#16281f"})
local close = ui.button(shop, {padding = ui.px(10), label = "Close", justifyContent = "center", backgroundColor = "#304b3a", hoverColor = "#3f6049"})
ui.text(close, {text = "Close", fontSize = 16, color = "#fff3d7"})

staminaBuy.onPress = function()
    net.start("stamina")
    net.send()
end
haloBuy.onPress = function()
    net.start("halo")
    net.send()
end
close.onPress = function()
    ui.closeMenu(shop)
end

hook.Add("Input", "Stairs.shop", function(key, pressed)
    if key ~= "E" or not pressed or view.data.run then return end
    local target = view.target
    if target and target.Shop and target.distance <= shared.REACH then ui.openMenu(shop) end
end)

hook.Add("Present", "Stairs.shop", function()
    if view.menu ~= "shop" then return end
    local game = view.data
    level.text = game.stamina or ""
    wallet.text = game.wallet or ""
    staminaOffer.text = game.offer or ""
    haloOffer.text = game.haloOffer or ""
    staminaBuy.enabled = game.affordable == true
    haloBuy.enabled = game.haloOk == true
end)
