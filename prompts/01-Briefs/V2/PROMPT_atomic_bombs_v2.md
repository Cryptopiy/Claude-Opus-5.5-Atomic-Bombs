# Atomic Bombs V2 · Visuals, atmosphere, sound and destruction · Public edition

You are the developer, technical artist, sound designer and QA engineer. Work in the supplied project containing version 1 of the Godot 4.7.2 game. Keep V1 available for comparison.

The result will be shown in a second YouTube video about what Claude Opus 5.5 can do on its own. The first video showed v1. This time the game must be **visibly and audibly on another level**: the explosions must instil dread and awe, look and sound like the real thing, behave by the physics, and the test range must be full of detailed things that get destroyed convincingly. Top priorities, in order: (1) the explosions' visuals, (2) sound, (3) physical correctness, (4) a rich, detailed, destructible range. Everything else serves these.

All code, comments, file names and documentation you write are in English, except player-facing UI text (RU default + EN toggle, as in v1). Reference documents in `docs/` and `docs/v2/` are partly in Russian; read them as they are.

## 0. Working agreement

Work through the checklist in section 15 within the approved project scope. Record any blockers and remaining work. Respect stop requests.
- After a context reset, read docs/v2/00_TASK_PROMPT_V2.md and docs/v2/PROGRESS_V2.md.
- Share the render limits in section 0.1 with collaborators. Verify changes in the running game, in captures and in audio tests.

1. Record routine decisions in docs/DECISIONS.md. Ask before expanding access, spending money, or making irreversible changes.
2. **The FIRST action:** run `Get-Date -Format o` in PowerShell and write `START <time>` to `docs/v2/TIMELOG_V2.md`; append a timestamped line at the start and end of every stage.
3. **Task memory:** save this prompt to `docs/v2/00_TASK_PROMPT_V2.md` if it is not there; keep `docs/v2/PROGRESS_V2.md` (stages, all 20 bombs and all range object families with statuses: not started / in progress / done / verified). After any compaction re-read both first.
4. **Assets, audio and tools**
   - Create original assets or use models, textures, materials and sounds licensed for the project.
   - Work with Blender project files for modelling, texture baking and fracture simulations.
   - Prepare separate sound layers for impact, body, debris, tails, room vibration, destruction and ambience. Describe the listening position in each prompt. Record the text, settings and file in docs/ELEVENLABS_PROMPTS.md. Use existing recordings unless new paid calls have been separately approved.
   - Keep development tools and generated files within the approved project environment.
   Keep a record of every downloaded asset in `CREDITS.md` (what, URL, author, licence) and keep raw downloads in `_downloads/` (git-ignored); only processed, size-reasonable assets go into `assets/` (textures normally ≤ 2K, total new committed assets ≤ ~1.5 GB).
5. Do not change system settings, install system-wide tools, spend money or publish files as part of this brief.
6. You may and should use subagents and workflows (parallel research, asset production, independent reviews with fresh eyes, bug hunts). Integrate code sequentially; give each parallel worker its own files to avoid conflicting edits (see D023 in `docs/DECISIONS.md`).
7. This is a visualization of public historical and scientific data. No weapon-design details are needed; do not add any. No people or bodies are shown (mannequins are fine, as in the real tests); no gore.

## 0.1. Rendering and resource limits

Coordinate heavy jobs. Check memory use on a short test before attempting a long render.

- Run one rendering instance of Godot at a time, including frame capture and benchmarks. Use the project’s existing render guard. Do not override another running task.
- Run non-benchmark Godot instances with `--max-fps 120` (or lower) and the smallest window that answers the question. Only the FPS benchmark runs uncapped, alone.
- Schedule Blender jobs one at a time. Preserve open user files and pending changes.
- Keep enough RAM, VRAM and disk space free for other work. Pause or reduce the current render if resources run low.
- Cap caches by memory, not count (a 2560×1440 RGBA float image is 59 MB).
- Leave other applications and processes alone.
- Budget downloads and output space before generating large assets.

## 1. Environment

