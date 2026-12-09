-- One ragdoll puppet: eight rigid bodies (torso, head, two arms, two thighs,
-- two shins), seven cone-twist joints (neck, shoulders, hips, knees) and a controller.
--
-- States
--   stand  controlled: torso velocity-driven, rotation locked, hips and knees trace a walk cycle
--   ko     limp: real gravity on the torso, no motors (after a knockout, throw or fall)
--   held   limp while another puppet holds it; wriggles free after HOLD_TIME
--   getup  torso is steered upright and lifted back to standing height
--   out    fell off the roof
--   off    parked, not in this match
--
-- Events (ctx.events) let game.script add sound, fx and camera shake without
-- the controller knowing about any of them.
local C = require "game.config"
local arena = require "game.arena"
local Cmd = require "game.command"

local M = {}

local co = bullet3d.collision_object
local rb = bullet3d.rigid_body
local cons = bullet3d.constraint

local PARTS = { "torso", "head", "arm_l", "arm_r", "thigh_l", "thigh_r", "shin_l", "shin_r" }
local LIMBS = { "arm_l", "arm_r", "thigh_l", "thigh_r", "shin_l", "shin_r" }
local LEGS = {
	{ thigh = "thigh_l", shin = "shin_l" },
	{ thigh = "thigh_r", shin = "shin_r" },
}
M.PARTS = PARTS

local LAYOUT = {}
for _, p in ipairs(arena.parts) do
	LAYOUT[p.name] = {
		pos = vmath.vector3(p.x, p.y, p.z),
		half = vmath.vector3(p.hx, p.hy, p.hz),
	}
end
M.LAYOUT = LAYOUT

local ZERO = vmath.vector3(0, 0, 0)
local UP = vmath.vector3(0, 1, 0)
local ONE = vmath.vector3(1, 1, 1)
local HAND = vmath.vector3(0, -0.42, 0)
local WALK_RATE = math.pi * C.MOVE_SPEED / (2 * C.LEG_LEN * math.sin(C.WALK_AMP))

local function clamp(v, lo, hi)
	return math.max(lo, math.min(hi, v))
end

local function quat_inv(q)
	return vmath.quat(-q.x, -q.y, -q.z, q.w)
end

local function flat_dir(v, fallback)
	local l = math.sqrt(v.x * v.x + v.z * v.z)
	if l < 1e-4 then
		return fallback
	end
	return vmath.vector3(v.x / l, 0, v.z / l)
end

local function yaw_dir(yaw)
	return vmath.vector3(-math.sin(yaw), 0, -math.cos(yaw))
end

local function emit(ctx, kind, p, data)
	data = data or {}
	data.kind = kind
	data.who = p
	table.insert(ctx.events, data)
end

function M.pos(p, part)
	return co.get_position(p.body[part or "torso"])
end

function M.rot(p, part)
	return co.get_rotation(p.body[part or "torso"])
end

function M.hand(p, arm)
	local b = p.body[arm or "arm_r"]
	return co.get_position(b) + vmath.rotate(co.get_rotation(b), HAND)
end

function M.active(p)
	return p.state ~= "out" and p.state ~= "off"
end

-- Closest point of a part's box to `point`, and the distance to it.
local function box_query(body, half, point)
	local bp = co.get_position(body)
	local bq = co.get_rotation(body)
	local rel = vmath.rotate(quat_inv(bq), point - bp)
	local pivot = vmath.vector3(
		clamp(rel.x, -half.x, half.x),
		clamp(rel.y, -half.y, half.y),
		clamp(rel.z, -half.z, half.z))
	return vmath.length(rel - pivot), pivot
end

local function link(a, b, fa, fb, swing, twist)
	local c = cons.create_cone_twist(a, b, {
		frame_a_position = fa,
		frame_a_rotation = vmath.quat_rotation_z(math.rad(90)),
		frame_b_position = fb,
		frame_b_rotation = vmath.quat_rotation_z(math.rad(90)),
		collide_connected = false,
	})
	cons.set_cone_twist_limits(c, swing, swing, twist, 1.0, 0.5, 1.0)
	return c
