# Contributing to OpenDesertCombat

Thanks for helping build ODC: an original, open-source combined-arms shooter about big, open
battles. This page covers what you need to send a useful issue or pull request.

## Before you start

- **Read the [Design Goals](docs/design_goals.md)** (the pillars every feature is judged
  against) and the **[Roadmap](docs/roadmap.md)** (what's next and the known issues).
- **Pick up an issue or open one first** for anything bigger than a small fix, so we can agree
  on the approach before you spend time on it. Issues labelled `good first issue` are a
  good place to start.

## Original content only

This is the one rule that's never bent. ODC is GPL-3.0 and must stay free to redistribute.

- **No assets, map layouts, sounds, text or data from any commercial game**, including games
  that inspired ODC, even from copies you legally own. No extracting, tracing or "re-creating"
  them.
- **Era-true military designations, no brands:** weapons and vehicles are those of the 1991
  Gulf War, named by their military designation (M16A2, M249, M1A1, T-72, AKM, RPG-7, HMMWV).
  No manufacturer or brand names (Colt, Beretta, "Humvee"), trade names, logos or
  trademarks, and every model is our own.
- **Third-party assets** must be CC0, CC-BY or GPL-3.0-compatible. Add every one to
  `ASSETS.md` (author, licence, source link) in the same pull request.
- **No secrets** (API keys, tokens, passwords) and no personal data in code, tests or commits.

## Set up

You need **Godot 4.7.2** (standard build, not .NET). See the [README](README.md#quick-start)
for download links and how to run the game and the editor.

```bash
export GODOT=/path/to/Godot_v4.7.2   # the Godot binary
"$GODOT" --headless --path godot/ --import --quit   # once after cloning or pulling
godot/tests/run_all.sh                              # every test suite, ~3 min
```

## Making a change

1. **Branch** from `master`: `feat/…`, `fix/…`, `docs/…`, `test/…` or `chore/…`.
2. **Write typed GDScript.** The project treats untyped declarations and several other
   warnings as errors (see [Architecture § Code conventions](docs/architecture.md#7-code-conventions)),
   so the headless import fails on them. Put `class_name` on game scripts and tune gameplay
   numbers through `@export`s.
3. **Add or update a headless test.** Every milestone ships one. Name new suites
   `godot/tests/<name>_test.gd`, extend `res://tests/test_base.gd`, and `run_all.sh` picks
   them up. If you change how a vehicle or the soldier handles, `handling_test.gd` will tell
   you. Re-measure the numbers and update its bands on purpose, with the reason in your PR.
4. **Edit scenes in the Godot editor when you can.** If you write a new `.tscn` by hand, leave
   the `uid=` out of its header: Godot generates one. Commit the `.uid` and `.import` files
   Godot creates.
5. **Update the docs** that your change makes wrong: the README, [Gameplay Systems](docs/gameplay_systems.md)
   (tuning numbers), [Architecture](docs/architecture.md) and the [Roadmap](docs/roadmap.md).
6. **Commit messages:** a conventional prefix (`feat:`, `fix:`, `docs:`, `test:`, `chore:`)
   and a body that says *why*.

## Adding a sound

1. **Get a licence you can state.** Only sounds you made, or that are CC0 or under a licence the project can
   carry, may be added. Never add sounds from a commercial game. The current drafts are AI-generated with
   an unconfirmed model and licence (see `godot/assets/audio/CREDITS.md`); do not copy that for new files.
2. **Format:** mono, 16-bit PCM WAV, 44.1 kHz, peak about -1 dBFS. One-shots are trimmed with short fades.
   Loops are seamless and carry a loop chunk (`tools/process_audio.py` writes one).
3. **Name and place it:** `godot/assets/audio/<group>/<name>_01.wav` (`_02`, ... for variants of one sound) in
   `weapons`, `explosions`, `vehicles`, `impacts`, `foley`, `ui` or `ambience`. Loops are `<name>_loop.wav`.
   Use neutral names with no brand or manufacturer names.
4. **Register it:** add an entry to the table in `godot/scripts/audio/sound_bank.gd` (files, variant count,
   bus, loop flag, base pitch) and a `StringName` constant in `godot/scripts/audio/sfx.gd`. Play it with
   `Sfx.play_3d`, `Sfx.play_2d` or `Sfx.make_loop_player`.
5. **Process it** (if it comes from a draft): add the pick to `PICKS` in `tools/process_audio.py` and run
   `python3 -I tools/process_audio.py`.
6. **Import and commit:** run the headless import (`godot --headless --path godot --import`) and commit the
   `.import` files with the WAVs.
7. **Credit it:** add a line to `godot/assets/audio/CREDITS.md` with source, author and licence.
8. **Test it:** extend `audio_test.gd` or `gameplay_audio_test.gd`. Set `Sfx.enabled = true`, call
   `Sfx.reset_record()`, read `Sfx.last` or `Sfx.count_of(id)`, and set `Sfx.enabled = false` again at the end.

## Pull requests

- Keep a PR to one topic. Fill in the template: what changed, how you tested it, and what a
  play-tester should try.
- **CI must be green.** It runs the headless import and every suite on Linux for each PR.
- PRs are squash-merged into `master`.
- For anything that changes how the game feels, include a short note from a windowed play-test
  (what you tried, what felt off). A screenshot or short clip helps a lot.

## Reporting bugs

Use the **Bug report** issue form: what you did, what you expected, what happened, your OS
and Godot version, and the console output if there's an error. Exact steps, or a failing test,
are the fastest way to a fix.

## Licence

By contributing, you agree that your contributions are licensed under the
[GPL-3.0](LICENSE), like the rest of the project.
