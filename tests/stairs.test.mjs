// Run with: node --test tests/stairs.test.mjs
// Joins the real server and client scripts through a mock engine with network
// delay. It checks the documented limits but cannot prove the real engine agrees.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { run, toTable, fromTable, Table, pairs, ipairs, math } from './luau.mjs';
import { height, GROUND } from '../tools/map.mjs';

const root = new URL('../', import.meta.url);
const read = path => readFileSync(new URL(path, root), 'utf8');
const json = path => JSON.parse(read(path));
const world = json('world.json');
const coinsOf = p => +p.view.wallet.match(/Coins  (\d+)/)[1], bestOf = p => +p.view.wallet.match(/best  (\d+)/)[1], levelOf = p => +p.view.stamina.match(/level (\d+)/)[1];
const HZ = 60, bytes = s => Buffer.byteLength(s), ID = /^[A-Za-z0-9_-]{1,64}$/;
const CLIENT = ['scripts/shared/rules.luau', 'scripts/client/climb.luau', 'scripts/client/lobby.luau'];

function checkFields(fields, where) {
  assert.ok(Object.keys(fields).length <= (where === 'view' ? 48 : 12), `${where} has ${Object.keys(fields).length} fields`);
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
    this.widgets = []; this.send = send; this.menu = null;
    const num = (...v) => v.forEach(x => assert.ok(Number.isFinite(x), `bad number ${x}`));
    const color = c => assert.match(c, /^([0-9a-f]{6}|[0-9a-f]{8})$/);
    this.cameras = 0;
    const camera = toTable({ shake: (a, t) => { num(a, t); this.fx.shake = (this.fx.shake ?? 0) + 1; }, set: (...v) => { assert.equal(v.length, 7); num(...v); this.cameras++; } }), input = toTable({ lock() {} });
    const table = toTable({ insert(t, v) { if (t.length < 96) t.set(t.length + 1, v); }, clear(t) { t.map.clear(); } });
    this.models = []; this.sounds = []; this.bursts = 0; this.fx = {};
    const scene = toTable({ model: (id, model, x, y, z, yaw) => { num(x, y, z, yaw); assert.ok(world.files.includes(`models/${model}.json`), `model ${model}`); this.models.push({ id, model, x, y }); }, burst: (x, y, z, c) => { num(x, y, z); color(c); this.bursts++; }, ...Object.fromEntries(['particles', 'light', 'trail', 'beam'].map(kind => [kind, (...a) => { if (kind === 'trail') assert.equal(typeof a.shift(), 'string'); const o = fromTable(a.pop()); color(o.color); num(o.size, o.lifetime); assert.ok(o.lifetime <= 2); for (const pt of a) { const q = fromTable(pt); num(q.x, q.y, q.z); } this.fx[kind] = (this.fx[kind] ?? 0) + 1; if (kind === 'particles') this.bursts++; }])), hidePlayers: () => { this.hidden = true; } });
    const audio = toTable({ play: clip => { assert.ok(world.files.includes(`audio/${clip}.wav`), `clip ${clip}`); this.sounds.push(clip); } });
    // Widgets: plain records with a parent. A menu shows only while it is the open one.
    const widget = kind => (parent, props) => { const w = props ?? new Table(); assert.ok(parent instanceof Table, `${kind} needs a parent`); this.widgets.push({ w, parent, kind }); return w; };
    const size = n => { assert.ok(Number.isFinite(n)); return n; }, hud = new Table();
    const ui = toTable({
      hud: () => hud, px: size, percent: size, node: widget('node'), text: widget('text'), meter: widget('meter'), button: widget('button'),
      menu: (name, props) => { const w = props ?? new Table(); this.widgets.push({ w, parent: hud, kind: 'menu', name }); return w; },
      openMenu: m => { this.menu = this.widgets.find(x => x.w === m).name; this.view.set('menu', this.menu); }, closeMenu: () => { this.menu = null; this.view.set('menu', undefined); },
    }),
    net = toTable({ start: n => { this.message = { name: n, values: [], bits: 0 }; }, writeUInt: (v, bits) => { assert.ok(Number.isInteger(v) && v >= 0, `unsigned ${v}`); this.message.values.push(v); this.message.bits += bits; }, writeBool: v => { this.message.values.push(v === true); this.message.bits += 1; }, send: () => { send(this.message.name, this.message, true); return true; } });
    const shared = new Table(), globals = { shared, view: this.view, ui, net, camera, input, table, ipairs, scene, audio, hook: this.hooks.table, math: toTable(math) };
    this.tokens = CLIENT.reduce((n, f) => n + run(read(f), globals, { client: true }), 0);
  }
  // Whether a widget and everything above it is showing.
  showing(w) {
    for (let x = this.widgets.find(e => e.w === w); x; x = this.widgets.find(e => e.w === x.parent)) {
      if (x.w.get('visible') === false || (x.kind === 'menu' && x.name !== this.menu)) return false;
    }
    return true;
  }
  seen(kind) { return this.widgets.filter(x => x.kind === kind && this.showing(x.w)).map(x => x.w); }
  // One frame. Returns the text on screen.
  frame() {
    this.models = []; this.hidden = false; this.hooks.fire('Update', 1 / HZ); this.hooks.fire('Render', 1 / HZ); this.hooks.fire('Present');
    assert.ok(this.models.length <= 16, `${this.models.length} local models`); assert.equal(new Set(this.models.map(m => m.id)).size, this.models.length);
    for (const { w, kind } of this.widgets) { for (const k of ['text', 'color', 'backgroundColor']) if (w.get(k) !== undefined) assert.equal(typeof w.get(k), 'string', `${kind}.${k}`); if (w.get('visible') !== undefined) assert.equal(typeof w.get('visible'), 'boolean'); }
    return this.seen('text').map(w => w.get('text')).filter(Boolean);
  }
  // Direction of the next step as drawn, or undefined when no stairs are visible.
  next() {
    const steps = this.steps(), goat = this.models.find(m => m.model === 'goat');
    const b = goat && steps.find(b => Math.abs(b[1] - goat.y - 1.1) < 0.01);
    return b && (b[0] > goat.x ? 1 : 0);
  }
  // The local step models as [x, y], fixed in the world.
  steps() { this.frame(); return this.models.filter(m => m.model.startsWith('step')).map(m => [m.x, m.y]); }
  shown() { const texts = this.frame(); if (this.view.get('data').get('run') === undefined) return undefined; const t = texts.find(t => /^\d+$/.test(t)); return t === undefined ? undefined : +t; }
}

