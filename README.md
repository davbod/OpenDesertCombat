# OpenDesertCombat (ODC)

An open-source, modern-military combined-arms shooter inspired by *Desert Combat*, built
with **Godot 4.7**. The *Open* in the name is about open terrain and
long-range battles — it also happens to be open source.

> [!NOTE] **Pre-alpha, single-player for now.** A full Conquest match runs against bots: red vs
> blue teams, flag capture, spawning at captured flags, vehicles that belong to flags, ticket
> bleed, and the menus (match options, deploy screen with a map, pause, settings, scoreboard,
> round end). Bots fill both teams, fight in squads with fire and manoeuvre, suppression and
> cover, and ride APCs to far flags. You can drive the utility vehicle, the main battle tank,
> the AAVP7A1 and BTR-60PB armoured personnel carriers, the attack helicopter and the multirole
> fighter jet. Each side has its 1991 weapons (M16A2 / AKM, SMAW / RPG-7) with magazines,
> reloads and flag resupply. Soldiers and weapons are low-poly placeholders built in code, and
> every sound is an AI-generated draft of unconfirmed licence (see
> [audio credits](godot/assets/audio/CREDITS.md)). Not there yet: multiplayer (Sprint 6),
> anti-air, burning wrecks and real character models. Smoke, dust and fog banks are in, untuned. See the [roadmap](docs/roadmap.md).

ODC is an independent, original game. It is not affiliated with or endorsed by Electronic
Arts, DICE or the original *Desert Combat* team, and contains no assets from their games
(see the [asset policy](docs/design_goals.md)).

## Quick Start

**Just want to play?** Download a build for Linux, Windows or macOS from
[Releases](https://github.com/davbod/OpenDesertCombat/releases) (once the first one is
tagged). Builds are unsigned: on macOS right-click the app and choose *Open* the first time;
on Windows choose *More info → Run anyway*.

