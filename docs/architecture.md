# OpenDesertCombat — Architecture Overview

> Last reviewed 2026-12-04 (Godot 4.7.2 upgrade, then the switch to Jolt). Gameplay numbers
> live in [Gameplay Systems](gameplay_systems.md); open problems in the
> [roadmap](roadmap.md#known-issues).

## 1. Engine & Platforms

| | Today | Planned |
|---|---|---|
| Engine | Godot **4.7.2** | — |
| Physics | Built-in Jolt (`"Jolt Physics"`), 60 ticks/s | — |
| Renderer | Forward+ — Vulkan on Linux/Windows, Metal on macOS | — |
| Language | Typed GDScript (untyped declarations are errors) | — |
| Development | macOS and Linux | — |
| CI | GitHub Actions on Linux: headless import + all test suites ([§8](#8-testing)); release exports on `v*` tags (`release.yml`) | itch.io upload |
| Release target | Linux `x86_64`, Windows `x86_64` and macOS universal (ad-hoc signed) exports, from `godot/export_presets.cfg` | Signed and notarised macOS builds once there's a developer account |

### Why Godot and Jolt

- **Physics is Godot's built-in Jolt** (`3d/physics_engine="Jolt Physics"`): stable
  rigid-body simulation for helicopters, jets and tanks (`RigidBody3D`), wheeled vehicles
  (`VehicleBody3D`) and fast projectiles, better suited to large maps with many bodies, with
  no third-party GDExtension. Jolt caps bodies at 500 m/s (`max_linear_velocity`), far above
  the jet's ≈ 240 m/s.
- **Jolt only since the "Physics: Jolt + vehicle fixes" PR.** Before, `project.godot` said
  `"JoltPhysics3D"`, which isn't a registered engine name (the options are `DEFAULT`,
  `"Jolt Physics"`, `GodotPhysics3D`, `Dummy`), so Godot silently used Godot Physics and every
  vehicle was tuned there. The switch was measured with `handling_test.gd` and
  `jet_flight_test.gd`: the soldier, the helicopter, the utility vehicle (within about 2 %)
  and the jet's flight envelope stayed within their bands. Two things changed on purpose: the jet's
  crash check (Jolt spreads an impact over several ticks, so it now measures the velocity
  change over 0.15 s while the airframe touches something), and the tank, which never moved on
  either engine because ground friction held it: it now has a frictionless hull and applies
  its own track forces ([Gameplay Systems § Tank](gameplay_systems.md#11-tank)).
- **Rapid iteration:** modular `.tscn` prefabs, typed GDScript, the scene editor, and
  headless runs (`--headless`) for imports and automated tests keep the focus on vehicle
  feel, combat and multiplayer rather than engine plumbing.
- **Large terrain:** Terrain3D (MIT GDExtension) is the chosen route for large maps
  (Sprint 4.4).

---

## 2. Physics Layers & Collision Masks

Layers are named in `godot/project.godot`:

| Layer | Name | Bit | Used by |
|---|---|---|---|
| 1 | `World` | 1 | Ground and terrain, helipads, runway, bunkers, graybox buildings and cover (`StaticBody3D`) |
| 2 | `Players` | 2 | `PlayerController` (`CharacterBody3D`) |
| 3 | `Vehicles` | 4 | Helicopter, jet, tank (`RigidBody3D`), utility vehicle (`VehicleBody3D`) |
| 4 | `Projectiles` | 8 | Reserved — projectiles are ray-swept, not bodies |

| Actor / query | Layer | Mask | Notes |
|---|---|---|---|
| Player | 2 | 5 (World + Vehicles) | Collision is disabled while dead or seated in a vehicle |
| `InteractionRay` (6 m) | — | 5 | Finds vehicles; world geometry blocks it |
| Vehicles | 4 | 5 | Land on the world, collide with each other |
| `CapturePoint` (`Area3D`) | 0 | 6 (Players + Vehicles) | Tracks everyone inside; counts living soldiers and occupied vehicles |
| Rifle ray | — | 7 (World + Players + Vehicles) | Hits everything; excludes the shooter |
| Rocket / bomb flight ray | — | 7 | Excludes the shooter; detonates an `Explosion` on the first hit |
| Tank cannon ray | — | 7 | Excludes the tank; detonates an HE `Explosion` at the impact |
| Jet cannon ray | — | 7 | Hits everything |
| `Explosion` splash (sphere query) | — | 6 (Players + Vehicles) | Rockets, bombs, tank shells: damages soldiers and vehicles, pushes rigid bodies |
| Altitude rays (helicopter 500 m, jet 3 km) | — | 1 | Ground only |
| `SpawnPoint` ground snap | — | 1 | Places spawns on the ground |

---

## 3. Scene & Node Hierarchy

**Boot flow.** `res://scenes/ui/main_menu.tscn` is the main scene (`run/main_scene`). Two
autoloads exist, and neither holds match state:

| Autoload | Class | Job |
|---|---|---|
| `Settings` | `UserSettings` | User preferences (mouse, FOV, volume, fullscreen) in `user://settings.cfg` |
| `Game` | `GameFlow` | Scene changes: `start_match(settings)`, `quit_to_menu()`, `quit_game()` |

```
main_menu.tscn ── Play → map + match options ── Game.start_match(MatchSettings)
                     │   instantiate the map, GameFlow.inject_settings(map, settings),
                     │   then a deferred, guarded SceneTree.change_scene_to_node()
                     ▼
               the map (GameUI inside) ── Esc → Quit to menu ── Game.quit_to_menu()
                     └── round over → Restart (MatchManager.request_restart → same settings)
                                    → Back to menu
```

Running a map directly (the editor's *Run Current Scene*, the tests' `_load_map()`, or
`$GODOT --path godot/ res://scenes/maps/test_desert.tscn`, or `graybox_desert.tscn`) skips the menus: nothing is
injected, so `MatchManager` creates default `MatchSettings` and the player starts alive at
the map's `Player` position.

The test map:

```
TestDesertMap (Node3D — test_desert.gd)
├── WorldEnvironment          ProceduralSkyMaterial, Filmic tonemap, depth fog 300–1,150 m over the sky too (RenderBudget)
├── Sun                       DirectionalLight3D, 2 shadow splits out to 150 m
├── Ground                    StaticBody3D — 8000×8000 m flat box, desert_terrain.gdshader
├── Helipad / Runway          StaticBody3D — 18×18 m pad, 900 m runway at x = 300
├── Bunker1 / Bunker2         StaticBody3D cover blocks (12×8×12 m)
│
├── ConquestManager           Node — tickets, bleed, win condition
├── MatchManager              Node — participants, spawn rules, score
│
├── BaseUSMC                  ← capture_point.tscn (USMC, capturable = false, at -12, 0, 24)
├── BaseOPFOR                 ← capture_point.tscn (OPFOR, capturable = false, at 12, 0, -404)
├── CapturePointAlpha         ← capture_point.tscn (neutral, at -50, 0, -50)
├── CapturePointBravo         ← capture_point.tscn (neutral, at 50, 0, 50)
│
├── SpawnUSMC / SpawnOPFOR    SpawnPoint → BaseUSMC / BaseOPFOR
├── SpawnAlpha / SpawnBravo   SpawnPoint → CapturePointAlpha / CapturePointBravo
│
├── Player                    ← player.tscn (CharacterBody3D + HealthComponent)
│
├── HelicopterSpawn           VehicleSpawn → BaseUSMC     spawns "Helicopter"
├── HumveeSpawn               VehicleSpawn → BaseUSMC     spawns "Humvee"
├── TankSpawn                 VehicleSpawn → BaseUSMC     spawns "Tank"
├── JetSpawn                  VehicleSpawn → BaseUSMC     spawns "Jet" (runway threshold)
├── OPFORTankSpawn            VehicleSpawn → BaseOPFOR    spawns "OPFORTank"
├── OPFORHumveeSpawn          VehicleSpawn → BaseOPFOR    spawns "OPFORHumvee"
├── AlphaHumveeSpawn          VehicleSpawn → Alpha        spawns "AlphaHumvee" once Alpha is held
│
├── MapArea                   Playable area (1000×1000 m around the bases): map overview bounds
│
└── GameUI                    ← game_ui.tscn (Node, process ALWAYS) — the local player's UI
    ├── GameHUD               CanvasLayer 1, PAUSABLE — tickets, capture panel, banners;
    │                         last child DamageOverlay (hit flash, death fade, killer, hint; built in code)
    ├── SpectatorCamera       Camera3D, PAUSABLE, built in code; current only after a death fade
    ├── DeployLayer (10)      └── DeployScreen    team, kit, spawn on the MapOverview
    ├── ScoreboardLayer (20)  └── Scoreboard      hold Tab; never takes input
    ├── PauseLayer (30)       └── PauseMenu       Esc; contains the SettingsMenu
    ├── RoundEndLayer (40)    └── RoundEndScreen  victory/defeat, final scores
    └── RoundEndTimer         winner banner first, then the round-end screen
```

A higher layer draws on top. Screens never change the game: they emit signals, and `GameUI`
turns those into `MatchManager.request_*()` calls (each returns `""` or a reason to show).
`GameUI` only reacts to its own participant (the first `is_local` one), and after every
change it asks the match to pause or resume, sets the mouse mode and gates the soldier's
input (`PlayerController.input_enabled`).

| Open screen | Pauses (single-player) | Mouse | `Esc` | `Tab` |
|---|---|---|---|---|
| none | no | captured | opens pause | scoreboard |
| Deploy (after death / at join) | **no** — the respawn timer runs | visible | pause on top | scoreboard on top |
| Deploy, *Change team / kit* | yes | visible | closes it | scoreboard |
| Pause (and Settings inside) | yes | visible | back out of Settings, then close | focus navigation |
| Round end | no (tickets stop; spawns and suicide are refused) | visible | ignored | ignored |

With `MatchSettings.allow_pause = false` (multiplayer, later), `request_pause` refuses and
the pause menu opens as an unpaused overlay that says so.

The graybox map (Desert Outpost, `graybox_desert.tscn`) has the same gameplay nodes (managers,
`MapArea`, flags, spawn points, `Player`, vehicle spawns, `GameUI`); what differs is that its
ground and props are generated at load from short, hand-tunable settings in the scene:

```
GrayboxDesertMap (Node3D — graybox_desert.gd)
├── WorldEnvironment / Sun
├── Terrain                   StaticBody3D — GrayboxTerrain: hills / ridges / wadis + flat pads
│   ├── TerrainMesh           (generated) 32 × 32 chunks of 64 × 64 cells, 4 MeshInstance3Ds each (every 1st / 2nd / 4th / 8th vertex, switched by visibility range at 250 / 500 / 900 m, skirts, no shadows), 2049×2049 vertices 2 m apart, desert_terrain.gdshader
│   ├── TerrainCollision      (generated) HeightMapShape3D, scaled ×8, same heights and triangles
│   └── OuterGround*          (generated) flat slabs from the grid edge out to 8 km
├── HelipadUSMC / HelipadOPFOR / Runway   StaticBody3D slabs on flat pads
├── MapArea                   2600×4000 m
├── ConquestManager / MatchManager
├── BaseUSMC / BaseOPFOR      uncapturable flags, 2.8 km apart
├── CapturePointDepot / Quarry / Town / Oasis / Ridge   (Depot USMC, Ridge OPFOR at start)
├── Spawn*                    one SpawnPoint per base and flag
├── Player
├── *Spawn                    VehicleSpawns: 5 per base, a utility vehicle at 4 flags
├── Buildings*                GrayboxBuildings: town, compounds, base buildings (generated children)
├── Cover                     GrayboxCover: rocks, berms, sandbags, bunkers along the routes
└── GameUI
```

The three generators are plain scripts with fixed seeds, so the same scene always builds the
same map:

| Script | Group | Builds | Reads |
|---|---|---|---|
| `GrayboxTerrain` (`@tool`, so the editor shows the ground) | `graybox_terrain` | Heights from `hills` and `pads` (arrays of dictionaries in the scene), the mesh, the heightfield and the outer ground; `height_at()`, `normal_at()`, `slope_at()`, `pad_weight_at()` | — |
| `GrayboxBuildings` | `graybox_buildings` | Box buildings on a lot grid (some hollow with a door), an optional perimeter wall with gates | Terrain heights; flags, spawn points and vehicle spawns to keep clear of |
| `GrayboxCover` | — | Cover along every flag-to-flag route ≤ 1.1 km | Terrain heights and pads, markers, `GrayboxBuildings` radii, `MapArea` |

They work in `_ready` (the terrain builds on first use, so order doesn't matter); everything
they make is added as unowned children, so it is never saved into the scene. The grid is square with
2^n + 1 vertices (the safest shape for a Jolt heightfield as well; to confirm in the Jolt PR), and the mesh uses the same
triangle split as the collision (the p10–p01 diagonal), so `height_at()` is what both show.

Vehicles are spawned at runtime as children of their `VehicleSpawn` (with
`top_level = true`), so `find_child("Tank")` still finds them. The `Humvee` nodes and scene
are the utility vehicle (an internal name; players see "Utility Vehicle").

---

## 4. Game-State Layer

The match rules live in a few small scripts with one job each:

| Script | Kind | Responsibility |
|---|---|---|
| `Teams` | static class | Team ids, names, colours, `of(node)`, friendly-fire rule |
| `Kits` | static class | Kit definitions (health, speed, listed weapons); `weapon_names(kit, team)` gives the real weapon names for the deploy cards |
| `ConquestManager` | node | Tickets: bleed, death cost, win condition |
| `MatchManager` | node | Participants, spawn validation, respawn timer, kill credit, score; pause, suicide and restart requests; round end |
| `MatchSettings` | data (`Resource`) | One match's options: map, tickets, respawn time, friendly fire, bots per team, allow pause, deploy on join, resupply time |
| `Participant` | data (`RefCounted`) | One soldier's match state |
| `CapturePoint` | `Area3D` | Flag ownership and capture progress (also main bases) |
| `SpawnPoint` | `Marker3D` | Infantry spawn owned by a flag |
| `VehicleSpawn` | `Marker3D` | One vehicle per spot, owned by a flag; wreck, abandon, respawn |
| `HealthComponent` | node | Health, damage, death; asks `MatchManager.allows_damage()` before a teammate's hit applies |
| `WeaponDef`, `AmmoDef` | data (`Resource`) | One weapon's handling (`fire_modes`, `burst_count`, `burst_interval`), magazine and reload numbers; one ammunition type's damage. `.tres` files under `res://data/weapons/` and `res://data/ammo/` |
| `WeaponCatalog` | static class | Which weapons a soldier carries (Engineer only gets the launcher): `loadout(team, kit_id)`, `rifle_for(team)`, `launcher_for(team)` |
| `WeaponState` | data (`RefCounted`) | One slot's runtime state: rounds in the magazine, reserve, cooldown, reload progress |
| `WeaponInventory` | node (`Weapons` on the player) | Slots, trigger handling, reload, switching, resupply to loadout; signals for the HUD. Reads no input itself |
| `SoldierControls` | data (`RefCounted`, `controls` on the player) | What a soldier is told to do this tick: held `move`, `sprint`, `crouch`, `fire`, accumulated `look` (radians), one-shot edges. Filled by local input or a bot brain; `PlayerController` acts on it through one path |
| `BotBrain` | node (`scripts/bots/`, on each bot) | A bot's decisions: hunt the nearest enemy, poor aim by a random cone per burst, whisker steering, unstick, patrol to a flag. Writes `controls` only |
| `BotDirector` | node (added by `MatchManager` when `bots_per_team` > 0) | Fills teams with bots, groups them into squads, redeploys them through `request_spawn()`; ticks every squad before the bots think, then plans and ticks the squads' APC trips (`transport_enabled`); static kill-switch `enabled` (off in `test_base`) |
| `BotSquad` | `RefCounted` (`scripts/bots/`, one per four bots, owned by the director) | A fire team: shared contacts, mode (MOVE, CONTACT, ASSAULT), formations, bounding overwatch, one `SquadOrder` per member every 0.2 s. Reads member nodes only, never a brain |
| `BotTransport` | `RefCounted` (`scripts/bots/`, one per APC trip, owned by the director, referenced weakly by its squad) | One squad's APC trip: plan (far objective, a friendly free APC at hand), board through the seat API, ride (bodies held at the vehicle), dismount on arrival, contact or failure. Phases BOARDING, RIDING, HUMAN_RIDE, DONE. Reads members and the APC only; the squad stands aside while it rides and the transport rewrites boarders' orders |
| `BotDriver` | `RefCounted` (`scripts/bots/`, owned by a `BotTransport`) | The driving AI: straight line to the objective, whisker and slope probes, speed control, stuck detection (reverse and turn), time cap; steers through `ApcController.drive()` and nothing else |
| `SquadOrder` | `RefCounted` (`scripts/bots/`) | What a squad tells one member: kind (FREE, MOVE, HOLD, OVERWATCH, BOUND), where to go, what to face, where to area-fire |
| `CoverFinder` | `RefCounted`, static functions (`scripts/bots/`) | Finds a spot hidden from a threat (obstacles in the `cover` group plus rings), a peek point, cover claims by instance id and a one-search-a-tick quota |
| `Suppression` | node (`scripts/player/`, child of every soldier) | How pinned down a soldier is, 0..1: near misses and hits add, it decays, faster in cover. Hysteresis flag `suppressed`, `in_cover`, the last threat position |
| `TracerPool` | `Node3D` (`scripts/weapons/`, one per map, group `tracer_pool`) | A ring buffer of at most 96 streak meshes for rifle shots; visual only |
| `FxPool` / `DustTrail` | `Node3D`s (`scripts/fx/`; the pool one per map, group `fx_pool`; a trail on each ground vehicle) | Smoke and dust: rings of one-shot `GPUParticles3D` bursts (explosion smoke and dust, impact dust, muzzle smoke), rocket smoke trails, and dust behind wheels and tracks while moving on the ground. Visual only, `FxPool.enabled` kill-switch |
| `FogWeather` / `FogBanks` | `RefCounted` weather model and a `Node3D` on the map (`scripts/fx/`) | Fog banks that form upwind, drift across the battlefield and fade: the seeded weather (level, banks, `fog_at`), drawn as `FogVolume`s on a copy of the map's Environment plus thicker distance fog with the camera inside. `FogBanks.enabled` kill-switch |
| `WeaponModel` / `WeaponModelView` / `WeaponModelCarried` | `RefCounted` builder, and two `Node3D`s (`scripts/weapons/`) | Original primitive-mesh models of the M16A2, AKM, SMAW and RPG-7 with a `Muzzle` marker. The view is the local player's first-person weapon on the camera (kick, reload dip, raise on switch, tracer muzzle, flash); the carried one is what others see on every soldier's chest. Meshes and materials are shared |
| `SuppressionVignette` | `TextureRect` (`scripts/ui/`, child of `GameHUD`) | Radial dark vignette whose alpha follows the local player's suppression value (value x 0.6, hidden at 0, ignores the mouse) |
| `ResupplyTracker` | node (`Resupply` on the player) | The flag resupply timer: `IDLE`, `RESUPPLYING`, `RESUPPLIED`; resets on leaving, contest, loss, death or boarding a vehicle |

Ownership has one model: **everything belongs to a flag.** Main bases are flags that can't
be captured, so a spawn point or vehicle spawn at a base works exactly like one at a
captured flag.

**Server-authoritative in shape.** The player's side only *requests*; `MatchManager`
validates and acts. Bots (Sprint 5.1, done) and network peers (Sprint 6, planned) use the same calls.

```
HealthComponent.died(attacker)
    ├─→ MatchManager._on_actor_died()               (authority)
    │       ├─→ victim: alive = false, deaths += 1, death_time = now
    │       ├─→ killer = participant_for(attacker) (through a vehicle's occupant if needed):
    │       │       kills += 1, score += 10
    │       └─→ ConquestManager.on_player_killed(victim.team)   (−1 ticket)
    ├─→ PlayerController._on_player_died()          (body)
    │       └─→ hide player mesh, disable collision
    └─→ MatchManager.participant_died → GameUI      (local UI)
            └─→ DeployScreen.open(match, participant)
                    └─→ [team → kit → spawn point (map or list; only ones the team holds), DEPLOY]
                            └─→ (queued until MatchManager.time_until_spawn() == 0)
                                    └─→ deploy_requested(team, kit_id, spawn_point)
                                            └─→ GameUI → MatchManager.request_spawn()
                                                    ├─→ rejected → DeployScreen.report_spawn_failed(reason)
                                                    └─→ approved → PlayerController.spawn_at(transform, team, kit)
                                                            ├─→ team tint, kit health + speed
                                                            └─→ placed at SpawnPoint.get_spawn_transform()
```

**Match options.** `MatchSettings` is the single source of truth: `GameFlow` puts a copy on
the map's `MatchManager` before the map enters the tree, and `MatchManager._enter_tree()`
creates defaults when nothing was injected. Tickets, respawn time and friendly fire are read
from it; nothing global carries over from one match to the next. *Suicide* is
`request_suicide()` (no kill credit, −1 ticket, +1 death); *Change team / kit* stores the
choices on the deploy screen for the next deploy.

What is *not* authoritative yet: damage is applied by whoever fires (hitscan in the
shooter's script, explosions in `Explosion.detonate()` called by the projectile or tank),
and vehicles read `Input` directly (the soldier reads `SoldierControls`, so bots work on
foot). Both need to change before multiplayer — see the roadmap.

---

## 5. Vehicle Contract & Camera

Vehicles implement a lightweight **duck-typed contract** (no shared base class, because
they extend different body types):

| Member | Type | Required | Notes |
|---|---|---|---|
| `enter_vehicle(player)` | `func → int` | ✅ | Returns the seat index (0 = driver); sets `is_occupied`, `team`, `occupant` |
| `exit_vehicle(player)` | `func → void` | ✅ | Clears `is_occupied`, `team`, `occupant` |
| `is_occupied` | `bool` | ✅ | Vehicle logic only reads input while occupied |
| `team` | `int` | ✅ | Crew's team while occupied, `Teams.NONE` when empty (capture counting, friendly fire) |
| `occupant` | `Node3D` | ✅ | Driver/pilot while occupied; `MatchManager` credits kills made with the vehicle, rockets and bombs take it as their attacker at launch, and `Teams` counts its hits on this vehicle as self-damage |
| `vehicle_name` | `String` | optional | HUD prompt and vehicle panel |
| `seat_positions` | `Array[Vector3]` | optional | Local seat-camera positions |
| `chase_camera_offset` | `Vector3` | optional | Third-person camera offset |
| `altitude_agl` | `float` | optional | Shown as `ALT` on the vehicle panel |
| `get_hud_status()` | `func → String` | optional | Extra status line on the vehicle panel (jet) |
| `get_camera_mount(chase)` | `func(bool) → Node3D` | optional | Where the player's camera rides for the chase (`true`) or seat (`false`) view; the tank mounts both on its turret. Without it the camera rides on the body |

Every vehicle has a `HealthComponent` as a direct child. Vehicles currently seat one
person (the driver/pilot).

**Camera reparenting:** entering a vehicle disables `PlayerCollision`, hides the player
mesh, moves `CameraPivot` into the vehicle and places it at `chase_camera_offset` (third
person) or `seat_positions[seat]` (first person); `V` toggles between them. On exit the
pivot returns to the player, who is placed 3.5 m to the vehicle's right (global basis) and
1.5 m up. If the vehicle is destroyed with the player inside, the player is ejected and
killed.

---

## 6. Health & Death

`HealthComponent` is a plain `Node` added as a direct child of every actor that can take
damage — see [Gameplay Systems §7](gameplay_systems.md#7-health--damage) for members,
signals and damage sources.

| Actor | `max_health` | On death |
|---|---|---|
| Player | 100 (kit 75–110) | Deploy screen; deploy again after the respawn timer (10 s by default) |
| Utility vehicle | 200 | Occupant killed and ejected; wreck stays 4 s; its `VehicleSpawn` respawns it after `respawn_delay` |
| Jet | 250 | As above; also loses thrust and controls, and takes crash damage from impact speed |
| Helicopter | 300 | As above |
| Tank | 500 | As above |

The local player's death also starts the death view: `GameUI` opens the deploy screen but hides
`DeployLayer`, the HUD's `DamageOverlay` fades red to black with the killer's name, and at black
`GameUI` activates its one `SpectatorCamera` (the busiest mixed fight, at most 50 m up, at most 50
degrees of pitch). The camera is released by `PlayerController.spawn_at()` making the player's
camera current; `SpectatorCamera.deactivate()` never picks a camera itself. See
[Gameplay Systems §5](gameplay_systems.md#5-hud).

---

## 7. Code Conventions

- **Typed GDScript** for variables, parameters, return types (lambdas too) and `for`
  variables over untyped arrays: explicit types or `:=`. `godot/project.godot` raises
  the `untyped_declaration` warning to an error, so an untyped declaration fails to compile
  and the headless import and tests fail in CI. `unused_variable`, `shadowed_variable`,
  `shadowed_variable_base_class`, `standalone_expression`, `unreachable_code`,
  `missing_await` (a coroutine called without `await`, which silently breaks a test's timing)
  and `confusable_temporary_modification` are errors too; prefix an intentionally unused
  variable with `_`. Since 4.6 warnings in `res://addons` are ignored by default
  (`directory_rules`), so third-party addons such as Terrain3D don't trip these rules. The other warnings keep the engine
  defaults; the `unsafe_*` family stays off, since the duck-typed vehicle contract would
  trip it.
- **`class_name` on every game script**, so scenes and scripts refer to classes by name.
- **`@onready` for child node references** (`$Path`, `%Unique`). Lookups of other scene
  nodes go through groups (`match_manager`, `game_ui`, `map_area`, `capture_points`,
  `spawn_points`, `vehicle_spawns`) or are done once in `_ready`, so map layout can change
  without breaking scripts. `PlayerController` no longer wires any menu; `GameUI` binds to
  the local participant.
- **Two autoloads, no match state in them.** `Settings` (user preferences) and `Game`
  (scene changes). Match state lives in scene nodes (`ConquestManager`, `MatchManager`,
  `CapturePoint`, `VehicleSpawn`), so a map scene is self-contained and testable headlessly;
  match options arrive as a `MatchSettings` resource. Static helper classes (`Teams`, `Kits`,
  `Maps`, `UiStyle`) hold shared constants only.
- **Reach autoloads through their accessors, never by bare name, in class scripts:**
  `UserSettings.get_instance()` and `GameFlow.get_instance()` (null when absent). A
  `--script` test run compiles every class script before autoload names exist, so a bare
  `Settings.x` or `Game.x` fails to compile and breaks every suite.
- **Mouse and pause ownership.** Only `GameUI._refresh()` (in a match) and `MainMenu`
  write `Input.mouse_mode`; only `MatchManager.request_pause()` pauses the tree. Gameplay
  timers pass `process_always = false` to `create_timer()` so they stop while paused; UI
  nodes that must work while paused use `PROCESS_MODE_ALWAYS`.
- **Tune with exports.** Gameplay numbers are `@export`s on the node so they can be tuned in
  the editor or overridden per instance on a map.
- **Every milestone ships a headless test** (see below).

---

## 8. Testing

Tests are headless Godot scripts in `godot/tests/`. Each suite loads the real map, drives
it from code (teleports, input actions, damage, menu calls), prints one `  PASS  ` or
`  FAIL  ` line per check and a `N failure(s)` summary, and exits with code 0 or 1. Since
Godot 4.7 a `--script` that fails to *parse* exits with 0, so `run_all.sh` also fails a suite
that prints `SCRIPT ERROR` / `Parse Error` or never prints its summary; don't rely on the exit
code alone.

| Test | Covers | Checks | Runtime |
|---|---|---|---|
| `teams_test.gd` | Friendly fire, vehicle teams, death → ticket, team respawn, capture, hold, bleed, contest, game over | 44 | ≈ 17 s |
| `match_test.gd` | Participants, kill credit, spawn rules, flag spawns, deploy screen API, lost flags, main bases, vehicle wreck/abandon/respawn | 59 | ≈ 17 s |
| `jet_flight_test.gd` | Takeoff, climb, cruise, hard turn, stall (neither may cause crash damage), gentle landing, crash | 18 | ≈ 48 s |
| `combat_test.gd` | Rifle and RPG against soldiers, friendly fire, tank HE direct hit and splash with kill credit, helicopter rocket and bomb credit after the pilot bails out, splash on a multi-shape vehicle, bomb direct hit, ticket bleed rate | 33 | ≈ 25 s |
| `handling_test.gd` | Handling baseline with pass bands: soldier walk, sprint and jump; utility vehicle acceleration, speed, handbrake distance, turn rate, tilt, roll in the full-lock turn (leans out, at most 5°, all four wheels down) and how the roll settles after it (at most one overshoot); tank speed, turn at speed, braking distance, pivot turn and tilt; helicopter climb, hands-off drift, yaw and forward flight. Also: `W` drives the utility vehicle and tank nose first, `A` turns them left, an empty tank holds on a 20° ramp, and crossing a diagonal ground crease at 15 m/s jolts the utility vehicle's roll by at most 300 °/s² | 43 | ≈ 75 s |
| `vehicle_camera_test.gd` | The tank's chase camera follows the turret (turned by mouse motion) while the hull keeps its heading or pivots underneath (the stabiliser holds the gun's world heading through a hull pivot), keeps its pitch as the barrel elevates; the sight camera (`V`) looks along the gun; leaving and re-entering restore the soldier's camera and the turret camera | 28 | ≈ 7 s |
| `settings_test.gd` | User settings: defaults, missing/corrupt file, save/load round trip, clamping, change signals, look delta, isolation from the real file | 57 | < 1 s |
| `session_test.gd` | Direct vs injected match settings, no leaks between matches, deploy on join, pause, suicide, round end, restart, quit to menu, bad map path, `to_dict`/`from_dict` (incl. `time_of_day`) | 75 | ≈ 4 s |
| `game_ui_test.gd` | `Esc`/`Tab` via real input events, controller bindings, screen stacking, pause rules, mouse capture and input gating, a refused restart, the whole menu loop, the unpaused overlay when pausing is off | 74 | ≈ 2 s |
| `menus_test.gd` | Main menu pages and keyboard focus, map list and match options into a real match, ticket steps, community links (unknown URLs refused), settings panel live apply / save / reset, pause menu buttons, Back and status, no-pause mode, the Time of day switch (last in the focus chain, Night carried into the match) | 103 | ≈ 1 s |
| `time_of_day_test.gd` | `MatchSettings.time_of_day` round trip and clamping; Test Desert and Desert Outpost at night (dark sky, ambient floor, dim moon) and day again with the authored values (no leak) | 32 | ≈ 7 s |
| `look_settings_test.gd` | Sensitivity multiplier and invert Y in the soldier, helicopter, tank turret and jet stick; FOV on the camera, clamped, carried into vehicles and following live changes; no look while input is off | 25 | < 1 s |
| `scoreboard_test.gd` | Score table sorting, local highlight, dead marker, row limit, no mouse or focus; live refresh (also over the deploy screen); round-end victory/defeat, final table, status line, restart with the same options, back to menu | 59 | ≈ 1 s |
| `deploy_screen_test.gd` | `MapArea` bounds and the fallback box, overview geometry (view rect, markers, fanned spawns, picking, follow mode), team at join, kit/spawn selection (only the chosen button selected), map clicks and list in sync, captured and lost flags, queued deploy, CHANGE mode, minimap follow mode, drawing runs headless | 100 | ≈ 8 s |
| `graybox_map_test.gd` | Desert Outpost started from the main menu: Maps entry, 2 bases + 5 flags with their owners and distances, a spawn point per flag and base, spawn points and vehicle spawns on the ground and clear of buildings, a fair vehicle mix, vehicles resting after spawning, MapArea, terrain collision vs mesh, driveable routes and steep ridges, flat pads, buildings and cover (World layer, grounded, deterministic), overview footprints, deploy spawns per team, a soldier landing at each base, bleed with five flags | 62 | ≈ 9 s |
| `weapons_test.gd` | Magazine and reserve, tactical and empty reload timing, dry fire (latched per press), fire rate (about 10 rounds in the first second), fire modes (M16A2 burst and single, AKM auto and single, burst finishing after release, bot burst rate no faster than the old auto rate, cancel rules incl. boarding a vehicle, mode kept through reload), launcher one shot per press, reload cancelled by a switch or death, per-team loadouts, input gating, loadout restored on respawn | 119 | ≈ 10 s |
| `recoil_test.gd` | Recoil: no knock-back standing still; on the move each shot knocks the soldier back along the aim at 0.8 × walking speed (also while strafing), gone in half a second; the view kick, its recovery and cap; launcher kick; no kick for bots; tank main gun, roof gun and APC gun kick their shooter and knock nobody | 21 | ≈ 10 s |
| `resupply_test.gd` | `ResupplyTracker`: timer in an owned flag zone, `resupply_time` option, reset reasons (left, contested, lost, died, respawned), vehicle boarding, no loop once complete, refill to loadout | 48 | ≈ 17 s |
| `weapons_hud_test.gd` | Weapon panel name, ammo and colours, reload bar and prompt, low-ammo hint, dry-fire flash, RESUPPLYING / RESUPPLIED bar, hidden in a vehicle, controls hint | 50 | ≈ 11 s |
| `controls_test.gd` | `SoldierControls`: Input map to move, look and edges, held keys and one-shot edges, a bot driven through the same path, the Input map has no effect on a bot, bots never take the human's camera, HUD or `is_local` | 49 | ≈ 7 s |
| `bots_test.gd` | `BotBrain`: aim maths, picks a target at once, closes in, steers round a wall, unsticks over a low wall, fires only with line of sight, aim at 3, 10 and 120 m, reload, patrol to a flag, reset on death, camera and HUD untouched | 47 | ≈ 59 s |
| `bot_match_test.gd` | `BotDirector`: kill-switch, zero bots, fill (3 and 4 bots, names, flags), squads of at most four at 4 and 16 bots a team, deploy at team spawns, spawn and kit choice, respawn timing, kill credit and ticket cost, a round-over stop, a 16-per-team scoreboard with dimmed living-bot names | 37 | ≈ 4 s |
| `bots_e2e_test.gd` | Director on, Test Desert, 2 bots per team: an enemy bot closes in on a standing human, fires and lands a hit (seeded; the run ends once both have happened); the human's camera and HUD are unchanged | 7 | ≈ 5 s |
| `squad_test.gd` | `BotSquad`: formation offsets, membership and slots, formation choice (file, wedge, diamond, line) and its hold time, orders and losses, fan-out into a line, shared contacts, bounding (mover count, the rearmost go, suppressed members last, timeouts), bound cover searches spread over frames, a frozen follower, assault range and hysteresis, a lone member, the director's squads | 95 | ≈ 7 s |
| `bot_crew_test.gd` | Bot crews: drive and aim controls on the tank and utility vehicle, no keys or mouse reaching a bot's vehicle, the one-seat utility vehicle; a tank crew drives to stand-off range and holds, fires HE at a soldier and AP at an APC, holds HE with a teammate by the target; a second bot on the tank's roof gun takes a soldier over an enemy tank and hits him, and the tank fights on when it dies; an APC crew takes a gunner while it waits, holds at 70 to 90 m and fires, gets out when the gunner dies, sets off without one; a utility-vehicle crew drives to the flag and gets out; a wreck ends the crew; the director crews the idle tank and then the APC, never while a person stands by or is still to deploy, at most a third of a team, squad leaves the crewman out | 66 | ≈ 130 s |
| `bot_transport_test.gd` | APC transport, part 1 (Test Desert, real bots, a far flag): a squad boards the AAVP7A1 (driver, passengers, hidden bodies), drives to 70 to 90 m short of the flag faster than a sprint and dismounts, a part-full APC (the rest walk), a dead driver replaced, round a wall, dismount on contact facing the threat then the squad fights, a destroyed APC, a respawned bot boarding a new one | 49 | ≈ 130 s |
| `bot_transport_edge_test.gd` | APC transport, part 2: the travel-time cap, a walled-in hull giving up, two squads and one APC, a person in the APC (before the trip, as a passenger, taking the driver's seat), the round end, no leaks | 52 | ≈ 95 s |
| `suppress_feedback_test.gd` | Local player's suppression feedback: whiz-by once at the nearest path point (not for teammates, hits, own shots or bots), `SuppressionVignette` alpha follows the value and decays, clears on death, respawn and despawn, ignores the mouse, no leaks | 33 | ≈ 2 s |
| `suppression_test.gd` | `Suppression`: near-miss and segment maths, `report_shot` with real soldiers (teammates, shooter, vehicles), hits and friendly fire, hysteresis, decay in the open and in cover, reset, a bot's fire falling when suppressed and recovering, a live near-miss on a bystander | 41 | ≈ 26 s |
| `cover_test.gd` | `CoverFinder` (finds cover on the far side of a box, none in the open, not inside a body, search quota, claims) and the brain's cover states: TAKE_COVER to a covered spot, PEEK and burst limits, `MAX_PINNED` and cooldown, orders (formation move, bound, overwatch, assault switch), area fire | 37 | ≈ 36 s |
| `tracer_test.gd` | `TracerPool`: one streak per shot on the shot line, lifetime, frame-rate independence, the 96-streak cap with reuse, no node leak, both teams' colours, additive and unshaded look, the kill-switch, a new pool on a new map | 33 | ≈ 2 s |
| `fx_test.gd` | Smoke, dust and fog: the effect pool's fixed emitters and distance skip; explosion smoke and dust from rockets and the tank gun, tank muzzle smoke, rifle dust off sand and none off soldiers or metal; rocket trails left behind on impact, none on bombs; vehicle dust only while moving on the ground; an hour of fog weather (banks come and go, drift east across the battlefield, at most five, first fog within minutes); fog volumes on a copied Environment, volumetric fog only with banks, thicker with the camera inside; a bank hides a target from a bot and a bot crew, but not one a few metres into its edge or off to the side; both kill-switches | 68 | ≈ 12 s |
| `apc_test.gd` | The AAVP7A1 and BTR-60PB: a spawn per team at its base on both maps, the seat API and team lock, driving, turret limits and gun, boarding with camera and HUD, number keys changing seat, destruction and respawn, no leaks | 148 | ≈ 80 s |
| `hmmwv_model_test.gd` | The utility vehicle's look (`HmmwvModel`): one shared body mesh, the M1025's proportions (high hood, short windscreen, fenders clear of the tyres, flush wheels), the wheels at the real 3.3 m wheelbase and 1.82 m track, the roof inside the collision box, the tyres on the ground at rest |
| `aavp7a1_model_test.gd` | The USMC APC's look (`Aavp7a1Model`): hull, weapon station and guns as three shared meshes, the real 7.94 × 3.27 m size, roof and weapon-station heights, the scene's pivots and muzzle where the model puts them, hidden physics wheels, the tracks on the ground at rest, the BTR-60PB unchanged |
| `helicopter_crew_test.gd` | The attack helicopter: the AH-1W's model at the real size and the scene's pivots, rocket pods and seats where the model puts them, OPFOR's own look, the 5 s rotor spin-up before liftoff with the collective held (and a warm rotor back at once), pilot and gunner each with their own controls and weapon, the chin turret's limits and sight, the team lock, a death freeing the seat |
| `armour_test.gd` | Typed hits against armour: facings from the round's direction (the roof counts as rear), hits to kill per kind and facing for the tank and APC, unarmoured bodies at face value, a real rocket, APC gun, rifle and HE blast, the tank's 5 m death blast and unboardable wreck | 50 | ≈ 10 s |
| `tank_crew_test.gd` | Driver and roof-gunner seats, keys 1–2 and the HUD; the roof gun's own mount and mouse, elevation stop, heavy round (1/25 of an APC); the exposed gunner's hitbox (rifle hits the gunner, not the tank; off while the seat is empty); the coax on the right mouse (small arms: nothing on an APC); 20 HE / 20 AP, `B`, AP through an APC's side, a dry gun; refills only parked in a friendly zone; the recoil slide (≈ 0.35 m), nose and side rock and settling; the roof gunner killed with the tank | 51 | ≈ 40 s |
| `tank_view_test.gd` | The tank's thin barrel, bore evacuator and muzzle brake, the gunner's eye 0.8 m right of and 0.8 m above the bore (clear of the turret roof), and the shot landing on the sight line at 50, 150 and 400 m (sight view only) | 27 | a few seconds |
| `soldier_model_test.gd` | The four class models on both teams: height and feet, class gear, team uniforms and patch, triangle bound, shared materials, leg swing, arms with both hands on each weapon's grips (also when aiming up), bots show the model and follow kit and team changes, the local player's own stays hidden, no node leak | 96 | a few seconds |
| `weapon_model_test.gd` | The four weapon models (muzzle, triangle bound, team palettes), viewmodel switch, hidden states, kick and reload animation settling, tracer muzzle and flash, carried models on the player and on bots, no node leak | 91 | ≈ 3 s |
| `tactics_e2e_test.gd` | The tactics together on Test Desert, seeded, bots on: a squad holds formation on the way to a flag (leader 30 m on, members near their slots, no shots); a squad pinned by suppression takes cover on a covered spot, holds, never bounds and returns under half the fire; two squads fight with bounding and overwatch, suppression, cover and tracers, nobody stuck or idle | 26 | ≈ 36 s |
| `death_feedback_test.gd` | The overlay driven by hand (2-frame flash, 1 s red to black, reveal, `faded_out` once), killer lines (bot, human, nobody, suicide, teamkill, vehicle crew), live hit and kill through the HUD, the spectator's hotspot choice, height and pitch limits at several ground heights and over a roof, leaving by Space / Enter / click / timer / deploy, respawn mid-fade, pause, Change team / kit, round end | 113 | ≈ 15 s |
| `audio_test.gd` | `SoundBank` ids, files and loops; buses, limiter and sends; the volume settings (defaults, clamping, mute, save/load, reset); `Sfx` 3D, 2D and loop players, jitter, the 32-voice cap and eviction, disabled and missing-file behaviour; processed files do not clip | 53 | ≈ 1 s |
| `gameplay_audio_test.gd` | Shot sounds per team, launchers, dry fire, reload, switch, impacts by surface, explosions by radius, footsteps by stride, hit and death sounds for the player and bots, vehicle weapon sounds, engine loops by crew and speed | 69 | ≈ 19 s |
| `music_test.gd` | The track loads and loops, the player starts on the Music bus, fade-in level, `music_volume` reaching the bus, fade-out ends stopped and freed, no player left after leaving the menu or starting a match, coming back mid-fade reuses the one player, the kill-switch | 42 | ≈ 5 s |
| `ui_audio_test.gd` | Four volume sliders and their focus chain, UI click on buttons and switches, flag-captured and resupply cues on the UI bus, desert wind start and stop | 34 | < 1 s |

Tests run in real time (physics at 60 Hz).

**Settings isolation.** The `Settings` autoload reads `user://settings.cfg` at start-up, so
`test_base` points it at a per-process file (`user://settings_test_<pid>.cfg`) in
`_initialize`, resets it to defaults, and deletes the file in `_finish`. A test can never
read or overwrite a developer's real settings, and parallel runs don't collide.

**Scene-flow helpers.** `_load_map(path, settings = null)` injects `MatchSettings` the way
the main menu does; `_await_scene_change()` waits for `Game.start_match()` /
`quit_to_menu()` and re-points `map`; `_press(button)` presses a UI button;
`_send_action(action, pressed)` pushes a real input event (so `Esc`/`Tab` go through
`GameUI._input()`). Tests reach the autoloads through test_base's `user_settings` and
`game_flow` members.

**Handling baseline.** `handling_test.gd` drives the soldier, utility vehicle, tank and
helicopter through the real input actions (`Input.action_press`) on open, flat ground and
prints one `  INFO  HANDLING <metric> = <value> <unit>` line per number. Each number is
checked against a band (baseline ± tolerance) at the top of the file, measured on Jolt (the
file's header has the bands' history); the jet's envelope stays in `jet_flight_test.gd`. If an
engine or physics change moves a number out of its band, re-measure, decide on purpose
whether to accept the new handling or retune, then update the band and
[Gameplay Systems](gameplay_systems.md). The helicopter's
cyclic is mouse motion, so the test pushes `InputEventMouseMotion` into the root viewport in
local coordinates: the headless root window is 64×64 px, and the `canvas_items` stretch would
otherwise scale `relative` by 30.

**Visual scripts.** `tests/visual/*.gd` open a window, so `run_all.sh` (which only runs
`tests/*_test.gd`) and CI skip them. `capture_flyby.gd` is the clip rig: named shots
(`flyover`, `orbit`, `runway`) are Catmull-Rom camera paths anchored on map nodes (bases,
`capture_points`, `JetSpawn`, `Runway`), eased in and out, with every `CanvasLayer` hidden;
recorded with `--write-movie` at `--fixed-fps 60`. Run headless, it plays the shot and checks
the camera reached its last key, which verifies the logic without a window.

**Shared base.** Every suite starts with `extends "res://tests/test_base.gd"` (a
`SceneTree` script, deliberately without a `class_name`) and overrides `_run()`, which the
base calls once the tree is up. The base holds the helpers:

| Helper | Does |
|---|---|
| `_check(cond, msg)`, `_fail(msg)` | Print `PASS` / `FAIL` and record failures |
| `_finish()` | Print the summary, release any pressed input actions, quit with 0 or 1 |
| `_ticks(n)`, `_seconds(s)`, `_frames(n)` | Wait physics ticks, seconds of physics time, or process frames |
| `_elapsed()` | Physics time waited so far (the jet test's telemetry clock) |
| `_load_map(path)`, `_find(name)` | Instance a map as the current scene; find a node in it |
| `_make_actor(team)` | A bare `Node3D` with a team, as an attacker |
| `_make_contester(team, pos)` | A body on the Vehicles layer that capture points count for `team` |
| `_teleport(body, pos)`, `_flat_dist(a, b)` | Move and stop a body; horizontal distance |

**Runner.** `godot/tests/run_all.sh` (bash 3.2+, any working directory) needs `GODOT` set.
It runs the headless import once, then every `*_test.gd` in alphabetical order (or only the
suites named as arguments), and prints each suite's output and a table of passes, failures
and seconds. A suite fails if it exits non-zero, prints a `SCRIPT ERROR` or `Parse Error`
line, never prints its summary, or runs longer than `SUITE_TIMEOUT` (default 180 s). A
runtime script error usually stops the suite's coroutine, so such a suite hangs until the
timeout and is reported with both reasons. A script error during the import fails the run
but the suites still run; any other import failure stops the run. The script exits 1 if
anything failed and 2 on usage errors.

```bash
GODOT=/path/to/godot godot/tests/run_all.sh               # all suites
GODOT=/path/to/godot godot/tests/run_all.sh match_test    # only the named ones
SHARD=2/3 GODOT=/path/to/godot godot/tests/run_all.sh     # the 2nd of 3 balanced parts
```

`SHARD=I/N` splits the suites into N parts of about equal run time: longest first, each to
the least-loaded part, from a small table of measured seconds in the script (a suite not in
it counts as 15 s). The table only affects the balance: every suite is in exactly one part.

**CI.** [`.github/workflows/ci.yml`](../.github/workflows/ci.yml) runs on every pull
request and every push to `master`. On `ubuntu-latest` it downloads the standard Godot
Linux build (cached by version) and runs `run_all.sh` as three jobs side by side, one per
shard (`SHARD=1/3` … `3/3`, each importing first; all three must pass), so a run takes about
a third of the full suite's time (20 min timeout per job). The
Godot version is the single `GODOT_VERSION` variable at the top of the workflow, so an
engine upgrade is a one-line change there. Results show in the job log (one folded group
per suite), as annotations for failing checks, and on the run's summary page.

**Visual checks:** for UI and look-and-feel, a scripted *windowed* run (same `SceneTree`
pattern, without `--headless`) can save screenshots with
`root.get_texture().get_image().save_png()`. Disable the player's input processing in such
scripts, or keystrokes that reach the window will move the player. The 4.3 screens have
three: `tests/visual/menus_shots.gd`, `deploy_shots.gd` and `scores_shots.gd`; the 4.4
graybox map has `graybox_shots.gd` (deploy overview and fixed camera views, saved to
`user://screenshots/4_4/`). Each one
saves its shots to `user://screenshots/4_3/<script>_<shot>_<w>x<h>.png` and prints the paths.
Godot swallows its own `--resolution` before a script can read it, so the size is a user
argument after `--`, which `tests/visual/shot_window.gd` turns into a plain window of that
size. Run them at 1920×1080 and 1280×720:
`"$GODOT" --path godot/ --script res://tests/visual/menus_shots.gd -- --size 1280x720`.
`deploy_shots.gd -- --dry-run` runs headless and only checks that every shot sets up.

## 9. Audio

| Piece | Where | Role |
|---|---|---|
| `SoundBank` | `scripts/audio/sound_bank.gd` | Static table of sound ids: files, bus, loop flag, base pitch; lazy stream cache |
| `Sfx` | `scripts/audio/sfx.gd` | Pool node (group `sfx_pool`) with `play_3d`, `play_2d`, `make_loop_player`; the id constants; a record (`Sfx.last`, `Sfx.counts`) for tests |
| `Music`, `MusicPlayer` | `scripts/audio/music.gd`, `scripts/audio/music_player.gd` | Menu music: `Music` has the track path and the kill-switch `enabled` (off in `test_base`); `MusicPlayer` is one root-level node with a 1 s fade in and out on the Music bus, started and faded out by `MainMenu` |
| `GameplayAudio` | `scripts/audio/gameplay_audio.gd` | Static helpers: which rifle or launcher id, impact surface, explosion size, stride, listener distance |
| `VehicleEngineAudio` | `scripts/audio/vehicle_engine_audio.gd` | Child node of each vehicle: engine loop and destruction blast |
| Buses | `default_bus_layout.tres` | Master, SFX (limiter), UI, Ambience, Music |
| Volumes | `UserSettings` | `master_volume`, `sfx_volume`, `ui_volume`, `ambience_volume`, `music_volume`, each driving its bus |

**Assets.** `godot/assets/audio/<group>/` with groups `weapons`, `explosions`, `vehicles`, `impacts`,
`foley`, `ui` and `ambience`. One-shots are `<name>_01.wav`, `_02.wav`, ...; loops are
`<name>_loop.wav` with a `smpl` loop chunk. Mono, 16-bit, 44.1 kHz. `CREDITS.md` in that folder records
the provenance of every group (AI-generated drafts, model and licence to be confirmed by the owner).
Godot imports the WAVs as QOA (lossy) by default; the import settings were left alone.

**`tools/process_audio.py`.** Standard library only (`python3 -I tools/process_audio.py [--src DIR] [--out DIR]`).
Reads the picked takes from the drafts folder and writes the game files: mono mixdown, trimmed
lead and tail, fades, loop crossfade, peak normalisation. Deterministic. The list of picks is the
`PICKS` table at the top of the script.

**Tests.** `Sfx.enabled` is false by default (`test_base.gd` sets it in `_initialize`), so no suite
plays audio. A suite that checks sounds sets it true, calls `Sfx.reset_record()`, reads `Sfx.last` and
`Sfx.count_of(id)`, and sets it false again at the end.
