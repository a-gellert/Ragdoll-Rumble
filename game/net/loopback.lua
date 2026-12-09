-- In-memory transport: every peer lives in this process. Used by the unit tests
-- and by the `rr.net=loop` test hook, so the whole net path runs without a
-- browser pair. It simulates latency (in ticks) and loss on the unreliable
-- channel with a seeded RNG, so a run is reproducible.
--
-- Transport interface (a WebRTC implementation must provide the same):
--   ep:send(to, data, reliable)   queue bytes for peer `to`
--   ep:recv()                     array of { from = id, data = bytes } since the last call
--   ep.id                         this peer's id
-- Reliable = ordered and never dropped (WebRTC: ordered DataChannel).
-- Unreliable = may be dropped or reordered (WebRTC: ordered=false, maxRetransmits=0).
local rng = require "game.rng"

local M = {}

local Net = {}
Net.__index = Net

-- opts: lag (ticks, default 0), jitter (ticks), loss (0..1, unreliable only), seed
function M.new(opts)
	opts = opts or {}
	return setmetatable({
		lag = opts.lag or 0,
		jitter = opts.jitter or 0,
		loss = opts.loss or 0,
		rng = rng.new(opts.seed or 1),
		now = 0,
		queue = {},      -- in flight: { at, to, from, data, seq }
		inbox = {},      -- id -> delivered packets
		seq = 0,
		sent = 0,
		dropped = 0,
		bytes = 0,
	}, Net)
end

local Ep = {}
Ep.__index = Ep

function Net:endpoint(id)
	self.inbox[id] = self.inbox[id] or {}
	return setmetatable({ id = id, net = self }, Ep)
end

function Ep:send(to, data, reliable)
	local net = self.net
	net.sent = net.sent + 1
	net.bytes = net.bytes + #data
	if not reliable and net.loss > 0 and net.rng:next() < net.loss then
		net.dropped = net.dropped + 1
		return
	end
	local delay = net.lag
	if not reliable and net.jitter > 0 then
		delay = delay + net.rng:int(0, net.jitter)
	end
	net.seq = net.seq + 1
	table.insert(net.queue, { at = net.now + delay, to = to, from = self.id, data = data, seq = net.seq })
end

function Ep:recv()
	local box = self.net.inbox[self.id]
	self.net.inbox[self.id] = {}
	return box
end

-- Advance one tick and deliver everything that is due, in send order.
function Net:tick()
	self.now = self.now + 1
	local keep, due = {}, {}
	for _, p in ipairs(self.queue) do
		if p.at <= self.now then
			table.insert(due, p)
		else
			table.insert(keep, p)
		end
	end
	table.sort(due, function(a, b)
		if a.at ~= b.at then
			return a.at < b.at
		end
		return a.seq < b.seq
	end)
	for _, p in ipairs(due) do
		local box = self.inbox[p.to]
		if box then
			table.insert(box, { from = p.from, data = p.data })
		end
	end
	self.queue = keep
end

return M
