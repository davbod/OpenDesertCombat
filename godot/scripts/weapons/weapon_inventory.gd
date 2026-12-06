## WeaponInventory — a soldier's weapons, ammo, cooldowns and reloads.
## Driven from the owner's _physics_process through tick(). Firing emits `fired`; the owner
## turns that into the actual shot, so ammo and rate live here and the shot effect elsewhere.
## Running dry never reloads on its own: the player asks with request_reload().

class_name WeaponInventory
extends Node

signal fired(slot: int)
signal dry_fired(slot: int)
signal ammo_changed(slot: int)
signal reload_started(slot: int, time: float)
signal reload_finished(slot: int)
signal reload_cancelled(slot: int)
signal weapon_switched(slot: int)
signal fire_mode_changed(slot: int)
signal resupplied()

var states: Array[WeaponState] = []
var active_slot: int = 0  ## 0 = rifle (key 1), 1 = launcher (key 2)

## Bots hold the trigger through a burst and expect the next one: with this on, a held trigger
## counts as a new press once a burst is over. Humans must release and press again.
var held_trigger_repeats: bool = false

var _trigger_prev: bool = false
var _dry_latched: bool = false  ## This press has already dry-fired


## Full refill of the given weapons, active slot 0, any reload cancelled.
func setup(loadout: Array[WeaponDef]) -> void:
	cancel_reload()
	states.clear()
	for def in loadout:
		states.append(WeaponState.new(def))
	active_slot = 0
	for i in range(states.size()):
		ammo_changed.emit(i)
	weapon_switched.emit(active_slot)


func current() -> WeaponState:
	if active_slot >= 0 and active_slot < states.size():
		return states[active_slot]
	return null


## Call once per physics tick. `trigger` is the fire button being held.
func tick(delta: float, trigger: bool) -> void:
	# A shot adds its interval to a counter that runs down; idle time carries over by at most
	# one tick, so a long pause never stores a burst.
	for s in states:
		s.cooldown_left = maxf(s.cooldown_left - delta, -delta)

	var state := current()
	if state == null:
		_trigger_prev = trigger
		return

	if state.is_reloading():
		state.reload_left -= delta
		if state.reload_left <= 0.0:
			state.finish_reload()
			reload_finished.emit(active_slot)
			ammo_changed.emit(active_slot)
		_trigger_prev = trigger
		return

	var pressed := trigger and not _trigger_prev
	var mode := state.fire_mode()
	if state.is_bursting():
		# A started burst runs to its end whatever the trigger does
		if state.in_mag > 0 and state.cooldown_left <= 0.0:
			_fire_round(state, state.def.burst_interval if state.burst_left > 1 else state.def.burst_end_interval())
			state.burst_left -= 1
		if state.in_mag <= 0:
			state.burst_left = 0
	elif state.in_mag > 0:
		var wants_shot := pressed
		if mode == WeaponDef.FireMode.AUTO:
			wants_shot = trigger
		elif mode == WeaponDef.FireMode.BURST and held_trigger_repeats:
			wants_shot = trigger
		if wants_shot and state.cooldown_left <= 0.0:
			if mode == WeaponDef.FireMode.BURST:
				var rounds := mini(maxi(state.def.burst_count, 1), state.in_mag)
				_fire_round(state, state.def.burst_interval if rounds > 1 else state.def.burst_end_interval())
				state.burst_left = rounds - 1
			else:
				_fire_round(state, state.def.fire_interval)
	elif trigger and not _dry_latched:
		_dry_latched = true  # Once per press, however long the trigger is held
		dry_fired.emit(active_slot)
	if not trigger:
		_dry_latched = false
	_trigger_prev = trigger


func _fire_round(state: WeaponState, interval: float) -> void:
	state.in_mag -= 1
	state.cooldown_left += interval
	ammo_changed.emit(active_slot)
	fired.emit(active_slot)


## Steps the active weapon to its next fire mode. False (nothing changes) when it has only one
## mode, a burst is under way or the slot is empty.
func cycle_fire_mode() -> bool:
	var state := current()
	if state == null or not state.has_mode_choice() or state.is_bursting():
		return false
	state.mode_index = (state.mode_index + 1) % state.def.fire_modes.size()
	fire_mode_changed.emit(active_slot)
	return true


## True if the soldier carries a weapon in `slot`.
func has_slot(slot: int) -> bool:
	return slot >= 0 and slot < states.size()


## "" on success, else "full" | "no_ammo" | "busy".
func request_reload() -> String:
	var state := current()
	if state == null:
		return "no_ammo"
	var why := state.can_reload()
	if why != "":
		return why
	state.burst_left = 0  # A reload cancels a burst in progress
	state.reload_total = state.def.reload_time_tactical if state.in_mag > 0 else state.def.reload_time_empty
	state.reload_left = state.reload_total
	reload_started.emit(active_slot, state.reload_total)
	return ""


## Ends a burst in progress (the soldier boarded a vehicle or the round ended). Loses no rounds.
func cancel_burst() -> void:
	for state in states:
		state.burst_left = 0


## Stops any reload and any burst in progress (switching, dying, resupply). Loses no rounds.
func cancel_reload() -> void:
	for i in range(states.size()):
		var state := states[i]
		state.burst_left = 0
		if state.is_reloading():
			state.reload_left = 0.0
			state.reload_total = 0.0
			reload_cancelled.emit(i)


## Returns false (and changes nothing) for the active or an unknown slot.
func switch_to(slot: int) -> bool:
	if slot < 0 or slot >= states.size() or slot == active_slot:
		return false
	cancel_reload()
	active_slot = slot
	weapon_switched.emit(slot)
	return true


## total_rounds / loadout_total of a slot; -1 = the active one.
func ammo_fraction(slot: int = -1) -> float:
	var index := active_slot if slot < 0 else slot
	if index < 0 or index >= states.size():
		return 0.0
	var state := states[index]
	var total := state.loadout_total()
	return float(state.total_rounds()) / float(total) if total > 0 else 0.0


func is_low_ammo() -> bool:
	var state := current()
	return state != null and ammo_fraction() < state.def.low_ammo_fraction


## Refills both weapons to the full loadout, cancels reloads and returns the rounds given.
func resupply_to_loadout() -> int:
	cancel_reload()
	var given := 0
	for i in range(states.size()):
		var state := states[i]
		var before := state.total_rounds()
		state.refill()
		given += state.total_rounds() - before
		ammo_changed.emit(i)
	resupplied.emit()
	return given