class Game {
  constructor({ lag = 0, offset = 0, board } = {}) {
    this.tick = 0; this.lag = lag; this.players = []; this.queue = []; this.entities = new Map(); this.hooks = makeHooks();
    const ecs = toTable({ now: () => 1797000000 + offset + Math.floor(this.tick / HZ), find: id => this.entities.get(id), spawn: id => this.spawn(id), query: names => toTable([...this.entities.values()].filter(e => ipairs(names).every(([, n]) => e.data.has(n)))) });
    if (board) this.spawn('board').data.set('Board', board);
    this.binds = {};
    const shared = new Table(), input = toTable({ bind: (k, r) => { assert.match(k, /^[1-90BCEFGHIJKLNOPRTUXYZ]$/); this.binds[k] = r; } });
    run(read(CLIENT[0]), { shared });
    this.receivers = {};
    run(read('scripts/server/stairs.luau'), { shared, ecs, HZ, net: toTable({ receive: (name, fn) => { assert.match(name, ID); this.receivers[name] = fn; }, readUInt: () => this.inbox.shift(), readBool: () => this.inbox.shift() }), hook: this.hooks.table, pairs, ipairs, math: toTable(math), input, tonumber: v => { const n = v === '' ? NaN : Number(v); return Number.isNaN(n) ? undefined : n; } });
    
    this.hooks.fire('Start');
  }
  spawn(id) {
    assert.match(id, ID);
    const e = toTable({ id }); e.data = new Map();
    e.set('set', (_, name, v) => { const f = fromTable(v); checkFields(f, name); e.data.set(name, f); });
    e.set('get', (_, name) => toTable(e.data.get(name)));
    e.set('has', (_, name) => e.data.has(name));
    e.set('despawn', () => this.entities.delete(id));
    this.entities.set(id, e);
    return e;
  }
  api(p) {
    return toTable({
      id: p.id, name: p.name, y: 0.9, push: (_, x, y, z) => { assert.deepEqual([x, z], [0, 0]); assert.ok(y > 0 && y <= 60); p.pushes = (p.pushes ?? 0) + 1; },
      read: (_, k) => p.store[k], frozen: p.frozen,
      freeze: (_, on = true) => { p.frozen = on; return true; }, timer: (_, id, s) => { assert.ok(s >= 0.05); p.timer = this.tick + Math.ceil(s * HZ); return true; },
      teleport: (_, pos, yaw) => { const at = fromTable(pos); checkFields(at, 'pos'); p.at = { ...at, yaw }; return this.solid ? true : undefined; },
      save: (_, k, v) => { assert.ok(Number.isInteger(v) && Math.abs(v) < 2 ** 31, `${k}=${v}`); p.store[k] = v; p.writes++; },
    });
  }
  join(name, store = {}) {
    const p = { id: this.players.length + 1, name, store, writes: 0, view: {}, dropped: 0 };
    p.client = new Client((action, data, named) => this.later(() => { if (named && this.receivers[action]) { this.inbox = [...data.values]; return this.receivers[action](data.bits, this.api(p)); } if (!data) return this.hooks.fire('MenuAction', this.api(p), action); if (this.limiter && !this.limiter(this.tick)) return; const f = fromTable(data); checkFields(f, 'request'); this.hooks.fire('Request', this.api(p), action, toTable(f)); }));
    this.players.push(p);
    this.hooks.fire('Join', this.api(p), '');
    return p;
  }
  later(fn) { this.queue.push([this.tick + this.lag, fn]); }
  press(p, key, target, { drop = false } = {}) {
    if (target) p.client.view.set('target', toTable({ id: target, distance: 1, ...Object.fromEntries(this.entities.get(target).data) }));
    p.client.hooks.fire('Input', key, true); p.client.hooks.fire('Input', key, false);
    if (!drop && key in this.binds) this.later(() => { if (this.limiter && !this.limiter(this.tick)) return; if (!this.binds[key] || target) this.hooks.fire('Input', this.api(p), key, this.binds[key] ? this.entities.get(target) : undefined); });
  }
  step(n = 1) {
    while (n--) {
      this.tick++;
      const due = this.queue.filter(([t]) => t <= this.tick); this.queue = this.queue.filter(([t]) => t > this.tick);
      const snaps = this.players.map(p => toTable({ id: p.id, x: 0, z: 0, hp: 100, seated: false }));
      this.blocked = this.hooks.fire('Step', this.tick, toTable(snaps), new Table());
      this.players.forEach((p, i) => {
        const s = fromTable(snaps[i]); checkFields(s.view, 'view');
        p.view = { ...s.view, phase: s.view.run === undefined ? 'idle' : s.view.limit === 0 ? 'fall' : 'climb' }; p.suffix = s.suffix; if (s.reset) { p.at = { yaw: 0 }; p.reset = s.reset; p.resets = (p.resets ?? 0) + 1; assert.equal(s.yaw, 0); } if (s.notice) { assert.ok(bytes(s.notice) <= 140); p.notice = s.notice; }
        this.later(() => p.client.view.set('data', toTable(s.view)));
      });
      due.forEach(([, fn]) => fn());
      for (const p of this.players) if (p.timer === this.tick) { p.timer = 0; this.hooks.fire('Timer', this.api(p), 'seat'); }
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
    assert.equal(p.reset, 'pad1'); assert.equal(p.resets, 1, 'placed on the pad once'); const goat = p.client.models.find(m => m.model === 'goat');
    assert.ok(Math.abs(goat.y - (1.66 + 120 * 1.1)) < 0.01, 'the climber is 120 steps up'); assert.ok(Math.abs(goat.x - (-6 + p.view.col * 1.2)) < 0.01); assert.equal(p.client.hidden, true);
    assert.equal(p.client.sounds.filter(s => s !== 'start').length, 120); assert.ok(p.client.sounds.includes('jump'));
    assert.equal(p.client.fx.light, 120); assert.equal(p.client.fx.shake, undefined);
  }
});

