## Pure deterministic spring / friction physics (Wave C, Phase 5).
## Layer 2 (core): imports std/math only; explicit dt, no wall-clock, no OS/GPU.

import std/math

type
  Spring* = object
    value*: float32
    velocity*: float32
    target*: float32
    stiffness*: float32
    damping*: float32
    mass*: float32

proc initSpring*(start: float32; stiffness = 120.0'f32;
                 damping = 14.0'f32; mass = 1.0'f32): Spring =
  Spring(value: start, velocity: 0.0'f32, target: start,
         stiffness: stiffness, damping: damping,
         mass: max(0.01'f32, mass))

proc springTo*(s: var Spring; target: float32) =
  s.target = target

proc stepSpring*(s: var Spring; dt: float32): bool =
  ## Semi-implicit Euler step; returns true while still moving.
  let dtC = clamp(dt, 0.0'f32, 0.05'f32)
  let m = max(0.01'f32, s.mass)
  let accel = (-s.stiffness * (s.value - s.target) - s.damping * s.velocity) / m
  s.velocity += accel * dtC
  s.value += s.velocity * dtC
  if abs(s.value - s.target) < 0.001'f32 and abs(s.velocity) < 0.01'f32:
    s.value = s.target
    s.velocity = 0.0'f32
    return false
  true

proc decayFriction*(value: float32; velocity: var float32;
                    friction: float32; dt: float32): float32 =
  ## Exponential friction decay; returns the new position.
  let dtC = clamp(dt, 0.0'f32, 0.05'f32)
  let f = max(0.0'f32, friction)
  velocity *= exp(-f * dtC)
  let newValue = value + velocity * dtC
  if abs(velocity) < 0.01'f32:
    velocity = 0.0'f32
  newValue

proc ballisticPosition*(start: float32; velocity: float32;
                        friction: float32; t: float32): float32 =
  ## Closed-form ballistic position under exponential friction.
  let f = max(0.0'f32, friction)
  if f <= 0.0001'f32:
    start + velocity * t
  else:
    start + velocity * (1.0'f32 - exp(-f * t)) / f
