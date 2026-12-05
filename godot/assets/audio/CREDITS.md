# Audio credits and provenance

Every sound in this folder is an **AI-generated draft. The model and the licence are to be
confirmed by the owner.** No licence is claimed for any of these files until that is done;
treat them as placeholders that may need replacing.

The drafts were generated from short text prompts (three takes per sound). They were then
processed by `tools/process_audio.py` (mono mixdown, trim, fades, loop crossfade,
normalisation) and nothing else was changed. Re-running the script from the same drafts
gives identical files.

| Group (folder) | Files | Source | Status |
|---|---|---|---|
| `weapons/` | `m16a2_fire`, `akm_fire`, `rpg7_launch`, `smaw_launch`, `dry_fire`, `reload`, `switch` | AI-generated drafts | AI-generated draft, model and licence to be confirmed by the owner |
| `explosions/` | `heavy`, `rocket` | AI-generated drafts | AI-generated draft, model and licence to be confirmed by the owner |
| `vehicles/` | `tank_cannon`, `heli_rocket_pod`, `jet_cannon`, `jet_bomb_drop`, `tank_engine_loop`, `humvee_engine_loop`, `heli_rotor_loop`, `jet_engine_loop` | AI-generated drafts | AI-generated draft, model and licence to be confirmed by the owner |
| `impacts/` | `sand`, `metal` | AI-generated drafts | AI-generated draft, model and licence to be confirmed by the owner |
| `foley/` | `footstep_sand`, `soldier_hit` | AI-generated drafts | AI-generated draft, model and licence to be confirmed by the owner |
| `ui/` | `click`, `flag_captured`, `resupply_complete` | AI-generated drafts | AI-generated draft, model and licence to be confirmed by the owner |
| `ambience/` | `desert_wind_loop` | AI-generated draft | AI-generated draft, model and licence to be confirmed by the owner |

Numbered files (`_01`, `_02`, ...) are variants of one sound; the game picks between them.

## Not included

- Menu music: the draft track is **not** in the repository because its licence is unknown. The
  `Music` bus exists and has a volume setting; a track still has to be added (TODO).
- Vehicle enter and exit sounds: all drafts were clipped and were rejected; to be regenerated.
