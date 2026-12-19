# Infinite Stairs

An endless stair climb with your own character, on steps only you can see, for [Project MMO](https://brickwall.dev/mmo/), up to 16 players. Inspired by the Stairs custom game in Overwatch.

- Press **E** at a glowing pad to start.
- **F** jumps up the way you are facing. **C** turns you around and jumps. **X** gets you off.
- Stamina drains while you wait on a step, faster the higher you are. A wrong jump or empty stamina drops you to the bottom.
- Yellow coins are worth 1 and purple gems 5. Spend them on stamina at the shop.
- The stairs change color through seven zones on the way to 1,000 steps.
- The board keeps the five best climbs.

Stamina, prices, and zones are at the top of `scripts/server/stairs.luau`. Fall times are in `scripts/shared/rules.luau`.

Run the checks with `node --test tests/stairs.test.mjs`. They use a mock of the engine, so playtest after changes too.