test('a wrong key hangs, falls, then starts a new staircase within four seconds', () => {
  const g = new Game({ lag: 4 }), p = g.mount(g.join('Ana')), b = bot(p);
  for (let i = 0; i < 100; i++) { g.press(p, b.key(true)); g.step(15); }
  g.step(10);
  const serial = p.view.run;
  g.press(p, b.key(false));
  p.client.frame(); assert.ok(p.client.seen('node').some(w => w.get('innerShadow') && w.get('opacity') === 1), 'failure shows at once'); assert.equal(p.client.sounds.at(-1), 'fail'); assert.equal(p.client.fx.shake, 1);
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
});

// The guide only says "up to five presses per second", so try the likely ways to count.
const LIMITERS = {
  sliding: () => { let t = []; return now => { t = t.filter(x => now - x < HZ); return t.length < 5 && !!t.push(now); }; },
  fixed: () => { let w = -1, n = 0; return now => { const k = Math.floor(now / HZ); if (k !== w) { w = k; n = 0; } return ++n <= 5; }; },
  bucket: () => { let v = 5, last = 0; return now => { v = Math.min(5, v + (now - last) * 5 / HZ); last = now; return v >= 1 && !!v--; }; },
};
// Perfect play with uneven timing. Returns the share of runs that survive `steps` jumps.
function survival(limiter, gap, steps = 60, runs = 40) {
  let seed = 3, alive = 0; const rnd = n => (seed = seed * 48271 % 2147483647) % n;
  for (let r = 0; r < runs; r++) {
    const g = new Game({ lag: 4, offset: r * 31 }), p = g.mount(g.join('Ana', { level: 20 })), b = bot(p), serial = p.view.run;
    g.limiter = limiter();
    for (let i = 0; i < steps && p.view.phase === 'climb'; i++) { g.press(p, b.key(true)); g.step(gap - 2 + rnd(5)); }
    g.step(20); if (p.view.phase === 'climb' && p.view.run === serial) alive++;
  }
  return alive / runs;
}

