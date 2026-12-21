"use strict";
// The whole interface. scripts/client/climb.luau sends one "hud" snapshot up to
// 20 times a second and this lays it out. Nothing here decides anything.
const $ = (id) => document.getElementById(id);
function text(id, value) {
  const el = $(id);
  if (el.textContent !== (value || "")) el.textContent = value || "";
}
// The game's timers count up from 0, so a value lower than last time means a
// new one began: restart the animation.
const timers = {};
function replay(id, t) {
  const el = $(id);
  if (t < (timers[id] ?? 1)) {
    el.classList.remove("go");
    void el.offsetWidth;
    el.classList.add("go");
  }
  timers[id] = t;
}

ui.receive("hud", (h) => {
  $("hud").classList.toggle("climbing", !!h.climbing);
  text("coins", h.coins);
  text("gems", h.gems);
  text("best", h.best);
  text("stamina", h.stamina);
  text("record", h.record);
  for (let i = 1; i <= 5; i++) {
    text("n" + i, h["n" + i]);
    text("s" + i, h["s" + i]);
    $("n" + i).parentElement.hidden = !h["n" + i];
  }
  text("none", h.n1 ? "" : "No climbs yet. Be the first!");

  text("count", h.count);
  $("left").value = h.share;
  $("left").classList.toggle("low", h.share < 0.35);
  text("gain", h.failed ? "" : h.gain);
  $("gain").classList.toggle("gem", !!h.gem);
  replay("gain", h.sparkle);
  text("banner", h.falling ? "Falling!" : "Second chance!");
  $("banner").classList.toggle("falling", !!h.falling);
  replay("banner", h.bless);
  text("hint", h.hint);
  $("jolt").hidden = !(h.climbing && h.failed && !h.falling);

  text("action", h.prompt);
  for (let i = 1; i <= 4; i++) text("lift" + i, h.pad ? h["lift" + i] : "");

  text("level", h.stamina);
  text("purse1", "Coins  " + (h.coins || ""));
  text("purse2", "Gems  " + (h.gems || ""));
  text("buy1", h.offer);
  text("buy2", h.haloOffer);
  $("buy1").disabled = !h.affordable;
  $("buy2").disabled = !h.haloOk;
});
ui.receive("menu", ({ name }) => {
  $("shop").hidden = name !== "shop";
});
$("buy1").onclick = () => ui.send("shop.buy", { item: "stamina" });
$("buy2").onclick = () => ui.send("shop.buy", { item: "halo" });
$("close").onclick = () => ui.send("menu.close", {});
ui.send("screen.ready", {});
