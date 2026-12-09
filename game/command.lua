-- Player intent for one fixed step. Every puppet is driven by a command,
-- whoever produced it: the keyboard, a bot or a remote peer. This is the only
-- thing that crosses the network from a client to the host (see docs/features/p2p).
--
--   mx, mz   movement in [-1, 1] on the roof plane (screen right = +x, down = +z)
--   buttons  bit set of actions pressed since the previous step (edges, not held)
--   face     optional yaw in radians the puppet should turn to (bots aim with it)
--
-- Pure Lua: no Defold API, so the unit tests and the net code can use it.
local M = {}

M.JUMP = 1
M.PUNCH = 2
M.GRAB = 4

local TWO_PI = 2 * math.pi

function M.new()
	return { mx = 0, mz = 0, buttons = 0, face = nil }
end

function M.clear(c)
	c.mx, c.mz, c.buttons, c.face = 0, 0, 0, nil
	return c
end

function M.copy(c, out)
	out = out or {}
	out.mx, out.mz, out.buttons, out.face = c.mx, c.mz, c.buttons, c.face
	return out
end

function M.has(c, flag)
	return math.floor(c.buttons / flag) % 2 == 1
end

-- OR without the bit library (Lua 5.1 in HTML5 and LuaJIT behave the same)
function M.add(buttons, flag)
	if math.floor(buttons / flag) % 2 == 1 then
		return buttons
	end
	return buttons + flag
end

function M.merge(a, b)
	local r = a
	for _, f in ipairs({ M.JUMP, M.PUNCH, M.GRAB }) do
		if math.floor(b / f) % 2 == 1 then
			r = M.add(r, f)
		end
	end
	return r
end

local function round(x)
	return math.floor(x + 0.5)
end

local function clamp(v, lo, hi)
	return math.max(lo, math.min(hi, v))
end

-- Wire format: 4 bytes. i8 mx, i8 mz, u8 buttons, u8 face (0 = none, else 1..255).
function M.pack(c)
	local mx = clamp(round(c.mx * 127), -127, 127) % 256
	local mz = clamp(round(c.mz * 127), -127, 127) % 256
	local face = 0
	if c.face then
		face = 1 + round((c.face % TWO_PI) / TWO_PI * 254) % 255
	end
	return mx, mz, c.buttons % 256, face
end

function M.unpack(mx, mz, buttons, face, out)
	out = out or {}
	out.mx = (mx >= 128 and mx - 256 or mx) / 127
	out.mz = (mz >= 128 and mz - 256 or mz) / 127
	out.buttons = buttons
	out.face = face > 0 and ((face - 1) / 254 * TWO_PI) or nil
	return out
end

-- What the host will see: local commands go through this too, so a local
-- player and a remote one get exactly the same precision.
function M.quantize(c)
	local mx, mz, buttons, face = M.pack(c)
	return M.unpack(mx, mz, buttons, face, c)
end

return M