test('correct keys at up to twelve a second are never punished', () => {
  for (const [name, limiter] of Object.entries(LIMITERS)) {
    const rates = [15, 8, 5].map(gap => survival(limiter, gap));
    console.log(`${name}: survive 60 correct jumps at 4, 7.5 and 12 a second: ${rates.map(r => Math.round(r * 100) + '%').join(', ')}`);
    assert.ok(rates.every(r => r === 1), `${name} ${rates}`);
  }
});

test('mashing one key at full speed still gets nowhere', () => {
  const ends = [];
  for (let r = 0; r < 60; r++) { // a masher
    const g = new Game({ lag: 4, offset: r * 31 }), p = g.mount(g.join('Ana', { level: 20 }));
    g.limiter = LIMITERS.sliding();
    for (let i = 0; i < 300 && p.view.phase === 'climb'; i++) { g.press(p, 'F'); g.step(10); }
    ends.push(p.view.step);
  }
  ends.sort((x, y) => x - y);
  console.log(`masher: median ${ends[30]}, best of 60 tries ${ends[59]}`);
  assert.ok(ends[30] <= 15 && ends[59] <= 60, ends.join());
});

test('coins, the shop and saving', () => {
  const g = new Game(), p = g.mount(g.join('Ana')), b = bot(p);
  let expected = 0, gems = 0;
  for (let i = 1; i <= 300; i++) {
    const coin = Math.floor(p.view.coins / 32) % 2;
    if (coin) { if (i % 5 === 0) gems++; else expected++; }
    g.press(p, b.key(true)); g.step(20);
    assert.equal(coinsOf(p), expected);
  }
  assert.ok(expected >= 15 && expected < 150, `${expected} coins in 300 steps`); assert.ok(gems >= 3, `${gems} gems`); assert.equal(+p.view.wallet.match(/Gems  (\d+)/)[1], gems); assert.equal(p.view.gems, `GEMS  +${gems}`);
  assert.equal(p.view.gain, `COINS  +${expected}`); assert.ok(p.client.sounds.includes('coin') && p.client.sounds.includes('gem') && p.client.bursts > 5);
  g.hooks.fire('Request', g.api(p), 'stamina'); g.step(); assert.equal(levelOf(p), 1, 'no shopping mid-climb');
  g.press(p, 'X'); g.step(4);
  assert.deepEqual(p.store, { money: expected, best: 300, gems });
  g.press(p, 'E', 'shop'); assert.equal(p.client.menu, 'shop');
  assert.ok(p.client.frame().includes('Upgrade for 10 coins')); const buy = p.client.seen('button').find(w => w.get('label') === 'Upgrade stamina'); assert.equal(buy.get('enabled'), true);
  buy.get('onPress')(); g.step(2);
  assert.equal(p.store.level, 2); assert.equal(p.store.money, expected - 10);
  g.hooks.fire('Request', g.api(p), 'nonsense');
  const poor = g.join('Bo'); g.hooks.fire('Request', g.api(poor), 'stamina'); g.step(); assert.equal(levelOf(poor), 1);
  const rich = g.join('Cy', { money: 100000, level: 20 }); g.hooks.fire('Request', g.api(rich), 'stamina'); g.step(); assert.equal(levelOf(rich), 20);
  const writes = p.writes; g.step(10 * HZ); assert.equal(p.writes, writes, 'no idle writes');
});

