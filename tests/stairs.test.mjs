// Run with: node --test tests/stairs.test.mjs
// Joins the real server and client scripts through a mock engine with network
// delay. It checks the documented limits but cannot prove the real engine agrees.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { run, toTable, fromTable, Table, pairs, ipairs, math } from './luau.mjs';

const root = new URL('../', import.meta.url);
const read = path => readFileSync(new URL(path, root), 'utf8');
const json = path => JSON.parse(read(path));
const world = json('world.json'), MAP = json('maps/summit.json');
const coinsOf = p => +p.view.wallet.match(/Coins  (\d+)/)[1], bestOf = p => +p.view.wallet.match(/best  (\d+)/)[1], levelOf = p => +p.view.stamina.match(/\d+/)[0];
const HZ = 60, bytes = s => Buffer.byteLength(s), ID = /^[A-Za-z0-9_-]{1,64}$/;
const CLIENT = ['scripts/shared/rules.luau', 'scripts/client/climb.luau', 'scripts/client/lobby.luau'];

function checkFields(fields, where) {
  assert.ok(Object.keys(fields).length <= 12, `${where} has ${Object.keys(fields).length} fields`);
  for (const [k, v] of Object.entries(fields)) {
    assert.match(k, ID);
    assert.ok(['boolean', 'number', 'string'].includes(typeof v), `${where}.${k}`);
    if (typeof v === 'string') assert.ok(bytes(v) <= 128);
    if (typeof v === 'number') assert.ok(Number.isFinite(v) && Math.abs(v) <= 1e12, `${where}.${k} = ${v}`);
  }
}
function makeHooks() {
  const events = {};
  return {
    table: toTable({ Add(event, id, fn) { (events[event] ??= new Map()).set(id, fn); } }),
    fire(event, ...args) { for (const fn of events[event]?.values() ?? []) { const r = fn(...args); if (r !== undefined) return r; } },
  };
}

class Client {
  constructor(send) {
    this.hooks = makeHooks(); this.view = toTable({ data: {}, items: {}, saved: {}, now: 0, width: 1280, height: 720 });
    this.drawn = []; this.maxOps = 0; this.send = send; this.menu = null;
    const num = (...v) => v.forEach(x => assert.ok(Number.isFinite(x), `bad number ${x}`));
    const color = c => assert.match(c, /^([0-9a-f]{6}|[0-9a-f]{8})$/);
    this.rails = []; this.maxWorld = 0;
    const op = (kind, text = '', box) => this.drawn.push({ kind, text, box });
    const draw = toTable({
      rect(x, y, w, h, c) { num(x, y, w, h); color(c); op('rect', '', [x + w / 2, y, w]); },
      circle(x, y, r, c) { num(x, y, r); color(c); op('circle'); },
      text(x, y, t, s, c) { num(x, y, s); assert.equal(typeof t, 'string'); color(c); op('text', t); },
      button(id, x, y, w, h, label, f, t, on) { num(x, y, w, h); color(f); color(t); assert.equal(typeof on, 'boolean'); op('button', `${id}:${label}:${on}`); },
      billboard: num,
    });
    const ui = toTable({ open: m => { this.menu = m; }, close: () => { this.menu = null; }, send });
    const shared = new Table(), globals = { shared, view: this.view, draw, ui, hook: this.hooks.table, math: toTable(math) };
    this.tokens = CLIENT.reduce((n, f) => n + run(read(f), globals, { client: true }), 0);
  }
  frame(event = 'Draw', arg) {
    this.drawn = []; this.hooks.fire('Update', 1 / HZ); this.hooks.fire(event, arg);
    this.maxOps = Math.max(this.maxOps, this.drawn.length);
    assert.ok(this.drawn.length <= 64, `${this.drawn.length} draw calls`);
    return this.drawn.map(d => d.text).filter(Boolean);
  }
  // World panels: at most 12 panels and 96 operations per frame, across all of them.
  world() {
    let ops = 0, panels = 0; const boxes = [];
    for (const rail of this.rails) {
      this.drawn = []; this.hooks.fire('DrawWorld', toTable({ id: 'r', distance: 1, Rail: rail }));
      if (this.drawn.length) { panels++; ops += this.drawn.length; }
      for (const d of this.drawn) if (d.box?.[2] === 32) boxes.push([d.box[0], 88 + rail.strip * 96 - d.box[1]]);
    }
    this.maxWorld = Math.max(this.maxWorld, ops);
    assert.ok(ops <= 96 && panels <= 3, `${panels} panels, ${ops} operations`);
    return boxes; // step centres: x on the canvas, height above the feet, in pixels
  }
  // Direction of the next step as drawn, or undefined when no stairs are visible.
  next() { const b = this.world().find(([, h]) => Math.abs(h - 40) < 1); return b && (b[0] > 160 ? 1 : 0); }
  shown() { const t = this.frame().find(t => /^\d+$/.test(t)); return t === undefined ? undefined : +t; }
}

