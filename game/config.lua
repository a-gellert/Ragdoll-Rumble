-- Tuning in one place. Units: metres, seconds, radians, kilograms.
return {
	-- body and locomotion (see docs/features/ragdoll-locomotion)
	ROOT_Y = 1.7,          -- torso centre above the feet with straight legs
	LEG_LEN = 1.2,         -- thigh 0.6 + shin 0.6
	THIGH_LEN = 0.6,
	SHIN_LEN = 0.6,
	MOVE_SPEED = 2.8,
	TURN_RATE = 7,
	GRAVITY = 20,
	JUMP_SPEED = 6.5,
	HEIGHT_K = 14,
	HEIGHT_MAX = 5,
	RAY_LEN = 3.0,         -- ground probe from the torso centre while standing
	RAY_LIMP = 2.2,        -- a limp torso must be this close to the floor to start getting up
	RAY_GETUP = 2.6,       -- getting up aborts (falls again) when the floor is further than this
	VOID_TIME = 0.3,       -- no ground for this long: the puppet goes limp and falls
	OUT_Y = -5,            -- below this the puppet has left the roof
	WALK_AMP = 0.42,
	HIP_KP = 300, HIP_KD = 25, HIP_MAX = 45,
	-- knees: the shin is driven to (thigh pitch - bend); bend peaks while the leg swings forward
	KNEE_AMP = 0.75,
	KNEE_KP = 110, KNEE_KD = 9, KNEE_MAX = 24,
	KNEE_AIR = 0.9,        -- tuck while airborne
	ARM_AMP = 0.3,
	ARM_KP = 18, ARM_KD = 4, ARM_MAX = 10,
	GAIT_BLEND = 8,

	-- punch: windup -> strike -> recover; alternating arms
	PUNCH_WINDUP = 0.06,
	PUNCH_STRIKE = 0.13,
	PUNCH_RECOVER = 0.15,
	PUNCH_CD = 0.34,
	PUNCH_POSE = 1.55,
	PUNCH_KP = 220, PUNCH_KD = 10, PUNCH_MAX = 90,
	PUNCH_IMPULSE = 5.5,   -- m/s given to the fist at strike start
	PUNCH_LUNGE = 1.6,     -- m/s forward step on a punch
	PUNCH_AIM_RANGE = 2.8,
	PUNCH_AIM_COS = 0.3,   -- ~72 degrees either side
	HIT_TORSO = 0.2,       -- fist-to-box distance that counts as a hit
	HIT_HEAD = 0.42,       -- fist-to-head-centre distance

	-- dropkick: punch while airborne
	KICK_BOOST = 5.5,      -- m/s forward burst
	KICK_POSE = 1.25,      -- both hips swing forward
	KICK_POWER = 1.8,      -- multiplier on knock and daze
	KICK_FALL = 0.8,       -- the kicker lands on their back

	-- damage model: daze fills up, at 1 the puppet is knocked out
	KNOCK_BODY = 3.4,
	KNOCK_HEAD = 4.4,
	KNOCK_DAMP = 5,
	DAZE_BODY = 0.24,
	DAZE_HEAD = 0.36,
	DAZE_DECAY = 0.12,
	KO_TIME = 2.4,
	KO_PUSH = 6,
	KO_LIFT = 3.5,
	GETUP_TIME = 0.9,
	GETUP_ROT = 9,

	-- grab and throw (see docs/features/grab-and-throw)
	GRAB_RANGE = 0.85,
	GRAB_POSE = 1.1,
	GRAB_KP = 30, GRAB_KD = 6, GRAB_MAX = 20,
	GRAB_CD = 0.3,         -- after a grab attempt
	THROW_CD = 0.25,       -- no punch right after a throw
	ESCAPE_KO = 0.3,       -- limp time after wriggling free or being let go
	GRAB_BREAK = 1.7,      -- the joint snaps when hand and grip drift this far apart
	HOLD_TIME = 1.4,       -- a held puppet wriggles free after this
	THROW_SPEED = 9.5,
	THROW_UP = 5.5,
	THROW_KO = 1.4,
	CRATE_THROW = 10,
	CRATE_UP = 4,

	-- online: Poki Netlib game id. Any UUID works for development; on Poki use the game's own id.
	NET_GAME_ID = "9dcf613e-9cd8-4dbb-b7c8-1db83b772f9e",

	-- match
	WINS_TO_MATCH = 3,
	ROUND_INTRO = 2.6,
	ROUND_END = 2.6,
	SUDDEN_DEATH = 60,     -- after this many seconds hits push 1.6x harder
	SUDDEN_POWER = 1.6,

	COLORS = {
		{ 0.93, 0.27, 0.24 },
		{ 0.24, 0.50, 0.98 },
		{ 0.33, 0.80, 0.33 },
		{ 0.99, 0.76, 0.18 },
	},
}