test('a late profile restore is read, never overwritten', () => {
  const g = new Game(), p = g.mount(g.join('Ana'));
  p.store = { money: 500, level: 4, best: 250 };
  g.hooks.fire('ProfileReady', g.api(p), ''); g.step(2 * HZ);
  assert.deepEqual(p.store, { money: 500, level: 4, best: 250 });
  assert.equal(coinsOf(p), 500); assert.equal(p.view.phase, 'idle'); assert.match(p.view.record, /^Record  250 /);
});

test('lobby records sort, cap at five, persist and are announced', () => {
  const g = new Game({ board: { name1: 'Old', score1: 40, name2: 'Older', score2: 5 } });
  g.step(); const p = g.mount(g.join('N'.repeat(60))), b = bot(p);
  assert.match(p.view.record, /^Record  40  Old$/);
  for (let i = 0; i < 50; i++) { g.press(p, b.key(true)); g.step(13); }
  g.press(p, b.key(false)); g.step(HZ + 1);
  assert.match(p.notice, /^Player 1 set a new record: 50 steps!$/);
  ['B', 'C', 'D', 'E'].forEach((n, i) => g.join(n, { best: 10 + i })); g.step(HZ);
  const board = g.entities.get('board').data.get('Board');
  assert.deepEqual([1, 2, 3, 4, 5].map(i => board[`score${i}`]), [50, 40, 13, 12, 11]);
  const sign = g.players.at(-1).client, texts = sign.frame(); // someone in the lobby sees the list on screen
  assert.deepEqual(texts.filter(t => /^\d\d+$/.test(t)), ['50', '40', '13', '12', '11']); assert.ok(texts.includes('TOP CLIMBS') && !texts.includes('No climbs yet. Be the first!'));
});

test('every height draws within 64 calls, and zones are announced', () => {
  const g = new Game(), p = g.mount(g.join('Ana', { level: 20 })), b = bot(p);
  const names = new Set();
  for (let i = 0; i < 1100; i++) {
    g.press(p, b.key(true)); g.step(12);
    p.client.steps(); p.client.frame();
    if (/^You reached/.test(p.notice)) names.add(p.notice);
  }
  assert.equal(p.view.step, 1100); assert.equal(names.size, 6, [...names].join());
  g.press(p, b.key(false)); g.step(2 * HZ);
  const falling = +p.view.count; assert.ok(falling > 0 && falling < 1100, 'count runs down while falling');
  g.step(3 * HZ); assert.equal(p.view.count, '0');
});

