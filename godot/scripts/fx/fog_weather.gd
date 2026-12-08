## FogWeather — coastal fog that comes and goes, the way it rolls in off a cold ocean onto a
## desert coast. Pure logic (no nodes), seeded, stepped with advance(), so a test can run an
## hour of weather in a moment; FogBanks draws it.
##
## A weather `level` (0 clear … 1 thick) eases toward a target that is re-rolled every 4 to 10
## minutes; about half the rolls are clear spells. The level sets how many banks may exist
## (up to MAX_BANKS). Banks form 150 to 600 m upwind (west, −X) of the battlefield and no wider
## of it than its flags (`spread`), so they drift across it with WIND: fade in over FADE_IN, hold
## for 3 to 6 minutes, fade out over FADE_OUT and are gone. A match's first roll is always fog,
## and its first bank forms with its leading edge FIRST_BANK_LEAD upwind of the centre, so the
## fog arrives within the first couple of minutes; after that the weather wanders.
class_name FogWeather
extends RefCounted

const MAX_BANKS: int = 5
const WIND := Vector3(2.5, 0.0, 0.4)  ## m/s: off the sea, west to east
const FADE_IN: float = 60.0
const FADE_OUT: float = 90.0
const HOLD_MIN: float = 180.0
const HOLD_MAX: float = 360.0
const SPAWN_GAP: float = 45.0  ## s between new banks while below the level's count
const LEVEL_RATE: float = 1.0 / 240.0  ## Level change per second toward the target
const TARGET_MIN_TIME: float = 240.0
const TARGET_MAX_TIME: float = 600.0
const CLEAR_CHANCE: float = 0.45  ## Share of target rolls that are a clear spell
const UPWIND_MIN: float = 150.0  ## Banks form this far upwind of the centre …
const UPWIND_MAX: float = 600.0  ## … to this far (a bank drifts ≈ 800 to 1300 m in its life)
const FIRST_BANK_LEAD: float = 100.0  ## The first bank's leading edge, upwind of the centre
const SIZE_MIN := Vector3(350.0, 30.0, 300.0)
const SIZE_MAX := Vector3(800.0, 70.0, 700.0)
const DENSITY_MIN: float = 0.6
const DENSITY_MAX: float = 1.0
const SIGHT_SAMPLE: float = 10.0  ## m between fog samples along a line of sight


## One bank: where it is, how big (full size of the ellipsoid), how thick at full strength, and
## its life so far.
class Bank:
	var position: Vector3
	var size: Vector3
	var density: float  ## 0..1 at full strength
	var age: float = 0.0
	var hold: float
	var id: int

	## 0..1: fading in, full, fading out.
	func strength() -> float:
		if age < FADE_IN:
			return age / FADE_IN
		var out_start := FADE_IN + hold
		if age > out_start:
			return clampf(1.0 - (age - out_start) / FADE_OUT, 0.0, 1.0)
		return 1.0

	func finished() -> bool:
		return age >= FADE_IN + hold + FADE_OUT

	## 0..1: how deep `point` sits inside the bank (1 at the centre, 0 at the rim and outside).
	func depth_at(point: Vector3) -> float:
		var half := size * 0.5
		var d := Vector3((point.x - position.x) / half.x, (point.y - position.y) / half.y,
				(point.z - position.z) / half.z)
		return clampf(1.0 - d.length(), 0.0, 1.0)


var level: float = 0.0
var target: float = 0.0
var banks: Array[Bank] = []
var centre: Vector3 = Vector3.ZERO  ## The battlefield's middle; banks form upwind of it
var spread: float = 500.0  ## How far either side of the wind line banks form (FogBanks: the flags' reach + 300 m)
var ground_y: float = 0.0
var banks_made: int = 0
var _rng := RandomNumberGenerator.new()
var _target_timer: float = 0.0
var _spawn_timer: float = 0.0


func _init(seed_value: int = 0, start_level: float = -1.0) -> void:
	if seed_value == 0:
		_rng.randomize()
	else:
		_rng.seed = seed_value
	_roll_target(true)
	level = start_level if start_level >= 0.0 else target
	_spawn_timer = 0.0


## The number of banks the current level allows.
func wanted_banks() -> int:
	return clampi(roundi(level * MAX_BANKS), 0, MAX_BANKS)


## Steps the weather `dt` seconds (any size: long steps are cut into ≤ 5 s pieces).
func advance(dt: float) -> void:
	while dt > 0.0:
		var step := minf(dt, 5.0)
		_step(step)
		dt -= step