end

local function set_controlled(p)
	local t = p.body.torso
	rb.set_gravity(t, ZERO)
	rb.set_angular_factor(t, ZERO)
	rb.set_angular_velocity(t, ZERO)
	rb.set_linear_damping(t, 0.0)
	rb.set_angular_damping(t, 1.0)
end

local function set_limp(p)
	local t = p.body.torso
	rb.set_gravity(t, vmath.vector3(0, -C.GRAVITY, 0))
	rb.set_angular_factor(t, ONE)
	rb.set_linear_damping(t, 0.05)
	rb.set_angular_damping(t, 0.35)
	for _, name in ipairs(PARTS) do
		rb.clear_forces(p.body[name])
	end
end

-- Pitch of a limb around `dir` (forward), plus its tilt away from straight down.
local function limb_angles(p, name, dir)
	local d = vmath.rotate(co.get_rotation(p.body[name]), vmath.vector3(0, -1, 0))
	local pitch = math.asin(clamp(vmath.dot(d, dir), -1, 1))
	local tilt = math.acos(clamp(-d.y, -1, 1))
	return pitch, tilt
end

-- PD torque that drives a limb towards `target` pitch around `axis`.
local function swing(p, name, dir, axis, target, kp, kd, max_torque)
	local b = p.body[name]
	local pitch = limb_angles(p, name, dir)
	local w = vmath.dot(rb.get_angular_velocity(b), axis)
	-- positive rotation around `axis` moves the limb backwards, so the sign flips
	local torque = clamp(kp * (pitch - target) - kd * w, -max_torque, max_torque)
	-- torques accumulate until cleared; without this the motor ramps up every step
	rb.clear_forces(b)
	rb.apply_torque(b, axis * torque)
end

local function ground_probe(p, from, len)
	local hit = bullet3d.world.cast_ray_closest(p.world, from, vmath.vector3(0, -(len or C.RAY_LEN), 0), {
		ignore = p.list,
		include_triggers = false,
		mask_bits = p.ground_bits,
	})
	return hit and hit.point.y or nil
end

function M.new(index, world, ground_bits)
	local p = {
		index = index,
		world = world,
		ground_bits = ground_bits,
		body = {},
		model = {},
		list = {},
		input = { move = vmath.vector3(), face = nil },
	}
	for _, name in ipairs(PARTS) do
		local path = "/p" .. index .. "_" .. name
		local b = bullet3d.get_rigid_body(path .. "#co")
		p.body[name] = b
		p.model[name] = msg.url(nil, path, "model")
		table.insert(p.list, b)
		co.force_activation_state(b, co.DISABLE_DEACTIVATION)
	end
	local B = p.body
	p.joints = {
		link(B.torso, B.head, vmath.vector3(0, 0.5, 0), vmath.vector3(0, -0.21, 0), 0, 0),
		link(B.torso, B.arm_l, vmath.vector3(-0.35, 0.5, 0), vmath.vector3(0.08, 0.4, 0), 1.2, 0.6),
		link(B.torso, B.arm_r, vmath.vector3(0.35, 0.5, 0), vmath.vector3(-0.08, 0.4, 0), 1.2, 0.6),
		link(B.torso, B.thigh_l, vmath.vector3(-0.18, -0.5, 0), vmath.vector3(0, 0.3, 0), 0.6, 0.2),
		link(B.torso, B.thigh_r, vmath.vector3(0.18, -0.5, 0), vmath.vector3(0, 0.3, 0), 0.6, 0.2),
		-- knees: cone limits are symmetric, the knee motor keeps the bend backwards
		link(B.thigh_l, B.shin_l, vmath.vector3(0, -0.3, 0), vmath.vector3(0, 0.3, 0), 1.5, 0.1),
		link(B.thigh_r, B.shin_r, vmath.vector3(0, -0.3, 0), vmath.vector3(0, 0.3, 0), 1.5, 0.1),
	}
	for _, name in ipairs({ "thigh_l", "thigh_r", "shin_l", "shin_r" }) do
		rb.set_angular_damping(B[name], 0.2)
		rb.set_linear_damping(B[name], 0.1)
	end
	for _, name in ipairs({ "head", "arm_l", "arm_r" }) do
		rb.set_angular_damping(B[name], 0.9)
		rb.set_linear_damping(B[name], 0.3)
	end
	M.reset(p, M.pos(p).x, M.pos(p).z, 0)
	return p