test('the camera and panels belong to one climber per pad', () => {
  const g = new Game(), a = g.join('Ana'), b = g.join('Bo');
  g.step(3); a.client.frame(); assert.equal(a.client.cameras, 0, 'free camera in the lobby');
  g.mount(a); a.client.frame(); assert.ok(a.client.cameras > 0); assert.ok(a.client.steps().length >= 4);
  g.press(b, 'E', 'pad1'); g.step(3); assert.equal(b.view.phase, 'idle'); assert.match(b.notice, /taken/);
  assert.equal(b.client.steps().length, 0, 'no stairs for a bystander');
  g.press(b, 'E', 'pad2'); g.step(3); assert.equal(b.view.px, -2); assert.equal(b.reset, 'pad2');
  g.press(a, 'X'); g.step(3); g.press(b, 'X'); g.step(3); g.press(b, 'E', 'pad1'); g.step(3); assert.equal(b.view.px, -6);
});

test('sixteen players mashing keys never cause an error', () => {
  let seed = 9; const rnd = n => (seed = seed * 48271 % 2147483647) % n;
  const g = new Game({ lag: 2 }); for (let i = 0; i < 16; i++) g.join(`P${i}`);
  for (let i = 0; i < 4000; i++) {
    const p = g.players[rnd(16)], key = 'FFFCCCXE'[rnd(8)];
    g.press(p, key, key === 'E' ? ['pad1', 'pad2', 'pad3', 'pad4', 'shop', 'board'][rnd(6)] : undefined); g.step();
  }
  assert.ok(g.players.some(p => bestOf(p) > 1));
});

test('package and client stay inside the documented limits', () => {
  const c = new Client(() => {});
  assert.ok(c.tokens <= 8192 - 512, `${c.tokens} tokens, keep some slack`);
  assert.ok(bytes(CLIENT.map(read).join('')) <= 32768, `${bytes(CLIENT.map(read).join(''))} bytes`);
  const disk = ['models', 'audio', 'scripts/server', 'scripts/client', 'scripts/shared'].flatMap(d => readdirSync(new URL(d, root)).map(f => `${d}/${f}`));
  assert.deepEqual([...world.files].sort(), disk.sort());
  for (const f of world.files) assert.ok(bytes(read(f)) <= 65536);
  for (const f of world.files.filter(f => f.startsWith('models/'))) for (const p of json(f)) {
    assert.match(p.color, /^[0-9a-f]{6}$/); p.size.forEach(s => assert.ok(s > 0 && s <= 30)); p.position.forEach(s => assert.ok(Math.abs(s) <= 30));
  }
  for (const f of world.files.filter(f => f.startsWith('audio/'))) { const wav = readFileSync(new URL(f, root)); assert.equal(wav.toString('latin1', 0, 4) + wav.toString('latin1', 8, 12), 'RIFFWAVE'); assert.equal(wav.readUInt16LE(20), 1, 'PCM'); assert.equal(wav.readUInt16LE(34), 16, '16-bit'); assert.ok(wav.readUInt32LE(24) >= 8000 && wav.length > 44 && wav.length <= 65536); }
  const map = json('maps/summit.json');
  assert.equal(map.player_spawns.length, world.max_players);
  for (const s of map.player_spawns) assert.ok(s.every(v => Math.abs(v) < map.field_limit));
  const known = ['field_limit', 'ground_color', 'environment', 'sky_color', 'horizon_color', 'player_spawns', 'locations', 'decorations', 'terrain', 'scenery', 'portals'];
  for (const [x, z] of [...map.player_spawns, ...Object.values(map.locations), [12, 2], [-12, 2], [-12, -12]]) assert.equal(height(x, z), GROUND);
  assert.match(read('scripts/shared/rules.luau'), new RegExp(`shared.GROUND = ${GROUND} `));
  for (const s of map.scenery) assert.ok(world.files.includes(`models/${s.visual}.json`));
  assert.deepEqual(Object.keys(map).filter(k => !known.includes(k)), [], 'only fields the current guide lists');
  assert.deepEqual(Object.keys(map.locations), ['pad1', 'pad2', 'pad3', 'pad4']);
  console.log(`client: ${c.tokens} tokens, ${bytes(CLIENT.map(read).join(''))} bytes`);
});