class Game {
  constructor({ lag = 0, offset = 0, board } = {}) {
    this.tick = 0; this.lag = lag; this.players = []; this.queue = []; this.entities = new Map(); this.hooks = makeHooks();
    const ecs = toTable({ now: () => 1797000000 + offset + Math.floor(this.tick / HZ), find: id => this.entities.get(id), spawn: id => this.spawn(id) });
    if (board) this.spawn('board').data.set('Board', board);
    this.binds = {};
    const shared = new Table(), input = toTable({ bind: (k, r) => { assert.match(k, /^[1-90BCEFGHIJKLNOPRTUXYZ]$/); this.binds[k] = r; } });
    run(read(CLIENT[0]), { shared });
    run(read('scripts/server/stairs.luau'), { shared, ecs, HZ, hook: this.hooks.table, pairs, ipairs, math: toTable(math), input, tonumber: v => { const n = v === '' ? NaN : Number(v); return Number.isNaN(n) ? undefined : n; } });
    this.rules = fromTable(shared);
    this.hooks.fire('Start');
  }
  spawn(id) {
    assert.match(id, ID);
    const e = toTable({ id }); e.data = new Map();
    e.set('set', (_, name, v) => { const f = fromTable(v); checkFields(f, name); e.data.set(name, f); });
    e.set('get', (_, name) => toTable(e.data.get(name)));
    e.set('has', (_, name) => e.data.has(name));
    this.entities.set(id, e);
    return e;
  }
  api(p) {
    return toTable({
      id: p.id, name: p.name,
      read: (_, k) => p.store[k],
      save: (_, k, v) => { assert.ok(Number.isInteger(v) && Math.abs(v) < 2 ** 31, `${k}=${v}`); p.store[k] = v; p.writes++; },
    });
  }
  join(name, store = {}) {
    const p = { id: this.players.length + 1, name, store, writes: 0, view: {}, dropped: 0 };
    p.client = new Client(action => this.later(() => this.hooks.fire('MenuAction', this.api(p), action)));
    p.client.rails = [...this.entities.values()].filter(e => e.data.has('Rail')).map(e => e.data.get('Rail'));
    p.x = 0; p.z = 10; this.players.push(p);
    this.hooks.fire('Join', this.api(p), '');
    return p;
  }
  later(fn) { this.queue.push([this.tick + this.lag, fn]); }
  press(p, key, target, { drop = false } = {}) {
    if (target) p.client.view.set('target', toTable({ id: target, distance: 1, ...Object.fromEntries(this.entities.get(target).data) }));
    p.client.hooks.fire('Input', key, true); p.client.hooks.fire('Input', key, false);
    if (!drop) this.later(() => { if (!this.binds[key] || target) this.hooks.fire('Input', this.api(p), key, this.binds[key] ? this.entities.get(target) : undefined); });
  }
  step(n = 1) {
    while (n--) {
      this.tick++;
      const due = this.queue.filter(([t]) => t <= this.tick); this.queue = this.queue.filter(([t]) => t > this.tick);
      const snaps = this.players.map(p => toTable({ id: p.id, x: p.x, z: p.z, hp: 100, seated: false }));
      this.blocked = this.hooks.fire('Step', this.tick, toTable(snaps), new Table());
      this.players.forEach((p, i) => {
        const s = fromTable(snaps[i]); checkFields(s.view, 'view');
        if (s.reset) { assert.ok(MAP.locations[s.reset], s.reset); [p.x, p.z] = MAP.locations[s.reset]; p.yaw = s.yaw; p.resets = (p.resets ?? 0) + 1; }
        p.view = s.view; p.suffix = s.suffix; if (s.notice) { assert.ok(bytes(s.notice) <= 140); p.notice = s.notice; }
        this.later(() => p.client.view.set('data', toTable(s.view)));
      });
      due.forEach(([, fn]) => fn());
      if (this.tick % HZ === 0) for (const p of this.players) this.hooks.fire('Tick', this.api(p), '');
      for (const p of this.players) p.count = p.client.shown();
    }
  }
  mount(p) { this.step(this.lag * 2 + 2); this.press(p, 'E', 'pad1'); this.step(this.lag * 2 + 4); assert.equal(p.view.phase, 'climb'); return p; }
}

