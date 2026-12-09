# Ragdoll Rumble

3D ragdoll brawler prototype for HTML5. Defold 1.14 + Bullet 3D physics.

Design docs: [`docs/GDD.md`](docs/GDD.md).

## Run

Double-click **`play.cmd`**, or:

```powershell
powershell -File tools\play.ps1
# open http://127.0.0.1:8080/
```

Do **not** open `bundle/web/.../index.html` directly. Browsers block the
wasm/archive load from `file://`; the page stays black. It must be served over
HTTP.

## Controls

- `WASD` / arrows — move; the puppet turns towards the input direction
- `Space` — jump
- `E` — grab the dummy / press again to throw it
- `R` — reset the puppet and the dummy
- Click the canvas once to give the page input focus.

## Movement

- The torso is a dynamic body with **per-body gravity disabled**. It is driven
  by `set_linear_velocity`, not teleported, so the joints do not snap.
- Torso rotation is locked (`angular factor = 0`). Turning is a slow yaw applied
  to the transform (`TURN_RATE = 3 rad/s`); a physical yaw torque tore the arms
  off their joints.
- **Legs step.** Each hip gets a torque PD that traces a walk cycle
  (`WALK_AMP = 0.4 rad`), left and right half a cycle apart, the swing axis
  perpendicular to the movement direction.
- **The torso rides on the legs.** Its target height is computed from the
  measured leg tilt: `ROOT_Y - LEG_LEN * (1 - cos(tilt))`. Spreading the legs
  lowers the body, so the walk has a natural bob and the feet stay on the floor.
- Cadence is derived from the stride length, not guessed:
  `WALK_RATE = pi * MOVE_SPEED / (2 * LEG_LEN * sin(WALK_AMP))`.
- Arms counter-swing the legs; the right arm holds the grab pose while carrying.
- Fixed physics/update step at 60 Hz.
- Camera follows the torso with exponential smoothing (`FOLLOW = 12`).
- Jump: vertical velocity on the root, gravity in the controller; the legs tuck
  while airborne.

## Grab and throw

- `E` looks for the dummy within `GRAB_RANGE = 1.1 m` of the right hand.
- The grab is a real `point_to_point` constraint between the hand and the nearest
  point on the dummy's box (the local point is clamped to the box extents), not a
  magnet.
- Second `E` destroys the constraint and applies `THROW_SPEED = 9 m/s` along the
  body's facing plus `THROW_UP = 4 m/s`, scaled by the dummy's mass.
- The dummy is two bodies (2 kg body + 0.8 kg head) welded with a cone-twist
  joint; it stands on the floor, can be pushed over and can be thrown.

## Current state

- Six-part puppet: torso, head, two arms, two legs.
- Cone-twist joints: neck, shoulders, hips (`collide_connected = false`).
- Hip PD walk cycle at 2.6 m/s with a leg-driven body bob.
- Turning, jumping, grabbing and throwing a dummy.
- HTML5 build: 3.59 MB. Headless smoke: 0 Lua/JS errors.

## Known limitations

- Root gravity is disabled and torso rotation is locked — lab cheats. The body
  height is servo-driven; it is not held up by real contact forces.
- Legs are single-segment (no knee), so the step is a pendulum swing.
- Limbs can look detached for a moment under violent torque; arm/hip torques are
  capped low (14–45 N·m) and `clear_forces` runs before every `apply_torque`.
  Without `clear_forces` the torque accumulates and limbs fly off.
- Only one dummy exists; grabbing other players is not implemented.
- The dummy tips over easily when the player walks into it.

## Structure

- `main/main.collection` — floor, six puppet parts, dummy, controller, camera.
- `main/torso.go`, `head.go`, `arm.go`, `leg.go` — part prototypes.
- `main/dummy_body.go`, `main/dummy_head.go` — grab target.
- `main/puppet.go`, `main/puppet.script` — joints, movement, grab and throw.
- `main/ground.go` — static collision box (explicit half extents).
- `main/camera.go`, `main/camera.script` — perspective camera, smoothed follow.
- `assets/textures/*.png`, `assets/materials/prop.material` — 1x1 tints.
- `docs/` — GDD and feature notes.

## Notes

- Defold 1.14 uses `bullet3d.*` for 3D physics. `physics.*` is Box2D / 2D.
- `[physics] type = 3D` in `game.project` is required. Without it the engine
  silently runs Box2D and Z-axis forces do nothing.
- 3D collision shapes are scaled by the game object scale, but uniformly by the
  **smallest** scale component. Keep the collision GO at scale 1 and set shape
  half extents explicitly; scale only the visual GO.
- Collision masks are **repeated fields**, not comma lists:
  `mask: "ground"` then another `mask: "prop"`. `mask: "ground,prop"` is hashed
  as one group name and silently collides with nothing.
- `bullet3d.world.set_gravity` applies to every body; per-body gravity is set on
  the torso only.

## Next

1. Two-player local input and player-vs-player grabbing.
2. Rooftop arena with a fall-out KO and round flow.
3. Remove the height servo and let the legs carry the weight.
