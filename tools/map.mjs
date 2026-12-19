// Run with: node tools/map.mjs
// Writes maps/summit.json: a square island in open water, ringed by far mountains.
// The game has no water, so the sea is flat ground painted blue.
import { writeFileSync } from 'node:fs';

export const LIMIT = 60;
export const GROUND = 1.5; // height of the island, repeated in scripts/shared/rules.luau
const N = 31, at = i => -LIMIT + i * 2 * LIMIT / (N - 1);

export function height(x, z) {
  const r = Math.max(Math.abs(x), Math.abs(z));
  if (r <= 20) return Math.round(GROUND * Math.min(1, (20 - r) / 4) * 100) / 100; // island and beach
  if (r <= 40) return 0; // sea
  const ridge = 1.1 + 0.5 * Math.sin(x * 0.21 + 1) * Math.cos(z * 0.17);
  return Math.round(((r - 40) * ridge + 3 * Math.abs(Math.sin(x * 0.13) * Math.sin(z * 0.11))) * 100) / 100;
}

const strip = (center, size) => ({ center, size, color: '5d7a55', feather: 6 });
const forest = (origin, spread, seed) => ({ visual: 'pine', origin, spread, count: 180, seed, scale: [1.5, 3.2], yaw: [0, 6.283], shade: 0.35 });
const lobby = [-13, -8, 14, 15]; // pads, shop, board and spawn points

writeFileSync(new URL('../maps/summit.json', import.meta.url), JSON.stringify({
  field_limit: LIMIT,
  player_spawns: [8, 10, 12, 14].flatMap(z => [-6, -2, 2, 6].map(x => [x, z])),
  locations: { pad1: [-6, -5], pad2: [-2, -5], pad3: [2, -5], pad4: [6, -5] },
  decorations: [{ visual: 'tower', x: -12, z: -12 }],
  portals: [{ url: 'https://github.com/Keiron-Beadle/pmmo-world-lantern', name: 'Lantern Pass', x: 10, z: 11 }],
  ground_color: '2f7fb8', sky_color: '3f86d6', horizon_color: 'cfe6f7',
  terrain: Array.from({ length: N }, (_, r) => Array.from({ length: N }, (_, c) => height(at(c), at(r)))),
  environment: {
    variation: '256aa0', noise_scale: 12, margin: 256,
    fog_color: 'bfd9ee', fog_density: 0.004, clouds: 0.4, sun_color: 'fff2d6',
    patches: [
      { center: [0, 0], size: [44, 44], color: 'e2d3a0', feather: 2 },
      { center: [0, 0], size: [35, 35], color: '6fb35a', feather: 1.5 },
      { center: [0, -5], size: [20, 5], color: '8d8794', feather: 0.5 },
      strip([0, -52], [130, 26]), strip([0, 52], [130, 26]), strip([-52, 0], [26, 130]), strip([52, 0], [26, 130]),
    ],
  },
  scenery: [
    forest([0, 0, -51], [58, 0, 7], 3), forest([0, 0, 51], [58, 0, 7], 5), forest([-51, 0, 0], [7, 0, 58], 7), forest([51, 0, 0], [7, 0, 58], 9),
    { visual: 'rock', origin: [0, 0, 0], spread: [58, 0, 58], count: 160, seed: 13, scale: [1.5, 5], yaw: [0, 6.283], shade: 0.3, exclude: [[-42, -42, 42, 42]] },
    { visual: 'pine', origin: [0, 0, 0], spread: [15, 0, 15], count: 14, seed: 17, scale: [0.8, 1.4], yaw: [0, 6.283], shade: 0.3, shadows: true, exclude: [lobby] },
    { visual: 'rock', origin: [0, 0, 0], spread: [19, 0, 19], count: 18, seed: 19, scale: [0.4, 1.2], yaw: [0, 6.283], shade: 0.3, exclude: [lobby] },
    { visual: 'tuft', origin: [0, 0, 0], spread: [16, 0, 16], count: 500, seed: 23, scale: [0.6, 1.4], yaw: [0, 6.283], shade: 0.25, exclude: [[-10, -7, 10, -3]] },
  ],
}) + '\n');