end

function M.release(p, ctx)
	local g = p.grab
	if not g then
		return
	end
	p.grab = nil
	if g.joint and cons.is_valid(g.joint) then
		cons.destroy(g.joint)
	end
	local q = g.puppet
	if q and q.held_by == p then
		q.held_by = nil
		if q.state == "held" then
			q.state = "ko"
			q.ko_t = C.ESCAPE_KO
		end
	end
end

function M.reset(p, x, z, yaw, state, y)
	M.release(p)
	if p.held_by then
		M.release(p.held_by)
	end
	local q = vmath.quat_rotation_y(yaw)
	local base = vmath.vector3(x, y or 0, z)
	for _, name in ipairs(PARTS) do
		local b = p.body[name]
		co.set_position(b, base + vmath.rotate(q, LAYOUT[name].pos))
		co.set_rotation(b, q)
		rb.set_linear_velocity(b, ZERO)
		rb.set_angular_velocity(b, ZERO)
		rb.clear_forces(b)
	end
	set_controlled(p)
	p.state = state or "stand"
	p.yaw = yaw
	p.fwd = yaw_dir(yaw)
	p.vy = 0
	p.airborne = false
	p.void_t = 0
	p.phase = 0
	p.gait = 0
	p.knock = vmath.vector3()
	p.daze = 0
	p.ko_t = 0
	p.punch = nil
	p.punch_cd = 0
	p.grab_cd = 0
	p.kick = nil
	p.next_arm = "arm_r"
	p.held_by = nil
	p.flash = 0
	p.getup_t = 0
	p.last_hitter = nil
	p.input.move = vmath.vector3()
	p.input.face = nil
end

function M.knockout(p, vel, time, ctx)
	M.release(p)
	p.state = "ko"
	p.ko_t = time
	p.punch = nil
	p.airborne = false
	p.vy = 0
	p.knock = vmath.vector3()
	p.daze = 0
	set_limp(p)
	if vel then
		for _, name in ipairs(PARTS) do
			local b = p.body[name]
			rb.set_linear_velocity(b, rb.get_linear_velocity(b) + vel)
		end
	end
	if ctx then
		emit(ctx, "ko", p, { pos = M.pos(p, "head") })
	end
end

-- Nearest opponent torso in front, for punch auto-aim and bots.
function M.nearest_enemy(p, all, range, cos_limit)
	local tp = M.pos(p)
	local best, best_d, best_dir
	for _, q in ipairs(all) do
		if q ~= p and M.active(q) then
			local d = M.pos(q) - tp
			d.y = 0
			local dist = vmath.length(d)
			if dist < range and dist > 1e-3 then
				local dir = d / dist
				if not cos_limit or vmath.dot(dir, p.fwd) > cos_limit then
					if not best_d or dist < best_d then
						best, best_d, best_dir = q, dist, dir
					end
				end
			end
		end
	end
	return best, best_d, best_dir
end

function M.jump(p, ctx)
	if p.state ~= "stand" or p.airborne then
		return
	end
	p.vy = C.JUMP_SPEED
	p.airborne = true
	emit(ctx, "jump", p, { pos = M.pos(p) })
end

