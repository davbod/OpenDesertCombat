# OpenDesertCombat — Development Roadmap

> Sprints are prioritised against the pillars in [Design Goals](design_goals.md).
> *Last updated 2026-12-06 — **pre-alpha, single-player.** A full Conquest match runs against
> bots on the Desert Outpost graybox, with infantry, the utility vehicle, the tank, two APCs, the
> attack helicopter and the jet. Done and merged: Sprints 1–3 and Sprint 4's core (4.1–4.3,
> Hardening, the Godot 4.7.2 upgrade, Jolt), the 4.4 graybox map, weapons phase 1 and simple
> bots. Built in the open pull-request stack #15–#23 and being play-tested and merged: squad
> tactics, the death view, audio, weapons phase 2, APCs that bots ride, and the first weapon and
> soldier models. Multiplayer (Sprint 6) has not started.*
> Known problems are tracked under [Known issues](#known-issues), each with the milestone
> that fixes it.
>
> **Current focus: [Consolidation](#consolidation--next).** Finish what is built before
> starting new features: flaky tests, CI headroom, the audio licences, play-testing and merging
> the stack, v0.2.0. Then the Community track's visual baseline (C1) for the first devlog, and
> the vehicle-input split (5.0) that multiplayer needs.

## Order of Work

1. ✅ **Hardening** (Sprint 4) — combat fixes, ticket bleed, CI, repo hygiene, pre-public clean-up
2. ✅ **Godot 4.7.2 upgrade** — its own PR, with CI green
3. ✅ **Physics: Jolt + vehicle fixes** — its own PR, alongside 4.3; play-tested
4. ✅ **4.3 Menus**
5. **4.4 Large maps** — the Desert Outpost graybox is done; a Terrain3D trial, roads and towns, the HUD minimap and the out-of-bounds zone come later; breakable walls with Destroy Anything ([Destruction](#destruction))
6. **Sprint 5** — controls split (minimal), bots, squad tactics, APC rides, weapons phase 2, audio, weapon and soldier models: built, being play-tested and merged (#15–#23)
7. **Consolidation** (next) — see [below](#consolidation--next)
8. **C1 visual baseline** — real soldier and vehicle models and particle effects, then the first devlog
9. **5.0 vehicle-input split**, then **Sprint 6** multiplayer and **Sprint 7** atmosphere & air defence

## Definition of Done (every milestone)

- Code with a headless test; all suites green (`godot/tests/run_all.sh`, run by CI on every pull request)
- Docs updated: README, [Gameplay Systems](gameplay_systems.md), [Architecture](architecture.md), this roadmap
- Play-tested in a window against a short checklist: what changed, what to try, what felt off
- A screenshot or clip saved for the next devlog

## Consolidation — next

From the 2026-12-06 review: building ran well ahead of merging and play-testing (eight stacked
pull requests, #15–#22, plus this status update as #23, about half the code). Finish what is
built before starting new features.

- [x] Flaky `bot_transport_edge_test` ("once the person is out the squad rides", once in CI on
  #20): after five seconds of walking, the squad's leader was only a few metres beyond
  `BotTransport.FAR_OBJECTIVE` from its flag, and the director looks for rides once a second, so
  the leader sometimes crossed that line before the next look and the squad never rode. The game
  is right (a squad that close to its flag walks); the test now starts the squad well beyond the
  line. Fixed on #20 and #23
- [ ] CI headroom: the suites take about 16 minutes. The timeout is raised from 20 to 30 minutes
  (armour PR); splitting them across parallel jobs is still open. Also move the actions off
  Node.js 20 (`actions/checkout@v4` and `actions/cache@v4` print a deprecation warning)
- [ ] Audio licences: every sound is an AI-generated draft whose model and licence are
  unconfirmed, and the menu track's (Gemini/Lyria) redistribution terms are unchecked. The
  repository is public: confirm the licences or replace the files (CC0 / CC-BY) before v0.2.0
- [ ] Play-test what has not been tried yet: reload or switch mid-burst, the kit cards, a
  controller, the first-person weapon, driving the APCs, bots riding APCs, the class gear, legs
  and cover; re-check the round-3 fixes (settings scroll, rifle shot length, tank sight, arms)
- [ ] Merge the stack in order (#15 → #23), with merge commits
- [ ] v0.2.0: tag, `CHANGELOG.md` and a "Bots alpha" pre-release (the release workflow builds
  Linux, Windows and macOS on the tag), once the audio licences are settled
- [ ] A frame-time check for 16 bots a side on Desert Outpost (today the frame rate is judged by eye)
- [ ] Check the render budget on the Linux laptop (Intel graphics, 5–10 fps on master): fps at the horizon on foot and from a jet; then try `--rendering-method mobile` and `gl_compatibility` (on the M2 both were faster again: about 8.5 and 6.4 ms against Forward+'s 12 ms at 6K)
- [ ] Clean-up, with the owner's OK: merged remote branches, leftover workflow worktrees, the main
  checkout's old branch
- [ ] Decide how soldiers get real models (see C1): CC0 / CC-BY rigged characters, or original
  Blender models; then a skeleton, animations (idle, walk, run, aim, death) and weapon attachment

## Community Track (runs alongside every sprint)

Every milestone should end with something people can watch, play or talk about.

### C0 — Before going public
- [x] Name check — **keeping OpenDesertCombat**; "Open" means open terrain and open battle (it also happens to be open source). The only "DESERT COMBAT" trademark found was DICE's US-only class 9 registration, dead since 2013–14. Describe the game as *inspired by* Desert Combat and never use EA/DICE/Desert Combat logos or assets
- [ ] Before an itch.io/Steam release: check the EU, UK and Swedish registers by hand on TMview (automated search couldn't reach them)
- [x] Remove `tools/odc-converter`, the root `CMakeLists.txt` and the Refractor format notes from this repo — an extractor for *Battlefield 1942* archives contradicts the original-content policy. Removed in Hardening; they stay in git history if ever wanted for a separate repo
- [x] Generic or invented in-game names instead of real vehicle and weapon designations — vehicle makers have taken shooters to court over this before. Done in Hardening: "Attack Helicopter", "Multirole Fighter", "Utility Vehicle", "Main Battle Tank", and kit weapons such as "Assault Rifle" and "SMG"; docs and comments use the same generic terms. *Revised 2026-12-05 (owner decision): the game is set in the 1991 Gulf War and uses real military designations (M16A2, M1A1, T-72…); manufacturer and brand names (Colt, Beretta, "Humvee") stay out — see [CONTRIBUTING](../CONTRIBUTING.md)*
- [x] CI: headless import + all test suites on every pull request (`.github/workflows/ci.yml`)
- [ ] Repo storefront: description and topics updated 2026-12-06; still to do: a social preview image (repository Settings, web only), a README hero GIF and "follow development" links
- [x] Contributor guide: `CONTRIBUTING.md` (setup, tests, style, PR rules), bug and feature issue forms, PR template
- [ ] Contributor-ready on GitHub (repo settings): `good first issue` labels, GitHub Discussions

### C1 — Shareable by default
- [ ] Visual baseline before the first devlog: CC0 low-poly soldier and vehicle models (e.g. Kenney, Quaternius) with an `ASSETS.md` credits file — grey boxes don't travel. *Today the weapons and soldiers are original primitives built in code (`WeaponModel`, `SoldierModel`), and play-testers read the soldiers as blocky. Next: pick the route (CC0 / CC-BY rigged characters with animations, or original Blender models), then a skeleton, animations and weapon attachment*
- [ ] Minimum "juice" pulled forward from Sprint 7: explosion/impact particles, muzzle flash, smoke trails, core weapon/engine sounds — clips without them don't travel. *Today: tracers, a first-person muzzle flash, draft sounds, and first-draft smoke, dust and fog (untuned)*
- [x] Capture rig: `tests/visual/capture_flyby.gd` flies scripted camera shots (`flyover`, `orbit`, `runway`) with the HUD hidden under Godot Movie Maker (`--write-movie`, `--fixed-fps 60`), so any milestone clip re-records identically; ffmpeg turns the AVI into MP4/GIF (README "Clips for devlogs")
- [ ] Photo/spectator mode: free camera, hide HUD, screenshot key — so players make content too (the death view's spectator camera exists, but the player cannot steer it)
- [x] Release builds: CI exports Linux/Windows/macOS on `v*` tags → GitHub pre-release with checksums (`.github/workflows/release.yml`); dry-run builds on PRs that touch the export setup
- [ ] itch.io upload from the same workflow, once the page exists (butler key in GitHub Actions secrets)

### C2 — Cadence (every milestone) — GitHub first
- [ ] First devlog after 4.3 (menus, flags, jet), once the C1 visual baseline and basic juice are in
- [ ] Devlog post per milestone in `docs/devlog/`, announced in GitHub Discussions
- [ ] Public tech-demo build per sprint on GitHub Releases ("Jet demo", "Conquest alpha", "Bots alpha")
- [ ] Public project board mirroring this roadmap; `good first issue`s refreshed each milestone
- [ ] Bot-match demo before multiplayer; community playtests once multiplayer lands (Sprint 6)

### Later — when channels are chosen
- [ ] Discord server (#devlog, #playtest, #feedback), linked from the main menu and README
- [ ] itch.io page with automatic builds; clips for Reddit / YouTube / Bluesky / X
- [ ] Steam page for wishlists, once the game looks good enough to show
- [ ] Press kit (screenshots, logo, fact sheet) before the first big announcement

## Sprint 1: Core Flight & Sandbox — ✅ Complete
- [x] Godot 4.4.1 project with `JoltPhysics3D` (not a valid engine name: it really ran on Godot Physics until the Jolt PR) and Vulkan Forward+
- [x] `HelicopterController` 6-DOF flight model + prototype gunship mesh & spinning rotors
- [x] `PlayerController` FPS movement, vehicle enter/exit (`E`), camera toggle (`V`)
- [x] `ConquestManager`, `CapturePoint` (Alpha/Bravo), and `GameHUD`
- [x] Procedural desert terrain shader (`desert_terrain.gdshader`), helipad, and bunkers in `test_desert.tscn`
- [x] Headless `--import` and physics smoke test verified with zero errors

## Sprint 2: Ground Vehicles & Combat — ✅ Complete
- [x] `HumveeController` 4-wheel `VehicleBody3D`
- [x] `RocketProjectile` ballistic sweep + splash impulse (helicopter rocket pods + RPG) and hitscan rifle
- [x] `HealthComponent` reusable node — signals `damaged`, `healed`, `died`, `health_changed`; wired to player, helicopter, utility vehicle, tank
- [x] `VehicleSpawnManager` — registers vehicle + spawn point, auto-respawns after 30 s on death (replaced by `VehicleSpawn` nodes in 4.2)
- [x] `TankController` — `RigidBody3D` tracks tank: drive/steer forces, anti-slip, turret yaw (mouse X), barrel pitch clamped −5°/+15°, AP cannon hitscan + `CannonShell` tracer
- [x] `CannonShell` tracer scene and script
- [x] `KitSelectMenu` (Assault / Engineer / Medic / Sniper) — kit picker with confirm countdown, applies kit health to `HealthComponent`
- [x] Player death → `KitSelectMenu` shown → kit applied → respawn at `SpawnUSMC`
- [x] `SpawnUSMC` and `SpawnOPFOR` markers added to `test_desert.tscn`
- [x] All 7 `class_name` declarations registered; headless import + scene load — exit 0, zero errors

## Sprint 3: Fixed-Wing Air — ✅ Complete
- [x] `JetController` fixed-wing flight model — lift ∝ v² × AoA with stall, parasitic + induced drag, fly-by-wire rate command, AoA limiter, stick-free auto-trim
- [x] Jet weapons: hitscan 20 mm cannon with tracers, free-fall bombs (4, rearming)
- [x] Crash damage from impact speed; destroyed vehicles kill their occupants
- [x] `HealthComponent` added to the helicopter (300) and utility vehicle (200) — previously documented but missing
- [x] Map enlarged to 8 × 8 km with a 900 m runway; jet spawns at the threshold
- [x] Headless flight-model test (`tests/jet_flight_test.gd`)

## Sprint 4: Conquest Loop — Teams, Respawn, Menus & Large Maps (in progress)

The match layer is built server-authoritative in shape: players *request* a team,
kit or spawn and the match manager decides. Bots (Sprint 5) and network peers
(Sprint 6) plug into the same participant registry.

### 4.1 Teams (red vs blue) — ✅ Complete
- [x] `Teams` definitions in one place: names, colours, `enemy_of`, `of(node)`, friendly-fire rule
- [x] Player has a team; occupied vehicles take their crew's team
- [x] Capture points count real teams (previously everyone counted as USMC)
- [x] Owned flags stay owned when nobody is near (previously they decayed to neutral)
- [x] Friendly fire off by default; self-damage and crashes still apply
- [x] Deaths cost the victim's team a ticket (`on_player_killed` was never called)
- [x] Respawn at your own team's base; team picker on the death screen (interim, until 4.3)
- [x] HUD: own team highlighted, team-coloured tickets, flag capture progress bar
- [x] Capture points support `initial_team` and `capturable = false` (main-base flags)
- [x] Headless test (`tests/teams_test.gd`, 43 checks)

### 4.2 Match & spawning — ✅ Complete
- [x] `MatchManager` with a participant registry (id, name, team, kit, score, kills/deaths); kill credit through vehicle occupants
- [x] `SpawnPoint` nodes owned by a base or a flag; capturing a flag gives you its spawns; spawns spread out and snap to the ground
- [x] Main bases are uncapturable flags, so bases and captured flags share one ownership model
- [x] `VehicleSpawn` nodes (replacing the unused `VehicleSpawnManager`): one vehicle per spot, tied to base/flag ownership, wreck then respawn
- [x] Abandoned-vehicle respawn (empty and away from its spawn for N seconds)
- [x] Respawn timer with queued deploy; kit speed applied (only health was)
- [x] Deploy menu lists only the spawn points your team holds and falls back to the base if a flag is lost
- [x] Test map: OPFOR main base 400 m north with its own tank and utility vehicle; a utility vehicle at Alpha for whoever holds it
- [x] Main-base flags look different (bigger banner, team-coloured ring) and the HUD says `HOME BASE` / `CANNOT BE CAPTURED` — from the first play-test
- [x] Deploy menu drawn above the HUD; clear selected state on team / kit / spawn buttons
- [x] Headless test (`tests/match_test.gd`, 59 checks)

### Hardening — ✅ Complete (except deleting merged branches)
From the 2026-11-27 review; fixes the [Known issues](#known-issues) marked *Hardening*.
- [x] Combat fixes: rifle and rocket/bomb flight rays hit soldiers (World + Players + Vehicles, excluding the shooter); tank shells get HE splash so armour can hurt infantry; one shared `Explosion` for rockets, bombs and tank shells (direct hit counts once, a multi-shape vehicle takes splash once); rockets and bombs credit the occupant who fired them, fixed at launch, while your own fire still hurts the vehicle you're in
- [x] Ticket bleed grows with the flag lead (fractional accumulator instead of `ceil()`; `bleed_rate = 2.0`, so 1 ticket/s at full control on the test map), with a test (`tests/combat_test.gd`, 33 checks)
- [x] CI: GitHub Actions runs the headless import and all test suites on every pull request and push to `master` (`.github/workflows/ci.yml`)
- [x] Shared test helpers (`tests/test_base.gd`) and one runner script (`tests/run_all.sh`) instead of copy-pasted helpers in each suite
- [x] Repo hygiene: commit `*.import` files; raise key GDScript warnings to errors (untyped declarations, plus unused and shadowed variables, standalone expressions and unreachable code); tidy `test_desert.gd`; remove unused tank exports
- [ ] Repo hygiene: delete merged branches and the old worktree
- [x] Pre-public clean-up from C0: remove the converter tool and Refractor notes; generic in-game vehicle and weapon names

### Engine upgrade: Godot 4.7.2 — ✅ Complete
- [x] Handling baseline first: `tests/handling_test.gd` (29 checks) pins how the soldier, utility vehicle, tank and helicopter handle on 4.4.1, each number with a pass band, so a physics change shows up as numbers. It found the two vehicle issues under [Known issues](#known-issues)
- [x] Godot 4.4.1 → 4.7.2 in its own PR: every suite passes unchanged, every handling number stays in its 4.4.1 band and the jet envelope is identical. CI, README, docs and `.gitignore` moved to 4.7.2; CI checks the Godot download against the release's `SHA512-SUMS.txt`
- [x] `Project > Tools > Upgrade Project Files` run once as its own mechanical commit: real scene UIDs instead of the invalid hand-written ones, 4.6+ scene format. Proven a no-op: all 13,497 stored property values dump identically before and after
- [x] Found while upgrading: **the game never ran on Jolt.** `3d/physics_engine="JoltPhysics3D"` isn't a registered name, so Godot silently used Godot Physics. The setting now says `GodotPhysics3D` explicitly (no behaviour change); the switch is the next milestone
- [x] New warnings as errors: `missing_await`, `confusable_temporary_modification`

### Physics: Jolt + vehicle fixes — ✅ Complete
- [x] Switch `3d/physics_engine` to `"Jolt Physics"` (checked: a body launched at 1,000 m/s is clamped to Jolt's 500 m/s); rework the jet's crash check (Jolt spreads an impact's speed loss over several ticks, so the one-tick `crash_speed_loss` never fired): now the velocity change within 0.15 s while touching something, with no-damage checks for the hard turn, the stall and a gentle landing; re-measure `handling_test.gd` and re-pin its bands on purpose (soldier, helicopter and jet unchanged; see [Gameplay Systems](gameplay_systems.md) for the vehicles)
- [x] Fix the tank so it drives: frictionless hull, and the controller applies the tracks as forces (power-limited drive, brakes that hold on slopes, sideways grip, commanded turn rate). 17 m/s top speed, 30°/s pivot, 15°/s at full speed; speed, turn, braking, tilt and a 20° slope hold are pinned
- [x] Fix the utility vehicle's direction so `W` drives it nose first (negative engine force; `A` / `D` steer the natural way), pinned in `handling_test.gd`
- [x] Play-test checklist: utility vehicle, tank, helicopter, jet take-off and crash, soldier on slopes and stepping onto vehicles. Four rounds, 2026-12-04/05: the utility vehicle's boat-like rocking and then its hard roll edge on hills were fixed (suspension force, then dampers 1.5 / 5.5); the tank camera now follows the turret, which is stabilised; everything else passed

### 4.3 Menus — ✅ Complete
- [x] Main menu: Play (map select) / Settings / Quit, plus a community link bar (GitHub for now; Discord and a devlog join when they exist) — the game no longer boots straight into the test map
- [x] Match options when starting a game: tickets, respawn time, friendly fire (`Teams.friendly_fire` is gone; `MatchSettings` is injected per match)
- [x] Deploy screen replacing `KitSelectMenu`: team → kit → spawn point on a map overview. `MapOverview` is reused by the 4.4 minimap (`interactive = false`, `show_spawns = false`, `follow_radius` ≈ 250, `follow_target` = the player)
- [x] `Esc` pause menu: Resume, Change team/kit, Suicide (replaces the temporary `K` key), Settings, Quit to menu
- [x] Settings persisted to `user://settings.cfg`: mouse sensitivity, invert Y, FOV, volume, fullscreen
- [x] `Tab` scoreboard; end-of-round screen with restart / back to menu
- [x] Gamepad buttons for the menus (A, B, Start, Back)
- [x] Screens checked in a window at 1920×1080 and 1280×720 (screenshot scripts in `tests/visual/`); layout fixes from that run are in
- [x] Hands-on play-test of the menus (2026-12-04/05): map hover tooltips, `Enter` to deploy, pause → Change team / kit → Suicide, round end → Restart / Back to menu all pass. A controller is still untried

### 4.4 Large maps (in progress: the graybox is done)
- [x] Graybox first: lay out the first original map — two main bases (airfield/helipad + armour), flags 600–1,200 m apart. Done as **Desert Outpost** (`graybox_desert.tscn`, [Gameplay Systems § 14](gameplay_systems.md#14-maps)): bases 2.8 km apart (kept under 3 km while there are no bots, so it plays on foot), 5 flags 658–1,000 m apart — a forward flag per team (Depot, Ridge) and 3 neutral (Quarry, Town, Oasis) — on generated terrain (`GrayboxTerrain`: hills, ridges, wadis and flat pads as data, mesh + heightfield at load) with a town, walled compounds and seeded cover along the routes. Test: `tests/graybox_map_test.gd` (62 checks)
- [ ] Tune the graybox in play-tests: distances, flag count, vehicle mix, bleed rate (300 tickets last ≈ 17 min at a one-flag lead), how much cover; then decide the Terrain3D move. First play-tests (2026-12-04/05): the distances and the small towns feel right for this stage; the ground went from 8 m to 4 m facets (the creases jolted the utility vehicle) and is drawn in culled chunks; then 2 m (≈ 8.4 M triangles, on Jolt), which played smoothly with no noticeable load. Vehicle mix, bleed rate and cover still need bots or more players to judge
- [ ] Terrain3D 1.1.x (MIT GDExtension): sculpted/painted heightmap terrain, `Full / Game` collision so far-off vehicles and bots don't fall through, ≥ 2 m vertex spacing; Git LFS for region data. Picked over TerraBrush in the engine-assets review (2026-12-09; TerraBrush is a beta with one main maintainer and no normal query, so the ground would no longer match its collision triangle for triangle). Terrain3D is stable, with Linux x86_64 / macOS universal / Windows builds, and an API that maps onto `GrayboxTerrain` (`get_height`, `get_normal`, `get_mesh_vertex`, collision modes, navmesh source geometry). In steps:
  - [ ] Trial branch (1–2 days): vendor a trimmed `addons/terrain_3d` (no `csharp/`, no `demo/`, only the platforms we ship), credit it in `ASSETS.md`. Go only if it loads in 4.7.2 and under `--headless` in CI, a test finds its heights, normals and downward rays match today's `height_at` / `normal_at`, and the Dell runs it at least as fast as the chunked terrain of #35 (try `lightweight.gdshader`, no terrain shadows, tuned `mesh_lods` / `mesh_size`)
  - [ ] Procedural heights through Terrain3D: `GrayboxTerrain` keeps `compute_heights()` and imports them at load (`import_images`, `vertex_spacing` 2, regions of 1024), collision `FullGame`; its API becomes a facade over `Terrain3DData`, so callers and tests don't change; the outer ground stays. No region files committed yet
  - [ ] Bake and sculpt: save the regions, add Git LFS (`.gitattributes`, `lfs: true` in both workflows), then sculpt and paint in the editor; tests that read `heights[]` move to the facade
  - [ ] Look: the desert shader on Terrain3D's material, original or CC0 textures, scrub and rocks through its instancer
  - Risks: native code we can't rebuild (a Godot upgrade can break it), LFS quota, fragment cost on integrated graphics
- [ ] Sculpt and paint the grayboxed layout: dunes and wadis for cover, a few dense points of interest (town, airfield, bunkers)
- [ ] Roads and towns: the road pieces of Kenney's City Builder kit (CC0 models, 54–154 triangles, 1-tile pieces) recoloured for the desert by swapping their shared 512 px palette texture; towns laid out on a `GridMap` (as the kit's `builder.gd` builds its `MeshLibrary`), which draws a whole town in few draw calls. The kit's buildings, trees and lawns don't fit 1991 Iraq; its CC0 click sounds may serve the UI
- [ ] Out-of-bounds zone with return-to-battle warning
- [ ] HUD minimap built on the 4.3 map overview (flags, own position/heading, friendly vehicles)

### Sprint 4 wrap-up
- [ ] v0.2.0: git tag and `CHANGELOG.md` entry the devlog can point to — moved to [Consolidation](#consolidation--next). The README status was updated on 2026-12-06

## Weapons & ammo

Design: [Weapons & ammo design](weapons_ammo_design.md). Set in the 1991 Gulf War: USMC
carry the M16A2 and SMAW, OPFOR the AKM and RPG-7.

### Phase 1: magazines, reload, HUD, flag resupply — ✅ merged (#13)
- [x] `WeaponDef` / `AmmoDef` data, `WeaponInventory` with `in_mag` + reserve per weapon, `R` reload with tactical and empty times, dry fire, firing moved to `_physics_process`
- [x] Per-team weapons: M16A2 / AKM and SMAW / RPG-7, full loadout on every spawn
- [x] Flag resupply: 10 s in an owned flag zone (`resupply_time` match option), reset on leaving, contest, loss or death
- [x] Weapon panel, reload bar, low-ammo hint and resupply bar on the HUD
- [x] `weapons_test`, `resupply_test`, `weapons_hud_test`

### Phase 2: kit loadouts (with 5.1) — partly built (#19)
- [x] M16A2 burst and single (no auto), AKM auto and single, cycled with `B` (`fire_mode`); mode shown in the weapon panel
- [x] AT launcher (SMAW / RPG-7) on the Engineer only; other kits have one weapon slot (owner decision D4). Still open: bots do not use the launcher yet, so they cannot field it against armour
- [x] Kit cards show the team's real designations (`Kits.weapon_names`: M16A2 / AKM, plus SMAW / RPG-7 for the Engineer)
- [ ] Medic M249 / RPK, Sniper M40A1 / SVD and the M9 / Makarov secondary: those kits carry the team rifle until the weapons are built
- [ ] Vehicle ammo per the owner's decision (D10): finite shells, rockets, cannon rounds and bombs, refilled at friendly flags and base rearm pads
- [ ] Hit zones, damage falloff and vehicle armour classes for small arms
- [ ] Phase 3 and later: projectile bullets with gravity and drag (D3), Sniper zeroing, bots using ammo, server-side inventories in Sprint 6

## Sprint 5: Bots

### 5.0 Controls & soldier split — minimal version done
- [x] Soldiers read a `SoldierControls` object (move, look, sprint, crouch, fire, one-shot edges) filled by local input or a bot brain, instead of reading `Input` directly. A new test drives a soldier and a bot through it (`controls_test`)
- [x] A bot is a `PlayerController` with `is_bot` set: it never takes the camera, the HUD or `is_local`. This is the minimal split, not the full one
- [ ] Vehicles still read `Input` directly (5 scripts, the APC included), so bots and network clients cannot drive them yet; bots drive only the APC, through its seat API (`drive`, `aim_at`, `fire_gun`)
- [ ] Full split of `PlayerController` into a soldier body and a local-player layer (camera, HUD, menus), wired per player by `MatchManager` instead of `find_child`

### 5.1 Simple bots — done
- [x] Infantry bots hunt the nearest enemy at once, with poor aim: they mostly miss at range and hit reliably up close (`BotBrain`)
- [x] Bots use the same deploy and spawn rules as humans; `BotDirector` fills each team to *bots per team* (0 to 16, default 4) and redeploys them after the respawn timer
- [x] Bots show on the scoreboard, score kills and cost tickets like anyone
- [ ] Open: humans who change team on the deploy screen after the fill can unbalance the teams (no trim or top-up yet)
- [ ] Open: bots capture flags they walk through, because any `PlayerController` counts. Accepted for now
- [x] **Bots use APCs.** A squad with a far objective (> 220 m) boards a friendly APC within 70 m, rides it to 70 to 90 m short of the objective and dismounts facing any threat (`BotTransport`, `BotDriver`, `bot_transport_test`, `bot_transport_edge_test`)
- [ ] Open: bots use only the rifle, never a launcher or gadgets, and pick a random kit. They ride APCs as a squad and crew tanks, APCs (driver and gunner) and utility vehicles (BotCrew), including the tank roof gun; they never fly, and never use the coaxial gun
- [ ] Open: no navmesh. Bots steer with whisker rays and an unstick routine, so they can get lost behind large obstacles on Desert Outpost
- [x] Audio: see the Audio section below (phase 1 done). The open follow-ups are listed there
- [ ] Open: tune the aim cone and reaction times by play-testing
- [ ] Open: bot-aware difficulty options and flag-oriented roles (squads are done, see 5.2)
- [ ] Kit loadouts: real weapons and gadgets per kit (sniper rifle, LMG, SMG, AT mines, C4, medkits, grenades), so kits — and bots — play different roles
- [ ] Faction-true equipment for the 1991 setting (started: each team's rifle and launcher in weapons phase 1): per-team weapons per kit (USMC M16A2 / M249 / SMAW / M40A1 / M9; Iraqi Army AKM / RPK or PKM / RPG-7 / SVD / Tariq) and per-team vehicles (M998 HMMWV, M1A1, AH-1W, AV-8B against UAZ-469, T-72, Mi-24), renamed in game by designation
- [ ] IFF: team-coloured name tags / markers for friendlies, crosshair name on enemies
- [ ] Simple vehicle use (drive a utility vehicle or tank to a flag) — stretch

### 5.2 Bot tactics — done (play-tested in rounds 2 and 3: cover, peeks, tracer colours; tuning continues)
- [x] **Tracers.** Every rifle shot draws a red (USMC) or green (OPFOR) streak from the muzzle, from a pool of at most 96 (`TracerPool`, `tracer_test`)
- [x] **Weapon models.** Original low-poly M16A2, AKM, SMAW and RPG-7 (`WeaponModel`). A first-person viewmodel on the camera (kick, reload lower-and-raise, raise on a switch, muzzle flash, tracers start at its muzzle) and the same model carried by every soldier, so enemies are seen holding rifles and launchers (`weapon_model_test`). Open: play-test the viewmodel position and size; it can poke through walls
- [x] **Class models.** Each class has its own low-poly body (Assault, Engineer, Medic, Sniper) in the USMC desert or OPFOR olive uniform, with team patch, a leg swing and two-bone arms holding the weapon (`SoldierModel`, `soldier_model_test`). Play-tested: they read as blocky, so real models are planned (see C1 and [Consolidation](#consolidation--next)). Open: no walk or aim animation beyond the pitch, no per-class OPFOR headgear variety, no third-person death animation
- [x] **Squads.** Bots form squads of up to four per team and move in formation (file, wedge, diamond) behind a leader (`BotSquad`, `squad_test`)
- [x] **Fan out, bound and overwatch.** On contact the squad spreads into a line and advances by fire and manoeuvre: half bound to cover while the rest shoot, then swap. Inside 35 m everyone charges
- [x] **Suppression.** Near misses and hits build a 0..1 value that decays, faster in cover. Suppressed bots aim worse, burst shorter and pause longer (`Suppression`, `suppression_test`)
- [x] **Cover.** Suppressed bots run to the nearest covered spot, hold, peek to fire and go back until they recover (`CoverFinder`, `cover_test`). A squad whose members are all suppressed holds. `tactics_e2e_test` runs it all together
- [ ] Open: tune by play-test: bound length, formation spacing, how often pinned bots peek (they fire about two rounds in eight seconds), suppression gains, tracer look (checked only headless so far)
- [ ] Open: **navmesh.** Squads and cover use straight lines and whisker steering, so a formation can snag on large obstacles
- [x] **Vehicles.** Squads ride APCs and dismount on arrival or contact (see 5.1). Open: bots do not drive the tank, utility vehicle or aircraft, and none man the APC gun
- [x] **Player suppression feedback.** A dark vignette (alpha up to 0.6) follows the local player's value and a near miss plays a whiz-by (`SuppressionVignette`, `bullet_whiz`, `suppress_feedback_test`). Visual and audio only, no aim effect
- [ ] Open: muffled sound or ringing under heavy suppression
- [ ] Open: **flanking.** A squad only advances along the line to the enemy; no side routes
- [ ] Open: **grenades** (clearing a covered bot) and **medics** (reviving a squad mate)
- [ ] Open: cover is only what is in the `cover` group (rocks, berms, bunkers on Desert Outpost) plus rings of open ground; crouching does not lower the capsule yet, so low cover does not count
- [ ] Open: a tracer setting in the options menu (only the static kill-switch `TracerPool.enabled` exists)

### Death view & spectator — done (needs a play-test)
- [x] **Bots fight from cover.** Wider cover search (60 m), engaged bots stay tethered to cover and peek in short bursts, cover-to-cover hops toward far goals, stalemate advance (`cover_test`, `tactics_e2e_test`)
- [ ] Open: play-test the peek and hop timings (`ENGAGE_HIDE_*`, `HOP_*`, `STALEMATE` in `BotBrain`)
- [x] **Hit flash.** A non-lethal hit flashes the screen red (strong tint plus edge vignette) for at least 2 frames and 40 ms (`DamageOverlay`)
- [x] **Death fade.** On death the red fades to black over 1 s with `YOU DIED` and `KILLED BY <name>` (`death_feedback_test`)
- [x] **Spectator.** At black the view moves to the densest mixed fight, at most 50 m up and 50 degrees of pitch (`SpectatorCamera`). The deploy screen is hidden meanwhile and returns on Space / Enter / click, when the timer ends, or from *Change team / kit*
- [ ] Open: vehicle hull hits do not flash the screen
- [ ] Open: the spectator cannot be moved or cycled by the player; no follow-a-teammate view (spectator controls to cycle targets)
- [x] Hit and death sounds (a grunt on a hit, a lower-pitched one on death) are in; see Audio

## Audio

### Phase 1: plumbing and sounds — done (play-tested: volume sliders, music and footsteps pass; rifle shots cut twice, now 0.3 s, to re-check)
- [x] Picked drafts processed into `godot/assets/audio/` by `tools/process_audio.py` (mono 16-bit 44.1 kHz, loops with a loop chunk)
- [x] Buses Master, SFX (limiter), UI, Ambience, Music and a volume slider for each in Settings
- [x] `Sfx` pool: positional shots, impacts and explosions, flat UI sounds, looping engines; 32-voice cap
- [x] Gameplay: shots per weapon and team, dry fire, reload, switch, impacts by surface, explosions, footsteps, hit and death sounds, tank/helicopter/jet weapons, engine loops, vehicle destruction
- [x] UI: button clicks, flag-captured and resupply cues, desert wind
- [x] Music: the menu track (`the_ridge_at_noon.mp3`, looped, 1 s fade in and out) on the Music bus; its own commit so it can be reverted if the redistribution terms turn out to forbid it (see CREDITS.md)
- [ ] Open: **in-match music.** No track yet; the Music bus and slider exist
- [ ] Open: **vehicle enter and exit sounds.** All drafts were clipped and rejected; to be regenerated
- [ ] Open: **far and close gun layers.** One shot sound per weapon, so distant fire does not sound distant
- [ ] Open: **reverb zones** (town, bunkers, open desert)
- [x] **Suppression whiz-by** for near misses on the local player: `bullet_whiz`, `impacts/whiz_01..02`, derived from the metal impact takes by `process_audio.py --derive-only`
- [ ] Open: **player suppression effects** (muffling, ringing) on top of the vignette
- [ ] Open: **proper licensing of the drafts.** Every sound is an AI-generated draft whose model and licence are to be confirmed by the owner; replace or license them before a public release (see `godot/assets/audio/CREDITS.md`)
- [ ] Open: more surfaces (footsteps and impacts are sand only), a focus-change tick, enemy flag-capture cues

## APCs

- [x] One 8x8 APC per side: USMC LAV-25 (25 mm cannon) and OPFOR BTR-60PB (heavy MG), `VehicleBody3D` with eight wheels, 90 km/h, strong brakes; seats for a driver, a gunner and four passengers behind one seat API (`free_seat`, `occupy`, `leave`, `is_full`, `occupant_changed`, `drive`, `aim_at`, `fire_gun`) that people and bots share; team-locked; hull health 350, wreck and respawn like the other vehicles; spawns at both main bases (two per team on Desert Outpost). See [Gameplay Systems § 15](gameplay_systems.md#15-apc). Play-test needed (handling, seat comfort, the gunner's view)
- [x] Bots board and drive APCs to flags and combat zones (`BotTransport` and `BotDriver`; gameplay systems § 8b). Open: gunner bots (the gunner's seat stays empty), vehicle ammunition, bots using launchers against armour, a navmesh so a long wall cannot defeat the driver
- [ ] An APC cannon sound of its own (it reuses the jet cannon), seat switching without leaving, a turret stabiliser
- [ ] USMC APC becomes the **AAVP7A1** amphibious assault vehicle (the "amtrac"), as the Marines drove it into Kuwait in 1991; the OPFOR BTR-60PB stays as it is, so the two sides look and drive differently. Planned 2026-12-09:
  - Real figures: 7.9 m long, 3.3 m wide, 3.3 m tall, about 23 t (26 t loaded), tracked, 72 km/h on roads, 3 crew and 21 troops; the 1991 weapon station carries a 12.7 mm machine gun and a 40 mm grenade launcher. No bolted-on applique armour (that came after 1991)
  - Model: built in code like the utility vehicle's (`HmmwvModel`): one vertex-coloured mesh with a boxy hull, the raked scow bow with its headlight clusters, six road wheels, the sprocket, idler and a track band a side, the weapon station front right, the driver's and commander's hatches front left, roof cargo hatches, the rear ramp outline and whip antennas. Proportions from public-domain US military photos (Wikimedia Commons); no image goes into the repository
  - Drive, first step: keep `ApcController`'s `VehicleBody3D` with hidden wheels under the tracks, so bots, `BotTransport` and the APC tests keep working (it turns like a wheeled vehicle). Later, if play-tests want pivot turns: the tank's track forces shared with the APC
  - Guns: the gunner's seat gets the 12.7 mm (primary) and the 40 mm grenade launcher (secondary: lobbed rounds with a small blast through `Explosion`) in place of the 25 mm cannon; its own armour profile (aluminium hull: rifles never, heavy rounds and rockets sooner than the tank)
  - Tests: the APC suites unchanged; a model check (one surface, triangle budget, tracks on the ground, guns on the weapon station)

## Destruction

Destroy Anything (CC BY 4.0, Blythe Rutherford), chosen in the engine-assets review (2026-12-09).
It cuts a model into pieces once (Voronoi); in play a blast only hides pieces and switches their
collision off, so nothing is cut at runtime. Debris comes from a pool on its own layer (bot rays
pass through it), and the broken pieces are the same on every machine (host-authoritative sync
is built in, for Sprint 6).

- [ ] Trial: vendor only `runtime/`, `core/`, `icons/` and `LICENSE` under `addons/destructible_maker/` (the path its code expects). Leave out `editor/` and `plugin.gd`: the editor part checks GitHub daily and overwrites the addon with no checksum, adds an autoload and can load a test from our `res://tests/`. Check the headless import stays warning-clean (some of its code is untyped) and time cutting one of our code-built wall boxes into pieces. Credit "Blythe Rutherford" and note the changes, as CC BY 4.0 requires
- [ ] First PR, breakable walls: wall runs in `graybox_buildings.gd` become 4 m panels (one shared piece set per panel height); rockets and tank HE break them through `explosion.gd` (the tank's death blast less or not at all); a `Destruction.enabled` kill-switch, off in `test_base`. Tests: a blast breaks pieces, a World-mask ray passes through a gap a tick later, debris never blocks bot rays, the same blast breaks the same pieces, debris stays within the pool and is gone after its lifetime, the kill-switch works, and no updater or `HTTPRequest` code is under `addons/`
- [ ] Budget for integrated graphics (to check on the Dell): pool ≤ 24 pieces, ≤ 4 per blast, ≤ 3 s, debris without shadows, 16–32 pieces per panel, no bullet damage, a blast under 1 ms
- [ ] Then: building shells, sandbags and bunkers. Bots: a destroyed cover object leaves `CoverFinder.GROUP`, and a bot drops a cover spot that broke
- Not for: vehicle wrecks (the scorched wreck stays), rocks and berms, the "fall and stay" rubble mode (its rubble blocks sight and isn't synced). Breakable tracks are a tank mobility state, not mesh breaking
- Rejected: GAMS Mesh Shatterer 0.1.0 (new bodies every blast, fragments on the World layer that block bot sight, kept forever by default, random per machine)

## Sprint 6: Multiplayer & Linux Release
- [ ] Headless dedicated server mode (`--headless`)
- [ ] Server-authoritative vehicle ownership, hit registration (damage applied by the server, not the shooter), and `MultiplayerSynchronizer` replication
- [ ] Server browser / direct-connect UI on top of the Sprint 4 menus
- [ ] Standalone Linux binary export

## Sprint 7: Atmosphere & Air Defence
- [x] Night match option: Time of day switch in Match Options darkens the sky on Test Desert and Desert Outpost (`EnvironmentTimeOfDay`)
- [ ] Open: night flares, illumination rounds and night vision goggles; the night match has only the dim moon and the ambient floor
- [ ] Mobile AA vehicle + fixed AA emplacements, guided SAM projectile
- [x] Smoke, dust and fog: explosion smoke and dust, impact dust, tank muzzle smoke, rocket trails, dust behind vehicles, drifting fog banks (`FxPool`, `DustTrail`, `FogBanks`); untuned, awaiting a play-test
- [ ] Full particle pass beyond that (rotor downwash, burning wrecks, smoke grenades); bots should not see through smoke (fog already hides people from them)
- [ ] Rest of the audio pass: doppler and the items under Audio (the rotor loop, engine loops and desert wind are in)

## Known issues

*From the 2026-11-27 review. Each item is a verified fact about the code or repo today; the
italic note says which milestone fixes it.*

### Gameplay
- [x] **Rifle can't hit soldiers** — its ray mask was World + Vehicles (5); infantry are on Players (2). *Fixed in Hardening: mask 7.*
- [x] **Tank can't hurt infantry** — the cannon ray ignored Players and the shell had no splash. *Fixed in Hardening: mask 7 and an HE `Explosion`.*
- [x] **Rockets and bombs fly through soldiers** — the flight ray ignored Players; only the splash hurt them. *Fixed in Hardening: mask 7; the body hit takes full damage once.*
- [x] **Rockets and bombs lose their pilot in flight** — they credited the helicopter or jet, whose team and occupant were looked up on impact. If the pilot bailed out (or the vehicle was destroyed) first, the blast hurt teammates with friendly fire off and nobody got the kill. *Fixed in Hardening: the occupant is the attacker, fixed at launch.*
- [x] **Ticket bleed is flat** — `ceil(bleed_rate × difference / total)` was 1 ticket/s for *any* flag deficit. *Fixed in Hardening: fractional accumulator.*
- [ ] **Kits differ only a little** — each team has its own rifle and only the Engineer has the launcher, but the Medic and Sniper carry the team rifle and no kit has gadgets (mines, C4, grenades, medkits). *5.1 kit loadouts, weapons phase 2*
- [ ] **Particle effects are first drafts** — explosions, impacts, rocket trails and vehicles now raise smoke and dust, and fog banks drift in, but none of it has been tuned by eye yet. *C1*
- [ ] **No anti-air** — the counter-loop's "AA beats air" is missing, and OPFOR has no jet. *Sprint 7*
- [x] **The tank can't move** — its hull and track boxes sat on the ground with the default friction (1.0), which holds 62 t with about 600 kN; `drive_force` was 220 kN and `turn_torque` 180 kNm, so it stayed at 0 m/s and 0°/s. *Fixed in Physics: Jolt + vehicle fixes: frictionless hull, track forces in the controller.*
- [x] **`W` drives the utility vehicle tail first** — `VehicleBody3D` drives toward its +Z, but the scene, seat and chase camera treat −Z as the front, so from the player's view `W` reversed and `A` / `D` steered like a car in reverse. *Fixed in Physics: Jolt + vehicle fixes: the engine force is negated.*
- [x] **The game runs on Godot Physics, not Jolt** — `"JoltPhysics3D"` was never a valid engine name, so every vehicle was tuned on Godot Physics. *Named explicitly in the 4.7.2 upgrade; switched to `"Jolt Physics"` in Physics: Jolt + vehicle fixes.*

### Architecture (blocks bots and multiplayer)
- [ ] **Vehicles read `Input` directly** (5 scripts). The soldier now reads a `SoldierControls` object, so bots can walk and shoot, and bots drive the APC through its seat API, but only the local keyboard can drive the other vehicles. *Next step of 5.0*
- [ ] **`PlayerController` is still soldier and local player in one.** Bots work around it (`is_bot` skips camera, HUD and settings), but the full split is still to do. *5.0*
- [ ] **Damage is applied by whoever fires** (hitscan in the shooter's script, blasts in `Explosion.detonate()` called by the projectile or tank) — fine single-player, not authoritative for multiplayer. *Sprint 6*
- [x] `Teams.friendly_fire` was a static, global setting. *Fixed in 4.3: it is a `MatchSettings` option, applied through `MatchManager.allows_damage`.*
- [x] Unused tank exports `linear_damping_ground` and `turret_turn_speed`. *Removed in Hardening.*
- [ ] The helicopter's second seat position is defined but unused. *When multi-seat vehicles arrive*

### Repo & tooling
- [x] **No CI** — four headless suites (~100 s) only ran by hand; test helpers were copy-pasted between suites. *Fixed in Hardening: `test_base.gd`, `run_all.sh` and GitHub Actions CI.*
- [x] `.gitignore` excluded `*.import` files; Godot 4 expects them committed, which matters once real textures and models arrive. *Fixed in Hardening: committed.*
- [x] GDScript warnings weren't raised to errors (the docs used to claim they were). *Fixed in Hardening: untyped declarations and a few other warnings are errors (see [Architecture §7](architecture.md#7-code-conventions)).*
- [x] `test_desert.gd` had stale comments and hard-coded "v0.1.0". *Fixed in Hardening: it prints `application/config/version`. The version itself (0.1.0) goes to 0.2.0 at Sprint 4 wrap-up.*
- [ ] Merged branches are still around: 29 of the 37 remote branches besides `master` are merged or folded into the open stack, and leftover worktrees from scripted runs are still on disk. *Consolidation, with the owner's OK*
- [x] **A flaky suite:** `bot_transport_edge_test` ("once the person is out the squad rides") failed now and then, once in CI on #20: a timing race in the test, not in the game. *Fixed in Consolidation (#20, #23)*
- [ ] **CI is close to its time limit:** about 15.5 of 20 minutes, and its actions still target the deprecated Node.js 20. *Consolidation*
- [ ] **No performance test:** the frame rate is only judged by eye in play-tests (fine at 16 bots a side). *Consolidation*
- [ ] Some internal identifiers still use real designations: `HumveeController`, `humvee.tscn`, the `Humvee` map nodes (test output prints these node names) and `_fire_hydra_rocket`. Players never see them. *Rename later*

### Before going public
- [x] **`tools/odc-converter` and the Refractor format notes** — an extractor for *Battlefield 1942* archives contradicted the original-content policy. Removed, with the root `CMakeLists.txt` and the converter's `.gitignore` entries. *Done in Hardening*
- [x] **Real product names in game** — real vehicle and weapon designations went against the "original vehicle and weapon designs" pillar. Replaced with generic names in game, docs and comments. *Done in Hardening*. *Revised 2026-12-05: military designations of the 1991 Gulf War are back by owner decision; brand names stay out*
- [ ] **Audio of unconfirmed licence** — every sound is an AI-generated draft whose model and licence the owner still has to confirm, and the menu track's (Gemini/Lyria) redistribution terms are unchecked. The repository is already public. *Consolidation: confirm or replace before v0.2.0*

## Versioning & Playtest Release Pipeline
- [ ] **SemVer + Alpha Tagging**: Follow `vMAJOR.MINOR.PATCH-alpha.N` scheme with in-game HUD version watermark
- [ ] **Linux Tester Distribution Packaging**:
  - Self-contained `.tar.gz` bundle (`OpenDesertCombat.x86_64` + `.pck` + `start.sh` permissions wrapper)
  - `README_TESTERS.txt` with hardware/controls guide and Vulkan/OpenGL fallback commands
- [x] **GitHub Releases & CI/CD Export Pipeline**: `.github/workflows/release.yml` builds Linux, Windows and macOS on `v*` tags and makes a GitHub pre-release with checksums (C1). Not tried on a real tag yet; a changelog template is still to do
- [ ] **Playtester Feedback Loop**:
  - In-game crash log instructions (`~/.local/share/godot/app_userdata/OpenDesertCombat/logs/godot.log`)
  - GitHub Issue Template for playtest feedback (hardware, distro, steps to reproduce, targeted focus questions)
  - Optional: Itch.io restricted/password-protected channel for friends using the Itch app (delta patch auto-updates)