## 0..1: how thick the fog is at `point` (the deepest bank it is in, times that bank's strength).
func fog_at(point: Vector3) -> float:
	var best := 0.0
	for b: Bank in banks:
		best = maxf(best, b.depth_at(point) * b.strength() * b.density)
	return best


## Metres of full-strength fog along the line from `a` to `b`: fog_at() summed over samples at
## most SIGHT_SAMPLE apart. Only the stretch of line inside some bank is sampled (each bank's
## ellipsoid is clipped against the line exactly), and only the banks the line crosses are asked,
## so a sight line through clear air costs a few multiplications. Stops adding once past
## `stop_at` (a sight check only needs to know that).
func fog_along(a: Vector3, b: Vector3, stop_at: float = INF) -> float:
	var length := a.distance_to(b)
	if length < 0.01 or banks.is_empty():
		return 0.0
	var d := b - a
	var crossed: Array[Bank] = []
	var lo := 1.0
	var hi := 0.0
	for bank: Bank in banks:
		# The line a + t·d (t in 0..1) against the ellipsoid, in the bank's unit-sphere space
		var half := bank.size * 0.5
		var o := (a - bank.position) / half
		var dd := d / half
		var qa := dd.dot(dd)
		var qb := 2.0 * o.dot(dd)
		var qc := o.dot(o) - 1.0
		var disc := qb * qb - 4.0 * qa * qc
		if disc <= 0.0:
			continue
		var root := sqrt(disc)
		var t0 := maxf((-qb - root) / (2.0 * qa), 0.0)
		var t1 := minf((-qb + root) / (2.0 * qa), 1.0)
		if t1 <= t0:
			continue
		crossed.append(bank)
		lo = minf(lo, t0)
		hi = maxf(hi, t1)
	if crossed.is_empty():
		return 0.0
	var steps := maxi(1, ceili(length / SIGHT_SAMPLE))
	var step_len := length / steps
	# The same sample points as a walk of the whole line; the ones outside every bank add nothing
	var first := maxi(floori(lo * steps - 0.5), 0)
	var last := mini(ceili(hi * steps - 0.5), steps - 1)
	var total := 0.0
	for i in range(first, last + 1):
		var p := a.lerp(b, (i + 0.5) / steps)
		var best := 0.0
		for bank: Bank in crossed:
			best = maxf(best, bank.depth_at(p) * bank.strength() * bank.density)
		total += best * step_len
		if total > stop_at:
			break
	return total


func _step(dt: float) -> void:
	_target_timer -= dt
	if _target_timer <= 0.0:
		_roll_target()
	level = move_toward(level, target, LEVEL_RATE * dt)
	for b: Bank in banks:
		b.age += dt
		b.position += WIND * dt
	banks = banks.filter(func(b: Bank) -> bool: return not b.finished())
	_spawn_timer -= dt
	var live := banks.filter(func(b: Bank) -> bool: return b.age < FADE_IN + b.hold).size()
	if _spawn_timer <= 0.0 and live < wanted_banks() and banks.size() < MAX_BANKS:
		_spawn()
		_spawn_timer = SPAWN_GAP


func _roll_target(foggy: bool = false) -> void:
	if not foggy and _rng.randf() < CLEAR_CHANCE:
		target = _rng.randf_range(0.0, 0.15)
	else:
		target = _rng.randf_range(0.35, 1.0)
	_target_timer = _rng.randf_range(TARGET_MIN_TIME, TARGET_MAX_TIME)


func _spawn() -> void:
	var b := Bank.new()
	var wind_dir := Vector3(WIND.x, 0, WIND.z).normalized()
	var side := Vector3(-wind_dir.z, 0, wind_dir.x)
	b.size = Vector3(_rng.randf_range(SIZE_MIN.x, SIZE_MAX.x), _rng.randf_range(SIZE_MIN.y, SIZE_MAX.y),
			_rng.randf_range(SIZE_MIN.z, SIZE_MAX.z))
	if banks_made == 0:
		b.position = centre - wind_dir * (b.size.x * 0.5 + FIRST_BANK_LEAD)
	else:
		b.position = centre - wind_dir * _rng.randf_range(UPWIND_MIN, UPWIND_MAX) \
				+ side * _rng.randf_range(-spread, spread)
	b.position.y = ground_y + b.size.y * 0.2  # Hugs the ground: most of it is low
	b.density = _rng.randf_range(DENSITY_MIN, DENSITY_MAX)
	b.hold = _rng.randf_range(HOLD_MIN, HOLD_MAX)
	b.id = banks_made
	banks_made += 1
	banks.append(b)
