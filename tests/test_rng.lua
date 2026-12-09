return function(test, eq)
	local rng = require "game.rng"

	test("rng is deterministic for a seed", function()
		local a, b = rng.new(42), rng.new(42)
		for _ = 1, 100 do
			eq(a:next(), b:next())
		end
	end)

	test("rng stays in [0, 1) and ranges hold", function()
		local r = rng.new(7)
		for _ = 1, 2000 do
			local v = r:next()
			assert(v >= 0 and v < 1, "next out of range " .. v)
			local x = r:range(-2, 3)
			assert(x >= -2 and x < 3, "range out of bounds " .. x)
			local i = r:int(1, 4)
			assert(i >= 1 and i <= 4 and i == math.floor(i), "int out of bounds " .. i)
		end
	end)

	test("rng zero and negative seeds still work", function()
		for _, s in ipairs({ 0, -5, 2147483647 }) do
			local v = rng.new(s):next()
			assert(v > 0 and v < 1, "bad value for seed " .. s)
		end
	end)
end
