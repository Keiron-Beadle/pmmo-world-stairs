shared.REACH = 3

-- After a mistake: hang, then fall for FALL_BASE + FALL_PER_STEP * step, at most FALL_MAX.
shared.HANG = 1
shared.FALL_BASE = 0.6
shared.FALL_PER_STEP = 0.03
shared.FALL_MAX = 3
shared.GROUND = 1.5 -- height of the island, from tools/map.mjs
shared.PAD_Z = -5 -- the row of pads, as in the map's locations
