return function(test, eq)
	local C = require "game.config"
	local arena = require "game.arena"

	local function part(name)
		for _, p in ipairs(arena.parts) do
			if p.name == name then
				return p
			end
		end
	end

	test("four spawns inside the roof, away from the edge", function()
		eq(#arena.spawns, 4)
		for _, s in ipairs(arena.spawns) do
			assert(math.abs(s.x) < arena.roof.hx - 1.5 and math.abs(s.z) < arena.roof.hz - 1.5, "spawn too close to the edge")
		end
	end)

	test("puppet layout has eight parts with the torso first", function()
		eq(#arena.parts, 8)
		eq(arena.parts[1].name, "torso")
	end)

	test("hip, knee and foot line up with the leg lengths", function()
		local torso, thigh, shin = part("torso"), part("thigh_l"), part("shin_l")
		-- hip: bottom of the torso meets the top of the thigh
		assert(math.abs((torso.y - torso.hy) - (thigh.y + thigh.hy)) < 1e-6, "hip does not meet the thigh")
		-- knee: bottom of the thigh meets the top of the shin
		assert(math.abs((thigh.y - thigh.hy) - (shin.y + shin.hy)) < 1e-6, "knee does not meet the shin")
		assert(math.abs(shin.y - shin.hy) < 1e-6, "the foot is not on the floor")
		assert(math.abs(thigh.hy * 2 - C.THIGH_LEN) < 1e-6, "THIGH_LEN differs from the collider")
		assert(math.abs(shin.hy * 2 - C.SHIN_LEN) < 1e-6, "SHIN_LEN differs from the collider")
		assert(math.abs(C.THIGH_LEN + C.SHIN_LEN - C.LEG_LEN) < 1e-6, "LEG_LEN is not thigh + shin")
		assert(math.abs(torso.y - C.ROOT_Y) < 1e-6, "ROOT_Y differs from the torso spawn height")
	end)

	test("one colour per fighter", function()
		eq(#C.COLORS, 4)
	end)

	test("punch phases fit inside the cooldown plus recovery", function()
		assert(C.PUNCH_WINDUP + C.PUNCH_STRIKE < C.PUNCH_CD, "strike must end before the next punch can start")
	end)
end
