return function(test, eq)
	local C = require "game.config"
	local arena = require "game.arena"

	test("four spawns inside the roof, away from the edge", function()
		eq(#arena.spawns, 4)
		for _, s in ipairs(arena.spawns) do
			assert(math.abs(s.x) < arena.roof.hx - 1.5 and math.abs(s.z) < arena.roof.hz - 1.5, "spawn too close to the edge")
		end
	end)

	test("puppet layout has six parts with the torso first", function()
		eq(#arena.parts, 6)
		eq(arena.parts[1].name, "torso")
	end)

	test("hip and torso line up with the leg length", function()
		local torso, leg
		for _, p in ipairs(arena.parts) do
			if p.name == "torso" then torso = p end
			if p.name == "leg_l" then leg = p end
		end
		-- hip joint: bottom of the torso equals the top of the leg
		assert(math.abs((torso.y - torso.hy) - (leg.y + leg.hy)) < 1e-6, "hip does not meet the leg")
		assert(math.abs(leg.hy * 2 - C.LEG_LEN) < 1e-6, "LEG_LEN differs from the collider")
		assert(math.abs(torso.y - C.ROOT_Y) < 1e-6, "ROOT_Y differs from the torso spawn height")
	end)

	test("one colour per fighter", function()
		eq(#C.COLORS, 4)
	end)

	test("punch phases fit inside the cooldown plus recovery", function()
		assert(C.PUNCH_WINDUP + C.PUNCH_STRIKE < C.PUNCH_CD, "strike must end before the next punch can start")
	end)
end
