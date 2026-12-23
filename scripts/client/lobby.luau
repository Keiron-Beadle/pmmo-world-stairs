-- The lobby: the halo and the shop. The rest of the screen is in climb.luau.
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
local shop = ui.menu("shop", {width = ui.px(380), flexDirection = "column", padding = ui.px(20), gap = ui.px(12), backgroundGradient = {kind = "linear", angle = math.pi, stops = {{color = "#252d5cf5"}, {color = "#10142bf5"}}}, borderWidth = ui.px(1), borderColor = "#8fa8ff40", borderRadius = ui.px(16), boxShadow = true, boxShadowColor = "#00000080", boxShadowY = ui.px(8), boxShadowBlur = ui.px(28)})
ui.text(shop, {text = "SHOP", fontSize = 26, fontWeight = 800, color = "#f1f3f5"})
local wallet = ui.text(shop, {fontSize = 15, color = "#ffe14a"})
local staminaCard = ui.node(shop, {flexDirection = "column", padding = ui.px(14), gap = ui.px(8), backgroundColor = "#ffffff0d", borderRadius = ui.px(10)})
local level = ui.text(staminaCard, {fontSize = 19, fontWeight = 700, color = "#92e5ad"})
ui.text(staminaCard, {text = "More time on every step.", fontSize = 14, color = "#a9b2bd"})
local staminaBuy = ui.button(staminaCard, {padding = ui.px(12), label = "Upgrade stamina", justifyContent = "center", backgroundColor = "#92e5ad", hoverColor = "#b4f0c8", pressedColor = "#74c790", disabledColor = "#2b3152", disabledTextColor = "#8f98b3", borderRadius = ui.px(8), transition = 0.12})
local staminaOffer = ui.text(staminaBuy, {fontSize = 16, fontWeight = 700, color = "#16281f"})
local haloCard = ui.node(shop, {flexDirection = "column", padding = ui.px(14), gap = ui.px(8), backgroundColor = "#ffffff0d", borderRadius = ui.px(10)})
ui.text(haloCard, {text = "Halo", fontSize = 19, fontWeight = 700, color = "#d9b8ff"})
ui.text(haloCard, {text = "A 1 in 4 chance to survive a mistake.", fontSize = 14, color = "#a9b2bd"})
local haloBuy = ui.button(haloCard, {padding = ui.px(12), label = "Buy the halo", justifyContent = "center", backgroundColor = "#d9b8ff", hoverColor = "#e8d3ff", pressedColor = "#b994e6", disabledColor = "#2b3152", disabledTextColor = "#8f98b3", borderRadius = ui.px(8), transition = 0.12})
local haloOffer = ui.text(haloBuy, {fontSize = 16, fontWeight = 700, color = "#231a30"})
local close = ui.button(shop, {padding = ui.px(10), label = "Close", justifyContent = "center", backgroundColor = "#343c6b", hoverColor = "#465090", pressedColor = "#2a3158", borderRadius = ui.px(8), transition = 0.12})
ui.text(close, {text = "Close", fontSize = 16, color = "#f1f3f5"})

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
