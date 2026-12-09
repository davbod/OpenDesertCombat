# OpenDesertCombat — Design Goals

## Gameplay Reference

**[Desert Combat v0.8 Final — El-Alamein, lots of air fights](https://www.youtube.com/watch?v=qPH3r4tAJjw)**

This match shows everything that made the genre great. ODC aims to capture the
same **feel**: the pacing, the vehicle-driven sandbox, and the moment-to-moment
tension. It is a gameplay target, not a blueprint.

> [!IMPORTANT] **Original content only.** Every map, model, texture, sound and
> layout in ODC is created for this project or comes from a properly licensed
> source (CC0 / CC-BY / GPL-compatible). No assets, map layouts or data are
> extracted or copied from *Battlefield 1942*, *Desert Combat* or any other
> commercial game, even from legally owned copies. This keeps the GPL-3.0
> repository clean and free to redistribute.

## Pillars

### 1. Combined arms where every role matters
- Infantry, ground vehicles, helicopters and jets all have a reason to exist on
  the same map at the same time.
- A clear counter-loop: **AA beats air → air beats armour → armour beats
  infantry → infantry (AT kits, mines, C4) beats armour**. No vehicle is safe
  on its own.
- Transport matters: utility vehicles and transport helicopters move squads between
  distant flags.

### 2. Air superiority is a battle of its own
- Jets dogfight above the ground war. Winning the sky opens up strafing and
  bombing runs on the ground.
- Losing the air is a real problem, but fixed and mobile AA give the ground team
  a way back.
- Flight models are **arcade-first**: easy to take off and fly, with a skill
  ceiling in energy management, turn fights and gunnery.

### 3. Big, open desert maps
- Large maps with long sight lines, dunes and wadis for cover, and a few
  dense points of interest (towns, airfields, bunkers).
- Flags are far enough apart that you need vehicles to reach them, but
  close enough that infantry can still fight over them.
- Each side has a main base with an airfield or helipad and an armour
  spawn. Neutral flags in the middle can be captured to win vehicle spawns.

### 4. Conquest tension
- Ticket bleed puts constant pressure on both teams. Holding the majority of
  flags slowly wins the match.
- Captures can flip a match: taking a flag gives you a new spawn point and
  vehicles.
- A 20–40 minute match should have comebacks, not just stomps.

### 5. Readable, arcade-leaning combat
- Fast time-to-kill for infantry, chunky health pools for vehicles,
  satisfying explosions and physics.
- Clear silhouettes, tracers and audio cues so players can read the
  battlefield at a glance from the ground or the air.
- **Setting: the 1991 Gulf War** (Operation Desert Storm, Kuwait and southern Iraq):
  USMC against the Iraqi Army (OPFOR). Weapons and vehicles are those each side actually
  fielded in early 1991 (no later kit), carry their real military designations (M16A2,
  M249, SMAW, M1A1, AH-1W against AKM, PKM, RPG-7, T-72, Mi-24) and are built from our
  own models. Each side's kit differs where history says so (the M16A2 fires bursts, the
  AKM full auto); roles and time-to-kill stay balanced, the historical overmatch does not.

## Gap Analysis vs. Reference

*Updated 2026-12-06: master plus the open pull-request stack (#15–#23), single-player against
bots.*

| Pillar | Already built | Missing |
|---|---|---|
| Combined arms | Infantry in 4 kits with each team's rifle (M16A2 / AKM) and an anti-armour launcher for the Engineer (SMAW / RPG-7); utility vehicle, tank, AAVP7A1 and BTR-60PB APCs with six seats, attack helicopter, jet; bot squads ride APCs to far flags | AA vehicle and emplacements, transport helicopter, Medic and Sniper weapons, gadgets (AT mines, C4, grenades, medkits); bots never use launchers, man a gun or drive anything but the APC |
| Air superiority | An attack helicopter per team with rockets; a jet (lift/stall model, cannon, bombs, runway take-off) | AA counter, an OPFOR jet, landing and rearming on the runway |
| Big desert maps | Desert Outpost, an original graybox: generated hills, ridges and wadis, main bases 2.8 km apart, five flags, a town and walled compounds; the 8 × 8 km test map; a map overview on the deploy screen | Sculpted and painted terrain (Terrain3D), HUD minimap, out-of-bounds zone |
| Conquest tension | Red vs blue teams; flags that neutralise then capture; uncapturable main bases; spawning at held flags; vehicles that belong to flags; ticket bleed that grows with the flag lead, and death cost; respawn timer; scoreboard and round end; bots that fill both teams and fight in squads | Multiplayer; bleed rate and vehicle mix tuned on Desert Outpost |
| Readable combat | Team-coloured flags, uniforms, patches and tracers; hit flash and death fade; positional sound (draft files); low-poly weapon and class models; suppression vignette and whiz-by | Particle effects, real soldier and vehicle models with animations, IFF markers, HUD minimap |

**Counter-loop status** (pillar 1):

| Counter | Status |
|---|---|
| AA beats air | ❌ No AA yet |
| Air beats armour | ✅ Helicopter rockets, jet bombs |
| Armour beats infantry | ✅ Tank HE shell (a direct hit or a shell within ≈ 2.5 m kills a soldier); APC guns (AAVP7A1 12.7 mm and BTR-60PB 14.5 mm heavy machine guns) |
| Infantry beats armour | ✅ SMAW / RPG-7 on the Engineer (bots do not use them yet; no AT mines or C4) |
| Infantry vs infantry | ✅ M16A2 (burst) / AKM (auto) rifles and the launchers; 3–5 hits kill, by kit health |

## Asset Sourcing

| Need | Approach |
|---|---|
| Vehicles & weapons | Original low/mid-poly models (Blender), or CC0 bases (e.g. Kenney, Quaternius) modified for ODC |
| Soldiers | Rigged, animated characters (idle, walk, run, aim, death) with team uniforms and class gear: CC0 / CC-BY bases or original Blender models, decision pending (see the roadmap's C1). Today's soldiers are primitives built in code |
| Terrain | Procedurally generated or hand-sculpted heightmaps; CC0 textures (e.g. Poly Haven, ambientCG) |
| Audio | Self-recorded / synthesised, or CC0 / CC-BY libraries with attribution tracked in `godot/assets/audio/CREDITS.md`. The current sounds are AI-generated drafts with an unconfirmed model and licence, to be replaced or cleared |
| Maps | Original layouts designed around these pillars, not traced from existing games |
