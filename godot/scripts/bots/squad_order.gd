## What a squad tells one member to do this tick. BotBrain reads it through current_order().
class_name SquadOrder
extends RefCounted

enum Kind { FREE, MOVE, HOLD, OVERWATCH, BOUND }

## FREE = old individual behaviour. MOVE = go to move_to (formation slot or leader's lead point).
## HOLD = stand, face `face`. OVERWATCH = stand, face, shoot what is seen, else area-fire at fire_at.
## BOUND = run to move_to (sprint), then hold facing `face` until the order changes.
var kind: Kind = Kind.FREE
var move_to: Vector3 = Vector3.ZERO
var sprint: bool = false
var face: Vector3 = Vector3.ZERO
var fire_at: Vector3 = Vector3.ZERO
var has_fire_at: bool = false
var to_cover: bool = false  ## BOUND: move_to is a covered spot
