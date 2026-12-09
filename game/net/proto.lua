-- Wire protocol for host-authoritative P2P play (see docs/features/p2p).
-- One message per packet: a type byte, then the payload. Pure Lua.
--
--   hello    client -> host   reliable    version, player name
--   welcome  host -> client   reliable    seat the client controls (0 = spectator)
--   match    host -> all      reliable    mode and the fighter roster
--   input    client -> host   unreliable  seat, newest tick, last N commands (redundant)
--   snap     host -> all      unreliable  phase, timer, arena, every puppet's state and bodies, crates
--   event    host -> all      reliable    hit / ko / out / round banners, for sound and fx
local B = require "game.net.bytes"
local Cmd = require "game.command"

local M = {}

M.VERSION = 2     -- 2: snapshots carry the arena
M.POS_SCALE = 256    -- 1/256 m steps, range +-128 m
M.QUAT_SCALE = 32767
M.MAX_INPUTS = 4     -- commands repeated in every input packet

local TYPES = { "hello", "welcome", "match", "input", "snap", "event" }
local TYPE_ID = {}
for i, t in ipairs(TYPES) do
	TYPE_ID[t] = i
end

local function enum(list)
	local ids = {}
	for i, v in ipairs(list) do
		ids[v] = i
	end
	return list, ids
end

M.PHASES, M.PHASE_ID = enum({ "boot", "menu", "intro", "fight", "round_end", "match_end" })
M.STATES, M.STATE_ID = enum({ "stand", "ko", "held", "getup", "out", "off" })
M.EVENTS, M.EVENT_ID = enum({
	"hit", "hit_prop", "swing", "kick", "jump", "land", "grab", "grab_miss", "throw",
	"fall", "out", "escape", "getup", "ko",
	"round", "fight", "round_win", "round_draw", "match_win", "sudden",
})

local EV_HEAD, EV_KO, EV_PUPPET = 1, 2, 4

-- ------------------------------------------------------------------ bodies
local function write_body(w, b)
	w:fixed(b[1], M.POS_SCALE):fixed(b[2], M.POS_SCALE):fixed(b[3], M.POS_SCALE)
	-- q and -q are the same rotation; send the one with w >= 0
	local s = b[7] < 0 and -1 or 1
	w:i16(b[4] * s * M.QUAT_SCALE):i16(b[5] * s * M.QUAT_SCALE):i16(b[6] * s * M.QUAT_SCALE):i16(b[7] * s * M.QUAT_SCALE)
end

local function read_body(r)
	local x, y, z = r:fixed(M.POS_SCALE), r:fixed(M.POS_SCALE), r:fixed(M.POS_SCALE)
	local qx, qy, qz, qw = r:i16(), r:i16(), r:i16(), r:i16()
	local l = math.sqrt(qx * qx + qy * qy + qz * qz + qw * qw)
	if l < 1 then
		return { x, y, z, 0, 0, 0, 1 }
	end
	return { x, y, z, qx / l, qy / l, qz / l, qw / l }
end

-- ------------------------------------------------------------------ encoders
local enc, dec = {}, {}

function enc.hello(w, m)
	w:u8(M.VERSION):str(m.name)
end

function dec.hello(r, m)
	m.version = r:u8()
	m.name = r:str()
end

function enc.welcome(w, m)
	w:u8(m.seat or 0)
end

function dec.welcome(r, m)
	m.seat = r:u8()
end