function M.punch(p, ctx)
	if p.state ~= "stand" or p.punch_cd > 0 then
		return
	end
	if p.grab then
		M.throw(p, ctx)
		return
	end
	local _, _, dir = M.nearest_enemy(p, ctx.all, C.PUNCH_AIM_RANGE, C.PUNCH_AIM_COS)
	if p.airborne and not p.kick then
		-- dropkick: both feet forward, a burst of speed, and you land on your back
		p.kick = { t = 0, hit = false, dir = dir or p.fwd }
		p.punch_cd = C.PUNCH_CD
		p.knock = p.knock + p.kick.dir * C.KICK_BOOST
		p.vy = math.max(p.vy, 2.5)
		emit(ctx, "kick", p, { pos = M.pos(p) })
		return
	end
	local arm = p.next_arm
	p.next_arm = arm == "arm_r" and "arm_l" or "arm_r"
	p.punch = { arm = arm, t = 0, struck = false, hit = false, aim = dir }
	p.punch_cd = C.PUNCH_CD
	p.knock = p.knock + (dir or p.fwd) * C.PUNCH_LUNGE
	emit(ctx, "swing", p, { pos = M.pos(p) })
end

function M.grab(p, ctx)
	if p.state ~= "stand" or p.grab_cd > 0 then
		return
	end
	if p.grab then
		M.throw(p, ctx)
		return
	end
	p.grab_cd = C.GRAB_CD
	local hand = M.hand(p, "arm_r")
	local best
	for _, q in ipairs(ctx.all) do
		if q ~= p and M.active(q) and not q.held_by then
			for _, name in ipairs({ "torso", "head" }) do
				local d, pivot = box_query(q.body[name], LAYOUT[name].half, hand)
				if not best or d < best.d then
					best = { d = d, pivot = pivot, body = q.body[name], puppet = q }
				end
			end
		end
	end
	for _, b in ipairs(ctx.crates) do
		local d, pivot = box_query(b, vmath.vector3(0.3, 0.3, 0.3), hand)
		if not best or d < best.d then
			best = { d = d, pivot = pivot, body = b }
		end
	end
	if not best or best.d > C.GRAB_RANGE then
		emit(ctx, "grab_miss", p, { pos = hand })
		return
	end
	p.grab = {
		joint = cons.create_point_to_point(p.body.arm_r, best.body, {
			pivot_a = HAND,
			pivot_b = best.pivot,
			collide_connected = false,
		}),
		body = best.body,
		pivot = best.pivot,
		puppet = best.puppet,
	}
	local q = best.puppet
	if q then
		M.release(q)
		q.state = "held"
		q.held_by = p
		q.hold_t = C.HOLD_TIME
		q.punch = nil
		set_limp(q)
	end
	emit(ctx, "grab", p, { pos = hand, puppet = q })
end

function M.throw(p, ctx)
	local g = p.grab
	if not g then
		return
	end
	local q = g.puppet
	if q then
		q.held_by = nil
	end
	M.release(p)
	local dir = p.fwd
	if q then
		q.state = "ko"
		q.ko_t = C.THROW_KO
		q.last_hitter = p
		local v = dir * C.THROW_SPEED + UP * C.THROW_UP
		for _, name in ipairs(PARTS) do
			rb.set_linear_velocity(q.body[name], v)
		end
	elseif rb.is_valid(g.body) then
		local m = rb.get_mass(g.body)
		rb.apply_central_impulse(g.body, (dir * C.CRATE_THROW + UP * C.CRATE_UP) * m)
	end
	p.punch_cd = C.THROW_CD
	emit(ctx, "throw", p, { pos = M.hand(p, "arm_r"), puppet = q })
end