test('an elevator plays the stairs up to a floor the climber has reached and paid for', () => {
  const g = new Game(), p = g.join('Ada', { money: 250, best: 600 });
  g.step(3); g.press(p, '3', 'pad1'); g.step(3); assert.equal(p.view.phase, 'idle'); assert.match(p.notice, /750/);
  p.client.view.set('target', toTable({ id: 'pad1', distance: 1, Pad: {} }));
  assert.deepEqual(p.client.frame().filter(t => /Elevator/.test(t)), ['[1]   Elevator to 250   100 coins', '[2]   Elevator to 500   200 coins']);
  g.press(p, '2', 'pad1'); g.step(3); assert.equal(p.store.money, 50); assert.equal(p.view.ride, true);
  g.press(p, 'F'); g.step(HZ); assert.ok(p.view.step > 3 && p.view.step < 60, `slow start, ${p.view.step}`);
  let ticks = HZ; while (p.view.ride) { g.step(); ticks++; assert.ok(ticks < 20 * HZ); }
  assert.equal(p.view.step, 500); assert.ok(ticks > 5 * HZ, `${ticks} ticks`);
  g.step(10 * HZ); assert.equal(p.view.phase, 'climb', 'stamina waits for the first jump'); assert.equal(p.count, 500);
  const goat = p.client.models.find(m => m.model === 'goat'); assert.ok(Math.abs(goat.y - (1.66 + 500 * 1.1)) < 0.01);
  assert.equal(p.store.money, 50, 'nothing is collected on the ride');
  assert.ok(p.client.sounds.filter(c => c === 'jump').length > 10 && p.client.bursts > 10, 'the ride shows the jump effects');
  p.client.frame(); assert.equal(p.client.seen('meter')[0].get('value'), 1, 'the stamina bar is still full');
  const b = bot(p); g.press(p, b.key(true)); g.step(3); assert.equal(p.view.step, 501);
  g.step(10 * HZ); assert.equal(p.view.step, 0, 'stamina ran out after the jump');
  const poor = g.join('Bo', { money: 99, best: 300 }); g.step(3); g.press(poor, '1', 'pad2'); g.step(3); assert.equal(poor.view.phase, 'idle'); assert.match(poor.notice, /100 coins/);
});

test('the real character is frozen on each step, falls with the run, and is let go on leaving', () => {
  const g = new Game({ lag: 2 }); g.solid = true; const p = g.mount(g.join('Ana')), b = bot(p);
  for (let i = 0; i < 30; i++) { g.press(p, b.key(true)); g.step(15); }
  const yaw = p.at.yaw;
  assert.equal(p.frozen, true); assert.ok(Math.abs(p.at.y - (1.5 + 0.96 + 30 * 1.1)) < 0.01); assert.ok(Math.abs(p.at.x - (-6 + p.view.col * 1.2)) < 0.01); assert.equal(p.at.z, -5);
  assert.equal(Math.abs(yaw), 1.5708); assert.equal(yaw < 0, p.view.facing === 1);
  p.client.frame(); assert.equal(p.view.body, true); assert.equal(p.client.hidden, false); assert.ok(!p.client.models.some(m => m.model === 'goat'));
  g.step(40); g.press(p, b.key(false)); g.step(HZ * 2); assert.ok(p.at.y < 30, 'falls with the count'); g.step(HZ * 3); assert.ok(Math.abs(p.at.y - 2.46) < 0.01, 'back on the first step');
  g.press(p, 'X'); g.step(12); assert.equal(p.frozen, false); assert.equal(p.at.y, undefined); g.step(30); assert.equal(p.frozen, false);
});