**To build from source** you need **Godot 4.7.2** (standard build, not .NET) from
[godotengine.org](https://godotengine.org/download/archive/4.7.2-stable/) or
[GitHub releases](https://github.com/godotengine/godot/releases/tag/4.7.2-stable).
The binary is not committed.

```bash
# Point GODOT at your Godot 4.7.2 binary, for example:
export GODOT=./Godot_v4.7.2-stable_linux.x86_64             # Linux (repo root, gitignored)
export GODOT=/Applications/Godot.app/Contents/MacOS/Godot   # macOS

"$GODOT" --path godot/                   # play (opens the main menu)
"$GODOT" --path godot/ res://scenes/maps/test_desert.tscn   # skip the menus: default options, spawned in
"$GODOT" --path godot/ res://scenes/maps/graybox_desert.tscn   # same for the Desert Outpost graybox map
"$GODOT" --editor --path godot/          # open in the editor
"$GODOT" --headless --path godot/ --import --quit   # import once after pulling
```

### Release builds

`godot/export_presets.cfg` has Linux (x86_64), Windows (x86_64) and macOS (universal,
ad-hoc signed) presets, with the test suites left out. Pushing a version tag exports all
three on CI and publishes them, with `SHA256SUMS.txt`, as a GitHub pre-release
([release workflow](.github/workflows/release.yml)):

```bash
git tag v0.2.0 && git push origin v0.2.0
```

Pull requests that change the export setup get a dry-run build (downloadable artifacts, no
release), and the workflow can be run by hand from the Actions tab for test builds. To export
locally, install the Godot 4.7.2 export templates (Editor → Manage Export Templates), then for
example `"$GODOT" --headless --path godot/ --export-release Linux ../build/linux/OpenDesertCombat.x86_64`.

### Tests

Headless test suites, run in real time (about 7 min in total). The runner does the import,
runs every suite, prints a pass/fail table and exits non-zero if anything failed. It works
from any directory; [CI](.github/workflows/ci.yml) runs the same script on every pull
request and push to `master`.

```bash
godot/tests/run_all.sh              # all suites
godot/tests/run_all.sh match_test   # just one
SHARD=1/3 godot/tests/run_all.sh    # a third of them (CI runs all three side by side)
```

A single suite can also run directly (exit code 0 = pass):
`"$GODOT" --headless --path godot/ --script res://tests/match_test.gd`. New suites are picked
up automatically: name them `*_test.gd` and extend `res://tests/test_base.gd` (see
[Architecture § Testing](docs/architecture.md#8-testing)).

| Suite | Covers |
|---|---|
| `teams_test.gd` | Friendly fire, vehicle teams, tickets, team respawn, flag capture / hold / contest, game over |
| `match_test.gd` | Participants, kill credit, spawn rules, flag spawns, deploy screen API, main bases, vehicle wreck / abandon / respawn |
| `jet_flight_test.gd` | Jet takeoff, climb, cruise, hard turn, stall, gentle landing, crash |
| `combat_test.gd` | Rifle and RPG against soldiers, friendly fire, tank HE direct hit and splash, helicopter rocket and bomb credit after the pilot bails out, splash on a multi-shape vehicle, bomb direct hit, ticket bleed rate |
| `handling_test.gd` | Handling baseline: soldier walk, sprint and jump; utility vehicle, tank and helicopter speeds, braking, turn rates, climb and tilt, each checked against a pass band measured on Jolt; driving direction of the utility vehicle and tank; the tank holding on a slope; the utility vehicle crossing a ground crease without a hard roll jolt |
| `apc_test.gd` | The AAVP7A1 and BTR-60PB: a spawn per team at its base on both maps, the seat API and team lock, driving, turret limits and gun, boarding with camera and HUD, number keys changing seat, destruction and respawn, no leaks |
| `hmmwv_model_test.gd` | The utility vehicle's look (`HmmwvModel`): one shared body mesh, the M1025's proportions (high hood, short windscreen, fenders clear of the tyres, flush wheels), the wheels at the real 3.3 m wheelbase and 1.82 m track, the roof inside the collision box, the tyres on the ground at rest |
| `aavp7a1_model_test.gd` | The USMC APC's look (`Aavp7a1Model`): hull, weapon station and guns as three shared meshes, the real 7.94 × 3.27 m size, roof and weapon-station heights, the scene's pivots and muzzle where the model puts them, hidden physics wheels, the tracks on the ground at rest, the BTR-60PB unchanged |
| `helicopter_crew_test.gd` | The attack helicopter: the AH-1W's model at the real size and the scene's pivots, rocket pods and seats where the model puts them, OPFOR's own look, the 5 s rotor spin-up before liftoff with the collective held (and a warm rotor back at once), pilot and gunner each with their own controls and weapon, the chin turret's limits and sight, the team lock, a death freeing the seat |
| `armour_test.gd` | Typed hits against armour: facings from the round's direction (the roof counts as rear), hits to kill per kind and facing for the tank and APC, unarmoured bodies at face value, a real rocket, APC gun, rifle and HE blast, the tank's 5 m death blast and unboardable wreck |
| `soldier_model_test.gd` | The four class models (Assault, Engineer, Medic, Sniper) on both teams: size, gear, uniforms, leg swing, hands on the weapon grips, bots follow kit and team changes, the local body stays hidden |
| `tank_crew_test.gd` | The tank's driver and roof-gunner seats and the seat keys, the roof gun on its own mount (a heavy round), the exposed roof gunner's hitbox, the coaxial machine gun (right mouse, small arms), 20 HE and 20 AP shells with `B` and the HUD, refills parked in a friendly zone, the recoil slide and rock, the crew lost with the tank |
| `tank_view_test.gd` | The thin tank barrel, the gunner's offset eye and the shot landing on the sight line (sight view) |
| `vehicle_camera_test.gd` | Tank chase camera following the turret, the stabilised turret while the hull pivots, the gun sight (`V`), and the camera handed back on exit |
| `settings_test.gd` | User settings: defaults, missing or corrupt file, save/load round trip, clamping, change signals, look delta, test isolation from your real settings |
| `session_test.gd` | Match settings injection and isolation between matches, deploy on join, pause, suicide, round end, restart, quit to menu, bad map path |
| `game_ui_test.gd` | `Esc` and `Tab` handling, screen stacking, pause rules, mouse capture and input gating, the whole menu loop |
| `menus_test.gd` | Main menu, map list and match options into a real match, settings panel, pause menu, no-pause mode |
| `look_settings_test.gd` | Mouse sensitivity, invert Y and FOV in the soldier and every vehicle |
| `deploy_screen_test.gd` | Deploy screen and map overview: team/kit/spawn picking, map clicks, captured and lost flags, queued deploy, change mode, minimap mode |
| `scoreboard_test.gd` | Scoreboard sorting, highlighting and live updates; round-end screen, restart and back to menu |
| `graybox_map_test.gd` | Desert Outpost from the main menu: bases and flags with their owners and distances, spawns and vehicles on the ground and clear of buildings, map area, terrain collision vs mesh, driveable routes and steep ridges, buildings and cover, deploy spawns per team, soldiers landing at each base, ticket bleed with five flags |
| `weapons_test.gd` | Weapon inventory: magazine and reserve, reload timing (tactical and empty), dry fire, fire rate, fire modes and the M16A2 burst, Engineer-only launcher, weapon switching, per-team loadouts (M16A2 / AKM, SMAW / RPG-7), input gating, respawn loadout |
| `recoil_test.gd` | Recoil: no knock-back standing still; on the move each shot knocks the soldier back along the aim at 0.8 × walking speed (also while strafing), gone in half a second; the view kick, its recovery and cap; launcher kick; no kick for bots; tank main gun, roof gun and APC gun kick their shooter and knock nobody |
| `resupply_test.gd` | Flag resupply: 10 s in an owned flag zone, reset on leaving, contest, loss, death or a vehicle, no loop after completion, `resupply_time` option |
| `bot_crew_test.gd` | Bot crews: drive and aim controls on the tank and utility vehicle, no keys or mouse reaching a bot's vehicle, the one-seat utility vehicle; a tank crew drives to stand-off range and holds, fires HE at a soldier and AP at an APC, holds HE with a teammate by the target; a second bot on the tank's roof gun takes a soldier over an enemy tank and hits him, and the tank fights on when it dies; an APC crew takes a gunner while it waits, holds at 70 to 90 m and fires, gets out when the gunner dies, sets off without one; a utility-vehicle crew drives to the flag and gets out; a wreck ends the crew; the director crews the idle tank and then the APC, never while a person stands by or is still to deploy, at most a third of a team, squad leaves the crewman out |
| `bots_test.gd` | Bot brain: picks a target at once, closes in, steers round a wall, gets unstuck, fires only with line of sight, poor aim at range and good aim up close, reloads, heads for a flag with nobody to fight, resets on death, leaves the camera and HUD alone |
| `bot_match_test.gd` | Bot director: kill-switch, zero bots, filling both teams, squads of at most four, deploying at team spawns, spawn and kit choice, respawn timing, kill credit and ticket cost, a full 16-a-team scoreboard |
| `bots_e2e_test.gd` | End to end on Test Desert with the director on: an enemy bot closes in on a standing human, fires and lands a hit; the human's camera and HUD are unchanged |
| `squad_test.gd` | Bot squads: formations, fan-out, shared contacts, bounding overwatch, assault range, losses |
| `suppression_test.gd` | Suppression: near misses and hits, decay, cover, and a suppressed bot returning less fire |
| `suppress_feedback_test.gd` | The local player's suppression feedback: whiz-by at the nearest path point, vignette following the value, cleared on death and respawn |
| `cover_test.gd` | Cover finding and the brain's take-cover and peek behaviour, orders from a squad |
| `tracer_test.gd` | Tracers: one streak per shot, lifetime, the cap and reuse, team colours, no leaks |
| `fx_test.gd` | Smoke, dust and fog: the effect pool's fixed emitters and distance skip; explosion smoke and dust from rockets and the tank gun, tank muzzle smoke, rifle dust off sand and none off soldiers or metal; rocket trails left behind on impact, none on bombs; vehicle dust only while moving on the ground; an hour of fog weather (banks come and go, drift east across the battlefield, at most five, first fog within minutes); fog volumes on a copied Environment, volumetric fog only with banks, thicker with the camera inside; a bank hides a target from a bot and a bot crew, but not one a few metres into its edge or off to the side; both kill-switches |
| `tactics_e2e_test.gd` | All of it together: a squad in formation, a pinned squad in cover, two squads fighting with bounding, suppression and tracers |
| `audio_test.gd` | Sound bank ids, buses and limiter, volume settings, the Sfx pool and its voice cap, loops |
| `gameplay_audio_test.gd` | Shot, impact, explosion, footstep, hit/death and engine sounds triggered from real gameplay |
| `ui_audio_test.gd` | Volume sliders, UI clicks, flag and resupply cues, desert wind |
| `time_of_day_test.gd` | Time of day option: settings round trip and clamping; Test Desert and Desert Outpost at night and back to day with no leak |
| `death_feedback_test.gd` | Hit flash (2 frames), death fade to black with the killer's name, spectator camera (busiest mixed fight, at most 50 m up and 50 degrees), leaving the spectator, respawn mid-fade, round end |
| `controls_test.gd` | Soldier controls object: Input map to controls, held and one-shot edges, a bot driven through the same path, bots never touch the human's input, camera or HUD |
| `weapons_hud_test.gd` | Weapon panel, ammo colours, reload bar and prompt, low-ammo hint, dry-fire flash, RESUPPLYING / RESUPPLIED bar, controls hint |

Every suite gets its own throw-away settings file, so tests never read or change your real
`user://settings.cfg`.

### Clips for devlogs

`godot/tests/visual/capture_flyby.gd` flies a camera along a scripted shot over the test
map with the HUD hidden (`flyover`, `orbit`, `runway`). Run under Godot's Movie Maker, it
renders every frame at a fixed rate, so a milestone clip can be re-recorded identically:

```bash
"$GODOT" --path godot/ --resolution 1920x1080 --fixed-fps 60 \
  --write-movie "$PWD/build/clips/flyover.avi" \
  --script res://tests/visual/capture_flyby.gd -- flyover
ffmpeg -i build/clips/flyover.avi -c:v libx264 -crf 18 -pix_fmt yuv420p flyover.mp4  # optional
```

Scripts in `tests/visual/` open a window, so `run_all.sh` and CI skip them.

## Controls

| Context | Action | Key / Input |
|---|---|---|
| **Infantry** | Move | `W` `A` `S` `D` |
| | Sprint / Crouch / Jump | `Left Shift` / `Left Ctrl` / `Space` |
| | Fire (rifle or RPG) | `Left Mouse` |
| | Switch weapon (rifle / launcher, Engineer only) | `1` / `2` |
| | Fire mode (M16A2 burst / single, AKM auto / single) | `B` |
| | Enter / exit vehicle | `E` |
| **Any vehicle with seats** (APC, helicopter) | Move to a free seat (APC: 1 driver, 2 gunner, 3–6 passengers; helicopter: 1 pilot, 2 gunner) | `1`–`6` |
| **Helicopter** (pilot) | Collective up / down (after the 5 s rotor spin-up) | `W` / `S` |
| | Yaw left / right | `A` / `D` |
| | Cyclic pitch / roll | `Mouse` |
| | Fire rockets | `Left Mouse` |
| | Toggle chase / cockpit camera | `V` |
| **Helicopter** (gunner) | Aim the chin turret | `Mouse` |
| | Fire the 20 mm | `Left Mouse` |
| | Toggle chase / gun sight camera | `V` |
| **Utility vehicle** | Throttle / reverse | `W` / `S` |
| | Steer left / right | `A` / `D` |
| | Handbrake | `Space` |
| | Toggle chase / cockpit camera | `V` |
| **Tank** | Throttle / brake, then reverse | `W` / `S` |
| | Turn left / right | `A` / `D` |
| | Rotate turret / elevate barrel | `Mouse X` / `Mouse Y` |
| | Fire main gun (HE or AP, 20 of each) | `Left Mouse` |
| | Fire coaxial machine gun | `Right Mouse` |
| | Switch HE / AP | `B` |
| | Driver / roof gunner (12.7 mm, aim with the mouse, fire with `Left Mouse`) | `1` / `2` |
| | Toggle chase / cockpit camera | `V` |
| **Jet** | Throttle up / down | `W` / `S` (hold) |
| | Rudder left / right | `A` / `D` |
| | Pitch / roll | `Mouse` (virtual stick, self-centring) |
| | Fire 20 mm cannon | `Left Mouse` |
| | Drop bomb (4, one rearms every 10 s) | `Right Mouse` |
| | Wheel brake (on the runway) | `Space` |
| | Toggle chase / cockpit camera | `V` |
| **Deploy screen** | Pick team, kit and spawn point (click a flag on the map or the list), then DEPLOY | `Mouse` / keyboard |
| **Any time** | Pause menu: Resume, Change team / kit, Suicide, Settings, Quit to menu | `Esc` |
| | Scoreboard (hold) | `Tab` |
| | Recapture the mouse after alt-tabbing | `Left Mouse` |

## How a Match Works

- **Maps:** *Test Desert* (flat, two neutral flags, every vehicle near the USMC base) and
  *Desert Outpost*, the first real layout, still a graybox: main bases 2.8 km apart at the
  south (USMC, with the airfield) and north (OPFOR, with the armour) ends, a forward flag
  each (Depot, Ridge) and three neutral flags in the middle (Quarry, Town, Oasis), with hills,
  ridges, wadis, a town, walled compounds and cover between the flags. Layout and numbers:
  [Gameplay Systems § 14](docs/gameplay_systems.md#14-maps).
- **Starting:** the game opens on the main menu. *Play* lists the maps and the match options
  — tickets (default 300), respawn time (default 10 s), bots per team (default 4, 0 to 16)
  friendly fire (default off) and time of day (*Day* by default, or *Night*) —
  then drops you on the deploy screen. *Settings* (also in the pause menu) holds mouse
  sensitivity, invert Y, field of view, fullscreen and a volume for each channel (master,
  effects, UI, ambience, music), saved to `user://settings.cfg`.
- Two teams: **USMC** (blue) and **OPFOR** (red), 300 tickets each by default.
- **Flags:** stand on a flag (or drive onto it) to capture it. An enemy flag lowers and turns
  neutral first, then rises in your colour. Capturing takes 10 s alone, faster with more
  soldiers; equal numbers contest it.
- **Main bases** (bigger flag with a ring) can't be captured — they're each team's
  guaranteed spawn.
- **Tickets:** the team holding fewer flags bleeds tickets, faster the bigger the lead, and
  every death costs a ticket. First to 0 loses. On the test map, holding both middle flags
  drains the enemy's 300 tickets in about 5 minutes; a one-flag lead takes about 10. On
  Desert Outpost (seven flags) a one-flag lead takes about 17 minutes, all five flags about 3.5.
- **Respawn:** after the respawn timer (10 s by default), pick a team, a kit and a spawn
  point — your main base or any flag your team holds. Capturing a flag also gives your team
  the vehicles parked there. *Change team / kit* in the pause menu applies at your next
  deploy; *Suicide* (counts as a death) switches straight away.
- **Pausing:** the pause menu and *Change team / kit* pause a single-player match; the deploy
  screen after a death doesn't, so the timer keeps running.
- **Round end:** when a team runs out of tickets, the winner is announced, then the
  round-end screen shows the final scores with *Restart* (same options) and *Back to menu*.
- Friendly fire is off unless the match options turn it on.
- **Hit and death feedback:** a hit that does not kill flashes the screen red for two frames. On
  death the red stays and fades to black over one second with *YOU DIED* and the killer's name,
  then the view moves to a spectator camera over the busiest mixed fight (never more than 50 m
  above the ground, pitched no more than 50 degrees). Space, Enter or a click brings the deploy
  screen back. Details: [Gameplay Systems](docs/gameplay_systems.md).
- **Night:** pick *Night* under Play, Match Options, Time of day for a dark sky and a dim moon on
  Test Desert and Desert Outpost.
- **Bots:** each team is topped up with AI soldiers to *bots per team* (your own team counts
  you). They deploy through the same spawn rules as you and aim badly: they mostly miss at
  range and hit reliably up close. They move in squads of up to four, in formation, and when
  they meet the enemy they fan out and advance by bounds, half running while the rest cover
  them. Rounds that pass close, and hits, suppress them: a suppressed bot returns less fire
  and runs for cover until it has recovered. A squad whose flag is far away boards a friendly APC
  parked near it and rides there. The local player gets a whiz-by sound and a dark vignette when rounds pass close. Rifle shots leave tracers (red for USMC, green
  for OPFOR). Set bots per team to 0 for an empty match. Details:
  [Gameplay Systems § 8b](docs/gameplay_systems.md#8b-bots).

| Kit | Weapons (USMC / OPFOR) | Health | Speed |
|---|---|---|---|
| Assault | M16A2 / AKM | 100 | 1.0x |
| Engineer | M16A2 + SMAW / AKM + RPG-7 | 85 | 1.05x |
| Medic | M16A2 / AKM | 110 | 0.9x |
| Sniper | M16A2 / AKM | 75 | 1.1x |

Every kit carries its team's rifle; only the Engineer also has the anti-armour launcher (slot `2`).
Medic and Sniper keep the rifle until their own weapons (M249 / RPK, M40A1 / SVD) exist. `B`
cycles the fire mode: the M16A2 fires a 3-round burst or single shots, the AKM full auto or single.
The deploy cards list each team's real weapons.

## Project Structure

```
OpenDesertCombat/
├── .github/workflows/ci.yml                # CI: headless import + all suites on Linux
├── .github/workflows/release.yml           # Linux/Windows/macOS exports → GitHub pre-release on v* tags
├── tools/process_audio.py                  # Draft sounds to game WAVs (stdlib only)
├── godot/                                  # Godot project root
│   ├── export_presets.cfg                  # Linux, Windows and macOS export presets
│   ├── project.godot                       # Project config, input map, physics engine and layers
│   ├── assets/audio/                       # Processed sounds by group (weapons, explosions, vehicles, impacts, foley, ui, ambience) + CREDITS.md
│   ├── assets/materials/
│   │   └── desert_terrain.gdshader         # Procedural desert dune & tactical grid shader
│   ├── scenes/
│   │   ├── game/capture_point.tscn         # Flag zone + flagpole/banner (also main bases)
│   │   ├── infantry/player.tscn            # FPS soldier (CharacterBody3D + HealthComponent)
│   │   ├── maps/test_desert.tscn           # Test map: two bases, Alpha/Bravo, vehicle spawns
│   │   ├── maps/graybox_desert.tscn        # Desert Outpost graybox: 2 bases, 5 flags, terrain, town, cover
│   │   ├── ui/
│   │   │   ├── main_menu.tscn              # Boot scene: Play (maps + match options), Settings, Quit, links
│   │   │   ├── game_ui.tscn                # In-match UI: HUD + deploy, scoreboard, pause, round-end layers
│   │   │   ├── game_hud.tscn               # HUD: tickets, capture panel, banners, vehicle panel
│   │   │   ├── deploy_screen.tscn          # Team, kit and spawn point on a map overview; respawn timer
│   │   │   ├── pause_menu.tscn             # Esc menu (contains the settings panel)
│   │   │   ├── settings_menu.tscn          # Mouse, FOV, volume, fullscreen (main menu and pause menu)
│   │   │   ├── scoreboard.tscn             # Hold-Tab scores
│   │   │   └── round_end_screen.tscn       # Victory/defeat, final scores, Restart / Back to menu
│   │   ├── vehicles/
│   │   │   ├── helicopter.tscn             # USMC AH-1W attack helicopter (RigidBody3D, dressed by Ah1wModel)
│   │   │   ├── helicopter_opfor.tscn       # OPFOR attack helicopter (the prototype's look)
│   │   │   ├── humvee.tscn                 # 4×4 utility vehicle (VehicleBody3D)
│   │   │   ├── jet.tscn                    # Multirole fighter (RigidBody3D + gear)
│   │   │   └── tank.tscn                   # Main battle tank (RigidBody3D)
│   │   └── weapons/
│   │       ├── cannon_shell.tscn           # Visual tank-cannon tracer
│   │       └── rocket_projectile.tscn      # Rocket / RPG / bomb projectile
│   ├── scripts/
│   │   ├── audio/                          # SoundBank, Sfx pool, GameplayAudio, VehicleEngineAudio
│   │   ├── core/
│   │   │   ├── user_settings.gd            # Autoload `Settings`: user preferences in user://settings.cfg
│   │   │   └── game_flow.gd                # Autoload `Game`: start / restart / quit a match, scene changes
│   │   ├── game/
│   │   │   ├── capture_point.gd            # Flag ownership, capture progress, banner
│   │   │   ├── bot_director.gd             # Fills teams with bots, deploys and respawns them
│   │   │   ├── conquest_manager.gd         # Tickets: bleed, death cost, win condition
│   │   │   ├── health_component.gd         # Health, damage, death (+ friendly-fire rule)
│   │   │   ├── kits.gd                     # Kit definitions
│   │   │   ├── map_area.gd                 # Playable area of a map (map overview bounds)
│   │   │   ├── maps.gd                     # Playable map list
│   │   │   ├── match_manager.gd            # Participants, spawn rules, kill credit, score, pause/suicide/restart requests
│   │   │   ├── match_settings.gd           # One match's options: tickets, respawn time, friendly fire…
│   │   │   ├── participant.gd              # One soldier's match data
│   │   │   ├── spawn_point.gd              # Infantry spawn owned by a flag
│   │   │   ├── teams.gd                    # Team ids, names, colours, friendly-fire rule
│   │   │   └── vehicle_spawn.gd            # One vehicle per spot: flag ownership, wreck, abandon, respawn
│   │   ├── maps/
│   │   │   ├── test_desert.gd, graybox_desert.gd   # Map startup scripts
│   │   │   ├── graybox_terrain.gd          # Ground from a list of hills, ridges, wadis and flat pads (mesh + heightfield)
│   │   │   ├── graybox_buildings.gd        # Seeded town blocks and walled compounds of box buildings
│   │   │   └── graybox_cover.gd            # Seeded rocks, berms, sandbags and bunkers along the routes between flags
│   │   ├── bots/
│   │   │   ├── bot_brain.gd                # Bot AI: hunt, aim badly, steer, unstick, patrol, obey squad orders, take cover
│   │   │   ├── bot_squad.gd                # Fire team of up to four: contacts, formations, bounding overwatch
│   │   │   ├── squad_order.gd              # What a squad tells one member to do
│   │   │   └── cover_finder.gd             # Cover and peek spots, claims, search quota
│   │   ├── player/
│   │   │   ├── player_controller.gd        # Movement, weapons, vehicles, death and respawn (humans and bots)
│   │   │   ├── soldier_controls.gd         # Controls object a soldier is driven by (local input or a brain)
│   │   │   └── suppression.gd              # How pinned down a soldier is (near misses, hits, decay)
│   │   ├── ui/
│   │   │   ├── game_ui.gd                  # Local-player UI coordinator: screens, pause, mouse, Esc/Tab
│   │   │   ├── game_hud.gd                 # HUD logic
│   │   │   ├── deploy_screen.gd            # Deploy screen logic
│   │   │   ├── map_overview.gd             # Top-down map: flags, spawns, clicks (the 4.4 minimap reuses it)
│   │   │   ├── main_menu.gd, settings_menu.gd, pause_menu.gd, community_links.gd
│   │   │   ├── scoreboard.gd, score_table.gd, round_end_screen.gd
│   │   │   ├── suppression_vignette.gd     # Dark vignette that follows the local player's suppression
│   │   │   └── ui_style.gd                 # Shared colours, font sizes, button and panel styles
│   │   ├── vehicles/
│   │   │   ├── ah1w_model.gd               # The AH-1W built in code (body, rotors, chin turret and gun)
│   │   │   ├── helicopter_controller.gd    # 6-DOF flight model, rotor spin-up, pilot (rockets) and gunner (chin gun) seats
│   │   │   ├── humvee_controller.gd        # Wheeled driving
│   │   │   ├── jet_controller.gd           # Lift/stall/drag model, fly-by-wire, cannon + bombs
│   │   │   └── tank_controller.gd          # Tracks, turret, HE/AP gun, coax, roof gun, two seats
│   │   └── weapons/
│   │       ├── cannon_shell.gd             # Tracer (visual only)
│   │       ├── explosion.gd                # Shared blast: direct hit, splash, push, flash
│   │       ├── recoil.gd                   # View kick per weapon (knock-back is the soldier's)
│   │       └── rocket_projectile.gd        # Ray-swept rocket / bomb that detonates an Explosion
│   └── tests/
│       ├── run_all.sh                      # Import + every suite + summary table (used by CI)
│       ├── test_base.gd                    # Shared base: checks, waits, map loading, test actors
│       ├── teams_test.gd                   # Sprint 4.1 headless test
│       ├── match_test.gd                   # Sprint 4.2 headless test
│       ├── jet_flight_test.gd              # Jet flight-model test
│       ├── combat_test.gd                  # Weapons vs soldiers, tank HE, ticket bleed
│       ├── handling_test.gd                # Soldier and vehicle handling numbers with pass bands
│       ├── settings_test.gd                # User settings: defaults, save/load, clamping, look delta
│       ├── session_test.gd                 # Match settings, scene flow, pause, suicide, round end, restart
│       ├── game_ui_test.gd                 # Esc/Tab handling, screen stacking, mouse and input gating
│       ├── menus_test.gd                   # Main menu, match options, settings and pause menus
│       ├── look_settings_test.gd           # Sensitivity, invert Y and FOV in the soldier and every vehicle
│       ├── deploy_screen_test.gd           # Deploy screen and map overview: picking, flags, fallbacks, minimap mode
│       ├── scoreboard_test.gd              # Scoreboard and round-end screen
│       ├── graybox_map_test.gd             # Desert Outpost: layout, ground, terrain, buildings, spawns, bleed
│       ├── controls_test.gd                # Soldier controls object, bots through the common path
│       ├── bots_test.gd                    # Bot brain: hunting, steering, aim, line of sight
│       ├── bot_match_test.gd               # Bot director: fill, deploy, respawn, scoring, scoreboard
│       ├── bots_e2e_test.gd                # A bot hunts and hits a standing human on Test Desert
│       ├── squad_test.gd                   # Squads: formations, fan-out, bounding
│       ├── suppression_test.gd             # Suppression and a suppressed bot's fire
│       ├── suppress_feedback_test.gd       # Whiz-by and vignette for the local player
│       ├── cover_test.gd                   # Cover finder and the brain's cover behaviour
│       ├── tracer_test.gd                  # Tracer pool
│       ├── tactics_e2e_test.gd             # Formation, cover, bounding and tracers together
│       ├── audio_test.gd                   # Sound bank, Sfx pool, buses, volume settings, loops
│       ├── gameplay_audio_test.gd          # Shots, impacts, explosions, footsteps, hit/death, engine loops
│       ├── ui_audio_test.gd                # Volume sliders, UI clicks, flag and resupply cues, wind
│       └── visual/                         # Window-only: menus_shots, deploy_shots, scores_shots, graybox_shots
└── docs/
    ├── design_goals.md                     # Pillars, reference match, gap analysis, asset policy
    ├── architecture.md                     # Engine, physics layers, scene tree, game-state layer, testing
    ├── gameplay_systems.md                 # Every system with its tuning numbers
    └── roadmap.md                          # Sprints, community track, known issues
```

## Audio

Sound is played through the `Sfx` pool (positional `play_3d`, flat `play_2d`, looping
`make_loop_player`) from ids in `SoundBank`. Buses: Master, SFX, UI, Ambience, Music, each with a
volume slider in Settings. The sound files are **AI-generated drafts whose model and licence are
still to be confirmed by the owner**; no licence is claimed for them and they may be replaced
(see [godot/assets/audio/CREDITS.md](godot/assets/audio/CREDITS.md)). The menu plays one
AI-generated track (Gemini/Lyria; redistribution terms still to be re-checked by the owner, see the
credits file); there is no in-match music yet. See [Gameplay Systems](docs/gameplay_systems.md#8c-audio)
and [Contributing](CONTRIBUTING.md#adding-a-sound).

## Documentation

| Doc | Contents |
|---|---|
| [Design Goals](docs/design_goals.md) | Gameplay pillars, reference match, gap analysis, original-content policy |
| [Architecture](docs/architecture.md) | Engine and platforms, physics layers, scene tree, game-state layer, vehicle contract, testing |
| [Gameplay Systems](docs/gameplay_systems.md) | Teams, match & spawning, flags & tickets, deploy menu, HUD, damage, infantry, every vehicle |
| [Weapons & Ammo Design](docs/weapons_ammo_design.md) | Plan for the weapon phases, the owner's decisions, the 1991 equipment per side |
| [Roadmap](docs/roadmap.md) | Current status, what comes next (consolidation), community track, sprint progress, known issues |
| [Contributing](CONTRIBUTING.md) | Original-content rule, setup, tests, adding a sound, pull requests |

## Tech Stack

| Component | Choice | Notes |
|---|---|---|
| Engine | Godot 4.7.2 (MIT) | |
| Physics | Jolt (Godot's built-in `"Jolt Physics"`) | 60 ticks/s |
| Renderer | Forward+ | Vulkan on Linux/Windows, Metal on macOS; FXAA, no SSAO; 1.2 km view in depth fog (2 km for pilots), terrain detail by distance (`RenderBudget`) |
| Language | GDScript | Typed; untyped declarations are errors |
| Platforms | Linux `x86_64` first | Developed on macOS and Linux; the release workflow builds Linux, Windows and macOS on version tags (none tagged yet) |

## License

GPL-3.0 — game code and original assets.
The Godot Engine is MIT-licensed.
