# Infinite Stairs

An endless stair climb for [Project MMO](https://brickwall.dev/mmo/), up to 16 players. Inspired by the Stairs custom game in Overwatch.

- Press **E** at a glowing pad to start. The steps appear around your own character, and only you can see them.
- **F** jumps up the way you are facing. **C** turns you around and jumps. **X** gets you off.
- Stamina drains while you wait on a step, faster the higher you are. A wrong jump or empty stamina drops you to the bottom.
- Yellow coins are worth 1 and purple gems 5. Spend them on stamina at the shop.
- The board keeps the five best climbs.

Stamina, prices and fall times are in `scripts/shared/rules.luau`.

Run the checks with `node --test tests/stairs.test.mjs`. They use a mock of the engine, so playtest after changes too.