// A player reading the stairs on their own screen: plays from the delayed client view.
function bot(p) {
  const s = { step: p.view.step, facing: p.view.facing };
  const key = right => {
    const d = fromTable(p.client.view.get('data'));
    const want = Math.floor(d.bits / 2 ** (4 + s.step - d.step)) % 2;
    const k = want === s.facing ? 'F' : 'C', other = k === 'F' ? 'C' : 'F';
    if (right) { s.facing = want; s.step++; }
    return right ? k : other;
  };
  return { s, key };
}

test('F keeps direction, C turns, and the screen follows the server under lag', () => {
  for (const lag of [0, 3, 6, 12]) {
    const g = new Game({ lag, offset: lag }), p = g.mount(g.join('Ana')), b = bot(p);
    for (let i = 1; i <= 120; i++) {
      g.press(p, b.key(true)); g.step(10);
      const d = fromTable(p.client.view.get('data'));
      assert.equal(p.client.next(), Math.floor(d.bits / 2 ** (4 + i - d.step)) % 2, `step ${i} at lag ${lag}`);
      g.step(5);
    }
    g.step(lag * 2 + 2);
    assert.equal(p.view.step, 120, `server at lag ${lag}`); assert.equal(p.view.phase, 'climb');
    assert.match(p.suffix, /120 steps/); assert.equal(g.blocked, true);
  }
});

test('a wrong key hangs, falls, then starts a new staircase within four seconds', () => {
  const g = new Game({ lag: 4 }), p = g.mount(g.join('Ana')), b = bot(p);
  for (let i = 0; i < 100; i++) { g.press(p, b.key(true)); g.step(15); }
  g.step(10);
  const serial = p.view.run;
  g.press(p, b.key(false));
  assert.ok(p.client.frame().includes('Missed!'), 'failure shows at once');
  g.step(10); assert.equal(p.view.phase, 'fall');
  g.press(p, 'F'); g.step(5); assert.equal(p.view.step, 100, 'keys do nothing while falling');
  g.step(4 * HZ);
  assert.equal(p.view.phase, 'climb'); assert.equal(p.view.step, 0); assert.notEqual(p.view.run, serial);
  assert.equal(p.count, 0); assert.equal(bestOf(p), 100);
  g.step(30 * HZ); assert.equal(p.view.phase, 'climb', 'no drain before the first jump');
  g.press(p, 'X'); g.step(12); assert.equal(p.view.phase, 'idle'); assert.equal(p.count, undefined); assert.equal(g.blocked, undefined);
});

