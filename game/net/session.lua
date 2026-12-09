-- Host and client sessions for host-authoritative P2P play. Pure Lua over any
-- transport with the loopback.lua interface (send / recv / id).
--
-- Host: runs the real match. Remote peers say hello, get a seat, then stream
-- their commands; the host feeds them to the puppets in those seats and
-- broadcasts snapshots and events.
--
-- Client: sends hello, then one input packet per tick (the last MAX_INPUTS
-- commands, so a lost packet costs nothing), and renders the host's snapshots
-- with interpolation a few ticks in the past.
local P = require "game.net.proto"
local Cmd = require "game.command"

local M = {}

M.STALE_TICKS = 30   -- no input for this long: the remote puppet stops walking

-- ------------------------------------------------------------------ host
local Host = {}
Host.__index = Host

-- opts.seats: fighter slots a remote peer may take, in join order
function M.host(ep, opts)
	opts = opts or {}
	local free = {}
	for i, s in ipairs(opts.seats or {}) do
		free[i] = s
	end
	return setmetatable({
		ep = ep,
		free = free,
		peers = {},      -- id -> { seat, name, last_tick, seen }
		order = {},      -- peer ids in join order
		cmds = {},       -- seat -> latest command (movement and face)
		pending = {},    -- seat -> buttons pressed since the host last read them
		tick = 0,
		joined = {},     -- peers that joined since the last take_joined()
		bad = 0,         -- malformed packets
	}, Host)
end

function Host:send_all(m, reliable)
	local data = P.encode(m)
	for _, id in ipairs(self.order) do
		self.ep:send(id, data, reliable)
	end
end

function Host:poll(tick)
	self.tick = tick or (self.tick + 1)
	for _, pkt in ipairs(self.ep:recv()) do
		local m = P.decode(pkt.data)
		if not m then
			self.bad = self.bad + 1
		elseif m.type == "hello" then
			local peer = self.peers[pkt.from]
			if not peer then
				local seat = 0
				if m.version == P.VERSION and #self.free > 0 then
					seat = table.remove(self.free, 1)
				end
				peer = { seat = seat, name = m.name, last_tick = -1, seen = self.tick }
				self.peers[pkt.from] = peer
				table.insert(self.order, pkt.from)
				table.insert(self.joined, { id = pkt.from, seat = seat, name = m.name })
			end
			self.ep:send(pkt.from, P.encode({ type = "welcome", seat = peer.seat }), true)
		elseif m.type == "input" then
			local peer = self.peers[pkt.from]
			if peer and peer.seat > 0 and m.seat == peer.seat and m.tick > peer.last_tick then
				local first = m.tick - #m.cmds + 1
				local latest
				for i, c in ipairs(m.cmds) do
					if first + i - 1 > peer.last_tick then
						self.pending[peer.seat] = Cmd.merge(self.pending[peer.seat] or 0, c.buttons)
						latest = c
					end
				end
				if latest then
					self.cmds[peer.seat] = Cmd.copy(latest)
				end
				peer.last_tick = m.tick
				peer.seen = self.tick
			end
		end
	end
end

-- The command for a remote seat this tick. Button presses are handed out once.
function Host:command(seat, out)
	out = out or Cmd.new()
	local c = self.cmds[seat]
	if not c then
		return Cmd.clear(out)
	end
	Cmd.copy(c, out)
	out.buttons = self.pending[seat] or 0
	self.pending[seat] = 0
	for _, peer in pairs(self.peers) do
		if peer.seat == seat and self.tick - peer.seen > M.STALE_TICKS then
			out.mx, out.mz, out.face = 0, 0, nil
		end
	end
	return out
end

function Host:take_joined()
	local j = self.joined
	self.joined = {}
	return j
end

function Host:snapshot(snap)
	snap.type = "snap"
	self:send_all(snap, false)
end

function Host:event(e)
	e.type = "event"
	self:send_all(e, true)
end

function Host:match(m)
	m.type = "match"
	self:send_all(m, true)
end

