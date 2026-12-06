# Audio credits and provenance

Every sound in this folder is an **AI-generated draft. The model and the licence are to be
confirmed by the owner.** No licence is claimed for any of these files until that is done;
treat them as placeholders that may need replacing.

Three takes per sound were supplied. The picked takes were then
processed by `tools/process_audio.py` (mono mixdown, trim, fades, loop crossfade,
normalisation). The four rifle-shot files (`m16a2_fire_*`, `akm_fire_*`) were then cut to
a fifth of their length (0.3 s) with a short fade-out (`--shorten-only` step of the same script),
and footstep playback is trimmed by 4 dB in the game code (`Sfx.FOOTSTEP_TRIM_DB`); the footstep
files themselves are unchanged. Re-running the script from the same drafts gives identical files.

| Group (folder) | Files | Source | Status |
|---|---|---|---|
| `weapons/` | `m16a2_fire`, `akm_fire`, `rpg7_launch`, `smaw_launch`, `dry_fire`, `reload`, `switch` | AI-generated drafts | AI-generated draft, model and licence to be confirmed by the owner |
| `explosions/` | `heavy`, `rocket` | AI-generated drafts | AI-generated draft, model and licence to be confirmed by the owner |
| `vehicles/` | `tank_cannon`, `heli_rocket_pod`, `jet_cannon`, `jet_bomb_drop`, `tank_engine_loop`, `hmmwv_engine_loop`, `heli_rotor_loop`, `jet_engine_loop` | AI-generated drafts | AI-generated draft, model and licence to be confirmed by the owner |
| `impacts/` | `sand`, `metal` | AI-generated drafts | AI-generated draft, model and licence to be confirmed by the owner |
| `impacts/whiz_01`, `whiz_02` | Near-miss whiz-by | Derived by `tools/process_audio.py --derive-only` from the processed `impacts/metal_01` and `metal_02` takes (pitched up, high-passed, reshaped), so from the AI drafts | AI-generated draft, model and licence to be confirmed by the owner |
| `foley/` | `footstep_sand`, `soldier_hit` | AI-generated drafts | AI-generated draft, model and licence to be confirmed by the owner |
| `ui/` | `click`, `flag_captured`, `resupply_complete` | AI-generated drafts | AI-generated draft, model and licence to be confirmed by the owner |
| `ambience/` | `desert_wind_loop` | AI-generated draft | AI-generated draft, model and licence to be confirmed by the owner |
| `music/` | `the_ridge_at_noon.mp3` | AI-generated music by Gemini (Lyria) | See the music note below |

Music note: `music/the_ridge_at_noon.mp3` is AI-generated music by Gemini (Lyria), made by the
project owner on a paid Google AI Pro plan (Gemini app). Google's terms say it does not claim
ownership of generated content; redistribution terms for the Gemini apps were not confirmed (the
service-specific terms could not be read) and are to be re-checked by the owner. The track carries
Google's SynthID watermark; do not remove it. If the terms restrict redistribution, remove this
file and its import in one commit (git revert of the feat/audio-music commit). The file is the
original MP3, not re-encoded or processed by `tools/process_audio.py`; its import sets `loop = true`.

Numbered files (`_01`, `_02`, ...) are variants of one sound; the game picks between them.

## Not included

- In-match music: none yet. Only the menu track exists.
- Vehicle enter and exit sounds: all drafts were clipped and were rejected; to be regenerated.