local function take_hit(p, q, dir, part, hand, ctx, mult)
	local head = part == "head"
	local power = (ctx.power or 1) * (mult or 1)
	q.flash = 1
	q.last_hitter = p
	local ko = false
	if q.state == "stand" or q.state == "getup" then
		q.knock = q.knock + dir * (head and C.KNOCK_HEAD or C.KNOCK_BODY) * power
		q.daze = q.daze + (head and C.DAZE_HEAD or C.DAZE_BODY) * power
		q.punch = nil
		if q.daze >= 1 then
			M.knockout(q, dir * C.KO_PUSH * power + UP * C.KO_LIFT, C.KO_TIME)
			ko = true
		end
	else
		local b = q.body[part]
		rb.apply_central_impulse(b, (dir * 5 * power + UP * 2.5) * rb.get_mass(b))
	end
	emit(ctx, "hit", p, { pos = hand, victim = q, head = head, ko = ko })
end

local function punch_contact(p, ctx)
	local pu = p.punch
	local hand = M.hand(p, pu.arm)
	for _, q in ipairs(ctx.all) do
		if q ~= p and M.active(q) then
			local hp = M.pos(q, "head")
			if vmath.length(hand - hp) < C.HIT_HEAD then
				return take_hit(p, q, flat_dir(hp - M.pos(p), p.fwd), "head", hand, ctx)
			end
			local d = box_query(q.body.torso, LAYOUT.torso.half, hand)
			if d < C.HIT_TORSO then
				return take_hit(p, q, flat_dir(M.pos(q) - M.pos(p), p.fwd), "torso", hand, ctx)
			end
		end
	end
	for _, b in ipairs(ctx.crates) do
		local d = box_query(b, vmath.vector3(0.3, 0.3, 0.3), hand)
		if d < 0.15 then
			local dir = flat_dir(co.get_position(b) - M.pos(p), p.fwd)
			rb.apply_central_impulse(b, (dir * 6 + UP * 2) * rb.get_mass(b))
			emit(ctx, "hit_prop", p, { pos = hand })
			return true
		end
	end
end

