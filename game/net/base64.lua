-- Base64 for the html5.run bridge (JS <-> Lua passes strings only, and our
-- packets are binary). Plain arithmetic: same result in Lua 5.1 and LuaJIT.
local M = {}

local ALPHA = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local ENC, DEC = {}, {}
for i = 1, 64 do
	local c = ALPHA:sub(i, i)
	ENC[i - 1] = c
	DEC[c:byte()] = i - 1
end

local floor, byte, char = math.floor, string.byte, string.char

function M.encode(s)
	local out, n = {}, 0
	for i = 1, #s, 3 do
		local a, b, c = byte(s, i, i + 2)
		local v = a * 65536 + (b or 0) * 256 + (c or 0)
		n = n + 1
		out[n] = ENC[floor(v / 262144)] .. ENC[floor(v / 4096) % 64]
			.. (b and ENC[floor(v / 64) % 64] or "=") .. (c and ENC[v % 64] or "=")
	end
	return table.concat(out)
end

-- Returns nil for malformed input.
function M.decode(s)
	s = s:gsub("%s", "")
	if #s % 4 ~= 0 then
		return nil
	end
	local out, n = {}, 0
	for i = 1, #s, 4 do
		local c1, c2, c3, c4 = byte(s, i, i + 3)
		local a, b = DEC[c1], DEC[c2]
		-- not `c3 ~= 61 and DEC[c3] or 0`: a bad character would turn into 0
		local c, d = 0, 0
		if c3 ~= 61 then
			c = DEC[c3]
		end
		if c4 ~= 61 then
			d = DEC[c4]
		end
		if not a or not b or not c or not d then
			return nil
		end
		local v = a * 262144 + b * 4096 + c * 64 + d
		n = n + 1
		if c3 == 61 then
			out[n] = char(floor(v / 65536))
		elseif c4 == 61 then
			out[n] = char(floor(v / 65536), floor(v / 256) % 256)
		else
			out[n] = char(floor(v / 65536), floor(v / 256) % 256, v % 256)
		end
	end
	return table.concat(out)
end

return M
