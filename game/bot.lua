-- CPU fighter: chase, punch, grab the dazed, carry them to the edge, throw.
-- Output is a command per step, exactly like a keyboard or a remote peer.
-- Uses its own seeded RNG so a match replays the same way for the same seed.
local C = require "game.config"
local R = require "game.ragdoll"
local arena = require "game.arena"
local rng = require "game.rng"
local Cmd = require "game.command"

local M = {}

local HX, HZ = arena.roof.hx, arena.roof.hz

local function edge_info(pos)
	-- distance to the nearest roof edge and the outward direction there
	local dx, dz = HX - math.abs(pos.x), HZ - math.abs(pos.z)
	if dx < dz then
		return dx, vmath.vector3(pos.x >= 0 and 1 or -1, 0, 0)
	end
	return dz, vmath.vector3(0, 0, pos.z >= 0 and 1 or -1)
end

function M.new(p, seed, skill)
	return {
		p = p,
		rng = rng.new(seed),
		skill = skill or 0.6,
		think = 0,
		target = nil,
		attack_t = 0.6,
		carry_t = 0,
		strafe = 1,
		jump_t = 3,
		kick_t = nil,
	}
end

local function pick_target(b, all)
	local p = b.p
	local tp = R.pos(p)
	local best, best_score
	for _, q in ipairs(all) do
		if q ~= p and R.active(q) and q.held_by == nil then
			local d = vmath.length(R.pos(q) - tp)
			-- prefer close targets, and the ones already reeling
			local score = d - q.daze * 2 - (q.state == "ko" and 1.5 or 0) + b.rng:range(0, 3)
			if not best_score or score < best_score then
				best, best_score = q, score
			end
		end
	end
	return best
end

-- Fills `cmd` (game/command.lua) like a player would: the bot never touches the
-- puppet directly, so bots and humans go through the same rules.
function M.update(b, dt, ctx, cmd)
	Cmd.clear(cmd)
	local p = b.p
	if p.state ~= "stand" then
		b.carry_t = 0
		return cmd
	end
	local pos = R.pos(p)
	b.think = b.think - dt
	b.attack_t = b.attack_t - dt
	b.jump_t = b.jump_t - dt
	local move = vmath.vector3()
	local face

	local function finish()
		if vmath.length(move) > 1 then
			move = vmath.normalize(move)
		end
		cmd.mx, cmd.mz = move.x, move.z
		cmd.face = face and R.face_yaw(face) or nil
		return cmd
	end
	local function press(flag)
		cmd.buttons = Cmd.add(cmd.buttons, flag)
	end

	-- holding a crate: turn to the target and throw it at them, not off the roof
	if p.grab and not p.grab.puppet then
		b.carry_t = b.carry_t + dt
		local q = b.target and R.active(b.target) and b.target or pick_target(b, ctx.all)
		local d = q and (R.pos(q) - pos) or vmath.vector3(p.fwd)
		d.y = 0
		face = vmath.length(d) > 1e-3 and vmath.normalize(d) or p.fwd
		if vmath.dot(p.fwd, face) > 0.9 or b.carry_t > 1.2 then
			press(Cmd.GRAB) -- grab while holding = throw
			b.attack_t = 0.6
		end
		return finish()
	end

	-- carrying someone: walk to the nearest edge and throw them off
	if p.grab then
		b.carry_t = b.carry_t + dt
		local edge, out = edge_info(pos)
		move = out * 0.9
		if edge < 2.4 or b.carry_t > 1.3 then
			face = out
			if vmath.dot(p.fwd, out) > 0.8 or b.carry_t > 1.8 then
				press(Cmd.GRAB)
				b.attack_t = 0.5
			end
		end
		return finish()
	end
	b.carry_t = 0

	if b.think <= 0 or not b.target or not R.active(b.target) or b.target.held_by then
		b.target = pick_target(b, ctx.all)
		b.think = b.rng:range(0.6, 1.4)
		b.strafe = b.rng:next() < 0.5 and -1 or 1
	end
	local q = b.target
	if not q then
		return finish()
	end

	local d = R.pos(q) - pos
	d.y = 0
	local dist = vmath.length(d)
	local dir = dist > 1e-3 and d / dist or p.fwd
	local side = vmath.vector3(-dir.z, 0, dir.x) * b.strafe

	if dist > 1.35 then
		move = dir + side * 0.25
	else
		move = side * 0.35
		face = dir
	end

	-- never walk off the roof on purpose
	local edge, out = edge_info(pos)
	if edge < 1.6 then
		local push = vmath.dot(move, out)
		if push > 0 then
			move = move - out * (push + 0.6)
		end
	end

	-- a dropkick now and then from mid range: jump, then punch at the top of the arc
	if b.kick_t then
		b.kick_t = b.kick_t - dt
		face = dir
		if b.kick_t <= 0 then
			b.kick_t = nil
			press(Cmd.PUNCH)
		end
	elseif dist > 2.0 and dist < 3.0 and b.attack_t <= 0 and b.rng:next() < 0.02 * b.skill then
		press(Cmd.JUMP)
		b.kick_t = 0.16
		b.attack_t = 1.2
	end

	if dist < 1.7 and b.attack_t <= 0 then
		local reeling = q.state == "ko" or q.daze > 0.55
		if reeling and b.rng:next() < 0.55 then
			press(Cmd.GRAB)
		else
			press(Cmd.PUNCH)
		end
		-- slower reactions for lower skill
		b.attack_t = b.rng:range(0.3, 0.75) * (1.6 - b.skill)
	end

	-- hop over clutter when stuck
	local v = bullet3d.rigid_body.get_linear_velocity(p.body.torso)
	if b.jump_t <= 0 and dist > 2 and vmath.length(vmath.vector3(v.x, 0, v.z)) < 0.4 then
		press(Cmd.JUMP)
		b.jump_t = b.rng:range(2, 4)
	end
	return finish()
end

return M
