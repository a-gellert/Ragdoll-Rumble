return function(test, eq)
	local Cmd = require "game.command"
	local B = require "game.net.bytes"
	local P = require "game.net.proto"
	local Loop = require "game.net.loopback"
	local S = require "game.net.session"

	local function near(a, b, tol, msg)
		if math.abs(a - b) > tol then
			error((msg or "") .. string.format(" expected %.5f, got %.5f", b, a), 2)
		end
	end

	-- ---------------------------------------------------------------- base64
	test("base64 matches known vectors and round-trips binary", function()
		local b64 = require "game.net.base64"
		local vectors = { [""] = "", f = "Zg==", fo = "Zm8=", foo = "Zm9v", foob = "Zm9vYg==", fooba = "Zm9vYmE=", foobar = "Zm9vYmFy" }
		for plain, enc in pairs(vectors) do
			eq(b64.encode(plain), enc, plain)
			eq(b64.decode(enc), plain, enc)
		end
		local all = {}
		for i = 0, 255 do
			all[#all + 1] = string.char(i)
		end
		local bin = table.concat(all) .. "\0\0\255"
		eq(b64.decode(b64.encode(bin)), bin, "all byte values")
		eq(b64.decode("abc"), nil, "bad length")
		eq(b64.decode("ab!d"), nil, "bad character")
	end)

	-- ---------------------------------------------------------------- command
	test("command pack/unpack keeps movement, buttons and face", function()
		local c = { mx = -0.7071, mz = 1, buttons = Cmd.add(Cmd.JUMP, Cmd.GRAB), face = 2.5 }
		local a, b, d, f = Cmd.pack(c)
		local o = Cmd.unpack(a, b, d, f)
		near(o.mx, -0.7071, 1 / 127)
		near(o.mz, 1, 1e-9)
		assert(Cmd.has(o, Cmd.JUMP) and Cmd.has(o, Cmd.GRAB) and not Cmd.has(o, Cmd.PUNCH), "buttons")
		near(o.face, 2.5, 2 * math.pi / 254)
		eq(Cmd.unpack(Cmd.pack(Cmd.new())).face, nil, "no face")
	end)

	test("command merge is an OR", function()
		eq(Cmd.merge(Cmd.JUMP, Cmd.PUNCH), 3)
		eq(Cmd.merge(3, Cmd.PUNCH), 3)
		eq(Cmd.merge(0, 7), 7)
		eq(Cmd.add(Cmd.GRAB, Cmd.GRAB), 4)
	end)

	test("quantize is idempotent", function()
		local c = Cmd.quantize({ mx = 0.333, mz = -0.5, buttons = 2, face = 1 })
		local mx, mz, face = c.mx, c.mz, c.face
		Cmd.quantize(c)
		eq(c.mx, mx)
		eq(c.mz, mz)
		near(c.face, face, 1e-12)
	end)

	-- ---------------------------------------------------------------- bytes
	test("bytes round trip all widths and clamp", function()
		local w = B.writer()
		w:u8(255):i8(-128):i8(300):u16(65535):i16(-32768):i16(-1):u32(4000000000):fixed(-1.25, 256):str("кукла")
		local r = B.reader(w:result())
		eq(r:u8(), 255)
		eq(r:i8(), -128)
		eq(r:i8(), 127, "i8 clamps")
		eq(r:u16(), 65535)
		eq(r:i16(), -32768)
		eq(r:i16(), -1)
		eq(r:u32(), 4000000000)
		eq(r:fixed(256), -1.25)
		eq(r:str(), "кукла")
		eq(r:left(), 0)
	end)

	test("short packet raises, decode returns nil", function()
		local ok = pcall(function() B.reader("\1"):u16() end)
		assert(not ok, "reader must reject a short packet")
		local m, err = P.decode(string.char(5, 1, 2))
		eq(m, nil)
		assert(err, "error message")
		eq(P.decode(string.char(99)), nil, "unknown type")
	end)

	-- ---------------------------------------------------------------- proto
	local function fake_snap(tick, x)
		local snap = { tick = tick, phase = "fight", timer = 12.3, round = 2, sudden = true, arena = 3, puppets = {}, crates = {} }
		for i = 1, 4 do
			local p = { state = i == 4 and "out" or "stand", daze = 0.5, flash = 0, bodies = {} }
			for k = 1, 8 do
				local h = 0.3 * k
				p.bodies[k] = { x + i, 1 + k * 0.1, -2.5, 0, math.sin(h), 0, -math.cos(h) }
			end
			snap.puppets[i] = p
		end
		for k = 1, 5 do
			snap.crates[k] = { -k, 0.3, k * 0.5, 0, 0, 0, 1 }
		end
		return snap
	end

	test("snapshot round trip within quantization", function()
		local snap = fake_snap(1234, 3.3)
		snap.type = "snap"
		local data = P.encode(snap)
		local m = P.decode(data)
		eq(m.type, "snap")
		eq(m.tick, 1234)
		eq(m.phase, "fight")
		near(m.timer, 12.3, 0.1)
		eq(m.round, 2)
		eq(m.sudden, true)
		eq(m.arena, 3)
		eq(#m.puppets, 4)
		eq(#m.puppets[4].bodies, 0, "an out puppet sends no bodies")
		eq(#m.crates, 5)
		for i = 1, 3 do
			near(m.puppets[i].daze, 0.5, 1 / 255)
			for k = 1, 8 do
				local a, b = snap.puppets[i].bodies[k], m.puppets[i].bodies[k]
				for c = 1, 3 do
					near(b[c], a[c], 0.5 / P.POS_SCALE + 1e-9, "position")
				end
				-- q and -q are the same rotation: compare |dot|
				local dot = a[4] * b[4] + a[5] * b[5] + a[6] * b[6] + a[7] * b[7]
				near(math.abs(dot), 1, 1e-4, "rotation")
			end
		end
		assert(#data < 600, "snapshot too big: " .. #data .. " bytes")
	end)

	test("input, hello, welcome, match, event round trip", function()
		local cmds = {}
		for i = 1, 6 do
			cmds[i] = { mx = i / 10, mz = 0, buttons = i == 6 and Cmd.PUNCH or 0 }
		end
		local m = P.decode(P.encode({ type = "input", seat = 2, tick = 77, cmds = cmds }))
		eq(m.seat, 2)
		eq(m.tick, 77)
		eq(#m.cmds, P.MAX_INPUTS, "only the newest commands travel")
		near(m.cmds[#m.cmds].mx, 0.6, 1 / 127)
		assert(Cmd.has(m.cmds[#m.cmds], Cmd.PUNCH), "newest command last")

		eq(P.decode(P.encode({ type = "hello", name = "Гость" })).name, "Гость")
		eq(P.decode(P.encode({ type = "welcome", seat = 3 })).seat, 3)
		local mt = P.decode(P.encode({ type = "match", mode = "duo", fighters = { { name = "A", human = 1, wins = 2 }, { name = "B" } } }))
		eq(mt.mode, "duo")
		eq(mt.fighters[1].human, 1)
		eq(mt.fighters[1].wins, 2)
		eq(mt.fighters[2].human, nil)
		local ev = P.decode(P.encode({ type = "event", kind = "hit", who = 3, pos = { 1.5, 2, -3 }, head = true, ko = true, arg = 2 }))
		eq(ev.kind, "hit")
		eq(ev.who, 3)
		assert(ev.head and ev.ko and not ev.puppet, "event flags")
		near(ev.pos[3], -3, 1e-9)
		eq(ev.arg, 2)
	end)

	-- ---------------------------------------------------------------- loopback
	test("loopback delivers after the lag, drops only unreliable", function()
		local net = Loop.new({ lag = 3, loss = 1 })
		local a, b = net:endpoint("a"), net:endpoint("b")
		a:send("b", "x", true)
		a:send("b", "y", false)
		net:tick()
		net:tick()
		eq(#b:recv(), 0, "too early")
		net:tick()
		local got = b:recv()
		eq(#got, 1, "the unreliable one is lost at loss = 1")
		eq(got[1].data, "x")
		eq(got[1].from, "a")
		eq(net.dropped, 1)
	end)

	-- ---------------------------------------------------------------- session
	local function run_session(opts)
		local net = Loop.new(opts)
		local host = S.host(net:endpoint("host"), { seats = { 2 } })
		local client = S.client(net:endpoint("c1"), "host", "Гость")
		local presses, moved = 0, 0
		local out = Cmd.new()
		for tick = 1, 240 do
			client:poll()
			local c = Cmd.new()
			c.mx = 1
			if tick == 60 or tick == 150 then
				c.buttons = Cmd.JUMP
			end
			client:send_input(tick, c)
			net:tick()
			host:poll(tick)
			host:command(2, out)
			if Cmd.has(out, Cmd.JUMP) then
				presses = presses + 1
			end
			if out.mx > 0.99 then
				moved = moved + 1
			end
		end
		return host, client, presses, moved, net
	end

	test("session: join gives a seat and inputs reach the host", function()
		local host, client, presses, moved = run_session({ lag = 2 })
		eq(client.seat, 2)
		eq(#host:take_joined(), 1)
		eq(presses, 2, "each press is read exactly once")
		assert(moved > 200, "movement arrives every tick: " .. moved)
	end)

	test("session: presses survive 30% loss thanks to redundancy", function()
		local _, client, presses, moved, net = run_session({ lag = 2, jitter = 2, loss = 0.3, seed = 99 })
		eq(client.seat, 2)
		assert(net.dropped > 30, "the test must actually lose packets: " .. net.dropped)
		eq(presses, 2, "a press was lost or doubled")
		assert(moved > 150, "movement: " .. moved)
	end)

	test("session: a second client gets no seat when none is free", function()
		local net = Loop.new()
		local host = S.host(net:endpoint("host"), { seats = { 2 } })
		local c1 = S.client(net:endpoint("c1"), "host", "A")
		local c2 = S.client(net:endpoint("c2"), "host", "B")
		net:tick()
		host:poll(1)
		net:tick()
		c1:poll()
		c2:poll()
		eq(c1.seat, 2)
		eq(c2.seat, 0, "spectator")
	end)

	test("session: snapshots interpolate between ticks", function()
		local net = Loop.new({ lag = 1 })
		local host = S.host(net:endpoint("host"), { seats = { 2 } })
		local client = S.client(net:endpoint("c1"), "host", "")
		net:tick()
		host:poll(1)
		for tick = 3, 30, 3 do
			host:snapshot(fake_snap(tick, tick * 0.1))
			net:tick()
			client:poll()
		end
		eq(client:newest_tick(), 30)
		local s = client:sample(25.5)
		near(s.puppets[1].bodies[1][1], 25.5 * 0.1 + 1, 0.01, "interpolated x")
		eq(client:sample(99).tick, 30, "holds the newest")
		local q = s.puppets[1].bodies[3]
		near(q[4] * q[4] + q[5] * q[5] + q[6] * q[6] + q[7] * q[7], 1, 1e-6, "unit quaternion")
	end)
end
