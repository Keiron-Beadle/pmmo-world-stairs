shared.REACH = 3

-- Seconds allowed on one step: (BASE + PER_LEVEL * (level - 1)) / (1 + step / RAMP)
shared.STAMINA_BASE = 2
shared.STAMINA_PER_LEVEL = 0.3
shared.STAMINA_RAMP = 100
shared.MAX_LEVEL = 20

-- Upgrading from a level costs COST_BASE + COST_PER_LEVEL * (level - 1)
shared.COST_BASE = 10
shared.COST_PER_LEVEL = 5

-- A step whose number divides by GEM_EVERY holds a purple gem instead of a coin.
shared.COIN_VALUE = 1
shared.GEM_VALUE = 5
shared.GEM_EVERY = 5

-- After a mistake: hang, then fall for FALL_BASE + FALL_PER_STEP * step, at most FALL_MAX.
shared.HANG = 1
shared.FALL_BASE = 0.6
shared.FALL_PER_STEP = 0.03
shared.FALL_MAX = 3