- Target platform for this build · Windows and PowerShell.
- Godot 4.7.2 with an editor and console build. Resolve executable paths locally. Record frames in a windowed rendering session.
- Use Blender for models, fracture, UVs and texture bakes. Export glTF into assets/ and keep editable sources under assets_src/.
- Use the available project tools for scripting, audio and video checks.
- `run.bat`, `run_cinematic.bat`, `build.bat` exist and must keep working.

## 2. What exists (v1) — read before changing anything

Read fully: `README_EN.md`, `docs/DECISIONS.md` (D001–D044: why things are the way they are), `docs/QA_REPORT.md` (section 3 FPS, section 6 known limitations), `docs/reviews/cycle3_final_review.json` (the last art review: every bomb scored 3–6/10; the systemic problems are listed there), `docs/v2/05_V1_CODE_AUDIT_EN.md` (a code audit with file:line references: architecture, what is present/partial/missing, fragile spots), `docs/01_BOMBS_REFERENCE.md`, `docs/02_PHYSICS_REFERENCE.md`, `docs/03_GODOT_REFERENCE.md`, `docs/RESEARCH_NOTES.md`.

**Keep everything v1 does** (20 bombs and their signatures, the terminal menu and all controls, range slider and recommended distances, RU/EN, determinism — every effect is a function of the explosion age, so slow motion, pause, scrubbing and offline rendering stay exact —, Movie Maker rendering, the ElevenLabs blast recordings and their per-event adaptation, the bunker reactions, the selftest and QA tools). You may rewrite any part when the result is better and nothing regresses. Do not add new maps (a megacity and a mountain map are postponed by the owner), but do not add new hard-coded desert assumptions either.

## 3. Reference material for v2 and MANDATORY research

`docs/v2/` holds research made for this task (read all of it before designing):
- `01_RESEARCH_SUMMARY_RU.md` — the overall analysis and priorities (sections 5–7 about new maps are postponed; their destruction and rendering techniques do apply to the range).
- `02_VISUALS_PHYSICS_RESEARCH_RU.md` — what makes nuclear explosions terrifying on screen (films, games, viral videos), a physics checklist with numbers and Glasstone & Dolan sections, real-time rendering techniques for Godot 4.7, video ideas and what looks fake.
- `03_SOUND_RESEARCH_RU.md` — real acoustics, how film/game sound designers did it, a bunker event timeline, Godot 4.7 audio implementation details and limits, free sound sources, YouTube mixing.
- `04_RANGE_CONTENT_RESEARCH_RU.md` — what real test ranges built as targets, free asset sources usable without login (APIs), and a pipeline for many detailed destructible objects.
- `06_CITY_AND_TERRAIN_TECHNIQUES_RU.md` — techniques for thousands of buildings and their destruction (use them for the range).

These speed you up; they do not replace your own research. Use the internet at the start and throughout; verify every API against `docs.godotengine.org` for 4.7; record findings in `docs/v2/RESEARCH_NOTES_V2.md` (fact → source → how used). Download new reference stills/films for anything you change (keep them in `docs/refs/`, which is git-ignored for the build via `.gdignore`) and compare your frames against them by eye.

## 4. The experience v2 must deliver

Every launch is a short film with these beats, driven by the physics the game already computes (arrival time, overpressure, thermal fluence):

1. **Ordinary life before:** the range is alive — wind in the grass and trees, dust devils, flags and wires moving, at night lit windows and street lamps in the range towns, beacons on masts, the rocket rising.
2. **The flash:** whiteout, the double flash at the correct times, exposure recovering slowly, a retinal after-image, everything outside lit by the fireball as the dominant light with long moving shadows; the world goes silent.
3. **The thermal pulse before the shock:** facades and roofs smoke, paint blisters, dry grass, brush and trees flash into flame, sand "popcorns" (by material thresholds), shadows burnt on walls.
4. **The wait:** the ground trembles before any sound (seismic arrival), dust trickles in the bunker, a long rising rumble; the HUD countdown; the fireball becomes a dark, rolling, red-glowing toroid and climbs.
5. **The front:** a visible refraction lens and dust wall sweeping across the range toward the camera; over the desert a precursor; windows burst before walls; objects are destroyed one after another exactly as the front reaches them — never all at once; then the impact on the bunker (shake, sound, glass, lights).
6. **The negative phase:** the wind reverses and pulls dust and smoke back toward ground zero and up the stem.
7. **After:** the sky darkens under the cloud, fires burn and smoke columns rise from the ruins, ash and debris fall, the cloud keeps rising and spreading on its real timeline.