test('a report of an impossible climb is cut down to a human pace', () => {
  const g = new Game(), p = g.mount(g.join('Ana'));
  g.hooks.fire('Request', g.api(p), 'at', toTable({ run: p.view.run, step: 9999, fail: false })); g.step(2);
  assert.ok(p.view.step <= 4, `${p.view.step} steps`);
  g.hooks.fire('Request', g.api(p), 'at', toTable({ run: p.view.run + 1, step: 50 })); g.step(2);
  assert.ok(p.view.step <= 4, 'a report for another run is ignored');
});

test('Space jumps and Shift turns', () => {
  const g = new Game({ lag: 2 }), p = g.mount(g.join('Ana')), b = bot(p);
  for (let i = 0; i < 20; i++) { g.press(p, b.key(true) === 'F' ? 'Space' : 'Shift'); g.step(15); }
  g.step(20); assert.equal(p.view.step, 20); assert.equal(p.view.phase, 'climb');
});

test('a halo costs gems and forgives about one mistake in four', () => {
  const g = new Game({ lag: 2 }), p = g.join('Ana', { gems: 12 }); g.step(3);
  g.hooks.fire('Request', g.api(p), 'halo'); g.step(2); assert.equal(p.store.halo, 1); assert.equal(p.store.gems, 2); assert.equal(p.view.halo, true); assert.equal(p.view.haloOffer, 'Halo owned');
  g.hooks.fire('Request', g.api(p), 'halo'); g.step(2); assert.equal(p.store.gems, 2, 'bought once');
  g.mount(p); let spared = 0, fell = 0;
  for (let n = 0; n < 60; n++) {
    const b = bot(p); for (let i = 0; i < 3; i++) { g.press(p, b.key(true)); g.step(15); }
    g.step(20); const serial = p.view.run, at = p.view.step; assert.equal(at % 3, 0);
    g.press(p, b.key(false)); g.step(30);
    if (p.view.phase === 'fall') { fell++; g.step(5 * HZ); continue; }
    spared++; g.step(40); assert.equal(p.view.step, at); assert.equal(p.view.run, serial); assert.equal(p.client.sounds.at(-1), 'save');
    assert.ok(p.client.frame().includes('Second chance!')); g.step(10 * HZ); assert.equal(p.view.phase, 'climb', 'stamina waits after a rescue');
  }
  assert.ok(spared >= 5 && spared <= 30, `${spared} rescues in 60 mistakes`);
  const none = new Game(), q = none.mount(none.join('Bo')), nb = bot(q); none.press(q, nb.key(true)); none.step(40); none.press(q, nb.key(false)); none.step(30); assert.equal(q.view.phase, 'fall', 'no halo, no rescue');
});

test('a held or bouncing key jumps once, and a run starts facing its first step', () => {
  const g = new Game({ lag: 2 }); g.solid = true; const p = g.mount(g.join('Ana')), b = bot(p);
  g.step(12); assert.equal(p.at.yaw, p.view.facing === 1 ? -1.5708 : 1.5708, 'turned to the stairs after the reset onto the pad');
  assert.equal(p.view.facing, Math.floor(p.view.bits / 16) % 2, 'facing the first step');
  const key = b.key(true); for (let i = 0; i < 5; i++) { p.client.hooks.fire('Input', key, true); g.step(2); }
  g.step(10); assert.equal(p.view.step, 1, 'repeats while held do nothing'); assert.equal(p.view.phase, 'climb');
  p.client.hooks.fire('Input', key, false); g.press(p, b.key(true)); g.step(10); assert.equal(p.view.step, 2);
});

test('the shop closes with its button, and nothing of the old web or drawn interface is left', () => {
  const g = new Game(), p = g.join('A'); g.step(3);
  g.press(p, 'E', 'shop'); assert.equal(p.client.menu, 'shop'); assert.ok(p.client.frame().includes('Close'));
  p.client.seen('button').find(w => w.get('label') === 'Close').get('onPress')(); assert.equal(p.client.menu, null);
  assert.ok(!p.client.frame().includes('Close'));
  assert.ok(!world.files.some(f => f.startsWith('ui/') || f === 'hud.json'));
});
