## Music — constants and the kill-switch for the menu music (see MusicPlayer).
##
## Tests: `enabled` is the kill-switch (tests/test_base.gd turns it off); while off no music
## player is created. tests/music_test.gd turns it on and restores it.

class_name Music
extends RefCounted

const TRACK: String = "res://assets/audio/music/the_ridge_at_noon.mp3"
const BUS: StringName = &"Music"
const FADE_SECONDS: float = 1.0

static var enabled: bool = true  ## Kill-switch; tests/test_base.gd sets it false