-- fighters: { name, human (peer seat or 0), wins }
function enc.match(w, m)
	w:str(m.mode or ""):u8(#m.fighters)
	for _, f in ipairs(m.fighters) do
		w:str(f.name):u8(f.human or 0):u8(f.wins or 0)
	end
end

function dec.match(r, m)
	m.mode = r:str()
	if m.mode == "" then
		m.mode = nil
	end
	m.fighters = {}
	for i = 1, r:u8() do
		local name, human, wins = r:str(), r:u8(), r:u8()
		m.fighters[i] = { name = name, human = human > 0 and human or nil, wins = wins }
	end
end

-- cmds: oldest first, the last one belongs to `tick`
function enc.input(w, m)
	local n = math.min(#m.cmds, M.MAX_INPUTS)
	w:u8(m.seat):u32(m.tick):u8(n)
	for i = #m.cmds - n + 1, #m.cmds do
		local a, b, c, d = Cmd.pack(m.cmds[i])
		w:u8(a):u8(b):u8(c):u8(d)
	end
end

function dec.input(r, m)
	m.seat = r:u8()
	m.tick = r:u32()
	m.cmds = {}
	for i = 1, r:u8() do
		m.cmds[i] = Cmd.unpack(r:u8(), r:u8(), r:u8(), r:u8())
	end
end

-- puppets: { state, daze, flash, bodies = { {x,y,z,qx,qy,qz,qw}, ... } }
-- Bodies are skipped for puppets that are out or parked.
function enc.snap(w, m)
	w:u32(m.tick):u8(M.PHASE_ID[m.phase] or 1):u16(math.floor((m.timer or 0) * 10)):u8(m.round or 0)
	w:u8(m.sudden and 1 or 0):u8(m.arena or 0):u8(#m.puppets)
	for _, p in ipairs(m.puppets) do
		w:u8(M.STATE_ID[p.state] or 1):u8((p.daze or 0) * 255):u8((p.flash or 0) * 255)
		local bodies = (p.state == "out" or p.state == "off") and {} or p.bodies
		w:u8(#bodies)
		for _, b in ipairs(bodies) do
			write_body(w, b)
		end
	end
	w:u8(#m.crates)
	for _, b in ipairs(m.crates) do
		write_body(w, b)
	end
end

function dec.snap(r, m)
	m.tick = r:u32()
	m.phase = M.PHASES[r:u8()] or "boot"
	m.timer = r:u16() / 10
	m.round = r:u8()
	m.sudden = r:u8() == 1
	m.arena = r:u8()
	m.puppets = {}
	for i = 1, r:u8() do
		local p = { state = M.STATES[r:u8()] or "off", daze = r:u8() / 255, flash = r:u8() / 255, bodies = {} }
		for k = 1, r:u8() do
			p.bodies[k] = read_body(r)
		end
		m.puppets[i] = p
	end
	m.crates = {}
	for k = 1, r:u8() do
		m.crates[k] = read_body(r)
	end
end

-- events: kind, who (puppet index or 0), pos {x,y,z}, head, ko, puppet, text args
function enc.event(w, m)
	local flags = (m.head and EV_HEAD or 0) + (m.ko and EV_KO or 0) + (m.puppet and EV_PUPPET or 0)
	local pos = m.pos or { 0, 0, 0 }
	w:u8(M.EVENT_ID[m.kind] or 0):u8(m.who or 0):u8(flags)
	w:fixed(pos[1], M.POS_SCALE):fixed(pos[2], M.POS_SCALE):fixed(pos[3], M.POS_SCALE)
	w:u8(m.arg or 0)
end

function dec.event(r, m)
	m.kind = M.EVENTS[r:u8()]
	m.who = r:u8()
	local flags = r:u8()
	m.head = flags % 2 == 1
	m.ko = math.floor(flags / 2) % 2 == 1
	m.puppet = math.floor(flags / 4) % 2 == 1
	m.pos = { r:fixed(M.POS_SCALE), r:fixed(M.POS_SCALE), r:fixed(M.POS_SCALE) }
	m.arg = r:u8()
end

-- ------------------------------------------------------------------ api
function M.encode(m)
	local w = B.writer()
	w:u8(TYPE_ID[m.type] or error("net: unknown message " .. tostring(m.type)))
	enc[m.type](w, m)
	return w:result()
end

-- Returns the message table, or nil and an error for a malformed packet.
function M.decode(data)
	local ok, res = pcall(function()
		local r = B.reader(data)
		local t = TYPES[r:u8()]
		if not t then
			error("net: unknown message type")
		end
		local m = { type = t }
		dec[t](r, m)
		return m
	end)
	if ok then
		return res
	end
	return nil, res
end

return M