test('stamina runs out, sooner higher up and later when upgraded', () => {
  const timeOut = (steps, level) => {
    const g = new Game(), p = g.mount(g.join('Ana', { level })), b = bot(p);
    for (let i = 0; i < steps; i++) { g.press(p, b.key(true)); g.step(12); }
    assert.equal(p.view.step, steps); assert.equal(p.view.phase, 'climb');
    let t = 0; while (p.view.phase === 'climb') { g.step(); t++; }
    return t / HZ;
  };
  const [low, high, upgraded] = [timeOut(10, 1), timeOut(200, 1), timeOut(200, 10)];
  assert.ok(high < low && high < upgraded, `${low} ${high} ${upgraded}`);
  const r = new Game().rules, at = (s, l) => (r.STAMINA_BASE + r.STAMINA_PER_LEVEL * (l - 1)) / (1 + s / r.STAMINA_RAMP);
  assert.ok(at(1000, 1) < 0.2, 'level 1 cannot reach 1000 at five presses a second');
  assert.ok(at(1000, r.MAX_LEVEL) > 0.4, 'a full upgrade can');
});

test('a dropped or unseen key press heals without a reset', () => {
  const g = new Game({ lag: 3 }), p = g.mount(g.join('Ana')), b = bot(p);
  for (let i = 0; i < 5; i++) { g.press(p, b.key(true)); g.step(15); }
  const before = p.client.world();
  g.press(p, b.key(true), undefined, { drop: true }); g.step(10);
  assert.notDeepEqual(p.client.world(), before); g.step(50);
  assert.deepEqual(p.client.world(), before); assert.equal(p.view.phase, 'climb');
});

test('coins, the shop and saving', () => {
  const g = new Game(), p = g.mount(g.join('Ana')), b = bot(p);
  let expected = 0;
  for (let i = 1; i <= 300; i++) {
    const coin = Math.floor(p.view.coins / 32) % 2;
    if (coin) expected += i % g.rules.GEM_EVERY === 0 ? g.rules.GEM_VALUE : g.rules.COIN_VALUE;
    g.press(p, b.key(true)); g.step(13);
    assert.equal(coinsOf(p), expected);
  }
  assert.ok(expected >= 20 && expected < 150, `${expected} coins in 300 steps`);
  g.hooks.fire('MenuAction', g.api(p), 'stamina'); g.step(); assert.equal(levelOf(p), 1, 'no shopping mid-climb');
  g.press(p, 'X'); g.step(4);
  assert.deepEqual(p.store, { money: expected, best: 300 });
  g.press(p, 'E', 'shop'); assert.equal(p.client.menu, 'shop');
  assert.ok(p.client.frame('DrawMenu', 'shop').some(t => /^stamina:Upgrade for 10 coins:true/.test(t)));
  p.client.hooks.fire('Click', 'shop', 'stamina'); g.step(2);
  assert.equal(p.store.level, 2); assert.equal(p.store.money, expected - 10);
  g.hooks.fire('MenuAction', g.api(p), 'nonsense');
  const poor = g.join('Bo'); g.hooks.fire('MenuAction', g.api(poor), 'stamina'); g.step(); assert.equal(levelOf(poor), 1);
  const rich = g.join('Cy', { money: 100000, level: 20 }); g.hooks.fire('MenuAction', g.api(rich), 'stamina'); g.step(); assert.equal(levelOf(rich), 20);
  const writes = p.writes; g.step(10 * HZ); assert.equal(p.writes, writes, 'no idle writes');
});

test('a late profile restore is read, never overwritten', () => {
  const g = new Game(), p = g.mount(g.join('Ana'));
  p.store = { money: 500, level: 4, best: 250 };
  g.hooks.fire('Join', g.api(p), ''); g.step(2 * HZ);
  assert.deepEqual(p.store, { money: 500, level: 4, best: 250 });
  assert.equal(coinsOf(p), 500); assert.equal(p.view.phase, 'idle'); assert.match(p.view.record, /^Record  250 /);
});