-- ------------------------------------------------------------------ client
local Client = {}
Client.__index = Client

function M.client(ep, host_id, name)
	local c = setmetatable({
		ep = ep,
		host = host_id,
		seat = nil,
		history = {},
		snaps = {},     -- newest last, at most 8
		events = {},
		match = nil,
		bad = 0,
	}, Client)
	ep:send(host_id, P.encode({ type = "hello", name = name or "" }), true)
	return c
end

-- Call once per fixed step, even with an empty command.
function Client:send_input(tick, cmd)
	if not self.seat or self.seat == 0 then
		return
	end
	table.insert(self.history, Cmd.copy(cmd))
	while #self.history > P.MAX_INPUTS do
		table.remove(self.history, 1)
	end
	self.ep:send(self.host, P.encode({ type = "input", seat = self.seat, tick = tick, cmds = self.history }), false)
end

function Client:poll()
	for _, pkt in ipairs(self.ep:recv()) do
		local m = pkt.from == self.host and P.decode(pkt.data)
		if not m then
			self.bad = self.bad + 1
		elseif m.type == "welcome" then
			self.seat = m.seat
		elseif m.type == "match" then
			self.match = m
		elseif m.type == "event" then
			table.insert(self.events, m)
		elseif m.type == "snap" then
			local newest = self.snaps[#self.snaps]
			if not newest or m.tick > newest.tick then
				table.insert(self.snaps, m)
				if #self.snaps > 8 then
					table.remove(self.snaps, 1)
				end
			end
		end
	end
end

function Client:take_events()
	local e = self.events
	self.events = {}
	return e
end

function Client:newest_tick()
	local s = self.snaps[#self.snaps]
	return s and s.tick
end

local function lerp_body(a, b, t, out)
	out = out or {}
	for k = 1, 3 do
		out[k] = a[k] + (b[k] - a[k]) * t
	end
	-- nlerp along the short arc
	local s = (a[4] * b[4] + a[5] * b[5] + a[6] * b[6] + a[7] * b[7]) < 0 and -1 or 1
	local l = 0
	for k = 4, 7 do
		out[k] = a[k] + (b[k] * s - a[k]) * t
		l = l + out[k] * out[k]
	end
	l = math.sqrt(l)
	for k = 4, 7 do
		out[k] = out[k] / l
	end
	return out
end
M.lerp_body = lerp_body

-- The world as it was at `tick` (fractional), blended from the two snapshots
-- around it. Past the newest snapshot it holds the newest (no extrapolation).
function Client:sample(tick)
	local snaps = self.snaps
	if #snaps == 0 then
		return nil
	end
	local a, b = snaps[1], snaps[#snaps]
	if tick <= a.tick then
		return a
	end
	if tick >= b.tick then
		return b
	end
	for i = 1, #snaps - 1 do
		if snaps[i].tick <= tick and tick <= snaps[i + 1].tick then
			a, b = snaps[i], snaps[i + 1]
			break
		end
	end
	local t = (tick - a.tick) / (b.tick - a.tick)
	local near = t < 0.5 and a or b
	if a.arena ~= b.arena then
		-- a new round on another arena: nothing to blend between
		a, b, t = near, near, 0
	end
	local out = { tick = tick, phase = near.phase, timer = near.timer, round = near.round, sudden = near.sudden, arena = near.arena, puppets = {}, crates = {} }
	for i, pa in ipairs(a.puppets) do
		local pb = b.puppets[i] or pa
		local pn = t < 0.5 and pa or pb
		local p = { state = pn.state, daze = pn.daze, flash = pn.flash, bodies = {} }
		if #pa.bodies == #pb.bodies then
			for k, ba in ipairs(pa.bodies) do
				p.bodies[k] = lerp_body(ba, pb.bodies[k], t)
			end
		else
			p.bodies = pn.bodies
		end
		out.puppets[i] = p
	end
	for k, ca in ipairs(a.crates) do
		out.crates[k] = b.crates[k] and lerp_body(ca, b.crates[k], t) or ca
	end
	return out
end

return M
