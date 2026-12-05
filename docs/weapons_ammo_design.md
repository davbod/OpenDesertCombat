# OpenDesertCombat — Weapons & Ammo Design

*Design note, 2026-12-05. Phase 1 is built (see [Gameplay Systems § 8a](gameplay_systems.md#8a-weapons-ammo--resupply)); this
document keeps the plan for the phases after it, the owner decisions and the 1991 equipment
mapping.*

Reads with: [Design Goals](design_goals.md) (pillars), [Gameplay Systems](gameplay_systems.md),
[Roadmap](roadmap.md) (Sprints 5 and 6) and [Architecture](architecture.md).

Pillars: **P1** combined arms where every role matters, **P2** air superiority, **P3** big
open desert maps, **P4** conquest tension, **P5** readable, arcade-leaning combat.

---

## 1. Recommendation

Build a readable **ammunition economy** and leave inventory simulation out. Every weapon fires
from a magazine with a reserve; reloads take real time and leave the soldier exposed, with a
quicker tactical reload than an empty one. Resupply is a loop players and bots both have to
play: standing in a friendly flag's zone refills the soldier to the kit loadout. Vehicles get
finite ammunition refilled the same way. Bullets become fast projectiles with gravity and
simple drag in a later phase, because on large desert maps travel time and drop are part of
the sniper and machine-gun game.

Skipped on purpose, because they slow the fast combined-arms game (P4, P5): container mass,
stamina drained by load, breathing sway on every weapon, magazine repacking, hidden ammo
counts, backblast damage.

## 2. Owner decisions

| # | Decision | What it means |
|---|---|---|
| D1 | **One reserve pool per weapon**, not discrete magazines | `WeaponState` holds `in_mag` and `reserve`. A reload moves `mag_size - in_mag` rounds from the reserve; rounds left in the old magazine stay counted. Tactical and empty reload times stay. HUD shows `in_mag / reserve`. No repack |
| D3 | **Projectile bullets** | Fast projectiles with gravity and simple drag; zeroing on the sniper rifle only. Phases 1 and 2 ship on hitscan first |
| D4 | **Launcher on the Engineer only** | The other kits lose the launcher in phase 2; bots must field Engineers against armour |
| D5 | Loadout depth **deferred** | Fixed kit loadouts until discussed |
| D8 | **Resupply = stand next to a friendly flag for 10 s** | Inside an owned flag's zone (bases included) a timer runs; on completion the soldier is refilled to the kit loadout, never above. Leaving, the flag being contested or lost, or dying resets it. HUD: `RESUPPLYING` with a bar, then `RESUPPLIED`. Replaces ammo crates, ammo bags and drops from the dead |
| D10 | **Limited vehicle ammo, refilled at friendly flags** (and base rearm pads) | Vehicle weapons get finite ammo. A vehicle at rest, or a helicopter landed or hovering low, inside an owned flag's zone refills too (the same 10 s rule or a per-second trickle, to settle in play-tests) |
| D13 | **Real military designations**, never maker or brand names | M16A2, AKM, SMAW, RPG-7 in the game, the UI and tracked files |

Proposed vehicle ammunition for D10 (to tune in play-tests):

| Vehicle weapon | Amount |
|---|---|
| Tank cannon | 40 shells (HE only today; HE / AP split later) |
| Helicopter rockets | 28 (2 x 14) |
| Jet 20 mm cannon | 450 rounds |
| Jet bombs | 4, refilled at friendly flags like the rest (the 10 s trickle goes) |

## 3. Setting: Iraq, Gulf War 1991

> Owner directive: the game is set in Iraq during the first Gulf War. Weapons and vehicles
> must match this era and be true to the factions at war. It is fine to branch from what the
> game had, but stay historically true.

Kuwait and southern Iraq, Operation Desert Storm (17 Jan to 28 Feb 1991, ground war 24 to 28
Feb). **USMC** is I Marine Expeditionary Force. **OPFOR** is the Iraqi Army, regular and
Republican Guard units. Equipment must have been in service with that side in early 1991:
nothing later (no M4, no AH-1Z, no T-90).

Each side gets **its own** weapon per slot. `WeaponCatalog.loadout(team, kit_id)` picks by team
today; phase 2 adds per-kit weapons. Time to kill and role strength stay close between the
sides: the flavour comes from fire modes, muzzle velocity, magazine size and reload. The real
1991 match-up was very lopsided, especially in the air and at night; the game keeps the
era-true kit but not that overmatch.

### Infantry (per kit)

| Kit slot | USMC 1991 | Iraqi Army 1991 | Gameplay note |
|---|---|---|---|
| Assault primary | **M16A2** (5.56 mm, 30 rd, single and 3-round burst, no auto) | **AKM** (7.62x39 mm, 30 rd, single and auto) | USMC accurate, flat, burst. OPFOR heavier hit, more drop, auto |
| Engineer primary | M16A2 | AKMS (folding stock) | Combat engineers carried the rifle; no SMG for line Marines |
| Engineer AT | **SMAW** (83 mm, reloadable) | **RPG-7** (reloadable) | Fits D4: both sides carry a reloadable tube on the Engineer |
| Engineer mines / demo | M21 AT mine, C4 | TM-62 AT mine, TNT blocks | Later gadgets |
| Medic / support | **M249** (5.56 mm) | **RPK** (7.62x39 mm) | Medic's machine gun |
| Sniper | **M40A1** (7.62 mm, bolt, 5 rd) | **SVD** (7.62x54R mm, semi-auto, 10 rd) | Bolt versus semi-auto: an era-true asymmetry |
| Pistol | M9 (9 mm) | Makarov PM | Secondary |
| Grenade | M67 | RGD-5 | Later gadget |
| MANPADS (later) | FIM-92 Stinger | 9K32 Strela-2 | Air defence once jets matter |

Phase 1 weapons as built: M16A2 and AKM (30-round magazine, 150 in reserve, 25 damage, 0.11 s
between shots, reload 2.0 s tactical or 2.6 s empty) and SMAW and RPG-7 (one round, 3 in
reserve, 1.1 s cooldown, reload 3.5 s). Round counts and velocities for later weapons still
need checking against references before they become `.tres` values.

### Vehicles (map roles)

| Role | USMC 1991 | Iraqi Army 1991 | Notes |
|---|---|---|---|
| Utility | M998 HMMWV | UAZ-469, pickup trucks | Today's utility vehicle suits USMC; OPFOR needs its own |
| Main battle tank | **M1A1** (120 mm, about 40 rounds) | **T-72** (125 mm, autoloader); T-62 for regular units | Tank ammunition of 40 matches the M1A1 |
| IFV / APC (later) | LAV-25, AAV-7A1 | BMP-1, MT-LB, BTR-60 | A good next vehicle |
| Attack helicopter | **AH-1W SuperCobra** | **Mi-24** | Helicopter rockets of 28 are in range |
| Jet | **AV-8B Harrier II** or F/A-18C | MiG-23, MiG-29, Mirage F1EQ | The Iraqi Air Force barely flew, so a second tank instead of a jet for OPFOR is historically right |
| AA (later) | Stinger teams, Avenger | ZSU-23-4 Shilka, ZU-23-2 | |

Existing assets to check against this: the tank is one model for both teams today and needs
M1A1 and T-72 variants; the helicopter and jet are generic and need era shapes.

## 4. Kits and weapons (plan for phase 2)

Values are starting points for tuning, set as `.tres` values. Soldier health stays 100 (kits
75 to 110). The rifle's 25 damage every 0.11 s (4 hits to kill a 100 hp soldier) sets the
time-to-kill baseline.

| Kit | Primary | Secondary | Gadgets | Team job |
|---|---|---|---|---|
| Assault (100 hp, 1.0x) | Assault rifle | Pistol | Hand grenades | Line infantry |
| Engineer (85 hp, 1.05x) | Carbine | Pistol | Launcher (1 + 3 rockets), AT mines | The on-foot anti-armour role |
| Medic (110 hp, 0.9x) | Light machine gun | Pistol | Grenade, medkits | Suppression and healing |
| Sniper (75 hp, 1.1x) | Sniper rifle | Pistol | C4 | Long range, demolition |

Hit zones: head x2.0 (sniper x2.5), body x1.0, limbs x0.8. Each vehicle gets an
`armour_class` (0 unarmoured, 1 light, 2 heavy) and each ammunition type a multiplier per
class, so that infantry beats armour only with the launcher:

| Ammunition | Soldier | Unarmoured | Light | Heavy |
|---|---|---|---|---|
| Rifle, machine gun, pistol | 1.0 | 0.4 | 0.2 | 0.0 |
| Sniper bullet | 1.0 | 0.6 | 0.5 | 0.0 |
| Jet 20 mm | 1.0 | 1.0 | 1.0 | 0.25 |
| Explosives | unchanged: existing direct-hit and splash rules | | | |

## 5. Resupply and bots

The loop: spawn with a full loadout, fight, reload (tactically when safe), run low, resupply
at a held flag, go back in. Each step pulls players toward flags, which is what conquest needs.

Bots (Sprint 5.1) use the same `WeaponInventory` and controls object as humans:

- Reload when the magazine is empty, or tactically when below 35 % and no enemy has been
  visible for 1.5 s.
- Switch to the pistol when the primary is empty mid-fight and the target is within 30 m.
- Pick a fire mode by range: auto under 30 m, burst 30 to 150 m, single beyond.
- Resupply goal: when total ammo is below 25 %, the next goal is the nearest friendly flag.
  Flags are goals bots path to anyway, so this reuses the flag goal and the navmesh.
- `MatchSettings.infinite_ammo` (default off) for testing and casual matches.

## 6. HUD and input

The weapon panel at the bottom right shows the weapon name, `in_mag / reserve`, a reload bar,
`[R] RELOAD` when the magazine is empty, low-ammo colours, a `LOW AMMO: resupply at a flag`
hint and the resupply bar. Ammo counts are always shown: no hidden counts.

| Action | Default | Notes |
|---|---|---|
| `reload` | `R` | Built |
| `weapon_1`, `weapon_2` | `1`, `2` | Built; more slots in phase 2 |
| `fire_mode` | `B` | Built (M16A2 burst and single, AKM auto and single) |
| `throw_grenade` | `G` | Phase 2 |
| `zero_up`, `zero_down` | `PageUp`, `PageDown` | Sniper rifle only, with projectiles |

All bindings go through input actions so the settings screen can rebind them later.

## 7. Phased plan

| Phase | Scope |
|---|---|
| 1. Magazines, reload, HUD, flag resupply | **Done.** Weapons, ammo, reload, per-team loadouts, flag resupply, HUD, three test suites |
| 2. Kit loadouts | Kit weapon names, M16A2 burst, launcher on the Engineer only, fire-mode key, weapon slots, hit zones, falloff, armour classes, vehicle ammunition (D10), hand grenades |
| 3. Projectile ballistics | Pooled bullets with drag and gravity, sniper zeroing and hold breath, machine-gun bracing |
| 4. Resupply depth | Rearm pads, mines, C4, medkits as gadget charges |
| 5. Bots use ammo | Reload, fire-mode and pistol rules, resupply goal |
| 6. Multiplayer authority | Server-side inventories and combat resolution, client-predicted ammo |
