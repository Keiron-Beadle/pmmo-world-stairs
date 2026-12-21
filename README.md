# Infinite Stairs

An endless stair climb into the sky above a small island, on steps only you can see, for [Project MMO](https://brickwall.dev/mmo/), up to 16 players. Inspired by the Stairs custom game in Overwatch.

- Press **E** at a glowing pad to start.
- **Space** jumps up the way you are facing. **Shift** turns you around and jumps. **X** gets you off. F and C also work.
- Stamina drains while you wait on a step, faster the higher you are. A wrong jump or empty stamina drops you to the bottom.
- Yellow coins are worth 1 and purple gems 5. Spend them on stamina at the shop.
- The stairs change color through seven zones on the way to 1,000 steps.
- The board keeps the five best climbs.

While you climb, the server freezes your character and teleports it onto each step. If the game refuses a spot, a goat does the jumping in its place. Your own screen judges each jump and reports your step to the server with `net.request`.

At a pad, keys **1** to **4** buy an elevator to 250, 500, 750 or 1,000 steps for 100 coins per 250, once your best climb has reached that height. It plays the stairs for you, slow at each end, and stamina waits for your first jump.

Stamina, prices, and zones are at the top of `scripts/server/stairs.luau`. The island map comes from `node tools/map.mjs`. Fall times are in `scripts/shared/rules.luau`.

Run the checks with `node --test tests/stairs.test.mjs`. They use a mock of the engine, so playtest after changes too.

## Interface

The screen is a web page in `ui/`, fed by `scripts/client/climb.luau`. The server operator has to enable web UI for this repository. To look at it without the game, serve this folder (`python -m http.server`) and open `/tests/ui.html`.