local function step_stand(p, dt, ctx)
	local torso = p.body.torso
	local tp = M.pos(p)
	local move = p.input.move
	local moving = vmath.length_sqr(move) > 0.01

	-- facing: punch aim > explicit face request > movement
	local want_dir = (p.punch and p.punch.aim) or p.input.face or (moving and move) or nil
	if want_dir then
		local want = math.atan2(-want_dir.x, -want_dir.z)
		local diff = (want - p.yaw + math.pi) % (2 * math.pi) - math.pi
		local rate = C.TURN_RATE * dt
		if math.abs(diff) > 1e-4 then
			p.yaw = p.yaw + clamp(diff, -rate, rate)
			co.set_rotation(torso, vmath.quat_rotation_y(p.yaw))
		end
	end
	local f = yaw_dir(p.yaw)
	p.fwd = f
	local axis = vmath.vector3(f.z, 0, -f.x)

	local goal = moving and 1 or 0
	p.gait = p.gait + (goal - p.gait) * math.min(1, C.GAIT_BLEND * dt)
	if moving then
		p.phase = p.phase + WALK_RATE * dt * math.min(1, vmath.length(move))
	end

	-- hips and knees; the body rests on whichever leg reaches lowest (the stance leg)
	local reach = 0
	for i, leg in ipairs(LEGS) do
		local ph = p.phase + (i == 1 and 0 or math.pi)
		local hip = C.WALK_AMP * p.gait * math.sin(ph)
		-- the knee bends while the leg swings forward (hip velocity > 0) to lift the foot
		local bend = C.KNEE_AMP * p.gait * math.max(0, math.cos(ph))
		if p.kick then
			hip, bend = C.KICK_POSE, 0
		elseif p.airborne then
			hip = (i == 1) and 0.5 or -0.1
			bend = C.KNEE_AIR * ((i == 1) and 1.2 or 0.8)
		end
		swing(p, leg.thigh, f, axis, hip, C.HIP_KP, C.HIP_KD, C.HIP_MAX)
		swing(p, leg.shin, f, axis, hip - bend, C.KNEE_KP, C.KNEE_KD, C.KNEE_MAX)
		local _, t1 = limb_angles(p, leg.thigh, f)
		local _, t2 = limb_angles(p, leg.shin, f)
		reach = math.max(reach, C.THIGH_LEN * math.cos(t1) + C.SHIN_LEN * math.cos(t2))
	end

	-- arms: punch timeline, grab pose, guard while an enemy is near, else counter-swing
	local pu = p.punch
	if pu then
		pu.t = pu.t + dt
		local strike_end = C.PUNCH_WINDUP + C.PUNCH_STRIKE
		if pu.t >= C.PUNCH_WINDUP and not pu.struck then
			pu.struck = true
			local b = p.body[pu.arm]
			rb.apply_central_impulse(b, (pu.aim or f) * C.PUNCH_IMPULSE * rb.get_mass(b))
		end
		if pu.struck and not pu.hit and pu.t <= strike_end + 0.06 then
			pu.hit = punch_contact(p, ctx) and true or false
		end
		if pu.t > strike_end + C.PUNCH_RECOVER then
			p.punch = nil
		end
	end
	local k = p.kick
	if k then
		k.t = k.t + dt
		if not k.hit and k.t > 0.08 then
			for _, leg in ipairs({ "shin_l", "shin_r" }) do
				local foot = co.get_position(p.body[leg]) + vmath.rotate(co.get_rotation(p.body[leg]), vmath.vector3(0, -0.25, 0))
				for _, q in ipairs(ctx.all) do
					if not k.hit and q ~= p and M.active(q) then
						local d = box_query(q.body.torso, LAYOUT.torso.half, foot)
						local dh = vmath.length(foot - M.pos(q, "head"))
						if d < 0.28 or dh < 0.4 then
							k.hit = true
							take_hit(p, q, flat_dir(M.pos(q) - tp, k.dir), dh < 0.4 and "head" or "torso", foot, ctx, C.KICK_POWER)
						end
					end
				end
			end
		end
	end
	for i, name in ipairs({ "arm_l", "arm_r" }) do
		if pu and pu.arm == name then
			local strike_end = C.PUNCH_WINDUP + C.PUNCH_STRIKE
			if pu.t < C.PUNCH_WINDUP then
				swing(p, name, f, axis, -0.5, 60, 6, 40)
			elseif pu.t < strike_end then
				swing(p, name, f, axis, C.PUNCH_POSE, C.PUNCH_KP, C.PUNCH_KD, C.PUNCH_MAX)
			else
				swing(p, name, f, axis, 0.5, 40, 6, 30)
			end
		elseif name == "arm_r" and p.grab then
			swing(p, name, f, axis, C.GRAB_POSE, C.GRAB_KP, C.GRAB_KD, C.GRAB_MAX)
		elseif pu or p.guard then
			swing(p, name, f, axis, 0.75, 30, 5, 18)
		else
			local ph = p.phase + (i == 1 and math.pi or 0)
			swing(p, name, f, axis, -C.ARM_AMP * p.gait * math.sin(ph), C.ARM_KP, C.ARM_KD, C.ARM_MAX)
		end
	end

	-- the torso rides on the legs: spreading the hips lowers the body
	local ground = ground_probe(p, tp)
	local target_y = ground and (ground + C.ROOT_Y - (C.LEG_LEN - reach))
	if p.airborne then
		p.vy = p.vy - C.GRAVITY * dt
		if target_y and p.vy <= 0 and tp.y <= target_y then
			p.airborne = false
			p.vy = 0
			emit(ctx, "land", p, { pos = vmath.vector3(tp.x, ground, tp.z) })
			if p.kick then
				-- the price of a dropkick: flat on your back for a moment
				p.kick = nil
				M.knockout(p, p.fwd * 1.5, C.KICK_FALL)
				return
			end
		end
	elseif not target_y then
		p.airborne = true
		p.vy = 0
	else
		p.vy = clamp((target_y - tp.y) * C.HEIGHT_K, -C.HEIGHT_MAX, C.HEIGHT_MAX)
	end
	if ground then
		p.void_t = 0
	else
		p.void_t = p.void_t + dt
		if p.void_t > C.VOID_TIME then
			M.knockout(p, nil, 99)
			emit(ctx, "fall", p, { pos = tp })
			return
		end
	end

	local speed = C.MOVE_SPEED
	if p.punch then
		speed = speed * 0.55
	end
	if p.grab and p.grab.puppet then
		speed = speed * 0.8
	end
	p.knock = p.knock * math.exp(-C.KNOCK_DAMP * dt)
	local mv = moving and move or ZERO
	rb.set_linear_velocity(torso, vmath.vector3(
		mv.x * speed + p.knock.x,
		p.vy,
		mv.z * speed + p.knock.z))