## 5. Explosions v2: visuals (priority 1)

Fix every systemic problem of the last review and lift every bomb well above v1. Required:

1. **The fireball as the dominant light source:** a real light (OmniLight3D or equivalent) at the fireball with shadows, power from the thermal-pulse curve P(t) and colour from the blackbody temperature T(t); it lights the terrain, the objects, the cloud and the bunker interior. Night and dusk launches must be breathtaking.
2. **A new lighting model for the volumes (no more "cotton"):** self-shadowing from a transmittance volume (a compute shader via `RenderingDevice` writing a 3D texture toward the sun every few frames), multiple-scattering approximation (Wrenninge octaves), dual-lobe Henyey–Greenstein phase, energy-conserving integration (Hillaire), beer-powder; a second radial transmittance volume from the fireball so the cap is lit red from inside and below; dark undersides; early red-brown NO₂ colouring that whitens as the cloud cools; soot and dirt where the cloud carries ground.
3. **Render the volume at ½–¼ resolution with blue-noise jitter, temporal reprojection and depth-aware upsampling** (a `CompositorEffect`; `SunshineClouds2` on GitHub is a good model) and spend the saved time on more steps and detail. Remove the proxy-box clipping (straight cuts) completely.
4. **Real motion:** the cap rolls as a toroidal vortex (Hill's spherical vortex / vortex-ring velocity field + curl noise advecting the noise lookups — not a rigid rotation), the stem is fed from the ground, the reverse afterwind pulls dust inward and up; no "floating ball" endings — column bursts leave a fall-out veil and a dirty trail.
5. **The shock wave you can see:** a refraction lens only behind the front (depth-tested), a thin condensation sheet in humid air, the Wilson cloud, the Mach stem and its rising triple point, the desert precursor (only where the physics allows it), a ground dust wall, debris and dust lofted by the wind behind the front.
6. **Thermal effects** (section 4 beat 3) on terrain, vegetation and every range object; scorch decals; burnt-in shadows.
7. **Camera and eye:** whiteout, slow exposure recovery, after-image, a short chromatic aberration, a convolution-style glare (the built-in glow is too soft), shake exactly at the arrival with amplitude from the pressure, heat haze, aerial perspective that properly hazes distant objects and clouds (a Hillaire-2020-style LUT is a good option). No more than 3 full-screen flashes per second (photosensitivity).
8. **After the blast:** sky darkening and dimming of the sun under the cloud, fires and smoke columns, ash fall near the camera (FogVolume / particles for the near field only), the cloud shadow on the ground.
9. **Detail:** wherever procedural noise cannot reach film-like detail (fire and smoke of the conventional bombs, the turbulent fireball surface, ejecta), you may bake simulations in Blender (Mantaflow fire/smoke, rigid bodies) and use them as 3D textures / flipbooks / vertex animation textures inside the analytic shapes — if it reads better than procedural and stays within the frame budget.
10. Each bomb keeps its recognizable signature (v1 prompt section 6.3 in `PROMPT_atomic_bombs.md`) and its measured sizes and timings.

## 6. Game physics and effects

Extend the scene simulation and visual regression tests.
- Test how viewpoint and elevation affect parallax, the horizon and the visibility of the light front.
- Give ground dust a distinct layer with direction and motion that read from a moving camera.
- Animate the outward gust and return flow consistently across smoke, debris, dust and foliage.
- Use a two-stage light cue with a brief dip, then a gradual falloff. Keep the scene readable.
- Create distinct art-directed damage stages for windows, masonry, timber and foliage. Synchronize visual and audio cues.
- Account for occlusion by buildings and terrain in the lighting and particles.
- Cloud rise and stabilisation, tropopause interaction, base surge, crater and ejecta, Earth curvature at long range: check against the numbers in `docs/v2/02_*` and fix deviations.
- Selftest additions with tolerances for each of the above.

## 7. The range v2: many more, much more detailed, destructible things (priority 4)

v1 has ~10³ simple procedural instances of 17 types, placed in "stations" on psi rings around each ground zero, animated in a vertex shader, with no LOD (see the audit). v2 must turn the range into a real nuclear test range full of authentic targets, and make them **detailed** (real proportions, windows, doors, frames, roofs, porches, chimneys, fences, interiors visible through windows where it matters, PBR materials with weathering) and **destroyed convincingly in the right order**.

- **Content** (see `docs/v2/04_RANGE_CONTENT_RESEARCH_RU.md` for the real targets, sizes and distances): test-range towns in the spirit of Nevada's "Doom Town"/"Survival Town" (two-story wood-frame houses, brick and concrete-block houses, ranch houses, a motel, gas station, utility buildings, shelters, mannequins, parked cars, street lamps, utility poles and wires, fences, mailboxes, a water tower), Soviet "Opytnoye Pole" style targets (multi-storey brick and reinforced-concrete buildings, steel-truss and concrete bridges, a rail line with locomotive and wagons, tanks, APCs, artillery, parked aircraft and helicopters, hangars, fuel tanks, a factory with a chimney, a grain elevator, measuring towers and instrument lines, camera towers, observation bunkers), planted forest plots and fields of dry grass and brush (ignite), Joshua trees and junipers, and the shot tower for tower bursts. Target **several thousand to ~20,000 instances** with real variety (no visible copy-paste).
- **Placement:** keep the psi-ring logic so every launch shows the whole damage scale, but arrange objects as believable groups (towns with streets, military parks, rail and road lines, forest plots), dense enough to read from the bunker in the binoculars and from cinematic cameras; plus permanent range infrastructure near the bunker. Every launch keeps line of sight from the bunker to ground zero.
- **Sources:** model in Blender, use licensed assets or generate procedurally — whatever gives the best result fastest. Make LODs (Godot import LODs / decimation in Blender), use `visibility_range` HLOD and MultiMesh per mesh, chunk the world, compress textures; setup must run off the main thread with no hitch at launch.
- **Destruction** — per object, starting at the moment the front reaches it, scaled by its local overpressure / dynamic pressure / thermal fluence:
  - thermal: smoke, blistering, curtains and roofs igniting, vegetation flash-fires;
  - glass breaks first (shard particles, darkened window holes), doors and walls cave in on the facing side, roofs lift, frames rack and collapse away from the blast, debris flies with drag and falls, dust bursts from collapsing buildings, vehicles roll and burn, trees snap and are stripped, poles fall and wires whip, towers buckle, bridges drop, tanks of fuel rupture and burn;
  - what remains stays: rubble heaps, burning ruins, smoke columns until reset.
  Use pre-fractured meshes for detailed objects (Blender Cell Fracture / Geometry Nodes) with **deterministic** motion: closed-form ballistics or rigid-body simulations baked in Blender into vertex animation textures, replayed as a function of the explosion age and the local pressure. Live Jolt rigid bodies only if they do not break determinism (otherwise do not use them). Far objects may use the cheaper shader collapse.
- At night the range towns have lit windows and street lamps that **go out ring by ring** as the front passes (sparks / arcs on power lines are a plus).

## 8. Sound v2 (priority 2)

Read `docs/v2/03_SOUND_RESEARCH_RU.md` fully. Required:
- **The dramaturgy** around the computed arrival time: at the flash the world drops ~30 dB within 50 ms, breath and heartbeat; the seismic precursor (rumble and rattles) arrives at the seismic speed, long before the air wave; a slowly rising rumble and a short reverse swell into the arrival; the arrival as a layered impact (N-wave crack/double crack, concrete thump 40–80 Hz, steel door ring, debris hitting the bunker, flickering lamp buzz); the negative phase 1–3 s later (reverse wind, door groaning the other way); the long tail (rolling echoes, wind toward the cloud, distant fires).
- **Ears:** muffling of the world bus (low-pass down to 500–800 Hz, recovering over 4–10 s) and tinnitus at 3.5–6 kHz that is not obnoxious; a `Body` bus that bypasses the muffling (felt impacts).
- **Destruction sounds on the range:** every destroyed object type emits sounds at the right moment and position (glass cascades by arrival rings, wood and masonry collapse, metal groans and crashes, trees cracking, wires snapping, fuel tanks rupturing, fires crackling), propagated to the listener with the speed of sound, distance attenuation and air absorption; many events are rendered as granular / polyphonic layers by arrival time (`AudioStreamPolyphonic`), not thousands of players. Life before the blast (wind, insects, distant machinery, the rocket) for contrast.
- **Small speakers of the video audience:** the game is for PC only, but many viewers of the YouTube video will hear it on phones and laptops, whose speakers cannot reproduce sub-bass (< 100–150 Hz), so a pure sub-bass impact disappears for them. Add a parallel harmonic-bass layer (generated overtones of the low rumble, ~100–300 Hz) so the impact also reads on small speakers, without changing how it sounds on good headphones; keep the master clean (no limiter pumping: pre-duck by the known arrival time, the limiter should cut ≤ 3 dB).
- **Loudness for YouTube:** a Movie-Maker render of a reference launch should measure about −14 LUFS integrated over a 60 s clip and ≤ −1 dBTP; the silence in the bunker before the arrival around −35…−30 LUFS (measure with `ffmpeg -af ebur128=peak=true`).
- Keep and improve the per-bomb ElevenLabs recordings and their adaptation (`blast_samples.gd`); add layers from existing sound recordings, licensed libraries and your own synthesis. Godot has no convolution reverb: pre-convolve offline (ffmpeg `afir`) with free impulse responses if needed. `AudioEffectDelay` taps are ≤ 1.5 s: schedule long echoes as separate players.

## 9. Video tools

- Slow-motion mode for the first ~100 ms with a microsecond timecode (fireball growth, rope tricks, breakaway, the brightness dip).
- Cinematic ground cameras at the range towns and targets (see the front hit a house up close), keeping the existing director angles.
- Optional overlays (toggle, RU/EN): damage-zone rings with labels (e.g. "newspaper ignites here", "houses collapse here"), scale markers (Everest, airliner cruising altitude, the stratosphere), the countdown to light / heat / blast / sound.
- A 2×2 split view of four synchronized cameras at increasing distances with their own countdowns (nice to have).
- `run_cinematic.bat` keeps working for offline 2K/4K renders.

## 10. Performance

At 2560×1440 on the target GPU: ≥ 60 fps in typical bunker scenes with the full range content, ≥ 30 fps in the worst case (megaton cloud filling the binoculars, night), automatic quality adaptation plus manual presets (Low / Medium / High / Cinematic). No hitches at launch, detonation or front arrival (warm up shaders, set up objects off the main thread). Measure FPS only in separate windowed runs, alone on the machine (section 0.1), and report it as in v1 (`tools/fps_report.py`).

## 11. Verification: without it the work is not done

1. Extend the deterministic test rig and contact sheets from v1 (`tools/`, `scripts/tools/shot_rig.gd`); render through the render lock (section 0.1).
2. **Look at every frame yourself** and compare it with the references. For every bomb run **at least 3 full "fix → render → look" cycles**, each closed by an **independent art-director subagent** with fresh eyes and the reference images, who scores the bomb 1–10 and lists what looks fake, ugly or physically wrong. Target: **every bomb ≥ 8/10**; keep cycling (up to 6 cycles per bomb) while a bomb is below 8, then record the remaining issues honestly. Do the same for the range objects (detail, variety, destruction order and timing) and for the sound (a sound-director subagent reviewing measured loudness, spectra and event timing against the timeline in section 8).
3. **V1 vs V2 comparison.** Use a preserved V1 build and render the same scene, distance, time of day, camera and timeline position. Save matched image pairs in docs/v2/compare/ for the video.
4. Physics selftests (v1 plus section 6 additions) print `READY` and no `FAIL`.
5. Audio checks: event timing in the rendered audio matches the computed seismic/air arrival times; loudness targets from section 8 are met.
6. QA matrix: 20 bombs × 3 distances × 2 times of day without crashes or log errors; repeated launches without restarting (no node/memory growth over 20 launches); all v1 controls and modes; RU/EN.
7. Performance report (section 10).

## 12. Order of work (stages)

0. Start time, prompt copy, `PROGRESS_V2.md`; read everything in sections 2–3; render the v1 baseline frames for later comparison.
1. Check visual references, cleared asset candidates and project-local art tools.
2. Rendering core: volume lighting model, low-res + temporal compositor, fireball light, camera/eye effects — bring **one reference nuclear bomb** (Little Boy or Trinity, night and day) to full quality first, then one conventional bomb (MOAB).
3. Physics v2 + selftests.
4. Range v2: asset production (Blender / downloads / procedural, in parallel by families), LODs, placement, the destruction system, thermal effects, fires, night lights.
5. Sound v2.
6. All 20 bombs: profiles, review cycles, fixes.
7. Video tools.
8. Performance, auto-quality, warm-up.
9. Full QA matrix, v1-vs-v2 comparisons, final review cycles.
10. Documentation: `README.md` / `README_EN.md` (what is new in v2), `CREDITS.md` (every downloaded asset), `docs/v2/QA_REPORT_V2.md`, `docs/DECISIONS.md`; the best screenshots in `docs/v2/screens/` (2–3 per bomb, plus range destruction close-ups).
11. Final statistics (section 14).

Update PROGRESS_V2.md and TIMELOG_V2.md before and after each stage. Keep recoverable checkpoints in the project.

## 13. Practices that save time

- Small runs with logs; long jobs in the background with polling (and the render lock).
- Keep a recoverable checkpoint before editing shared shaders or scripts. Retest a few reference scenes afterwards.
- Asset families in parallel by independent workers, each owning its own folders; the lead owns shared code.
- If an API does not exist in 4.7.2, find a workaround and log it.

## 14. Final report (mandatory)

At the very end compute and show:
1. **Time:** start from `docs/v2/TIMELOG_V2.md`, end (`Get-Date -Format o`), total and per stage; time spent waiting on background jobs if measurable.
2. **Tokens.** Use only aggregate usage data supplied for this project. Report unavailable values as unknown. Do not open private account or session histories.
3. **Cost at API-equivalent prices:** current official Anthropic prices for the models used (input, output, cache write by tier, cache read; long-context pricing if applicable). Show formula, prices and assumptions; no invented numbers.
Write it to `docs/v2/PROJECT_STATS_V2.md` and repeat it in the final message, together with: what was done, what was verified and how, known limitations, where the best frames and comparisons are, how to run.

## 15. Completion condition

Finish only when ALL of these are met and marked `verified` in `docs/v2/PROGRESS_V2.md`:
1. All 20 bombs launch at the recommended, near and far distances; each passed ≥ 3 review cycles with the independent art director, and each is ≥ 8/10 or has reached 6 cycles with the remaining issues documented.
2. The beats of section 4 happen in every nuclear launch (and the applicable ones for conventional bombs), driven by the physics.
3. The range has thousands of detailed, varied objects that are destroyed in the right order with the effects of section 7; the night lights go out ring by ring.
4. Sound v2 is in place; timing and loudness checks pass.
5. Physics selftests: `READY`, no `FAIL`. QA matrix clean; `docs/v2/QA_REPORT_V2.md` filled in.
6. Performance targets met or deviations honestly described.
7. v1-vs-v2 comparison images exist for every bomb.
8. A clean start via `run.bat` works (menu, slider, launch, explosion, no manual steps); `run_cinematic.bat` works; `build.bat` produces a working build.
9. Documentation and CREDITS.md are complete. A recoverable project checkpoint is ready.
10. The final statistics (section 14) are computed and shown.

Record completed checks, outstanding limitations and the next step for any blocked item.