test('lobby records sort, cap at five, persist and are announced', () => {
  const g = new Game({ board: { name1: 'Old', score1: 40, name2: 'Older', score2: 5 } });
  g.step(); const p = g.mount(g.join('N'.repeat(60))), b = bot(p);
  assert.equal(p.view.record, 'Record  40  Old');
  for (let i = 0; i < 50; i++) { g.press(p, b.key(true)); g.step(13); }
  g.press(p, b.key(false)); g.step(HZ + 1);
  assert.match(p.notice, /^Player 1 set a new record: 50 steps!$/);
  ['B', 'C', 'D', 'E'].forEach((n, i) => g.join(n, { best: 10 + i })); g.step(HZ);
  const board = g.entities.get('board').data.get('Board');
  assert.deepEqual([1, 2, 3, 4, 5].map(i => board[`score${i}`]), ['50', '40', '13', '12', '11']);
  const sign = p.client; sign.drawn = [];
  sign.hooks.fire('DrawWorld', toTable({ id: 'board', distance: 5, Board: board }));
  assert.equal(sign.drawn.filter(d => d.text).length, 5);
  sign.hooks.fire('DrawWorld', toTable({ id: 'shop', distance: 5, Shop: { open: true } }));
});

test('only the climber sees the stairs, and they stay on the pad', () => {
  const g = new Game(), p = g.mount(g.join('Ana')), other = g.join('Bo');
  g.step(10);
  assert.deepEqual([p.x, p.z], MAP.locations.pad1); assert.equal(p.yaw, 0); assert.equal(p.resets, 1);
  assert.equal(p.client.world().length, 8); assert.equal(other.client.world().length, 0);
  g.press(other, 'E', 'pad3'); g.step(5);
  assert.deepEqual([other.x, other.z], MAP.locations.pad3); assert.equal(other.client.world().length, 8);
  p.x += 0.3; g.step(); assert.equal(p.resets, 1); p.x += 2; g.step(); assert.equal(p.resets, 2);
  assert.equal(p.yaw, undefined, 'the camera is only turned at the start');
  const b = bot(p); let seen = 0;
  for (let i = 0; i < 60; i++) { g.press(p, b.key(true)); g.step(1); seen = Math.max(seen, p.client.world().length); g.step(12); }
  g.press(p, b.key(false)); g.step(5); assert.ok(p.client.world().length >= 6, 'stairs stay up while hanging');
  for (let i = 0; i < 2.2 * HZ; i++) { g.step(); p.client.world(); }
  assert.ok(p.client.maxWorld <= 60, `${p.client.maxWorld} operations leaves room for signs`);
  g.press(p, 'X'); g.step(4); assert.equal(p.client.world().length, 0);
});

test('sixteen players mashing keys never cause an error', () => {
  let seed = 9; const rnd = n => (seed = seed * 48271 % 2147483647) % n;
  const g = new Game({ lag: 2 }); for (let i = 0; i < 16; i++) g.join(`P${i}`);
  for (let i = 0; i < 4000; i++) {
    const p = g.players[rnd(16)], key = 'FFFCCCXE'[rnd(8)];
    g.press(p, key, key === 'E' ? ['pad1', 'shop', 'board'][rnd(3)] : undefined); g.step();
  }
  assert.ok(g.players.some(p => bestOf(p) > 1));
});

test('package and client stay inside the documented limits', () => {
  const c = new Client(() => {});
  assert.ok(c.tokens <= 4096, `${c.tokens} tokens`);
  assert.ok(bytes(CLIENT.map(read).join('')) <= 16384, `${bytes(CLIENT.map(read).join(''))} bytes`);
  const disk = ['models', 'scripts/server', 'scripts/client', 'scripts/shared'].flatMap(d => readdirSync(new URL(d, root)).map(f => `${d}/${f}`)).concat('hud.json');
  assert.deepEqual([...world.files].sort(), disk.sort());
  for (const f of world.files) assert.ok(bytes(read(f)) <= 65536);
  for (const f of world.files.filter(f => f.startsWith('models/'))) for (const p of json(f)) {
    assert.match(p.color, /^[0-9a-f]{6}$/); p.size.forEach(s => assert.ok(s > 0 && s <= 30)); p.position.forEach(s => assert.ok(Math.abs(s) <= 30));
  }
  const map = json('maps/summit.json');
  assert.equal(map.player_spawns.length, world.max_players);
  for (const s of map.player_spawns) assert.ok(s.every(v => Math.abs(v) < map.field_limit));
  console.log(`client: ${c.tokens} tokens, ${bytes(CLIENT.map(read).join(''))} bytes`);
});
