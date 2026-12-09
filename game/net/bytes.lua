-- Little-endian byte writer and reader over Lua strings. No string.pack (Lua 5.1
-- in HTML5 has none) and no bit library: plain arithmetic, so it runs the same
-- in the browser, in LuaJIT and in the unit tests.
local M = {}

local char, byte, floor = string.char, string.byte, math.floor

local function round(x)
	return floor(x + 0.5)
end

local function clamp(v, lo, hi)
	return v < lo and lo or (v > hi and hi or v)
end

-- ------------------------------------------------------------------ writer
local W = {}
W.__index = W

function M.writer()
	return setmetatable({ parts = {}, n = 0 }, W)
end

function W:u8(v)
	self.n = self.n + 1
	self.parts[self.n] = char(clamp(floor(v), 0, 255))
	return self
end

function W:i8(v)
	return self:u8(clamp(round(v), -128, 127) % 256)
end

function W:u16(v)
	v = clamp(floor(v), 0, 65535)
	self.n = self.n + 1
	self.parts[self.n] = char(v % 256, floor(v / 256))
	return self
end

function W:i16(v)
	return self:u16(clamp(round(v), -32768, 32767) % 65536)
end

function W:u32(v)
	v = clamp(floor(v), 0, 4294967295)
	self.n = self.n + 1
	self.parts[self.n] = char(v % 256, floor(v / 256) % 256, floor(v / 65536) % 256, floor(v / 16777216))
	return self
end

-- fixed point: value * scale stored in an i16
function W:fixed(v, scale)
	return self:i16(v * scale)
end

function W:str(s)
	s = tostring(s or "")
	if #s > 255 then
		s = s:sub(1, 255)
	end
	self:u8(#s)
	self.n = self.n + 1
	self.parts[self.n] = s
	return self
end

function W:bytes(s)
	self.n = self.n + 1
	self.parts[self.n] = s
	return self
end

function W:result()
	return table.concat(self.parts, "", 1, self.n)
end

-- ------------------------------------------------------------------ reader
local Rd = {}
Rd.__index = Rd

function M.reader(s, pos)
	return setmetatable({ s = s, pos = pos or 1 }, Rd)
end

function Rd:left()
	return #self.s - self.pos + 1
end

local function need(self, n)
	if self.pos + n - 1 > #self.s then
		error("net: packet too short", 3)
	end
end

function Rd:u8()
	need(self, 1)
	local v = byte(self.s, self.pos)
	self.pos = self.pos + 1
	return v
end

function Rd:i8()
	local v = self:u8()
	return v >= 128 and v - 256 or v
end

function Rd:u16()
	need(self, 2)
	local a, b = byte(self.s, self.pos, self.pos + 1)
	self.pos = self.pos + 2
	return a + b * 256
end

function Rd:i16()
	local v = self:u16()
	return v >= 32768 and v - 65536 or v
end

function Rd:u32()
	need(self, 4)
	local a, b, c, d = byte(self.s, self.pos, self.pos + 3)
	self.pos = self.pos + 4
	return a + b * 256 + c * 65536 + d * 16777216
end

function Rd:fixed(scale)
	return self:i16() / scale
end

function Rd:str()
	local n = self:u8()
	need(self, n)
	local s = self.s:sub(self.pos, self.pos + n - 1)
	self.pos = self.pos + n
	return s
end

function Rd:bytes(n)
	need(self, n)
	local s = self.s:sub(self.pos, self.pos + n - 1)
	self.pos = self.pos + n
	return s
end

return M
