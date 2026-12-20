shared.REACH = 3

-- After a mistake: hang, then fall for FALL_BASE + FALL_PER_STEP * step, at most FALL_MAX.
shared.HANG = 1
shared.FALL_BASE = 0.6
shared.FALL_PER_STEP = 0.03
shared.FALL_MAX = 3
shared.GROUND = 1.5 -- height of the island, from tools/map.mjs
-- Metres between steps, sideways and up. Two steps up must clear the climber's head.
shared.RUN = 1.2
shared.RISE = 1.1
shared.CEIL = 200 -- steps before the climb stops gaining real height: the sky ends a little under 300 m up
shared.PAD_Z = -5 -- the row of pads, as in the map's locations