end

local function start_getup(p)
	p.state = "getup"
	p.getup_t = 0
	local t = p.body.torso
	rb.set_gravity(t, ZERO)
	-- keep facing roughly where the chest points now
	local fwd = vmath.rotate(M.rot(p), vmath.vector3(0, 0, -1))
	local up = vmath.rotate(M.rot(p), UP)
	local d = flat_dir(fwd, nil) or flat_dir(up, nil)
	if d then
		p.yaw = math.atan2(-d.x, -d.z)
	end
end

local function step_limp(p, dt, ctx)
	if p.state == "held" then
		p.hold_t = p.hold_t - dt
		if p.hold_t <= 0 and p.held_by then
			local holder = p.held_by
			M.release(holder) -- leaves p limp for ESCAPE_KO
			emit(ctx, "escape", p, { pos = M.pos(p) })
		end
		return
	end
	p.ko_t = p.ko_t - dt
	if p.ko_t > 0 then
		return
	end
	local tp = M.pos(p)
	local ground = ground_probe(p, tp, C.RAY_LIMP)
	local v = rb.get_linear_velocity(p.body.torso)
	if ground and vmath.length(v) < 3 then
		start_getup(p)
	else
		p.ko_t = 0.3
	end
end

local function step_getup(p, dt, ctx)
	p.getup_t = p.getup_t + dt
	local t = p.body.torso
	local tp = M.pos(p)
	local ground = ground_probe(p, tp, C.RAY_GETUP)
	if not ground then
		M.knockout(p, nil, 0.5)
		return
	end
	local qt = vmath.quat_rotation_y(p.yaw)
	local qe = qt * quat_inv(M.rot(p))
	if qe.w < 0 then
		qe = vmath.quat(-qe.x, -qe.y, -qe.z, -qe.w)
	end
	local angle = 2 * math.acos(clamp(qe.w, -1, 1))
	local s = math.sqrt(math.max(1 - qe.w * qe.w, 0))
	local w = ZERO
	if s > 1e-4 then
		w = vmath.vector3(qe.x / s, qe.y / s, qe.z / s) * math.min(angle * C.GETUP_ROT, 12)
	end
	rb.set_angular_velocity(t, w)
	local dy = ground + C.ROOT_Y - tp.y
	rb.set_linear_velocity(t, vmath.vector3(0, clamp(dy * 7, -4, 6), 0))

	local f = yaw_dir(p.yaw)
	local axis = vmath.vector3(f.z, 0, -f.x)
	for _, name in ipairs(LIMBS) do
		if name:sub(1, 4) == "shin" then
			swing(p, name, f, axis, 0, C.KNEE_KP, C.KNEE_KD, C.KNEE_MAX)
		else
			swing(p, name, f, axis, 0, C.HIP_KP, C.HIP_KD, C.HIP_MAX)
		end
	end

	if (angle < 0.15 and math.abs(dy) < 0.25) or p.getup_t > C.GETUP_TIME then
		co.set_rotation(t, qt)
		set_controlled(p)
		p.state = "stand"
		p.fwd = f
		p.vy = 0
		p.airborne = false
		p.void_t = 0
		p.knock = vmath.vector3()
		emit(ctx, "getup", p, { pos = tp })
	end
