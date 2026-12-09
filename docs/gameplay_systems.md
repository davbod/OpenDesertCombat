# OpenDesertCombat — Gameplay Systems Reference

How each system works today, with the numbers that matter for tuning. Values are code
defaults unless noted; the test map can override them per node.

> Last reviewed 2026-12-05 (Sprint 4.3 menus; the switch to Jolt and the vehicle fixes; the 4.4 Desert Outpost graybox in § 14). Known gaps are
> listed in the [roadmap](roadmap.md#known-issues) and flagged ⚠ below.

## Contents

1. [Teams](#1-teams)
2. [Match, participants & spawning](#2-match-participants--spawning)
3. [Conquest: flags & tickets](#3-conquest-flags--tickets)
4. [Deploy screen & kits](#4-deploy-screen--kits)
5. [HUD](#5-hud)
6. [Menus & settings](#6-menus--settings)
7. [Health & damage](#7-health--damage)
8. [Infantry](#8-infantry)
   (weapons, ammo and resupply: [8a](#8a-weapons-ammo--resupply); bots: [8b](#8b-bots))
9. [Vehicle spawns](#9-vehicle-spawns)
10. [Helicopter](#10-helicopter)
11. [Utility vehicle](#11-utility-vehicle)
12. [Tank](#12-tank)
13. [Jet](#13-jet)
14. [Maps](#14-maps)
15. [APC](#15-apc)

---

## 1. Teams

Script: [`teams.gd`](../godot/scripts/game/teams.gd) · Test: [`teams_test.gd`](../godot/tests/teams_test.gd)

A static helper class (no node, no autoload) that is the single source of truth for teams.
Team ids are plain `int`s so they serialise cleanly for bots and network peers later.

| Id | Constant | Name | Colour |
|---|---|---|---|
| 0 | `Teams.NONE` | NEUTRAL | white |
| 1 | `Teams.USMC` | USMC | blue |
| 2 | `Teams.OPFOR` | OPFOR | red |

| Function | Notes |
|---|---|
| `name_of(team)`, `color_of(team)`, `ui_color_of(team)` | Display name, world colour (flags, uniforms), lighter text colour for UI |
| `enemy_of(team)` | `USMC ↔ OPFOR`, `NONE → NONE` |
| `of(node)` | Team of any actor with a `team: int` property; `NONE` for null, freed or teamless nodes |
| `is_friendly_fire(attacker, victim)` | True when both are on the same non-neutral team and are different actors. A vehicle counts as its occupant, so a hit on the vehicle you're in is self-damage |

**Who has a team:** `PlayerController.team` (exported, default USMC, chosen on the deploy
menu). Every vehicle's `team` is its crew's team while occupied and `NONE` when empty.

**Friendly fire** is a match option (`MatchSettings.friendly_fire`, default off).
`HealthComponent.take_damage()` asks `MatchManager.allows_damage(attacker, victim)`, which
lets a teammate's hit through only when the option is on; with no match in the tree,
teammate hits are ignored. Nothing global carries over between matches. Self-damage (including your own rockets, bombs or shells
hitting the vehicle you're in) and damage with no attacker (crashes) always apply. Empty
vehicles are neutral, so anyone can damage them.

---

## 2. Match, participants & spawning

Scripts: [`match_manager.gd`](../godot/scripts/game/match_manager.gd),
[`participant.gd`](../godot/scripts/game/participant.gd),
[`spawn_point.gd`](../godot/scripts/game/spawn_point.gd) ·
Test: [`match_test.gd`](../godot/tests/match_test.gd)

`MatchManager` is the authority for who is in the match, where they may spawn, and the
score. Clients *request*; it validates and acts. Today the only client is the local
`PlayerController`; bots (Sprint 5.1) and network peers (Sprint 6) use the same calls.

**Participants** (`Participant`, plain data): `id`, `display_name`, `team`, `kit_id`,
`actor`, `is_local`, `is_bot`, `alive`, `death_time`, `kills`, `deaths`, `score`.
`register(actor, name, team)` adds one and listens to the actor's `HealthComponent.died`.
`participant_for(node)` resolves a soldier from their body or from a vehicle's `occupant`.

**Deaths & score:**

| Event | Effect |
|---|---|
| Death (any cause, including crashes and *Suicide* from the pause menu) | victim `deaths += 1`, `alive = false`, −1 team ticket via `ConquestManager.on_player_killed()` |
| Enemy kill | killer `kills += 1`, `score += SCORE_KILL` (10) |
| Teamkill (only possible with friendly fire on) | killer `score += SCORE_TEAMKILL` (−20) |
| Flag captured | each living soldier of the new owner on the flag `score += SCORE_CAPTURE` (20) |
| Flag neutralised | each attacker on the flag `score += SCORE_NEUTRALISE` (10) |

Signals: `participant_joined`, `participant_spawned`, `participant_died(victim, killer)`,
`score_changed`, `round_ended(winning_team)`, `pause_changed(paused)`. The scoreboard
(hold `Tab`) and the round-end screen show the score.

**Match options** (`MatchSettings`, a `Resource`; set on the main menu's Play panel):

| Option | Default | Range / notes |
|---|---|---|
| `tickets` | 300 | 10–5000 per team |
| `respawn_time` | 10 s | 0–60 s |
| `friendly_fire` | off | |
| `bots_per_team` | 4 | 0–16 (0 = no bots; see [8b](#8b-bots)) |
| `allow_pause` | on | Single-player menus pause the game; multiplayer will turn it off |
| `deploy_on_join` | off (on from the main menu) | Soldiers join on the deploy screen instead of at the map's `Player` position |

A map run directly (editor or tests) gets the defaults.

**Spawning:** `request_spawn(participant, team, kit_id, spawn_point)` returns `""` on
success or a reason: not in the match, round over, already deployed, invalid team/kit/spawn,
spawn point not held by that team, or respawn timer still running (`respawn_time`). On
success it calls the actor's `spawn_at(transform, team, kit_id)`.

**Other requests** (each returns `""` or a reason the UI shows):

| Request | Does | Refused when |
|---|---|---|
| `request_pause(p, paused)` | Pauses or resumes the game | Pausing is off in this match; not in the match |
| `request_suicide(p)` | Kills the soldier: +1 death, −1 ticket, no kill credit | Not in the match; round over; not deployed |
| `request_restart(p)` | Restarts the map with the same options | Round still running; not in the match |

**`SpawnPoint`** (`Marker3D`, group `spawn_points`): owned by its `capture_point` (or a
parent flag), else a fixed `team`. `get_spawn_transform()` picks a random spot within
`spread_radius` (4 m) and snaps it to the ground with a downward ray against the World
layer, so it already works on heightmap terrain. `get_display_name()` uses `spawn_name` or
the flag's name.

**Main bases** are ordinary `CapturePoint`s with `initial_team` set and
`capturable = false`. Their spawn points and vehicle spawns point at them, so a base and a
captured flag work the same way.

---

## 3. Conquest: flags & tickets

Scripts: [`capture_point.gd`](../godot/scripts/game/capture_point.gd),
[`conquest_manager.gd`](../godot/scripts/game/conquest_manager.gd) ·
Scene: [`capture_point.tscn`](../godot/scenes/game/capture_point.tscn)

**Capture points** are `Area3D` zones (12 m radius, 8 m tall, mask Players + Vehicles,
group `capture_points`). Each physics tick they count living soldiers per team: a player on
foot counts for their team, an occupied vehicle counts once for its crew's team, and dead
players and empty vehicles don't count.

- `capture_progress` runs from `-1.0` (fully OPFOR) to `+1.0` (fully USMC). The side with
  more soldiers moves it by `delta / capture_time × difference` (`capture_time = 10 s`;
  difference capped at `max_capture_multiplier = 4`).
- An enemy flag must be dragged back through `0` first. Crossing `0` neutralises it
  (`captured(name, Teams.NONE)`); reaching `±1` hands it over (`captured(name, team)`).
- Equal numbers from both teams means **contested**: progress holds. With nobody present,
  progress drifts back to the owner's full height (or to `0` if neutral), so **owned flags
  stay owned**.
- The banner rises and lowers with `|capture_progress|` and shows the owner's colour, or
  the raising team's colour on a neutral flag.
- `initial_team` pre-owns a flag. `capturable = false` locks it (main bases): it flies a
  bigger banner (`base_banner_scale = 1.6`) with a team-coloured ring around the pole, and
  the HUD says `HOME BASE` or `CANNOT BE CAPTURED`.

**Tickets** (`ConquestManager`): both teams start with `300`.

- **Bleed:** the team holding fewer flags loses
  `bleed_rate × flag_difference / total_flags` tickets per second (`bleed_rate = 2.0`), so
  a bigger lead bleeds the enemy faster. Base flags count toward both totals. The amount
  builds up as a fraction per team every physics tick; whole tickets come off as it passes
  each integer, and `ticket_updated` fires only when a team's ticket count changes. A
  leftover fraction carries over if the bleed stops and starts again.

  Pacing on the test map (4 flags, 2 of them uncapturable bases, so the biggest possible
  lead is 2), from bleed alone:

  | Flag lead | Bleed | 300 tickets last |
  |---|---|---|
  | 1 | 0.5 ticket/s | ≈ 10 min |
  | 2 (every capturable flag) | 1 ticket/s | ≈ 5 min |

  Each flag of lead is worth `bleed_rate / total_flags` tickets per second, so maps with
  more flags bleed more slowly per flag (Desert Outpost: 7 flags, so 0.29 ticket/s per flag
  of lead; see [§ 14](#14-maps)). Tune `bleed_rate` per map toward the 20–40 minute
  match the [design goals](design_goals.md) ask for.
- **Deaths:** `MatchManager` calls `on_player_killed(team)` for every death
  (`kill_ticket_cost = 1`).
- **End:** the first team to reach `0` loses; `game_over(winning_team)` fires once, the HUD
  shows `<TEAM> WINS`, and `MatchManager.round_ended` follows. Tickets stop; spawning and
  suicide are refused; the soldier's input is gated. After `GameUI.round_end_delay` (3 s)
  the round-end screen shows the result and final scores, with *Restart* (same options) and
  *Back to menu*.

---

## 4. Deploy screen & kits

Scripts: [`deploy_screen.gd`](../godot/scripts/ui/deploy_screen.gd),
[`map_overview.gd`](../godot/scripts/ui/map_overview.gd),
[`map_area.gd`](../godot/scripts/game/map_area.gd),
[`kits.gd`](../godot/scripts/game/kits.gd) ·
Scene: [`deploy_screen.tscn`](../godot/scenes/ui/deploy_screen.tscn), under `GameUI` (layer 10) ·
Test: [`deploy_screen_test.gd`](../godot/tests/deploy_screen_test.gd)

**Kits** (`Kits.ALL`, shared by the screen, `MatchManager` and `PlayerController`):

| ID | Name | Weapons (USMC / OPFOR) | Health | Speed |
|---|---|---|---|---|
| 0 | Assault | M16A2 / AKM | 100 | 1.0× |
| 1 | Engineer | M16A2 + SMAW / AKM + RPG-7 | 85 | 1.05× |
| 2 | Medic | M16A2 / AKM | 110 | 0.9× |
| 3 | Sniper | M16A2 / AKM | 75 | 1.1× |

⚠ Kits change health and movement speed; the weapons come from the team (`Kits.weapon_names`
is what the cards show). Only the Engineer carries a launcher (SMAW for USMC, RPG-7 for OPFOR);
every other kit has the rifle only. Grenades, mines, medkits and C4 do not exist yet.

**Screen:** full screen over the dimmed game. On top, the title in your team's colour
("DEPLOY — USMC", or "CHANGE TEAM / KIT — USMC") and the two team buttons with their player
counts. Kit cards on the left (name, weapon, health, speed), the map overview in the middle,
the spawn list on the right, then the status line and the *DEPLOY* button. *DEPLOY* has focus
when the screen opens, so `Enter` deploys; the arrow keys move between every button.

**Map overview:** top-down, north (−Z) up, framed by the map's `MapArea` node (one per map,
group `map_area`; the test desert's is 1000 × 1000 m centred on x = 130), with a 100 m grid
and the runway, helipads, bunkers and buildings as footprints (direct children of the map
named `Runway*`, `Helipad*`, `Bunker*` or `Building*`; every mesh inside counts, so a
`GrayboxBuildings` node named `BuildingsTown` draws its whole town). Flags show in the owner's colour with a
capture-progress ring, and main bases as *HQ* squares. Each flag you can deploy at has a white
ring, and the chosen one a double amber ring. Click a flag (or pick it from the list; the two
stay in sync) and hover for its name. In *CHANGE* mode an arrow shows where you are. A map
without a `MapArea` falls back to a box around its flags and spawns, padded 20 % and at least
200 m across. The 4.4 minimap reuses the overview in follow mode.

**Flow:**

1. Joining a match (`deploy_on_join`) or dying opens the screen in *DEPLOY* mode. A soldier who
   has never deployed starts on the team with fewer other players (a tie keeps their team);
   after that, the team, kit and spawn point are remembered between openings.
2. Pick a **team**, a **kit** and a **spawn point**. Only spawn points the chosen team holds
   are offered (main base + captured flags). The screen refreshes every 0.5 s; if your flag
   is lost it says so ("Alpha was lost. USMC Base selected.") and falls back to the main base.
3. **DEPLOY** during the respawn timer queues the deploy ("Deploying at Alpha in 3…");
   after the timer it deploys at once.
4. `deploy_requested(team, kit_id, spawn_point)` → `GameUI` →
   `MatchManager.request_spawn()`, which re-validates everything. Refused: the screen shows
   the reason. Approved: `PlayerController.spawn_at()` applies team tint, kit health and kit
   speed, and places the soldier at `SpawnPoint.get_spawn_transform()`.
5. *Change team / kit* in the pause menu opens the screen in *CHANGE* mode while you're
   alive. Its button reads *APPLY AT NEXT DEPLOY*: it stores the choices and closes. *Suicide*
   in the pause menu applies them now.
6. **After a death the deploy screen is open but hidden** while the death view runs (see §5,
   *Death view*): its countdown and queued deploy carry on, and it comes back on **Space**,
   **Enter / controller A**, a **left click**, when the respawn timer reaches 0 (no earlier than
   1.5 s after the death) or from the pause menu's *Change team / kit*. Joining dead
   (`deploy_on_join`) has no death view: the screen shows at once.

---

## 5. HUD

Script: [`game_hud.gd`](../godot/scripts/ui/game_hud.gd) ·
Scene: [`game_hud.tscn`](../godot/scenes/ui/game_hud.tscn) (`CanvasLayer`)

- **Tickets:** team-coloured counters, `»` marks your own team.
- **Capture panel** (top centre) while you or your vehicle are in a zone: flag name and
  state — `CAPTURING`, `NEUTRALISING`, `SECURING`, `SECURED`, `CONTESTED`, `OUTNUMBERED` —
  plus a progress bar in the leading team's colour. On main bases: `HOME BASE` or
  `CANNOT BE CAPTURED`, without a bar.
- **Banners:** team-coloured "ALPHA CAPTURED BY USMC" / "ALPHA NEUTRALISED" for 3 s, and a
  persistent `<TEAM> WINS`.
- **Vehicle panel:** vehicle name, `ALT` (from the vehicle's `altitude_agl`, if any), `SPD`
  in km/h, and a status line from `get_hud_status()` (jet: throttle, bombs, `LOW SPEED`,
  `!! STALL !!`).
- **Prompts:** `[E] Enter <vehicle_name>` when the 6 m interaction ray finds a vehicle; a
  controls hint bottom-left.
- **Hit flash:** when your soldier takes non-lethal damage the whole screen flashes red (a
  0.6 alpha red tint plus a stronger red edge vignette) for at least 2 rendered frames and at least
  40 ms, so 5 frames at 120 Hz (`DamageOverlay`, [`damage_overlay.gd`](../godot/scripts/ui/damage_overlay.gd),
  the HUD's last child, so under every menu). Vehicle hull hits do not flash.
- **Death view:** on death the red stays and fades to black over 1 s, showing `YOU DIED` and
  `KILLED BY <name>` (`(TEAMMATE)` for a team kill; nothing for a suicide or an unknown
  attacker; the crew of a vehicle resolve to the person). The crosshair, weapon panel, prompts
  and vehicle panel are hidden while dead. At black, a **spectator camera**
  ([`spectator_camera.gd`](../godot/scripts/player/spectator_camera.gd)) takes the view and the
  black lifts over 0.5 s, leaving the hint `KILLED BY <name> · Deploy in N s · [SPACE] Choose
  deployment`. It looks at the densest mixed fight (score `10 * min(USMC, OPFOR) + total`
  within 60 m, re-picked every 3 s; no fight: the middle of the closest USMC and OPFOR flags,
  then the map centre), orbits it slowly 30 m out, never more than 50 m above the ground below
  it (at least 3 m) and never pitched more than 50 degrees; it turns away from walls that block
  the line of sight. A respawn before the fade ends skips the spectator. A round end clears the
  overlay so the banner and the end screen are never behind black.

---

## 6. Menus & settings

Scripts: [`main_menu.gd`](../godot/scripts/ui/main_menu.gd),
[`settings_menu.gd`](../godot/scripts/ui/settings_menu.gd),
[`pause_menu.gd`](../godot/scripts/ui/pause_menu.gd),
[`scoreboard.gd`](../godot/scripts/ui/scoreboard.gd),
[`round_end_screen.gd`](../godot/scripts/ui/round_end_screen.gd),
[`community_links.gd`](../godot/scripts/ui/community_links.gd),
[`user_settings.gd`](../godot/scripts/core/user_settings.gd) ·
Tests: [`menus_test.gd`](../godot/tests/menus_test.gd),
[`settings_test.gd`](../godot/tests/settings_test.gd),
[`look_settings_test.gd`](../godot/tests/look_settings_test.gd),
[`scoreboard_test.gd`](../godot/tests/scoreboard_test.gd)

**Main menu** (the project's main scene): *PLAY*, *SETTINGS*, *QUIT*. The footer shows the
version, the key hints and the link bar. Links come only from `CommunityLinks.ALL` (GitHub
for now), which are code constants: the game never opens a URL read from a file. Loading a
map scene directly skips the menus and uses the map's own match options.

**New match** (*PLAY*): pick a map from `Maps.ALL` (only the test desert so far) and set the
match options. *START* builds a `MatchSettings` with `deploy_on_join = true` and
`GameFlow.start_match()` swaps to the map; you join on the deploy screen.

**Time of day** (last Match Options row, a switch: *Day* / *Night*, default Day): *Night* gives
Test Desert and Desert Outpost a dark sky, a dim moon as the sun and a cool ambient floor, so
soldiers stay visible (no stars yet; bots see the same as by day). The owner picks it in
Play → Match Options → Time of day. Maps loaded directly (dev runs, tests) are always day.
`EnvironmentTimeOfDay.apply()` works on copies of the map's environment, so night never leaks
into the next day match.

| Option | Range | Default | Control |
|---|---|---|---|
| Tickets per team | 10–5000 | 300 | Slider; ← / → step 10 up to 100, 50 up to 1000, then 250 |
| Respawn time | 0–60 s | 10 s | Slider, 1 s steps |
| Friendly fire | on / off | off | Switch |
| Bots per team | 0–16 | 4 | Slider, 1 step |
| Time of day | Day / Night | Day | Switch |

**Pause menu** (`Esc`): *Resume*, *Change team / kit*, *Suicide*, *Settings*, *Quit to menu*.
The title reads *PAUSED* while the game is paused, or *MATCH MENU* when the match has pausing
off and the world keeps running. *Suicide* is disabled while you aren't deployed, and refused
requests explain themselves on the status line. `Esc` closes the settings panel first, then
the menu.

**Scoreboard** (hold `Tab`): both teams side by side with their tickets. Each row shows
rank, name, kit, score, kills and deaths. Sorted by score, then kills, then fewer deaths.
Your row is highlighted, and dead soldiers (including anyone still on the deploy screen) read
*DEAD*. It refreshes every 0.25 s, shows up to 20 rows per team (yours always included, the
rest as "+N more"), and never takes the mouse. It also works over the deploy screen.

**Round-end screen:** *VICTORY* or *DEFEAT* in your team's colour, the winner, the round
time and the final score table, with *Restart* (same options, fresh map) and *Back to menu*.
A refused restart says why on its status line.

**Settings** (one panel, in the main menu and the pause menu). Changes apply at once; leaving
the panel saves `user://settings.cfg`. *Reset to defaults* restores every row.

| Setting | Range | Default | Effect |
|---|---|---|---|
| Mouse sensitivity | 0.10–3.00×, steps of 0.05 | 1.00× | Multiplies each controller's tuned base: on foot 0.002, helicopter cyclic 0.015, tank turret 0.0018, jet stick 0.012 |
| Invert mouse Y | on / off | off | Flips mouse Y everywhere: looking, cyclic pitch, barrel elevation, jet pitch |
| Field of view | 60–100° (vertical) | 80° | The player camera; it goes with you into vehicles |
| Fullscreen | on / off | off | Off returns to a maximised window |
| Master volume | 0–100 %, steps of 5 | 100 % | The Master bus; muted at 0 |

A missing or corrupt file gives the defaults; a value of the wrong type gives that field's
default, and an out-of-range one is clamped. The test suites write a per-process file, never
the player's.

**Controller:** a gamepad can drive every menu. The d-pad or stick moves focus, *A* presses,
*B* goes back, *Start* opens the pause menu and *Back* holds the scoreboard. Playing itself is
keyboard and mouse only until the 5.0 controls abstraction.

---

## 7. Health & damage

Script: [`health_component.gd`](../godot/scripts/game/health_component.gd)

`HealthComponent` is a plain `Node` added as a direct child of any actor that needs
health; the actor is its parent (used for the friendly-fire check).

| Member | Notes |
|---|---|
| `max_health` (export, 100) | Kits override it for infantry |
| `is_invincible` (export, false) | Ignores all damage |
| `take_damage(amount, attacker)` | Ignored when dead, invincible, `amount <= 0` or friendly fire |
| `heal(amount)`, `reset()`, `is_dead()`, `get_health_ratio()` | |

Signals: `damaged(amount, attacker)`, `healed(amount)`, `died(attacker)`,
`health_changed(current, maximum)`.

**Health pools:** Player 100 (kit 75–110), utility vehicle 200, jet 250, helicopter 300, APC 350, tank 500.

**Armour** ([`damage.gd`](../godot/scripts/game/damage.gd),
[`armour_profile.gd`](../godot/scripts/game/armour_profile.gd), profiles in `data/armour/`).
Every weapon hit goes through `Damage.deal(body, amount, attacker, kind, direction)` with a
kind: **small arms** (rifles, 7.62 mm), **heavy** (12.7 / 14.5 mm, the 20 mm cannon: the APC
guns, the jet cannon), **AT** (SMAW, RPG-7, helicopter rockets, bombs) or **HE** (the tank's HE
shell, and the splash of every blast). An armoured vehicle (`armour` set: the tank and both
APCs) ignores `amount` and takes `max_health / hits` for the kind and the facing struck, so it
dies on exactly that many hits:

| Hit by | Tank | APC |
|---|---|---|
| Small arms | never | never |
| Heavy | 50 | 25 |
| AT | front 4, side 2, rear / roof 1 | front 2, side 1, rear 1 |
| HE (direct) | front 16, side 8, rear 4 | front 4, side 2, rear 1 |

The facing comes from the way the round travelled, in the hull's frame: within 45° of head-on
the front, within 45° of straight up the back the rear, otherwise the side; a round coming down
at more than ≈ 50° hits the roof and counts as the rear (air beats armour). HE splash on armour
is the HE hit for the facing (from the blast centre) times the falloff. Unarmoured bodies
(soldiers, the utility vehicle, helicopter and jet) take `amount` as before. Crashes, a suicide
and a crew killed with its vehicle still call `take_damage()` directly; armour ignores them.
A destroyed tank blows up: everyone within 5 m dies, whatever their team (the blast is credited
to nobody), and the wreck can't be boarded.

**Damage sources:**

| Source | Damage | Delivery | Can hit |
|---|---|---|---|
| Rifle | 25 per shot, every 0.11 s | Hitscan 300 m, ray mask World + Players + Vehicles | Soldiers and unarmoured vehicles (small arms: not the tank or APCs); 4 hits kill a 100 hp soldier (3–5 by kit health) |
| RPG | Direct hit: 120 to a vehicle / 80 to a soldier (AT on armour, see above). Splash: the same × falloff over 8 m | `RocketProjectile`, 95 m/s, 2.5 m/s² drop, flight ray World + Players + Vehicles | Everything |
| Helicopter rockets | as RPG | Alternate wing pods every 0.22 s (the pilot) | as RPG |
| Helicopter 20 mm (chin gun) | 18 per round, every 0.082 s | Hitscan 1 km along the barrels (the gunner), tracer in the team colour | Everything |
| Tank gun, HE shell | Direct hit: 250 (HE on armour). Splash: 200 to soldiers / 40 to vehicles × falloff over 5 m | Hitscan 1,800 m, ray mask World + Players + Vehicles, every 3.5 s; 20 shells | Everything; kills a soldier on a direct hit or within ≈ 2.5 m |
| Tank gun, AP shell | Direct hit: 300 (AT on armour: a rocket's worth). Splash: 60 to soldiers × falloff over 1.5 m | as HE; 20 shells | Everything; meant for vehicles |
| Tank coaxial MG (7.62 mm) | 22 per round, every 0.09 s | Hitscan 800 m at the crosshair | Soldiers and unarmoured vehicles (small arms) |
| Tank roof MG (12.7 mm) | 34 per round, every 0.11 s | Hitscan 1.2 km along its own barrel | Everything (heavy: 50 hits kill a tank, 25 an APC) |
| Jet 20 mm | 18 per round, every 0.07 s | Hitscan 1.5 km, ray mask World + Players + Vehicles | Everything |
| Jet bomb | Direct hit: 450 to a vehicle / 200 to a soldier. Splash: the same × falloff over 16 m | `RocketProjectile` with `speed = 0` and full gravity | Everything |
| Jet crash | 40 + 12 per m/s of velocity change beyond 15 m/s within 0.15 s while touching something, once per impact | `JetController` | The jet |
| APC gun (AAVP7A1 12.7 mm / BTR-60PB 14.5 mm heavy MG) | 18 per round every 0.11 s / 22 per round every 0.10 s | Hitscan 1 km along the barrel, ray mask World + Players + Vehicles, tracer in the team colour | Everything |
| Vehicle destroyed | Kills the occupant (credited to the vehicle's attacker) | `PlayerController._on_vehicle_destroyed` | Occupant |
| *Suicide* (pause menu) | All remaining health, attacker = self | `MatchManager.request_suicide()` | Self (counts as a death) |

**Explosions** ([`explosion.gd`](../godot/scripts/weapons/explosion.gd)):
`Explosion.detonate()` is shared by rockets, bombs and the tank cannon.

- The body the projectile or shell hit takes its direct-hit damage once, with no falloff
  and no splash on top.
- Every other soldier or vehicle in the radius takes splash
  `damage × (1 − distance / radius)`, measured to the body's origin (at least 0.5 m).
  Soldiers are bodies on the Players layer; everything else counts as a vehicle. A vehicle
  with several collision shapes is hit once.
- `RigidBody3D`s in the radius are pushed away and slightly up with the same falloff:
  rockets 12,000, tank shells 15,000, bombs 60,000 N·s.
- All damage goes through `Damage.deal()` (then `HealthComponent.take_damage()`) with the shooter as attacker, so
  friendly fire stays off and the shooter gets the kill. For vehicle weapons the attacker is
  the occupant: the tank passes its occupant when it fires, and a rocket or bomb takes its
  vehicle's occupant at launch. A pilot who bails out, or whose vehicle is destroyed, before
  the rocket or bomb lands still gets the kill, and teammates are still spared.
- Nothing blocks splash yet: there is no line-of-sight check through walls.

---

## 8. Infantry

Script: [`player_controller.gd`](../godot/scripts/player/player_controller.gd) ·
Scene: [`player.tscn`](../godot/scenes/infantry/player.tscn) ·
Test: [`handling_test.gd`](../godot/tests/handling_test.gd)
(`CharacterBody3D`, layer Players, mask World + Vehicles)

- **Movement:** walk 5.0, sprint 8.5 (`Shift`), crouch 2.5 m/s (`Ctrl`), all × the kit's
  speed; jump 4.5 m/s (`Space`); mouse sensitivity 0.002 × the player's multiplier (invert Y
  applies, see [Menus & settings](#6-menus--settings)), pitch clamped to ±89°.
  Measured (identical on Godot 4.4.1 and 4.7.2, Godot Physics and Jolt): walk 5.00 m/s, sprint 8.50 m/s, jump apex 1.07 m.
- **Weapons:** slot `1` rifle, slot `2` launcher, `R` reloads. See
  [Weapons, ammo & resupply](#8a-weapons-ammo--resupply) and [Health & damage](#7-health--damage).
- **Recoil** ([`recoil.gd`](../godot/scripts/weapons/recoil.gd), test
  [`recoil_test.gd`](../godot/tests/recoil_test.gd)):
  - *Knock-back:* a shot fired while a move key is held knocks the soldier back along the aim
    (flat) at `recoil_knock_fraction` (0.8) × their walking speed, 4 m/s for most kits, on top of
    the walk. It fades with a 0.1 s time constant, so one shot costs about 0.4 m. Bots too.
    Standing still, shots don't move a soldier at all.
  - *View kick:* every shot tips a person's camera up and it recovers on its own (time constant
    0.09 s, at most 8° stacked). On foot the rifle aims along the camera, so a long burst climbs
    a little. Bots get no kick (their aim has its own cone). Vehicle guns kick their shooter's
    view too; the gun aims itself there, so it's only felt.

    | Weapon | Kick |
    |---|---|
    | Rifle | 0.4° |
    | Launcher | 2.5° |
    | Tank main gun | 2° |
    | Tank coax | 0.15° |
    | Tank roof MG, AAVP7A1 and BTR-60PB MGs | 0.3° |
    | Helicopter rocket | 0.5° |
    | Helicopter 20 mm | 0.15° |
    | Jet 20 mm | 0.12° |
- **Team look:** the capsule's tan uniform is tinted 55 % toward the team colour.
- **Vehicles:** the 6 m `InteractionRay` finds anything with `enter_vehicle()`. Entering
  hides the player, disables its collision and moves `CameraPivot` into the vehicle (chase
  camera, `V` for the seat camera). Exiting puts the player 3.5 m to the vehicle's right and
  1.5 m up.
- **Match:** registers itself with `MatchManager` as participant `"Player"`;
  `spawn_at(transform, team, kit)` is how the match puts it back in the world.
- **Suicide:** the pause menu's *Suicide* replaces the old `K` dev key. It counts as a death
  (−1 ticket) with no kill credit, and opens the deploy screen — the quick way to switch team
  or kit.
- **Fallback:** in a scene without `MatchManager` / deploy menu, it respawns after 5 s at a
  spawn point its team holds.

---

## 8a. Weapons, ammo & resupply

Scripts: [`weapon_inventory.gd`](../godot/scripts/weapons/weapon_inventory.gd),
[`weapon_state.gd`](../godot/scripts/weapons/weapon_state.gd),
[`weapon_def.gd`](../godot/scripts/weapons/weapon_def.gd),
[`ammo_def.gd`](../godot/scripts/weapons/ammo_def.gd),
[`weapon_catalog.gd`](../godot/scripts/weapons/weapon_catalog.gd),
[`resupply_tracker.gd`](../godot/scripts/game/resupply_tracker.gd) ·
Data: `godot/data/weapons/*.tres`, `godot/data/ammo/*.tres` ·
Tests: [`weapons_test.gd`](../godot/tests/weapons_test.gd),
[`resupply_test.gd`](../godot/tests/resupply_test.gd),
[`weapons_hud_test.gd`](../godot/tests/weapons_hud_test.gd) ·
Design: [Weapons & ammo design](weapons_ammo_design.md)

**Setting.** The game is set in the 1991 Gulf War, so weapons carry military designations of
that era (never maker or brand names). Each side has its own: **USMC** soldiers carry the
**M16A2** and the **SMAW**; **OPFOR** soldiers carry the **AKM** and the **RPG-7**. Which
set a soldier gets follows the team, in `WeaponCatalog.loadout(team, kit_id)`; in phase 1
every kit gets the same two weapons.

**Ammunition model.** One reserve pool per weapon, not discrete magazines. A `WeaponState`
holds `in_mag` and `reserve`. A reload moves `mag_size - in_mag` rounds from the reserve into
the magazine, so rounds still in the old magazine stay counted and nothing is lost. There is
no repacking and no chambered extra round.

| Weapon | Slot | Magazine | Reserve | Fire | Reload (tactical / empty) | Damage |
|---|---|---|---|---|---|---|
| M16A2 (5.56 mm) | 1 | 30 | 150 | 3-round burst (0.07 s between rounds, 0.19 s after the last, so 9 rounds a second like the AKM) or single | 2.0 s / 2.6 s | 25 to soldiers, 0 to vehicles |
| AKM (7.62x39 mm) | 1 | 30 | 150 | automatic (0.11 s between shots) or single | 2.0 s / 2.6 s | 25 to soldiers, 0 to vehicles |
| SMAW / RPG-7 (83 mm / PG-7), Engineer only | 2 | 1 | 3 | one shot per press, 1.1 s cooldown | 3.5 s / 3.5 s | in the rocket (see below) |

Every kit carries its team's rifle in slot 1; only the Engineer also has the launcher (slot 2).
Medic and Sniper keep the rifle until their own weapons (M249 / RPK, M40A1 / SVD) exist. The
deploy cards list each team's real weapons (`Kits.weapon_names`), e.g. `M16A2 + SMAW` for the USMC
Engineer and `AKM` for the OPFOR Medic.

- **Fire modes.** `WeaponDef.fire_modes` lists them (first = spawn mode), `B` (action
  `fire_mode`) cycles the active weapon (`WeaponInventory.cycle_fire_mode`, signal
  `fire_mode_changed`; the mode lives in `WeaponState.mode_index` and survives reloads and
  resupply). AUTO fires while held, SEMI once per press, BURST `burst_count` rounds per press.
  A burst that has started finishes even if the trigger is released; a held trigger gives one
  burst and the next needs a new press. A reload, a weapon switch, death or a resupply cancels
  the rest of a burst (no rounds lost), the mode cannot change mid-burst, and a magazine that
  runs out ends the burst without a dry click. Bots set `held_trigger_repeats`, so a held
  trigger starts the next burst by itself and their burst/pause brain logic is unchanged.
  `WeaponDef.burst_pause` sets the gap after the last round (default `fire_interval`); the M16A2
  uses 0.19 s, so a 3-round burst cycle (0.33 s) matches the 0.11 s auto rate. Boarding a
  vehicle, dying or the round ending also stops a burst (`cancel_burst`).
- **Empty slot 2.** Kits without a launcher have one `WeaponState`; key `2` does nothing (no
  sound) and the HUD keeps showing the rifle. The weapon panel shows the mode (`BURST  [B]`,
  the launcher just `SEMI`).

- **Firing.** Weapons fire from `_physics_process` through `WeaponInventory.tick(delta,
  trigger)`. The cooldown cannot store idle time, so holding fire after a pause does not give
  a burst; a rifle gives about 10 rounds in the first second. Non-automatic weapons fire only
  on the press edge, and a press that lands while the cooldown runs is lost (no buffering).
- **Rifle.** Hitscan as before: range 300 m, 25 damage per hit from the ammo, same sparks and
  collision mask. The values are read from the rifle's `WeaponDef` and `AmmoDef`.
- **Launcher.** The rocket is spawned 1.4 m in front of the camera, inherits the player's
  velocity and keeps its own damage (120 vehicle / 80 soldier direct, splash over 8 m), so
  the launcher's ammo has 0 damage values.
- **Dry fire.** Pulling the trigger on an empty weapon fires `dry_fired` once per press (a
  full-auto burst that runs dry gives one click; release and press again for another).
- **Reload.** `R` (action `reload`). A reload with rounds left in the magazine takes the
  tactical time, an empty one the longer time. It is refused with a full magazine
  (`"full"`) or no reserve (`"no_ammo"`). Switching weapon or dying cancels it without losing
  rounds (`reload_cancelled`). Reloads and cooldowns keep running while the soldier is dead
  or in a vehicle; reloads count down for the active weapon only.
- **Switching.** `1` and `2` (actions `weapon_1`, `weapon_2`); `2` is refused without a launcher.
  Ignored while dead, while input is off and while in a vehicle.
- **Loadout.** A full loadout on every spawn, and a refill to the loadout on resupply, never
  above it.

**Flag resupply.** A soldier on foot inside an owned flag's zone, with no living enemy in it,
runs a timer. When it completes (10 s by default) the soldier is refilled to the kit loadout.

| State | Meaning |
|---|---|
| `IDLE` | Nothing running |
| `RESUPPLYING` | The timer is running; progress is `elapsed / duration` |
| `RESUPPLIED` | Done; stays until a condition breaks, never loops |

Conditions: alive, not in a vehicle, inside the zone, the flag's owner is the soldier's team
(a neutral flag does nothing; main bases count), and no living enemy in the zone. Breaking
any of them returns to `IDLE` and emits `reset(reason)` with `left`, `contested`, `lost` or
`died`; `respawned` is emitted on every respawn. Boarding a vehicle counts as `left`.
The duration is the match option `resupply_time` (0.1 to 60 s, default 10 s), read live
from `MatchManager.settings`.

**HUD.** Bottom-right weapon panel: weapon name, `in_mag / reserve` (amber below a third of the
magazine, red at 0), a reload bar during a reload, `[R] RELOAD` when the magazine
is empty and the reserve is not (`NO AMMO` when both are), and a 3 s `LOW AMMO: resupply
at a flag` hint when total ammo falls below a quarter of the loadout. The ammo count flashes on a dry fire. Under it a bar shows `RESUPPLYING`
with progress, then `RESUPPLIED` for 2 s. The panel hides in a vehicle. The controls hint
lists `R: Reload`, `1/2: Weapon` and `1–6: Seat` (aboard a vehicle the number keys pick a seat).

---

## 8b. Bots

Scripts: [`bot_brain.gd`](../godot/scripts/bots/bot_brain.gd),
[`bot_squad.gd`](../godot/scripts/bots/bot_squad.gd),
[`squad_order.gd`](../godot/scripts/bots/squad_order.gd),
[`bot_transport.gd`](../godot/scripts/bots/bot_transport.gd),
[`bot_driver.gd`](../godot/scripts/bots/bot_driver.gd),
[`bot_crew.gd`](../godot/scripts/bots/bot_crew.gd),
[`cover_finder.gd`](../godot/scripts/bots/cover_finder.gd),
[`suppression.gd`](../godot/scripts/player/suppression.gd),
[`tracer_pool.gd`](../godot/scripts/weapons/tracer_pool.gd),
[`bot_director.gd`](../godot/scripts/game/bot_director.gd),
[`soldier_controls.gd`](../godot/scripts/player/soldier_controls.gd) ·
Tests: [`bots_test.gd`](../godot/tests/bots_test.gd),
[`bot_match_test.gd`](../godot/tests/bot_match_test.gd),
[`bots_e2e_test.gd`](../godot/tests/bots_e2e_test.gd),
[`squad_test.gd`](../godot/tests/squad_test.gd),
[`bot_transport_test.gd`](../godot/tests/bot_transport_test.gd),
[`bot_transport_edge_test.gd`](../godot/tests/bot_transport_edge_test.gd),
[`bot_crew_test.gd`](../godot/tests/bot_crew_test.gd),
[`suppression_test.gd`](../godot/tests/suppression_test.gd),
[`cover_test.gd`](../godot/tests/cover_test.gd),
[`tracer_test.gd`](../godot/tests/tracer_test.gd),
[`tactics_e2e_test.gd`](../godot/tests/tactics_e2e_test.gd),
[`controls_test.gd`](../godot/tests/controls_test.gd)

Bots are the same `player.tscn` as a human, with `is_bot` set, so they are ordinary match
participants (registry, tickets, score, spawn rules, scoreboard row). They fight on foot, ride
APCs as a squad (Bots and APCs), and crew tanks, APCs and utility vehicles (Bot vehicle crews).
Aircraft stay human-only.

**What an individual bot does.** A bot picks the nearest living enemy straight away (re-checked every second)
and runs at them, sprinting beyond 40 m. It turns at up to 120 °/s and shoots only with line of
sight and within 150 m. After gaining sight it waits 0.6 to 1.0 s before firing, then fires
bursts of 3 to 6 rounds with short pauses. Closer than 7 m it stops advancing and strafes. It
steers round walls with three whisker rays, and if it has not moved half a metre in a second it
runs an unstick routine (jump while pushing forward, sidestep, reverse, then a 70° detour). It
reloads when empty, or when idle at a third of a magazine or less, and always carries the
rifle. With no enemy alive it walks to the nearest flag its team does not own (never a main
base), so it may capture flags on the way, as any soldier would. Enemies seated in a vehicle are
targeted. Bots board and drive APCs as part of a squad trip (see Bots and APCs below), and
crew tanks, APCs and utility vehicles (see Bot vehicle crews).

**Poor aim.** Each burst gets one random aim offset inside a cone of 3.5° (half-angle), and
the shot is a hit only if it passes within 0.35 m of the chest. The chance of a hit on a still
target is therefore about 100 % at 3 m, 51 % at 8 m, 33 % at 10 m and 0.2 % at 120 m. Bots
miss almost everything at range and become dangerous close up. `aim_cone_deg` is an export on
`BotBrain` if the feel needs changing.

**How a bot behaves, in short.** It lives in a squad of up to four. With no enemy known, the
squad walks to a flag in formation. When any member sees an enemy, the squad fans out and
advances by fire and manoeuvre: half bound forward while the rest stand and fire. Inside 35 m
everyone charges as an individual. Rounds that pass close, and hits, suppress a bot: it shoots
less and worse, and runs for cover if it can find some, peeks out now and then and goes back
until the suppression has worn off. Every rifle shot draws a tracer.

### Weapon models

`WeaponModel.build(id, team)` makes each weapon from boxes and cylinders (each under 700 triangles, shared meshes and materials; USMC olive drab and black, OPFOR dark wood and steel). The local player sees it as a viewmodel on the camera at the lower right: a small kick on every shot, a lower-and-raise through the reload (over the reload time), a raise when the weapon changes, and a two-frame flash at the muzzle. It is hidden while dead, in a vehicle, spectating or without a weapon, casts no shadow and has no collision. Every soldier also carries the model at chest or shoulder height with both hands on it (pitching with the aim), hidden with the body; the local player's own copy is on render layer 2, which their camera skips.

### Soldier models (classes)

`SoldierModel.build(kit, team)` (`scripts/player/soldier_model.gd`) gives each soldier a body of
boxes and a few cylinders and spheres (about 1.7 m, feet on the ground, under 1400 triangles, shared
materials). The USMC wears desert tan with a PASGT-style helmet; OPFOR wears Iraqi olive khaki with a
steel-pattern helmet; a shoulder patch in the team colour keeps the sides readable. Each class has
its own gear:

| Class | Look |
|---|---|
| Assault | Helmet, chest rig, small pack |
| Engineer | Helmet with yellow tape, chest rig, big pack with a shovel |
| Medic | Helmet with a red cross on white, white medical pack and a bandolier, no heavy rig |
| Sniper | Boonie hat instead of a helmet, light rig, leafy strips on the shoulders and back |

The legs swing with ground speed and settle when the soldier stops. Each arm is two bones (upper
arm, forearm and hand) solved onto the weapon the soldier carries: the right hand on the pistol
grip, the left on the fore-end or tube (`WeaponModel.carry_grips`). The weapon sits at chest height
for rifles (butt at the right shoulder) and on the right shoulder for launchers, and the arms pitch
with it when the soldier aims up or down (`SoldierModel.pose_arms`, `set_aim_pitch`). The model is built when a
soldier spawns and only rebuilt when the team or class changes. Bots and everyone else see it; the
local player's own body is hidden in their view (the camera is in the head). The old capsule
mesh is hidden. Collision is unchanged.

### Tracers

Tracers start at the first-person weapon's muzzle (`WeaponModelView.muzzle_position()`), or at the old fixed offset when the shooter has no viewmodel (bots).

`TracerPool` (one per map, created on the first shot, a node in the group `tracer_pool`) draws
a short bright streak for every rifle shot, human or bot. It is visual only (no physics, no
damage). A streak grows out of the muzzle, flies at 750 m/s along the shot line and fades at
the far end; the head is slightly wider than the tail. USMC tracers are red-orange and OPFOR a saturated green
(0.25, 1, 0.25), both unshaded and additive, 5 cm wide, lightened only slightly toward white
so the colour still reads in daylight and at range. At most 96 streaks exist: a
ring buffer reuses the oldest, nothing is allocated while firing, and the pool stops processing
when none is active. `TracerPool.enabled` is a static kill-switch (no setting in the UI yet).
Vehicle guns already draw their own shells and are untouched.

### Squads and formations

`BotDirector` puts each team's bots into `BotSquad`s of at most four (`ceil(bots_per_team / 4)`
a team, filled evenly) and ticks every squad before the bots think, so the orders are fresh. A
bot keeps its squad and slot for life. A squad decides five times a second (`THINK_INTERVAL`
0.2 s) and gives each living member a `SquadOrder` (`FREE`, `MOVE`, `HOLD`, `OVERWATCH` or
`BOUND`). The brain obeys it. Without a squad, or on a `FREE` order, the brain keeps the old
individual behaviour, which is why `bots_test` is unchanged.

The leader is the lowest living slot. A member more than 80 m from the leader hunts alone
(`FREE_DISTANCE`).

| Mode | When | What the squad does |
|---|---|---|
| MOVE | no contact within 120 m | travel in formation toward the objective |
| CONTACT | a contact between 35 m and 120 m from the leader | fan out into a line facing it and bound |
| ASSAULT | a contact within 35 m (stays until 40 m) | everyone `FREE`: the old charge |

**Objective.** The nearest capturable flag the team does not own; with none left, the nearest
living enemy.

**Formations.** Offsets are metres to the right and back of the leader:

| Formation | Used when | Spacing | Slots 1 to 3 |
|---|---|---|---|
| FILE | the objective is over 150 m away, or both sides of the leader are blocked within 10 m | 6 m | straight behind: 6, 12, 18 m |
| WEDGE | the default on the move | 8 m | back-left, back-right, further back-left |
| LINE | in contact | 10 m | left, right, further left |
| DIAMOND | within 40 m of a flag objective | 8 m | back-left, back-right, 16 m back |

A switch needs two seconds since the last (`FORMATION_HOLD`), except into LINE on contact. The
leader walks 25 m ahead of itself toward the objective and sprints when the objective is over
60 m away and nobody lags more than 15 m. A follower sprints once it is more than 4 m from its
slot. The leader holds if any follower is more than 30 m behind, so the squad never strings out.
On Test Desert a squad of four keeps within about 7 m of its slots on average at speed.

**Fan out.** On contact the squad takes the LINE formation across the threat axis. Members
sorted by lateral position take the line slots centred on the squad, so a file spreads out
sideways without anyone crossing another's path.

### Fire and manoeuvre (bounding overwatch)

In CONTACT the squad splits into a **manoeuvre team** and a **fire team**. `bound_size(n)` is
`n / 2` rounded down, and at least one. Each bound:

- the rearmost members that are not suppressed and did not just fail to arrive get a `BOUND`
  order: sprint 15 to 30 m along the threat axis (5 m past the front man, never closer to the
  enemy than 30 m), to the nearest covered spot within 8 m of that point when there is one
  (the spot is claimed so no other bot takes it);
- everyone else gets `OVERWATCH`: stand, face the threat, shoot what is seen, and otherwise
  area-fire at the squad's last known contact (with a wider cone and longer pauses) while the
  line is clear;
- when every mover has arrived (or `BOUND_TIMEOUT` 6 s passes) the roles swap and the next
  rearmost go. A mover that never arrives sits out the next 12 s;
- bounding stops and the squad goes to ASSAULT when no one can advance without ending up inside
  30 m of the threat.

A lone survivor rests 2.5 to 4 s between bounds. A bot on `MOVE` or `BOUND` that sees an enemy
inside 35 m switches to the individual charge.

**Contacts** are shared: any member that sees an enemy, or is shot by one, tells the squad
(`report_contact`). A contact is remembered for 5 s unless refreshed.

### Bots and APCs

A squad whose objective is far rides a friendly APC instead of walking. `BotTransport` (one
`RefCounted` per trip, `scripts/bots/bot_transport.gd`) plans and runs it; `BotDriver`
(`scripts/bots/bot_driver.gd`) is the driving AI; `BotDirector` plans and ticks the trips (every
physics frame, after the squads) and `BotSquad` stands aside while its members ride. The seats are
the plain `ApcController` API (`occupy`, `leave`, `drive`), so there is no bot-only vehicle code.

**When a squad rides.** Once a second the director asks every squad that is on `MOVE`, has no
contact, has no suppressed member and has two or more living members. The objective is the one
the squad already picked (the nearest flag the team does not own, else the nearest living enemy,
so it follows the fighting) and it must be more than 220 m from the leader. An APC qualifies when
it is the squad's team's, intact, has no person aboard, has its driver's seat and a second seat
free, is no other trip's, and stands within 70 m of the leader (or of the team spawn the leader
is standing at). One APC carries one squad; a second squad walks (and may take the next free APC).
After a trip a squad waits 20 s (30 s after contact) before planning another.

**Boarding.** The squad's orders send up to as many members as there are free seats (the leader
first, then the nearest to the APC) at a sprint to the APC. Each one within 6 m takes a seat: the
driver's for the leader (the first to arrive once the leader has been 10 s late), then
passengers 2 to 5, the gunner's seat last. When all have boarded, or after 25 s, the ride starts
if two or more are aboard; whoever is not aboard goes on foot under the squad's own FREE orders.
Contact, suppression or fire while boarding cancels the trip. A seated bot's body is hidden, its
collision off, and the transport holds it at the APC's position each tick; the bot's brain does
not run (`PlayerController` already skips it while seated), so nothing moves the body but the
vehicle. A bot has no camera to move: `_apply_vehicle_camera_offset` ignores bots.

**Driving.** `BotDriver` steers the straight line from the APC to the objective through
`drive(throttle, steer, brake)`: three whisker rays (nose and 28 degrees either side, 14 to
45 m by speed, World and Vehicles, plus a low 20 m ray for vehicles that pass under the high one),
a slope and edge probe (a rise above 28 degrees, a missing floor or the `MapArea` edge 25 m ahead
counts as a wall), and a ray along the goal bearing so a detour holds until the way is open.
Speed: 20 m/s on a straight, 7 m/s in a sharp turn, slower short of an obstacle and over the last
40 m to the stop; the cap is 25 m/s. Stuck (under 1.5 m in 2 s) reverses for 2.2 s turning away
and tries the other side next time; past six of those, or on its side, it gives up. The travel
time is capped at distance / 6 m/s + 30 s. It stops 70 to 90 m from the objective (seeded roll).

**Dismounting.** The trip ends, and everyone aboard gets out through the seat API, when it
arrives, when the driver gives up (time, stuck, flipped), or on contact: any occupant with a
suppression value of 0.35 or more, a known enemy within 120 m with a line of sight (or the
squad's own contact), or the APC taking damage. Bots stand on a ring 5.5 m from the hull on the
side away from the threat (else away from the objective), pulled in if a wall is in the way and
dropped onto the ground, facing it. A threat is reported to the squad (`report_contact`) so it
goes straight to fire and manoeuvre; an arrival leaves it on `MOVE` toward the flag. The empty
APC stays where it is (the `VehicleSpawn` removes it after 60 s abandoned, as for any vehicle).

**Edge cases.**
- *Driver dies:* the next rider takes the seat (`leave` and `occupy` on seat 0); with nobody
  left the trip ends. *APC destroyed:* the APC kills whoever is aboard as before; the trip ends
  and the squad is free.
- *A person:* an APC with a person aboard is never chosen. If a person takes the driver's seat
  during a trip the bots keep riding as passengers and are let out once the vehicle has stood
  still for 4 s or the person leaves the seat; bots never take the driver's seat from a person.
  A person in another seat is carried along and stays aboard at the dismount.
- *Round end:* the director drops every trip and everyone gets out where they are.
- *Respawn:* a bot that dies leaves its seat, respawns at a spawn and is an ordinary squad
  member again; it may board a later trip.

### Bot vehicle crews

A bot that deploys can take a free tank, APC or utility vehicle at its base instead of going on
foot.
`BotCrew` (`scripts/bots/bot_crew.gd`, one `RefCounted` per vehicle) runs it; `BotDirector` makes
and ticks the crews; the driving is `BotDriver`, the same AI the APC trips use. The vehicles'
own API does the rest: `drive()`, `forward_speed()`, and on the tank `aim_at()` / `is_aimed()`
(the turret slews at 40°/s and the gun at 20°/s until the sight line is on the point) and
`fire_cannon()`.

**Who crews what.** When a dead bot may deploy again, the director looks for a vehicle that:
- belongs to the bot's team (its `VehicleSpawn` does), is intact and has nobody aboard;
- has stood at its spawn (within 25 m) for `crew_idle_time` (20 s) with no person within 40 m
  and no person of that team still to deploy (on the deploy screen or waiting to respawn; a
  person with no team yet holds every team's): a person nearby, one who just got out, or one
  about to deploy keeps it for themselves;
- has a team spawn point within 150 m, where the bot deploys before it boards;
- is no APC trip's or other crew's (the two systems share one claim list).
An APC crew still waiting at home for its gunner is filled first; then tanks, APCs and utility
vehicles in that order. At most a third of a team's bots crew vehicles at once (`crew_share`
0.34, rounded down). A crewman's squad leaves it out (`BotSquad.living()` skips `crew_of`) until it
is out again. The bot's body rides at the vehicle's position, so flags and the enemy see it there.

**Tank.** The driver heads for the team's objective (the nearest flag it doesn't own, else the
nearest living enemy), re-picked every second, and stops 100 to 130 m short (seeded roll).
After 12 s holding with nothing in sight it closes into the flag zone (8 m), where its crew
counts for the capture. Driving or holding, every 0.25 s the gun takes the nearest enemy it
can see within 450 m: AP at a vehicle, HE at a soldier (the other kind when one runs out), and
never HE with a teammate within 6 m of the aim point. Each shot has an aim error of up to 0.35°
(rolled per shot), and fires once the sight is within 0.008 rad. Out of both shells, it drives to
the nearest zone its team holds and waits there until it has 8 of each again.

**APC.** The first bot drives. The APC waits at home up to 10 s (`GUNNER_WAIT`) for a second
bot to deploy into the gunner's seat. With a gunner it drives to 70 to 90 m from the objective
and holds (closing into the flag zone after 12 s quiet, like the tank), and the gun takes the
nearest enemy it can see within 300 m: `aim_at`, then `fire_gun` while `is_aimed` (0.03 rad),
with an aim error of up to 0.8° rolled once a second so its bursts walk. With no gunner it
drives to that range and everyone gets out; if the gunner is killed while it holds, the
driver gets out too. Squad trips (Bots and APCs) still use the APCs no crew has.

**Tank roof gun.** A bot that deploys when its team has no free vehicle to crew can take the
empty roof gun of a crewed team tank that is near one of the team's spawns (at its base, or
refilling at a flag); it counts toward the third of the team. It swings the 12.7 mm onto the
nearest soldier or utility vehicle it can see within 250 m (never armour), at 90° a second
with an aim error of up to 1.2° rolled once a second, and fires while within 0.04 rad of it.
It sits exposed on the roof: if it is killed the tank fights on and the seat is free again.

**Utility vehicle.** The driver heads for the objective flag, stops 12 m from it and gets out:
an ordinary soldier again.

**Ends.** The vehicle is wrecked (the crew dies with it), the crew is dead or gone, the driver
gives up (stuck, flipped, out of time: everyone out on a ring beside the vehicle), the round
ends, or `crews_enabled` is switched off (everyone out where they are). `BotDirector.crew_default`
is the static switch for new directors; `test_base.gd` turns it off, so the other bot suites
keep the base vehicles free.

**Not done yet.** Bots in the APC gunner's seat on a squad trip, the coaxial gun, bots using the launcher against armour, and a navmesh (the driver steers a straight line round what its whiskers
see, so a large obstacle or a long wall can still defeat it; the time cap then puts everyone down).

### Suppression and cover

The local player sees it too: a dark vignette (alpha = value x 0.6, hidden at 0, in the HUD under
the damage overlay) and a near miss plays `bullet_whiz` at the nearest point of the shot's path.
Neither changes aim or look.

Each soldier carries a `Suppression` value from 0 to 1.

| Event | Effect |
|---|---|
| a round passes within 4 m of the chest of an enemy | + 0.03 (at 4 m) up to + 0.15 (at 0 m) |
| an enemy rifle hit | + 0.3 |
| nothing for 0.8 s | the value decays by 0.15 a second in the open, 0.4 a second in cover |

The soldier is **suppressed** from 0.5 and recovers below 0.2. The value and the shooter's
position are remembered for 8 s. In cover means a ray from the shooter to the chest is blocked
by the world. Near misses are worked out by geometry, with no physics query. They skip the
shooter's own team, the soldier who was hit, the dead and anyone in a vehicle. The value resets
on spawn and despawn. For the local human the HUD vignette shows it and near misses play a whiz-by.

**Less return fire.** A bot reads its value and turns it into worse shooting. At value *v*:
aim cone times (1 + 1.5 v); pause between bursts times (1 + 3 v); burst length cut by up to 50 %
(never below one round); reaction delay after gaining sight times (1 + v). Rooted in the open
30 m from its target, a bot at 0.9 fires about a quarter of what an unsuppressed one does.

**Return to cover.** A suppressed bot with a known threat asks `CoverFinder` for the nearest
spot within 60 m (`COVER_SEARCH_DIST`) that hides it from the shooter. The finder takes candidates behind obstacles in
the `cover` group (rocks, berms and bunkers; sandbags are too low) plus rings round the bot
(5 to 60 m; obstacles first, the far rings sampled evenly), tests at most 16 with a few rays each
(about 50 rays a search however wide it looks), and rejects a spot more than 2 m nearer the threat than
the bot, so a bot hides sideways or back, never forward. There is a global search quota of one
a physics tick and a 1.5 s retry per bot. The bot then:

1. **TAKE_COVER**: sprints to the spot (short moves strafe, still facing the threat), crouches
   and holds for 2.5 to 4 s (longer when more suppressed, up to 6 s);
2. **PEEK**: steps to a peek point, fires one reduced burst at what it sees (or blind with a
   wide cone if there is room ahead), and goes back, for 1.8 s;
3. repeats until it recovers. If an enemy is still in range then, or it has been pinned for 12 s
   (`MAX_PINNED`), it stays in cover as an engaged bot (below); with no enemy to fight, a 12 s
   pin makes it leave cover and not hide again for 8 s (`COVER_COOLDOWN`).

A pinned bot therefore fires sparsely: about two rounds in eight seconds from one peek. The
knobs are `PEEK_MIN`, `PEEK_MAX`, `SUPP_PAUSE_GAIN` and `SUPP_BURST_CUT` in `BotBrain`. If the
threat moves more than 10 m the bot looks for a new spot. A bot already in cover when it is
suppressed holds where it stands.

**Fighting from cover.** A bot with a living enemy in range (`engage_range`, seen in the last 4 s,
not closer than 8 m) and cover within 25 m (`ENGAGE_COVER_DIST`) goes to that cover and stays
tethered to it (`TETHER`, 3.5 m with the peek point) instead of charging. It hides 1 to 3 s
(`ENGAGE_HIDE_MIN`/`MAX`, longer when suppressed), steps to the peek point, fires one burst
(reaction and aim as for any peek) and goes back. It keeps its enemy while it fights, so hiding does
not make it pick a new one every second. It leaves cover only when:

- there is no enemy in range any more;
- its squad orders it to `BOUND` (a mover moves from cover to cover, the others hold);
- 20 s (`STALEMATE`) pass in engaged cover with nobody shooting at it: it moves to the next cover
  8 to 35 m nearer the enemy, and with none it gives the tether up for 8 s and charges the old way;
- it cannot reach the cover in 8 s (cooldown, old behaviour).

With no cover within 25 m the old behaviour applies (charge to 7 m, then strafe).

**Cover-to-cover hops.** Heading for a goal (the enemy, a flag, a squad leader's objective) that is 40
to 200 m away, with an enemy known (seen, a squad contact, or within 120 m) or at least three cover
obstacles within 60 m of the goal, a bot moves in hops: `CoverFinder` picks a spot that hides it
from the goal, 15 to 40 m ahead within 60 degrees of the direction of travel; the bot dashes
there, pauses 1 to 2.5 s, and picks the next. Beyond 200 m it runs straight, and with no cover
to hop to it runs straight too. A squad's leader hops while the others keep their slots.

**How the three fit together.**

- Cover wins over orders. A suppressed bot in TAKE_COVER or PEEK ignores `BOUND`, `MOVE` and
  `OVERWATCH` until it has recovered, so a squad order never drags a pinned bot out of cover. An
  engaged bot yields only to `BOUND`.
- Suppressed members are ranked last as movers, and a suppressed mover counts as arrived, so a
  bound does not wait for it.
- A fire team that is suppressed cannot overwatch at full rate: its fire goes through the same
  reductions, so the fire support falls as the suppression builds.
- A squad whose members are all suppressed holds: no bound is ordered, claims are released, and
  every member gets a `HOLD` facing the threat until one of them recovers.

**Not done yet.** Flanking, grenades, medics, bots manning APC guns, vehicle ammunition, a
navmesh, bots using the launcher, and muffling or ringing under heavy suppression. See the [roadmap](roadmap.md).

**Spawning and respawn.** `BotDirector` is added by `MatchManager` when `bots_per_team` is
above 0. It also groups the bots into squads (see above). It gives each team `bots_per_team` bots on top of any humans (the human picks a team only
at deploy, so they are not counted: 4 per team gives 4 bots a side), naming them `Bot 1`,
`Bot 2` and so on. A dead bot is redeployed through `MatchManager.request_spawn()` as soon as
the respawn timer allows, at the spawn its team holds nearest to a living enemy, with a random
kit. Bots stop moving and firing once the round is over. Bot deaths cost tickets and give kill credit like anyone's. A living bot's name is dimmed on the
scoreboard.

**Option.** *Bots per team* in the Play options: 0 to 16, default 4. `BotDirector.enabled` is
a static kill-switch that the test base turns off, so no suite gets bots unless it asks.

**Controls object.** A soldier acts on a `SoldierControls`, not on `Input`: `move`
(x strafe right, y negative for forward), `sprint`, `crouch`, `fire`, accumulated `look` in
radians (yaw right is positive, pitch down is positive) and one-shot edges (`jump_pressed`,
`interact_pressed`, `reload_pressed`, `chase_toggle_pressed`, `weapon_slot`). The local
player's input fills it from the Input map; a bot's `BotBrain.think()` fills it from its
decisions; the body applies it through one common path. Bots never read the Input map and
never touch the human's camera, HUD or `is_local` state.

---

## 8c. Audio

All sound goes through `Sfx` (`scripts/audio/sfx.gd`), a pooled player that looks ids up in
`SoundBank`. Positional sounds use `Sfx.play_3d(context, id, pos)` (a pool of 32 voices, the
quietest or oldest is evicted, 5 % pitch jitter, unit size 8 m, audible to 250 m); flat sounds use
`Sfx.play_2d`; engine and wind loops use `Sfx.make_loop_player` (or a plain player for the flat wind).
Loud sounds are tamed by a limiter on the SFX bus.

**Buses and sliders.** Master, SFX, UI, Ambience and Music all feed Master. Settings has a slider for
each (Master, Effects, Interface, Ambience, Music), stored as `master_volume`, `sfx_volume`,
`ui_volume`, `ambience_volume` and `music_volume` (0 to 1) in the `[audio]` section. Defaults:
1.0, 1.0, 1.0, 0.7, 0.7. A slider at 0 mutes its bus. The Music bus carries the menu track.

**Menu music.** `MusicPlayer` (`scripts/audio/music_player.gd`) plays `the_ridge_at_noon.mp3` (looped)
on the Music bus while the main menu is open: `MainMenu._ready` starts it with a 1.0 s fade in,
`MainMenu._exit_tree` fades it out over 1.0 s and frees it. The player hangs off the SceneTree root
so the fade outlives the menu when a match starts; one exists at a time, and coming back during the
fade-out reuses it. The fade moves the player's own volume, so the Music slider (on the bus) is
unaffected. `Music.enabled` is the kill-switch (off in `test_base`). The track's licence is still to
be re-checked, see CREDITS.md. No in-match music yet.

**Sound events.**

| Event | Sound | Bus | Notes |
|---|---|---|---|
| Rifle shot | `rifle_m16a2` (USMC), `rifle_akm` (OPFOR) | SFX | Positional at the muzzle |
| Launcher shot | `launcher_smaw` (USMC), `launcher_rpg7` (OPFOR) | SFX | Positional |
| Dry fire, reload, switch | `weapon_dry_fire`, `weapon_reload`, `weapon_switch` | SFX | Positional at chest height, also for the local player |
| Tank cannon, helicopter rocket pod, jet cannon, jet bomb release | `tank_cannon`, `heli_rocket_pod`, `jet_cannon`, `jet_bomb_drop` | SFX | Positional |
| Explosion | `explosion_heavy` (radius 12 m or more), `explosion_rocket` (smaller) | SFX | Played in `Explosion.detonate`, so rockets, bombs and tank shells share it |
| Vehicle destroyed | `explosion_heavy` | SFX | Once, when its health runs out |
| Bullet impact | `bullet_impact_sand`, `bullet_impact_metal` | SFX | Metal for vehicles, loose bodies, group `metal` or meta `material = metal`; soldiers have the hit sound instead. Jet cannon impacts play at -6 dB |
| Footstep | `footstep_sand` | SFX | By distance: stride 2.0 m walking, 3.0 m sprinting, 1.4 m crouched (-4 dB more). All footsteps -4 dB (`Sfx.FOOTSTEP_TRIM_DB`). Bots -3 dB and silent beyond 60 m. None airborne, in a vehicle, dead or below 0.8 m/s |
| Soldier hit | `soldier_hit` | SFX | Flat for the local player, positional for bots |
| Soldier death | `soldier_death` (the hit takes at pitch 0.8) | SFX | Flat for the local player, positional for bots |
| Engine loops | `loop_tank_engine`, `loop_hmmwv_engine`, `loop_heli_rotor`, `loop_jet_engine` | SFX | 150 m range on the ground, 250 m in the air. Heard when crewed or moving faster than 1 m/s (rotor: engine power above 0.05; jet: throttle above 0.02 or moving). Volume and pitch follow speed and throttle |
| Menu button press | `ui_click` | UI | Every menu button, kit cards and the settings and match switches. No focus-change sound |
| Local team captures a flag | `flag_captured` | UI | Enemy captures and neutralised flags are silent |
| Resupply complete | `resupply_complete` | UI | For the local player |
| Desert wind | `loop_desert_wind` | Ambience | Flat, -10 dB, random start, plays during a match and stops at round end |

Not done: vehicle enter and exit sounds (the drafts were clipped), in-match music, far and close gun layers,
reverb zones, muffling or ringing under suppression. See the [roadmap](roadmap.md).

---

## 8d. Smoke, dust and fog

None of it has physics or does damage. Fog hides people from bots (below); smoke does not yet. Particles
are procedural soft round sprites (a radial gradient), lit, billboarded and faded where they
meet the ground; nothing is a texture file.

**Smoke and dust bursts.** `FxPool` (one per map, made on first use, group `fx_pool`) keeps a
small ring of one-shot `GPUParticles3D` emitters per kind and moves and restarts one for each
burst, so firing allocates nothing; when every slot of a kind is busy the oldest is reused.
Particles live in world space, so a puff stays where it was made.

| Kind | Made by | Slots | Life | Skipped beyond |
|---|---|---|---|---|
| Explosion smoke: a grey column that rises and spreads | every `Explosion.detonate` (rockets, bombs, tank HE and AP), scaled by the blast radius | 8 | ≈ 7 s | 3000 m |
| Explosion dust: a tan ring thrown out low | the same | 8 | ≈ 3.5 s | 1500 m |
| Impact dust: a small puff off the surface | rifle, tank coax and roof gun, APC gun and jet cannon rounds that hit sand, ground or walls; none off soldiers or metal (the same surface rule as the impact sounds) | 24 | ≈ 1 s | 220 m |
| Muzzle smoke | the tank's main gun, pushed out along the barrel | 6 | ≈ 2.5 s | 1500 m |

**Rocket trails.** A rocket trails smoke from launch (`FxPool.attach_trail`); when it hits, the
trail is left where it is, stops emitting, fades and is freed. A dropped bomb (no speed of its
own) trails none. At most 24 trails at once; past that a rocket flies without one.

**Vehicle dust.** `DustTrail` puts an emitter behind each track of the tank and at the rearmost
wheels of the APCs and the utility vehicle. It throws dust only while the vehicle is on the
ground and moving faster than 1.5 m/s, more the faster it goes (full at 14 m/s), and not when
the camera is more than 900 m away.

**Fog weather.** Coastal fog banks that roll in off the sea and burn off again. `FogWeather` is
the weather, `FogBanks` draws it on the map:
- A weather level (0 clear to 1 thick) eases toward a target re-rolled every 4 to 10 minutes;
  45 % of the rolls are clear spells. The level sets how many banks there may be (at most 5).
- Banks form 150 to 600 m upwind (west) of the middle of the flags, no wider of it than the
  flags reach plus 300 m. Each is a low ellipsoid 350 to 800 m across and 30 to 70 m high that
  drifts east at about 2.5 m/s: it fades in over 1 minute, holds 3 to 6 minutes and fades out
  over 1.5 minutes.
- A match's first roll is always fog, and its first bank forms just upwind of the flags, so the
  first fog arrives within about two minutes.
- Each bank is a `FogVolume` of volumetric fog, seen from outside as a low white wall.
  Volumetric fog is on only while there are banks, and reaches 600 m from the camera. As the
  weather thickens the map's depth fog (the render budget's haze) closes in, to 1 / 1.6 of its
  distances in full fog, and with the camera inside a bank it ends at about 120 m. A pilot's own
  copy of the Environment follows it, pushed out to the 2 km view.
- It works on a copy of the map's Environment, after the time of day: at night the banks are
  dark.
- **Bots can't see through it.** Before a bot soldier or a bot crew's gunner sees anyone, it
  adds up the fog along the line of sight as metres of full-strength fog
  (`FogBanks.blocks_sight`, sampled every 10 m, only over the stretch of the line inside a
  bank, each bank's ellipsoid clipped exactly); past 60 m (`SIGHT_FOG_METRES`) the target is
  hidden. Deep in a bank that is roughly 60 to 100 m of sight, a few metres into its thin edge
  hardly anything. A bot soldier keeps engaging a target it saw in the last 4 s
  (`ENGAGE_MEMORY`), as it does when the target ducks behind a wall.

**Switches.** `FxPool.enabled` turns off every smoke and dust effect, `FogBanks.enabled` the
fog weather (no settings in the UI yet). The suites run without fog (`test_base`); `fx_test`
turns it on.

**Not done yet.** How it all looks has been checked only in headless runs, which draw nothing,
so the sizes, colours and fog densities are first guesses for a play-test. Bots see through
smoke. Still to come: burning wrecks, rotor downwash, smoke grenades, muzzle smoke for
the other guns.

---

## 9. Vehicle spawns

Script: [`vehicle_spawn.gd`](../godot/scripts/game/vehicle_spawn.gd) ·
Test: [`match_test.gd`](../godot/tests/match_test.gd)

A `Marker3D` placed in the map that keeps **one vehicle alive at that spot for whichever
team holds its flag**. It replaced the unused central `VehicleSpawnManager` in Sprint 4.2.

| Export | Default | Notes |
|---|---|---|
| `usmc_vehicle_scene` / `opfor_vehicle_scene` | — | Scene per owning team; if only one is set it is used for both |
| `vehicle_name` | scene name | Node name of the spawned vehicle (e.g. `Tank`, `OPFORTank`) |
| `capture_point` | parent flag | Ownership follows this flag; main-base vehicles point at the base flag |
| `team` | Neutral | Fixed owner, used only when there is no flag |
| `spawn_at_start` | `true` | Spawn on load if the flag is already owned |
| `respawn_delay` | 30 s | After the wreck is removed or an abandoned vehicle is returned |
| `wreck_time` | 4 s | How long a destroyed vehicle stays on show |
| `abandon_time` / `abandon_distance` | 60 s / 30 m | Empty and farther than this from its spawn for this long → returned |

**Rules:**

- Nothing spawns while the flag is neutral; once a team holds it, that team's vehicle
  appears.
- A vehicle already in the field is never taken away when its flag changes hands; only the
  *next* spawn follows the new owner.
- Occupied vehicles are never treated as abandoned.
- The vehicle is added as the marker's child with `top_level = true`, so vehicle scripts
  that use `transform.basis` keep working in world space.
- Signals: `vehicle_spawned(vehicle)`, `vehicle_removed(reason)` with `"destroyed"` or
  `"abandoned"`.

**On the test map** (both teams use the same vehicle scenes for now; the `Humvee` nodes are
the utility vehicle):

| Spawn | Vehicle | Owner | `respawn_delay` |
|---|---|---|---|
| `HelicopterSpawn` | `Helicopter` | USMC base | 45 s |
| `HumveeSpawn` | `Humvee` | USMC base | 30 s |
| `TankSpawn` | `Tank` | USMC base | 60 s |
| `JetSpawn` | `Jet` (runway threshold) | USMC base | 45 s |
| `OPFORTankSpawn` | `OPFORTank` | OPFOR base | 60 s |
| `OPFORHumveeSpawn` | `OPFORHumvee` | OPFOR base | 30 s |
| `AlphaHumveeSpawn` | `AlphaHumvee` | Alpha (whoever holds it) | 30 s |
| `APCSpawn` | `APC` (AAVP7A1) | USMC base | 60 s |
| `OPFORAPCSpawn` | `OPFORAPC` (BTR-60PB) | OPFOR base | 60 s |

---

## 10. Helicopter

Script: [`helicopter_controller.gd`](../godot/scripts/vehicles/helicopter_controller.gd) ·
Scenes: [`helicopter.tscn`](../godot/scenes/vehicles/helicopter.tscn) (USMC **AH-1W**),
[`helicopter_opfor.tscn`](../godot/scenes/vehicles/helicopter_opfor.tscn) (OPFOR, the first
prototype's look until it gets its own helicopter) ·
Tests: [`handling_test.gd`](../godot/tests/handling_test.gd),
[`helicopter_crew_test.gd`](../godot/tests/helicopter_crew_test.gd)

`RigidBody3D`, 5,000 kg, health 300, a crew of two. The USMC's is the AH-1W as flown in 1991,
built in code by [`ah1w_model.gd`](../godot/scripts/vehicles/ah1w_model.gd) (through the scene's
`code_model`, with [`low_poly_builder.gd`](../godot/scripts/vehicles/low_poly_builder.gd)): the
slim tandem fuselage (gunner in front, pilot behind and higher), stub wings with a rocket pod
and a TOW launcher a side, twin engines, the swept fin with the tail rotor on its right, skids,
a two-blade main rotor and the three-barrel 20 mm in a chin turret. Five meshes (body, main
rotor, tail rotor, turret, gun), one draw call each, ≈ 970 triangles, at the real 13.67 m
fuselage, 0.97 m wide, 3.28 m across the stub wings, a 14.6 m main rotor and a 2.97 m tail
rotor. A second box covers the tail boom and fin as a hitbox; the centre of mass (0, 0.1, 0.5)
and inertia are pinned to the main box's values, so the flight is unchanged.

- **Seats:** 0 pilot, 1 gunner, through the APC's seat API (`free_seat`, `occupy`, `leave`,
  `change_seat`, `can_enter`, `seat_of`, `crew_count`, `occupant_changed`). `E` takes the pilot's
  seat first; keys `1`–`2` change seat. Anyone may board an empty helicopter; once crewed, only
  the crew's team. The keys and mouse reach the controls of the seat a person holds (`is_bot`
  false), so a gunner alone can neither start the rotor nor fly. A crew member killed aboard
  frees the seat; a wreck takes nobody and flies nothing.
- **Rotor spin-up:** a stopped rotor takes `rotor_spin_up_time` = 5 s to come up to speed once a
  pilot is aboard (`rotor_rpm` 0 → 1). Until then the engine follows the rotor at idle
  (`idle_thrust_fraction × rotor_rpm`), the collective does nothing and the cyclic and tail rotor
  have only the rotor's share of authority: idle thrust is below the weight even in ground
  effect, so it cannot lift off. The pilot's HUD shows `Pilot · rotor spinning up NN %`. With no
  pilot the rotor runs down over 20 s, so a pilot who hops out and back in is at speed again at
  once.

- **Collective & engine spool:** `max_thrust = 85 kN` (≈1.73 thrust-to-weight),
  `idle_thrust_fraction = 0.42`, `engine_spool_rate = 1.2/s`. Holding `W` spools power to
  1.0; `S` sets the collective to −0.35, which drops target power to half of idle (0.21).
  Thrust acts along the body's +Y.
- **Ground effect:** a 500 m downward ray (World layer) gives `altitude_agl`; below 15 m,
  thrust scales up to 1.25×.
- **Cyclic (pitch & roll):** mouse motion (`cyclic_sensitivity = 0.015` × the player's
  multiplier, invert Y flips pitch; clamped ±1, decays to 0 when the mouse stops) → torques
  of 65 kNm (pitch) and 55 kNm (roll).
- **Tail rotor:** `A` / `D` → 35 kNm yaw torque.
- **Stability & drag:** quadratic drag (0.35); angular damping
  `−angular_velocity × 1.4 × mass`; gentle auto-level (4,500) when the cyclic is centred and
  tilt exceeds 0.08 rad.
- **Pilot's rockets:** `LMB` in the pilot's seat fires unguided rockets (`RocketProjectile`)
  alternately from the `rocket_pods` (the AH-1W's inboard pods, (±0.98, −0.05, −0.7)) every
  0.22 s, inheriting the helicopter's velocity. The pilot is credited for each rocket (see
  [Explosions](#7-health--damage)).
- **Gunner's chin gun:** the mouse turns the turret ±100° and elevates the gun from −50° to
  +10° (the real turret's limits); `LMB` fires the 20 mm: hitscan 1 km along the barrels, 18
  damage every 0.082 s (≈ 730 rounds a minute), 0.006 rad spread, heavy, tracer in the team
  colour, credit to the gunner. The gunner's chase camera swings and dips with the gun; the
  sight view (`V`) sits on the gun.
- **Camera:** the pilot's chase camera at (0, 5, 17); the cockpit views at the pilot's and
  gunner's eyes.

**Measured handling** (`handling_test.gd`, identical on Godot Physics and Jolt): climbing at
20.7 m/s after 4 s of full collective from the ground; hands-off from the top of the climb it
sinks 10 m in 3 s (idle thrust is below its weight); full yaw ≈ 61°/s after 2 s; nose held 10°
down with full collective, 6.1 m/s forward after 4 s.

---

## 11. Utility vehicle

Script: [`humvee_controller.gd`](../godot/scripts/vehicles/humvee_controller.gd) ·
Scene: [`humvee.tscn`](../godot/scenes/vehicles/humvee.tscn) ·
Test: [`handling_test.gd`](../godot/tests/handling_test.gd)

`VehicleBody3D`, 2,400 kg with the centre of mass lowered to (0, −0.35, 0) (about 0.43 m
above the ground), health 200, four `VehicleWheel3D`s (radius 0.46 m). Shown in game as
"Utility Vehicle" (the script and scene still use the internal name `Humvee`).

**Suspension and tyres** (the same on all four wheels, set in `humvee.tscn`):

| Wheel property | Value | Notes |
|---|---|---|
| `suspension_stiffness` | 30 | × the body's mass per metre: ≈ 8 cm of sag at rest, ≈ 1.7 Hz bounce |
| `damping_compression` / `damping_relaxation` | 1.5 / 5.5 | Soft on compression, firm on rebound, as real dampers are. Bumps and the creases of a faceted hill are soaked up instead of kicking the body into roll (crossing a diagonal crease at 15 m/s: 218 °/s² of roll acceleration, against 419 at the earlier 4.0 / 4.5, which felt like a hard edge in hilly corners), and the roll still settles after a turn without overshooting |
| `suspension_max_force` | 30,000 N | ≈ 5 × a wheel's share of the weight. At the 6,000 N default the springs were already at the limit at rest (5,890 N each), so the body had no roll or pitch stiffness: it rocked like a boat and could stay tilted after a turn |
| `wheel_roll_influence` | 1.0 | Tyre side forces act at the contact patch, below the centre of mass, so the body leans out of a turn. At the 0.1 default they acted 0.28 m above the lowered centre of mass and it leaned 13.5° into the turn |
| `wheel_friction_slip` | 1.2 | About 1.2 g of grip: full lock above ≈ 8 m/s slides wide, and a hard throw at speed skids instead of gripping at 1.6 g (the 10.5 default) |
| `wheel_rest_length` / `suspension_travel` | 0.22 / 0.2 m | |

- `W` / `S`: engine force 3,200 forward, 0.65× in reverse. The front is −Z like every other
  vehicle, but `VehicleBody3D`'s engine pushes toward +Z, so forward throttle is a negative
  `engine_force`. (Until the Jolt PR it wasn't, and `W` drove it tail first.)
- `A` / `D`: front-wheel steering up to 0.45 rad, eased at 3.5 rad/s; `A` turns left.
- `Space`: handbrake (80). Empty utility vehicles hold a resting brake of 15.
- No weapons; one seat (driver); chase camera at (0, 2.8, 7.5).

**Measured handling** (`handling_test.gd`, Jolt): 0 → 15 m/s in 3.3 s, 33.6 m/s after 10 s
at full throttle; the handbrake stops it from 15 m/s in 12.4 m; full steer from 10 m/s yaws at
78°/s and scrubs the speed to ≈ 8.4 m/s; in that turn it leans 3.5° out of the turn with all
four wheels down, and once the steering is released the roll is back within 0.5° of level in
1.0 s without swinging past level (the time is the slide recovering, not a bounce). At most
0.7° of pitch under throttle or the handbrake. Wheels at the real M1025's 3.3 m wheelbase and
1.82 m track since its model (2026-12-09); before, on a 2.9 m × 2.1 m stance, it leaned 2.6°,
and a probe then found the same ≈ 2.5° in a slalom and in a full-lock throw at 20 m/s (which
slides down to ≈ 10 m/s), with all four wheels down.

Before the suspension fix: 3.4 s, 32.4 m/s, 11.9 m, 89°/s at a steady 10 m/s (1.6 g),
13.5° of roll *into* the turn that stayed at ≈ 12° the other way after the turn, 6.9° of
pitch that stayed after accelerating, and two wheels off the ground in the 20 m/s throw.

---

## 12. Tank

Script: [`tank_controller.gd`](../godot/scripts/vehicles/tank_controller.gd) ·
Scene: [`tank.tscn`](../godot/scenes/vehicles/tank.tscn) ·
Tests: [`handling_test.gd`](../godot/tests/handling_test.gd),
[`tank_crew_test.gd`](../godot/tests/tank_crew_test.gd)

`RigidBody3D`, 62,000 kg, health 500 behind tank armour (see [Armour](#7-health--damage): rifles never, heavy rounds 50 hits, a rocket 4 / 2 / 1 on the front / side / rear). Destroyed, it blows up, killing everyone within 5 m, and stays a scorched wreck nobody can board. Shown in game as "Main Battle Tank".

**Tracks as forces.** The hull and track boxes have a frictionless `PhysicsMaterial`, and the
body's damping is replaced with 0, so neither ground friction nor damping decides how the tank
moves. (Until the Jolt PR the default friction of 1.0 held 62 t with about 600 kN against 220 kN
of drive: the tank never moved.) While a downward ray (World layer, 1 m below the hull origin)
finds the ground, the controller applies the tracks as forces at the centre of mass, so turning
and braking don't tip the hull. An empty tank keeps its brakes on.

| Parameter | Value | Notes |
|---|---|---|
| `drive_force` | 330,000 N (≈ 0.54 g) | Pull at low speed; enough to climb ≈ 30° |
| `engine_power` | 1.1 MW (≈ 1,500 hp) | Above ≈ 3.3 m/s the pull is `engine_power / speed` |
| `max_speed` / `max_reverse_speed` | 17 / 7 m/s (≈ 61 / 25 km/h) | Governed: the pull fades over the last 1 m/s; downhill the brakes hold the limit |
| `brake_force` | 400,000 N (≈ 0.65 g) | Off the throttle, or with the throttle against the direction of travel (`S` while rolling forward brakes, then reverses). Brings the tank to a stop and holds it against gravity on a slope |
| `track_grip` | 0.9 × weight | Most sideways force: cancels sideways slip at `lateral_grip_rate` (8/s) and gravity across a slope |
| `pivot_turn_rate` / `max_speed_turn_rate` | 30 / 15 °/s | Turn rate commanded at full steer, falling linearly with speed. `A` turns the nose left |
| `turn_torque` | 400,000 Nm | Most yaw torque the tracks give; `turn_response` (6/s) sets how hard they chase the commanded rate |
| `angular_damping_factor` | 4.5 | Pitch and roll damping |
| Upright torque | 15 × mass | Keeps the hull upright |

**Measured handling** (`handling_test.gd`, Jolt): 16.4 m/s after 8 s of full throttle
(0 → 10 m/s in 3.1 s, top speed 17 m/s); full steer at that speed turns at 15.2°/s; off the
throttle it stops from 16.8 m/s in 21.8 m; pivot turn 30°/s; no measurable roll or pitch on
flat ground; an empty tank on a 20° slope, nose 45° off the fall line, doesn't move. A probe
also found it holds on 25° facing up, down or across, and climbs 25° from a standstill.

**Turret & barrel:** mouse X turns `TurretPivot` (`turret_mouse_sensitivity = 0.0018` × the
player's multiplier); mouse Y elevates `BarrelPivot` within −5°…+15° (invert Y flips it).
Both are plain `Node3D`s, not simulated.

**Main gun:** hitscan from `Muzzle` (1,800 m, every 3.5 s, ray mask World + Players + Vehicles).
At the impact it detonates an [`Explosion`](#7-health--damage) credited to the driver. Two shells,
20 of each (`he_capacity`, `ap_capacity`); `B` switches, and the HUD shows `Driver · [HE] 20 · AP 20`
(the loaded one in brackets). With none of the loaded kind left the gun is dry.

| Export | Default | Notes |
|---|---|---|
| `cannon_damage` | 250 | HE direct hit: kills any soldier; on armour it's an HE hit (16 / 8 / 4 to kill a tank) |
| `splash_radius` | 5 m | HE |
| `splash_infantry_damage` | 200 | At the impact, falling off to 0 at the radius: kills within ≈ 2.5 m of a soldier's centre |
| `splash_vehicle_damage` | 40 | Same falloff; HE barely scratches armour |
| `splash_impulse` | 15,000 N·s | Push for rigid bodies |
| `ap_damage` | 300 | AP direct hit; on armour it's an AT hit, like a rocket (tank 4 / 2 / 1, APC 2 / 1 / 1) |
| `ap_splash_radius` / `ap_splash_infantry_damage` | 1.5 m / 60 | AP barely splashes |

A visual `CannonShell` tracer flies at 580 m/s and disappears at the impact point.

**Refill:** parked (under 1 m/s) inside the zone of a flag or base its crew's team holds, the tank
takes on one shell every 2 s (`refill_interval`), the loaded kind first. An empty tank takes
on nothing.

**Recoil:** each main-gun shot pushes the hull back along the gun at 2 m/s; the brakes stop it in
about 0.3 m. The hull and turret also rock on a `Suspension` node (built in `_ready`, carrying
`HullMesh` and `TurretPivot`): the gun side lifts ≈ 1.2° and settles in about a second (a damped
spring, `ROCK_SPRING` 60/s², `ROCK_DAMPING` 6/s). The rock is visual, not the body's: a rigid hull
flat on the ground can't pitch without digging its far edge in, and Jolt's contacts take out
any spin.

**Coaxial machine gun:** the driver's right mouse fires a 7.62 mm beside the main gun at the
crosshair (`get_aim_point()`): 22 per round every 0.09 s, 800 m, small arms (nothing on armour).

**Crew: driver and roof gunner.** Two seats; `E` takes the driver's seat first, `1` / `2` move
between them (see [APC](#15-apc) for the shared seat API: `free_seat`, `occupy`,
`leave`, `change_seat`, `occupant_changed`). An empty tank takes any team; a crewed one only the
crew's team. The tank's `team` and `occupant` come from the driver, or the roof gunner alone.

- **Roof gunner:** an exposed 12.7 mm on the turret roof (`RoofGunYaw` / `RoofGunPitch` under
  `TurretPivot`), turning with the turret plus its own yaw (all round) and pitch (−10°…60°).
  The mouse aims it (`roof_mouse_sensitivity` 0.0022), the left mouse fires: 34 per round every
  0.11 s, 1.2 km, heavy. Its camera mounts (`RoofChaseMount`, `RoofSightMount`) ride on the gun.
- **Exposed:** the gunner shows head and shoulders out of the hatch, a `SeatHitbox`
  (an `AnimatableBody3D` on the Players layer while the seat is taken, off and hidden while
  it's free). `Damage.deal` on it hits the gunner (`damage_target()`), not the tank, so rifles
  can pick the gunner off.
- **Destroyed:** everyone aboard dies with the tank.

**Thin barrel and offset eye:** the barrel is a 0.34 m cylinder (it was a 0.75 m box) with a bore
evacuator and muzzle brake. The gunner's eye sits 0.8 m right of the barrel axis, 0.8 m above it and 0.4 m behind
the barrel pivot (near the turret front), so the barrel is off to the left of the crosshair and the
turret roof only meets a look-down steeper than about 50°. Parallax correction: `get_aim_point()` casts the
sight line (eye looking along the gun) at World + Players + Vehicles (far end at `cannon_range`; a
hit behind the muzzle is ignored), and `get_shot_direction()` aims the shell from `Muzzle` at that
point, so in the sight view (V) shots land on the crosshair at any range. The chase camera is fixed
behind the turret and does not follow the barrel's elevation, so its centre is not the aim point.
Test: `tank_view_test.gd` (sight view only).

**Seat & camera:** driver seat at (0.8, 1.9, −1.4); chase camera at (0.8, 3.5, 9). The roof gunner's
eye is behind the roof gun. The camera
follows the turret, not the hull: `get_camera_mount(chase)` hands `PlayerController` a mount
on the turret, and the camera rides on it.

- **Chase camera** (default): on `ChaseCameraMount` under `TurretPivot`. It turns with the
  turret, so you look where the gun points while the hull turns (or drives) underneath. It
  does not follow the barrel's elevation, so the horizon stays put as you elevate (the barrel
  is in view).
- **Sight camera** (`V`): on `SightCameraMount` under `BarrelPivot`, at the seat position. It
  turns and elevates with the gun, so the screen centre is the line of fire.
- Both mounts are children of the turret, so the turret stays the authority: no smoothing and
  no lag. Their frames match the hull's with the turret centred and the barrel level, so the
  seat and chase offsets keep their hull coordinates and swing with the turret from there.
  Leaving the tank puts the camera back on the soldier as before.
- The turret is **stabilised** while the tank is crewed (`turret_stabilized = true`): the
  hull's change of heading is taken off the turret's angle each tick, so the gun and the camera
  hold their world heading while the hull turns; only the mouse turns the turret. An empty
  tank's turret stays fixed to the hull.

---

## 13. Jet

Script: [`jet_controller.gd`](../godot/scripts/vehicles/jet_controller.gd) ·
Scene: [`jet.tscn`](../godot/scenes/vehicles/jet.tscn) ·
Test: [`jet_flight_test.gd`](../godot/tests/jet_flight_test.gd)

`RigidBody3D`, 12,000 kg with explicit `inertia = (60000, 80000, 20000)`, health 250. Three
sphere colliders act as landing gear, with a zero-friction airframe material (tyre grip and
braking are applied in code). Damping modes are set to **replace**, so the project-default
0.1/s damping does not add phantom drag. Shown in game as "Multirole Fighter".

**Aerodynamics** (per physics tick):

| Force | Model | Defaults |
|---|---|---|
| Thrust | `max_thrust × throttle` along −Z | 150 kN (TWR ≈ 1.27); `W` / `S` ramp throttle at 0.6/s |
| Lift | `lift_factor × v² × CL`, perpendicular to airflow | `CL = 5.0 × (AoA + 2°)`; stall at 16°, lift falls to 35 % past it |
| Drag | `2.6 × v²` + `0.12 × lift × CL` (induced) | Top speed ≈ 240 m/s; hard turns bleed energy |
| Sideslip | Lateral velocity decays at 2.5/s × (v / 110) | |

**Fly-by-wire (rate command):** the mouse moves a self-centring virtual stick
(`mouse_sensitivity = 0.012` × the player's multiplier; invert Y flips pitch). The stick
commands a body rotation *rate* (pitch 1.2, roll 3.0, yaw 0.45 rad/s at 110 m/s, scaled by
`(v/110)²`). Torque = `inertia × (target − current) × 6`. On top of that:

- **AoA limiter** (arcade assist, on by default): pitch command is capped so AoA stays under
  90 % of stall.
- **Auto-trim** (stick-free): holds the AoA needed for a straight flight path
  (`1 g × cos γ / cos bank`). When the jet is too slow to reach it, the nose falls through
  and it recovers speed on its own.
- **Weathervane** yaw stability and **nose-drop** when stalled.

**Measured envelope** (`jet_flight_test.gd`, identical on Godot Physics and Jolt): liftoff
≈ 363 m / 9.5 s; 300 m AGL at 160 m/s after 20 s; hands-off cruise ≈ 139 m/s at 40 %
throttle; hard turn ≈ 137° in 6 s while bleeding ≈ 40 m/s (140 → 101 m/s).

**Weapons:** 20 mm hitscan cannon (`LMB`, alternating barrels, tracers) and free-fall bombs
(`RMB`, 4 carried, one rearms every 10 s) — damage in [Health & damage](#7-health--damage).

**Ground:** `Space` applies the wheel brakes (60 kN).

**Damage:** a crash is a velocity change (as a vector, so it also catches shallow and flat
impacts that keep most of the speed) of more than `crash_delta_v` (15 m/s) within
`crash_window` (0.15 s) while the airframe touches something (`contact_monitor`). Jolt spreads
an impact over several ticks, so a one-tick check misses it; the contact condition keeps hard
turns, stalls and explosion pushes out. Each impact costs 40 + 12 per m/s beyond the
threshold, charged once as the change grows. Measured on Jolt: a 45° dive into the ground at
120 m/s is an 89 m/s change and a 20° dive at 150 m/s 53 m/s (both destroy the jet, 250 hp); a
flat 30 m/s sink is ≈ 30 m/s (≈ 225 damage); landings at 2 / 8 / 12 m/s sink are 0.7 / 6.8 /
11.5 m/s (no damage). On death the jet loses thrust and controls; any occupant is killed and
ejected.

---

## 14. Maps

Maps are listed in [`maps.gd`](../godot/scripts/game/maps.gd) (`Maps.ALL`: id, name, scene,
description); the main menu's *Play* panel shows them in that order, the first is the default.

| Id | Name | Scene | What it is |
|---|---|---|---|
| `test_desert` | Test Desert | `test_desert.tscn` | Flat 8 km box, bases 430 m apart, two neutral flags; what most suites run on, so its layout is pinned by the tests |
| `graybox_desert` | Desert Outpost | `graybox_desert.tscn` | The first real layout (Sprint 4.4 graybox), below |

### Desert Outpost (graybox)

Scripts: [`graybox_terrain.gd`](../godot/scripts/maps/graybox_terrain.gd),
[`graybox_buildings.gd`](../godot/scripts/maps/graybox_buildings.gd),
[`graybox_cover.gd`](../godot/scripts/maps/graybox_cover.gd) ·
Test: [`graybox_map_test.gd`](../godot/tests/graybox_map_test.gd)

North (−Z) is OPFOR, south (+Z) USMC. The layout is point-symmetric about the town (turned
180° it maps onto itself), except that USMC has the airfield and OPFOR a second tank, the
Quarry flag sits in a 5 m pit where Oasis is flat, and the hills next to them differ slightly.
`MapArea`: 2600 × 4000 m centred on the origin. It is sized to play on foot while there are no
bots: bases 2.8 km apart, every flag within 1 km of its neighbours.

| Flag | Position (x, z) | Ground | At start | Around it | Vehicles |
|---|---|---|---|---|---|
| USMC Base | (0, 1400) | 0 m | USMC, uncapturable | 5 base buildings, helipad, runway 450 m east (z 1000–1900) | Helicopter, Jet, Tank, 2 utility vehicles, 2 AAVP7A1 |
| Depot | (−150, 700) | +6 m | **USMC** | Walled compound 80 × 80 m, gates north and south | Utility vehicle |
| Quarry | (−650, −100) | −5 m (pit) | neutral | Sheds | Utility vehicle |
| Town | (0, 0) | 0 m | neutral | Town of 6 × 6 lots (≈ 20 buildings) around a 34 m square | — |
| Oasis | (650, 100) | 0 m | neutral | Hamlet | Utility vehicle |
| Ridge | (150, −700) | +6 m | **OPFOR** | Walled compound 80 × 80 m, gates north and south | Utility vehicle |
| OPFOR Base | (0, −1400) | 0 m | OPFOR, uncapturable | 5 base buildings, helipad | Helicopter, 2 Tanks, 2 utility vehicles, 2 BTR-60PB |

Every flag and base has one spawn point 12–18 m from the flag. Vehicles at a flag spawn for
whoever holds it, so at the start USMC also has the Depot's and OPFOR the Ridge's.

**Distances** (the routes cover is scattered along; both bases are 1,400 m from the Town):

| Route | m | Route | m |
|---|---|---|---|
| USMC Base – Depot | 716 | Town – Quarry / Oasis | 658 |
| Depot – Town | 716 | Town – Ridge | 716 |
| Depot – Quarry | 943 | Quarry – Ridge | 1,000 |
| Depot – Oasis | 1,000 | Oasis – Ridge | 943 |
| Ridge – OPFOR Base | 716 | Base – Base | 2,800 |

**Tickets:** 7 flags (bases included) at `bleed_rate = 2.0`: 0.29 ticket/s per flag of lead.
At the start each team holds two (base + forward flag), so nothing bleeds. A one-flag lead
drains 300 tickets in ≈ 17 min, all five flags (1.43 ticket/s) in ≈ 3.5 min.

**Terrain** (`GrayboxTerrain`, the `Terrain` node): a 2049 × 2049 grid, 2 m apart (4,096 m
square, ≈ 8.4 M triangles), built at load (≈ 2.7 s headless on an M2 with the four detail levels, 1.9 s before them) from the
shape lists in the scene, then a flat frame out to 8 km. Mesh and `HeightMapShape3D` share the
heights and the triangle split. The mesh is cut into chunks of 64 × 64 cells, and each chunk has
four detail levels (every 1st, 2nd, 4th and 8th vertex) that the renderer swaps by distance
(visibility ranges, switching at 250, 500 and 900 m from the chunk centre, with 10 m of
hysteresis): the full grid near the camera, 16 m facets far off, in the haze. A coarse level
strays from the true ground by at most 0.3 m (4 m facets), 0.8 m (8 m) and 2.4 m (16 m). A skirt hangs from every chunk
edge to hide the slits between levels. The ground casts no shadow. Normals come from the whole
grid, so chunk edges match. History:
the first cut was 8 m apart, and in a play-test the creases between its facets jolted the
utility vehicle into roll on the hills (4 m roughly halved the jolt); 2 m then played smoothly.
It needs Jolt: on Godot Physics some vehicles fell through a heightfield this size. Hills are capsules
(a point, or a segment for a ridge) with profile `height × (1 − (d / radius)²)²`; the steepest
slope is ≈ atan(1.54 × height / radius). Pads then flatten bases, flags and the runway.

**Render budget** (`RenderBudget`, 2026-12-08): what a frame may draw, set the way 2003-era
engines set it, so the game runs on integrated graphics (a laptop on Intel graphics ran master at
5–10 fps looking at the horizon). The camera sees 1,200 m; depth fog starts at 300 m and has
swallowed everything, the sky included, by 1,150 m (curve 2: clear to the middle distance), so
the edge of the world never shows. In a jet or helicopter the camera sees 2,000 m with the haze
pushed out to match, on a copy of the Environment that the camera alone carries. Sun shadows
reach 150 m in two splits (atlas 2048, soft filter very low); FXAA replaces MSAA; no SSAO.
The fog banks' volumetric fog runs on a 48 × 48 × 32 grid (Godot's default is 64 × 64 × 64:
2.7 times the cells, for no visible difference on banks this soft).
Soldiers drop their small parts (boots, hands, gear details) beyond 60 m; the shoulder patch
stays. Measured on an M2 at 5760 × 3240 looking from the USMC base across the map: 4.48 M
primitives and 27 ms a frame before, 0.20 M and 12 ms after; from 300 m up with the pilot's
2 km view, 3.9 M and 46 ms before, 0.15 M and 13 ms after.
Night pulls the haze in to 150–800 m.

| Shapes (each also mirrored through the town) | Radius | Height | Steepest |
|---|---|---|---|
| Broad hills at (−600, 650), (900, 800), (−750, 1500) | 320, 260, 250 m | 30, 35, 40 m | 8–14° |
| Mid hills at (350, 400), (−350, 300) | 140, 110 m | 22, 20 m | 14–16° |
| Knolls by the Quarry (14 m, 10 m) and the Oasis (12 m, 8 m) | 60–70 m | 8–14 m | 12–17° |
| Steep ridges: (−380, 1100)–(−250, 900), (120, 330)–(260, 180), (−600, 330)–(−800, 520) | 28–35 m | 12–16 m | 33–36° (cover, not for driving) |
| Wadis: (−1150, 350)–(−800, 200)–(−450, 220), (−450, 480)–(100, 450) | 35–40 m | −5, −6 m | 12–13° |

| Pad | Radius + blend | Height |
|---|---|---|
| Bases | 150 + 100 m | 0 |
| Runway (450, 1000)–(450, 1900) | 45 + 80 m | 0 |
| Depot, Ridge | 60 + 50 m | +6 m |
| Town | 120 + 70 m | 0 |
| Quarry / Oasis | 55 + 40 m | −5 m / 0 |

Measured: every straight route above stays ≤ 16.3° (the test allows 25°, about what the
utility vehicle and tank should climb); where shapes overlap the ground reaches ≈ 41°; heights
run from −12 m (two wadi segments meet) to +40 m.

**Buildings** (`GrayboxBuildings`, nodes named `Buildings…`): a grid of lots around the
node; each lot gets a box building (45–75 % of the lot, 1–3 floors of 3.5 m) from a fixed seed,
some of them hollow one-room shells with a 2.2 × 2.6 m door. No building within the
`clear_radius` square, within 8 m of a flag, spawn point or vehicle spawn, or on ground that
varies more than 2.5 m. A compound adds a 2.6 m perimeter wall with 10 m gates. In all ≈ 60
buildings, a third of them enterable.

**Cover** (`GrayboxCover`, the `Cover` node): along every route of ≤ 1.1 km, one candidate
every 40 m, up to 70 m to either side: rocks (45 %), earth berms (25 %, 12–22 m long, across
the route), sandbag walls (18 %) and concrete bunkers (12 %). Nothing on a pad, within 25 m of
a flag or spawn, inside a town or compound, or within 12 m of other cover: ≈ 130 pieces,
tilted to the slope and sunk into the ground.

To retune, edit the lists and numbers in `graybox_desert.tscn` (or the inspector); the
markers sit on pads at known heights, so move a flag together with its pad, spawns and
vehicle spawns. `graybox_map_test.gd` checks the result.

---

## 15. APC

Script: [`apc_controller.gd`](../godot/scripts/vehicles/apc_controller.gd) ·
Scenes: [`apc_aavp7a1.tscn`](../godot/scenes/vehicles/apc_aavp7a1.tscn) (USMC **AAVP7A1**, 12.7 mm MG),
[`apc_btr60pb.tscn`](../godot/scenes/vehicles/apc_btr60pb.tscn) (OPFOR **BTR-60PB**, heavy MG) ·
Test: [`apc_test.gd`](../godot/tests/apc_test.gd)

An armoured personnel carrier for each side, one script, and deliberately unlike each other: the
USMC **AAVP7A1** amphibious assault vehicle, tracked, as the Marines drove it in 1991 (no applique
armour yet), and the OPFOR **BTR-60PB**, an 8×8 with its own low-poly scene meshes. The
AAVP7A1's look is built in code by
[`aavp7a1_model.gd`](../godot/scripts/vehicles/aavp7a1_model.gd) (through the scene's
`code_model`, with [`low_poly_builder.gd`](../godot/scripts/vehicles/low_poly_builder.gd)): three
meshes, one draw call each (hull with tracks, six road wheels a side, sprocket and idler; the
weapon station front right; its 12.7 mm MG and 40 mm grenade launcher), 7.94 m long, 3.27 m wide,
the roof at 2.42 m and the weapon station's top at 3.08 m, the real vehicle's figures. Tested in
[`aavp7a1_model_test.gd`](../godot/tests/aavp7a1_model_test.gd).

Both drive the same way for now: a
`VehicleBody3D` tuned like the utility vehicle (§ 11) but heavier: 12,000 kg (the real AAVP7A1
weighs about 23 t; to tune after a play-test), centre of mass at
(0, −0.45, 0), health 350 (armour: two rockets on the front, one on the side or rear; rifles do nothing), eight `VehicleWheel3D`s on four axles (radius 0.6 m,
the front axle steers, all eight drive; on the AAVP7A1 they are hidden under the tracks, so it
steers like a wheeled vehicle, without pivot turns), stiffness 14, dampers 1.0 / 4.0, `suspension_max_force`
75,000 N (≈ 5 × a wheel's share of the weight), friction slip 1.3, roll influence 1.0.

| Behaviour | Value (measured on flat ground, Jolt) |
|---|---|
| Top speed | BTR-60PB 25 m/s (90 km/h); AAVP7A1 20 m/s (72 km/h, its real road speed); governed over the last 3 m/s; reverse 8 m/s |
| 0 → 15 m/s | ≈ 5.7 s (5,200 N per wheel) |
| Steering | 0.5 rad at a standstill, 0.16 rad at top speed; full lock at speed turns ≈ 18°/s with ≈ 2° of roll |
| Brakes | `max_brake_force` 250 (≈ 1 g): ≈ 22 m from 23 m/s. Brake values are impulses per wheel per tick, so deceleration ≈ force × 8 × 60 / mass |
| Parked or driverless | brake 100: it stays put on a slope; coasting with a driver brakes lightly (12) |

**Seats:** 0 driver, 1 gunner (the turret), 2–5 passengers (inside; they fire nothing).
`seat_count` is 6. One API for humans and bots, none of it needs `Input`:

| Call | Notes |
|---|---|
| `free_seat() -> int` | First free seat (driver first), `-1` when full or wrecked |
| `occupy(soldier, seat) -> bool` | False for the wrong team, a taken or bad seat, a soldier already aboard, a wreck |
| `leave(soldier)` | No-op when not aboard; a soldier who leaves the tree leaves the seat |
| `change_seat(soldier, seat) -> bool` | Moves a soldier aboard to a free seat; false when not aboard, out of range, taken, their own seat, or a wreck |
| `is_full()`, `crew_count()`, `seat_of(soldier)`, `can_enter(soldier)` | |
| `occupants: Array[Node3D]` | One entry per seat, `null` when free |
| `occupant_changed(seat, soldier)` | `soldier` is `null` when a seat was vacated |
| `drive(throttle, steer, brake)` | Driver controls for a bot, −1..1 / −1..1 (left positive) / 0..1; held until the next call. Ignored while a person drives |
| `aim_at(point)`, `is_aimed(tol)`, `fire_gun() -> bool` | The gunner seat for a bot: the turret slews onto a world point (1.6 rad/s yaw, 1.0 rad/s elevation); `fire_gun` honours `gun_interval` |
| `set_turret(yaw, pitch)` | Direct set; yaw wraps with no stop, elevation −8° … +40° |

Only the owning team may board (`owner_team`: AAVP7A1 USMC, BTR-60PB OPFOR); the interaction
prompt does not appear for the other team and `enter_vehicle` returns `-1`. While nobody is
aboard `team` is `NONE`, like every vehicle, so an empty APC can be shot by anyone.

**People:** `E` takes the first free seat (driver, then gunner, then a passenger place) and `E`
leaves. The number keys `1`–`6` move a person to that seat when it is free
(`change_seat(soldier, seat) -> bool`, also open to bots; `PlayerController.change_seat(seat)`
moves the camera along), so a person alone can man the gun. A person driving uses the move keys (`W` / `S` / `A` / `D`) and `Space` as the
brake; `V` toggles the chase camera as for any vehicle. A person in seat 1 turns the turret and
elevates the gun with the mouse and fires with the fire button (held: automatic); the gunner's
chase camera rides on the turret and the sight view (`V`) on the gun. The turret is not
stabilised: it turns with the hull. Passengers see the chase view only (and a seat view inside
the hull). The HUD vehicle panel shows `AAVP7A1` / `BTR-60PB` with the person's seat under the
speed, followed by `keys 1–6: seat`. Anyone seated through the API who is not a person (a bot) is driven through the calls
above; whether a seat is held by a person is decided by `is_bot` on the soldier.

**Gun:** hitscan along the barrel from the muzzle, ray mask World + Players + Vehicles, credit
to the gunner. AAVP7A1 (12.7 mm machine gun): 18 damage, 0.11 s, 0.006 rad spread; its 40 mm grenade
launcher is modelled but does not fire yet. BTR-60PB (14.5 mm): 22 damage, 0.10 s, 0.009 rad.
Sound is the jet cannon's at −5 dB (a placeholder until an APC cannon sound is cut); the tracer
is the shared `TracerPool` streak (USMC red, OPFOR green).

**Destruction:** the hull's `HealthComponent` dies → the wreck stays dark (every mesh scorched),
no one can board, nothing drives or fires; anyone aboard dies (people through
`PlayerController._on_vehicle_destroyed`, others killed by the APC itself, credited to the
attacker), `VehicleEngineAudio` plays the heavy explosion. The `VehicleSpawn` removes the wreck
after `wreck_time` and respawns a fresh APC after `respawn_delay` (60 s). The engine is the
utility vehicle's loop at a lower pitch (`VehicleEngineAudio.Kind.APC`).

**Spawns:** one per team at its main base on the test desert (`APCSpawn`, `OPFORAPCSpawn`), two
per team on Desert Outpost (`APCSpawn`, `APC2Spawn`, `OPFORAPCSpawn`, `OPFORAPC2Spawn`). Bots board and drive
them as a squad trip (see [Bots and APCs](#bots-and-apcs) in § 8b).
