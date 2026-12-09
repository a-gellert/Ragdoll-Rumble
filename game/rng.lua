-- Park-Miller minimal standard RNG. Gameplay never uses math.random: the
-- sequence differs between LuaJIT (desktop) and Lua 5.1 (HTML5).
local M = {}
M.__index = M

function M.new(seed)
	local s = math.floor(seed or 1) % 2147483647
	if s <= 0 then
		s = s + 2147483646
	end
	return setmetatable({ s = s }, M)
end

function M:next()
	self.s = (self.s * 16807) % 2147483647
	return self.s / 2147483647
end

function M:range(lo, hi)
	return lo + (hi - lo) * self:next()
end

function M:int(lo, hi)
	return lo + math.floor(self:next() * (hi - lo + 1))
end

return M