end

function M.step(p, dt, ctx)
	if p.state == "off" or p.state == "out" then
		return
	end
	local tp = M.pos(p)
	if tp.y < C.OUT_Y then
		M.release(p)
		if p.held_by then
			M.release(p.held_by)
		end
		p.state = "out"
		emit(ctx, "out", p, { pos = tp })
		return
	end

	p.daze = math.max(0, p.daze - C.DAZE_DECAY * dt)
	p.flash = math.max(0, p.flash - dt * 5)
	p.punch_cd = math.max(0, p.punch_cd - dt)
	p.grab_cd = math.max(0, p.grab_cd - dt)

	if p.grab then
		local g = p.grab
		local ok = p.state == "stand" and rb.is_valid(g.body)
		if ok then
			local grip = co.get_position(g.body) + vmath.rotate(co.get_rotation(g.body), g.pivot)
			ok = vmath.length(grip - M.hand(p, "arm_r")) < C.GRAB_BREAK
		end
		if ok and g.puppet then
			ok = g.puppet.state == "held" and g.puppet.held_by == p
		end
		if not ok then
			M.release(p)
		end
	end

	if p.state == "stand" then
		step_stand(p, dt, ctx)
	elseif p.state == "getup" then
		step_getup(p, dt, ctx)
	else
		step_limp(p, dt, ctx)
	end
end

-- ------------------------------------------------------------------ commands
-- The single entry point for intent (game/command.lua). Keyboard, bots and
-- remote peers all end up here, so a puppet behaves the same whoever drives it.
-- `locked` (intro, round end) keeps the puppet standing still and ignores buttons.
function M.apply_command(p, cmd, ctx, locked)
	if locked then
		p.input.move = vmath.vector3()
		p.input.face = nil
		return
	end
	p.input.move = vmath.vector3(cmd.mx, 0, cmd.mz)
	p.input.face = cmd.face and yaw_dir(cmd.face) or nil
	if cmd.buttons ~= 0 then
		if Cmd.has(cmd, Cmd.JUMP) then
			M.jump(p, ctx)
		end
		if Cmd.has(cmd, Cmd.PUNCH) then
			M.punch(p, ctx)
		end
		if Cmd.has(cmd, Cmd.GRAB) then
			M.grab(p, ctx)
		end
	end
end

-- Yaw for a facing direction, in the convention of yaw_dir().
function M.face_yaw(dir)
	return math.atan2(-dir.x, -dir.z)
end

-- ------------------------------------------------------------------ snapshots
-- Plain-number state for the net snapshot (game/net/proto.lua): no vmath
-- objects, so it can be encoded and interpolated by pure Lua.
function M.capture(p)
	local s = { state = p.state, daze = p.daze, flash = p.flash, bodies = {} }
	for k, name in ipairs(PARTS) do
		local b = p.body[name]
		local pos, rot = co.get_position(b), co.get_rotation(b)
		s.bodies[k] = { pos.x, pos.y, pos.z, rot.x, rot.y, rot.z, rot.w }
	end
	return s
end

-- Client side: pose the puppet as the host saw it. The bodies keep simulating
-- between snapshots, so velocities are zeroed and the torso floats; the next
-- snapshot corrects any drift. (A client never calls M.step.)
function M.apply_snapshot(p, s)
	p.state = s.state
	p.daze = s.daze
	p.flash = math.max(p.flash, s.flash)
	if #s.bodies ~= #PARTS then
		return
	end
	for k, name in ipairs(PARTS) do
		local b, v = p.body[name], s.bodies[k]
		co.set_position(b, vmath.vector3(v[1], v[2], v[3]))
		co.set_rotation(b, vmath.quat(v[4], v[5], v[6], v[7]))
		rb.set_linear_velocity(b, ZERO)
		rb.set_angular_velocity(b, ZERO)
	end
end

return M
