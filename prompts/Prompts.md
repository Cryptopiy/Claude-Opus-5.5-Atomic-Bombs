# Atomic Bombs · Промпты разработки игры

Публичная подборка · V1–V3.4

Из одного задания на игру в Godot выросло несколько версий Atomic Bombs. Сначала игрок наблюдал за полигоном из бункера. Дальше появились более подробные разрушения, звуковые слои, город, прогулка по улицам и режим «Кино».

В подборке 109 записей. У 69 текстов сохранены исходные формулировки. Ещё 40 помечены как публичная редакция. Из них убраны личные данные и команды, привязанные к рабочему компьютеру. Часть технических описаний сокращена до постановочных задач для игры. Заголовки и пояснения добавлены при подготовке подборки.

Подборка показывает, как ставили задачи при разработке. Имена файлов в заданиях относятся к исходному проекту. Код игры, рабочие заметки и сами аудиозаписи нужно брать отдельно.

## С чего начать

1. Для V1 начните с английской стартовой команды и полного задания для Claude Opus 5.5. Русский перевод появился позднее.
2. V2 продолжает существующую игру. После первого этапа Opus в работу включили GPT-6.3 Astra.
3. Для V3 единого мастер-промпта не было. Автор сначала описал проблему с плоскими эффектами, затем уточнил, как должны выглядеть и разрушаться улицы и дома. В хронологии V3 собраны 4 запроса автора и 19 сообщений в Dots.
4. Для генерации звука скопируйте только английский текст. Длительность и параметр Influence указаны отдельно. Для генерации концепта бункера использовали кадр из игры.

## Разделы

1. [Стартовые команды и задания V1 и V2](#part-1) · 5
2. [Запросы автора к GPT-6.3 Astra](#part-2) · 10
3. [Задания и правки через Dots](#part-3) · 22
4. [От замысла до передачи проекта](#part-4) · 24
5. [Концепция бункера](#part-5) · 1
6. [Звуки V1](#part-6) · 24
7. [Звуковые слои V2](#part-7) · 23

<a id="part-1"></a>

## 1. Стартовые команды и задания V1 и V2

В каждой версии короткая стартовая команда отсылает к большому заданию. Для V1 использовали английский оригинал. Русский перевод появился позднее.

### 1.01 · Запуск первой версии

V1 · Задание Opus · Публичная редакция

Используется вместе с большим заданием V1.

````text
Hello. You are an autonomous developer running on Claude Opus 5.5. Work in the supplied project folder.

Your entire task is described in the file PROMPT_atomic_bombs.md in the root of this folder (a copy is at docs/00_TASK_PROMPT.md). Reference material is in docs/01_BOMBS_REFERENCE.md, docs/02_PHYSICS_REFERENCE.md and docs/03_GODOT_REFERENCE.md (these three are written in Russian; read them as they are).

Do this:
1. Read PROMPT_atomic_bombs.md in full, then all three reference files in docs/.
2. Perform the first action from section 0: write the start time to docs/TIMELOG.md.
3. Carry out the task from start to finish, strictly following that file.

Work within the agreed scope and record any blockers. After context compaction, re-read docs/00_TASK_PROMPT.md and docs/PROGRESS.md to continue from the last completed stage.

At the very end, calculate the time spent, the tokens used and the API-equivalent cost (section 14) and show the result.

Begin.
````

### 1.02 · Основное задание V1 на английском

V1 · Задание Opus · Публичная редакция

Первое техническое задание. Ссылки на файлы внутри проекта относятся к исходникам игры.

````text
# Atomic Bombs · Godot 4.7.2 game · Public edition

You are the developer, technical artist and QA engineer for an empty Godot project. Work in the project folder supplied for this task.
The result will be used for a YouTube video about what Claude Opus 5.5 can do from a single prompt, so the top priority is the **spectacle and realism of the explosions**. Everything else serves that.

Note: the reference documents in `docs/` (01, 02, 03) are written in Russian. Read them as they are. All code, comments, file names and documentation you write should be in English, except the player-facing UI text (see section 4).

## 0. Working agreement

Work through the checklist in section 15 within the approved project scope. Record any blockers and remaining work. Respect stop requests.
- After a context reset, read the project brief and progress notes. Recheck earlier results before making further changes.
- Review work by collaborators against actual frames and test results.
- Before you finish, open `docs/PROGRESS.md` and go through the section 15 checklist. Any item not marked `verified` means you keep working.

1. Record routine decisions in `docs/DECISIONS.md`. Ask before expanding access, spending money, or making irreversible changes.
2. **The FIRST action, before anything else:** run `Get-Date -Format o` in PowerShell and write a line `START <time>` to `docs/TIMELOG.md`. Then append a timestamped line at the start and end of every stage. This is needed for the final report (section 14).
3. **Task memory.** Your context will be compacted. So: immediately save a copy of this prompt to `docs/00_TASK_PROMPT.md` (if it does not exist yet), keep `docs/PROGRESS.md` (a checklist of stages and of all 20 bombs with statuses: not started / in progress / done / verified), and after any context compaction always re-read `docs/00_TASK_PROMPT.md` and `docs/PROGRESS.md` first.
4. Prefer procedural assets. Use only material licensed for this project and record its source and licence in CREDITS.md.
5. Keep changes inside the project. Preserve unrelated work and system settings. Do not publish, install system software or stop unrelated processes.
6. Build models in code from primitives (ArrayMesh, CSGShape, MeshInstance3D, etc.).
7. You may and should use subagents and workflows: parallel research, independent screenshot review with fresh eyes (an "art director" whose job is to find what looks fake), bug hunting. Integrate code sequentially and avoid conflicting edits to the same files.
8. This is a visualization of known public historical and scientific data. No technical details of weapon design are needed; do not add any.

## 1. Environment

- Target platform for this project build · Windows and PowerShell.
- Use the available Godot 4.7.2 editor and console build. Resolve executable paths locally.
- The project already has a `project.godot` (Forward+, Jolt Physics, d3d12 driver). Test both `--rendering-driver vulkan` and `d3d12`, pick the stable/faster one and pin it in the project.
- Capture footage with a windowed rendering session. Reserve headless runs for non-visual checks.
- Godot exit codes are unreliable: treat a run as successful only if the log contains your own `READY` marker and contains no `SCRIPT ERROR` / `ERROR:` / `Parse Error`. Run `--headless --import` first, and again after adding new `class_name`s or assets.
- Detailed facts about the CLI, rendering, particles, audio and GDScript pitfalls are in `docs/03_GODOT_REFERENCE.md`. **Read it fully before writing code.**

## 2. Reference material already in the project

- docs/01_BOMBS_REFERENCE.md · visual references for 20 game scenes.
- docs/02_PHYSICS_REFERENCE.md · reference material for scene scale, lighting, clouds, sound and the appearance of damage.
- `docs/03_GODOT_REFERENCE.md`: technical facts about Godot 4.7.2.
This is starting data collected from open sources. It does not replace your own research (section 3); it speeds it up.

## 3. MANDATORY internet research

Use the internet **at the start and throughout development**; do not rely on memory. Record results in `docs/RESEARCH_NOTES.md` (fact → source/URL → how it was used).

A. **Visual references.** Compare public footage for each scene. Record which details are visible and which are artistic interpretations. Use only cleared references for any distributed media.
Keep reference frames separate from exported game assets. Record differences in DECISIONS.md.

B. **About development.** Study current techniques: real-time volumetric explosions and mushroom clouds (raymarching in a spatial shader, fBM/curl noise, density → blackbody colour mapping, SDF torus and stem), shock waves with refraction, dust and base surges, cinematic post-processing in Godot 4.7, addon-free clipmap terrain in Godot, large (hundreds of km) scenes on float32, procedural synthesis of low-frequency sound. Reference links are at the end of `docs/03_GODOT_REFERENCE.md`. Always verify that an API actually exists in 4.7.2 (`docs.godotengine.org/en/stable`).

## 4. Game concept

- The player is in a **concrete bunker** at the edge of a huge **test range**. In front is a giant panoramic window (a viewing pane in a frame: slightly dirty, with reflections of the interior; wide field of view, default FOV 75–90°). Outside: desert and a horizon tens of kilometres away, with mountain ranges hazed in the distance.
- The bunker has an in-world terminal. Let the player select one of 20 game scenes. Show its title, a short historical note and a preview. Label artistic reconstructions.
- Add an observation-distance slider and a suggested view preset for every scene. Provide near, medium and far views.
- Stage a fictional flight outside the bunker window. Focus on the silhouette against the sky, the fading trail and how the flight reads through binoculars.
- Other controls: `R` reset, `Tab` menu, `Space` pause, `[` / `]` slow down / speed up time (0.05×–4×), `C` **cinematographer mode** (free camera outside the bunker, HUD hidden, `WASD` + mouse + `Shift`), `T` time of day (dawn, noon, dusk, night), `H` humidity (affects condensation domes), `F12` screenshot, `Esc` quit. Key hints are shown in the menu.
- Post-launch HUD (can be hidden): T+ seconds, distance, countdown to arrival of light / heat / blast wave / sound, current stage (flash, fireball, breakaway, rise, stabilization).
- The bunker must feel alive: when the blast wave arrives, camera shake (amplitude from the computed pressure at the observer), dust falling from the ceiling, flickering/dying lights, cracks on the glass above a threshold, darkening or white-out. The window glass is rated for 10 psi; above that it cracks, and at ≥ 25 psi it blows out and a "BUNKER DESTROYED" screen with a retry button appears. Before launching at a dangerous distance show a warning (but do not forbid it).
- UI language: Russian by default; bomb names show Russian + original. Provide an RU/EN toggle (all strings in a localization table).

## 5. Twenty game scenes, ordered by visual scale

Keep all 20 scene presets and give each its own visual identity. Use section 6.3 for the distinct appearance of each scene.

**Game models.** Use simple, fictional silhouettes and varied colours. Spend the detail budget on the environment and visual effects.

Store preset IDs, localised titles, UI descriptions, colours and effect parameters in data/bombs.json or a Godot resource. Keep data separate from scripts.

## 6. Explosions: the top priority

### 6.1. Architecture
- One physics module `blast_physics` (formulas from `02_PHYSICS_REFERENCE.md`: fireball radius and time, thermal pulse, pressure vs distance, arrival time, cloud height and width, rise rate, crater, burn ranges) plus an **explosion profile** (`ExplosionProfile`) per bomb. All stages are driven by the explosion's "age" in seconds, which shaders receive as a uniform or global parameter rather than `TIME`. This gives slow motion, pause, scrubbing and a deterministic offline render.
- Burst types: `CONVENTIONAL_SURFACE`, `CONVENTIONAL_BURIED` (camouflet), `THERMOBARIC`, `NUCLEAR_AIR`, `NUCLEAR_LOW_AIR` (precursor), `NUCLEAR_TOWER`, `NUCLEAR_SURFACE`, `NUCLEAR_BURIED` (Sedan), `NUCLEAR_UNDERWATER` (Baker), `NUCLEAR_HIGH_AIR` (Tsar class). For Baker, locally create water (a pond of about 3–5 km radius around the target); for Sedan, a ground dome and crater.
- All effect sizes are computed from formulas (yield and burst type), not eyeballed. Art parameters (colour ramps, noise scale, cap shape) sit on top of the physics, in each bomb's profile.

### 6.2. Effect layers (build all of them, not only the fireball)
1. **Flash:** an HDR white sphere, a powerful directional/point light, a global exposure flash (auto-exposure drops 3–8 stops and recovers over 5–20 s), bloom, a lens halo; a time-correct brightness curve (double thermal pulse, dip at t_min, peak at t₂).
2. **Fireball:** volumetric raymarching (fBM + curl noise, density → temperature → blackbody colour, cooling 8,000 K → 2,000 K), a "rapatronic" bumpy early shell, shock-front breakaway, a toroidal vortex inside during the rise. Sizes and times come from the formulas.
3. **Blast wave:** a visible expanding spherical shell with refraction (background distortion), a ring along the ground sweeping dust; **Mach stem** and thermal precursor (a ragged, low front) for low bursts; a dust "skirt"; the wave crosses the terrain and actually destroys range objects by the psi thresholds in `02_PHYSICS_REFERENCE.md` (section 6): glass / trees / houses / vehicles / towers / bridges in the correct order.
4. **Wilson condensation dome:** a white shell for 1–2 s in humid air (depends on the humidity setting).
5. **Dust, debris, base surge:** GPU particles that collide with the terrain (heightfield), large debris on ballistic arcs, a low-lying base surge for underwater / underground / low bursts.
6. **Cloud:** a toroidal vortex + cap + stem (SDF + raymarching + noise) and/or layered GPU particles; rise on the real speed curve; "cauliflower" structure; red-brown from nitrogen oxides at the start → white/grey as it cools; afterwinds along the stem; ice caps and ring-shaped "skirts" for megatons; overshoot and settling; sunlit with self-shadowing, lit from within by the glowing core, lit from clouds above the bunker; cloud shadow on the ground.
7. **Light on the landscape:** the flash lights the terrain; hard shadows sweep across the range while the fireball grows and rises; at dusk / night, dramatic scene lighting from the explosion itself.
8. **Heat and fires:** by the burn and ignition thresholds (section 4 of the physics reference), trees / grass / buildings ignite, the ground chars (a scorched-zone decal), heat haze over the ground.
9. **Crater and traces:** a crater of the correct size, ejected soil, fragment marks.
10. **Sound** (section 8) and the **bunker** (shake, dust, lights, cracks).
11. **Atmosphere:** aerial perspective, distance haze, a horizon; for megatons, a visible sky glow, and optionally ring clouds punched out by the shock wave.

### 6.3. Every bomb MUST have its own recognizable signature (not scaled copies of one cloud)
1 Mk 82: sharp flash, a small black-grey dirt cloud, a fan of fragments, a 5–8 m crater.
2 Mk 84: bigger: an orange ball and a black-brown column, a dust ring, a visible shock ring on dry ground.
3 Tallboy: no fireball: ground heave, a geyser of soil and smoke, a camouflet crater, ground tremor.
4 Grand Slam: the same but deeper and wider, volcano-like gas venting from the crater, a moderate orange flash.
5 MOAB: bright orange flame plus a lot of black smoke, a mini-mushroom, a visible wave ring, condensation.
6 Davy Crockett: a tiny nuclear explosion: white flash, a ≈15 m ball, a dirty small 3 km cap.
7 "Father of All Bombs": thermobaric: a huge rolling orange ball of ≈110 m lasting 8–9 s, little dust, the start of a mushroom.
8 B61 (0.3 kt): a bright white ≈40 m ball, a small clean 1.5–2 km cloud, a Wilson dome.
9 Little Boy: airburst at 580 m: flash, a ≈200 m ball, a shock wave with condensation, a dark boiling 9–12 km cloud, "black rain".
10 Grable: low burst at 160 m: Mach stem, precursor, a ragged dusty front.
11 Trinity: tower, dawn: a purple-green-white colour progression, an early-phase "bubble", a dust skirt, a three-layer red-brown cloud, trinitite.
12 Baker: no ball: a spray dome, a Wilson hemisphere ≈1.6 km across, a hollow 1.8 km water column, a base surge out to 5 km, waves.
13 Sedan: a ground dome, flash venting through it, a base surge, a dust column without a true cap, a ≈380 × 100 m crater.
14 Ivy "King": a blinding white ball of ≈0.7 km radius, a 20+ km cloud piercing the tropopause.
15 B83: a surface megaton burst: a dark dirty stem, a huge crater, a brown cloud.
16 RDS-37: high airburst: a giant white ball, a 14+ km cloud, a condensation ring on the stem, a transparent "skirt", a double "thunder".
17 Ivy "Mike": a gigantic surface burst: a ≈5 km ball, a wide 100+ km cap, a water curtain at the base, a crater in the reef.
18 Castle "Bravo": surface burst: condensation rings and ice caps, a crimson sky, a dark 7 km stem.
19 Test No. 219: Tsar class: an airburst at 3.75 km, a ball near the ground, a winter scene (optional snow on the range).
20 "Tsar Bomba": the limit: an ≈8 km ball touching the ground, a flash to the horizon, a two-tier 95/70 km cap, the shock wave visible in the sky.

### 6.4. Realism checklist: check every explosion against it
Double thermal pulse and correct fireball colour; the brightness dip at t_min; the ball is not "plasticine": a ragged, bumpy surface with fine turbulence; fine detail (prominences, vortices) on the cap; the cloud has a torus and "cauliflower" structure; correct stem-to-cap proportions; **correct sizes and times** (check the numbers against the physics reference tables: ball radius, cloud height, arrival time); sound delay and ground tremor; cloud shadow; scene illumination; eye exposure; dust and the wave along the ground; destruction of objects in the correct order; no artifacts (raymarching banding, flicker, pixel squares, hard LOD seams), no time "stair-stepping".

### 6.5. Extra amplifiers (do them where performance allows)
- Times of day: dawn (Trinity!), noon, dusk, night; at night the explosion lights the whole range, producing the most spectacular frames. Humidity and haze presets.
- Cinematographer mode: slow motion (0.05×), free camera, manual focus/zoom, fixed "director" angles (bunker, side view of the shock wave, low angle up at the cloud, orbit).
- Offline render for the video: `--write-movie` mode with a PNG sequence (60 fps, 4K) and maximum quality (more raymarch steps, higher particle resolution), enabled via `OS.has_feature("movie")`.
- Careful post-processing: HDR glow, tonemapper (AgX/ACES), light chromatic aberration and film grain (toggle), vignette, a delicate lens flare from the flash, heat haze.
- Near the target, instrumented structures and test objects in distance rings (wooden and brick houses, tanks, trucks, towers, a bridge, concrete bunkers, a hangar, aircraft on the apron, rows of trees) so the blast wave is "readable" and destruction is visible. Use `MultiMeshInstance3D` and procedural models. There should be enough objects to look alive, but not at the cost of FPS.
- The sound design (section 8) and the bunker's tactile reaction give the sense of scale; do not skip them.

## 7. World and scale

- Real 1:1 scale: a range up to 200 km, a target on the slider at 0.5–200 km, a cloud up to 67 km high. The camera and bunker sit at the origin (0,0,0); vertices and effects use local coordinates (see `03_GODOT_REFERENCE.md`: float32, reversed-Z, far plane 200–300 km, near plane 1–5 m outside the bunker; a separate layer/camera with a small near plane for the bunker interior).
- Addon-free terrain: a clipmap or chunks with LOD from a heightmap (procedural low-frequency ridges at the horizon, a dry lake / playa around the target, washes, roads), normals in the shader, aerial perspective, texturing by height/slope with macro variation. For CPU height queries (destruction, object placement) use the same noise function.
- Sky: a procedural sky shader (Rayleigh/Mie scattering, sun, stars at night); clouds at altitude must not hide the explosion (on/off option).
- Environment for special bombs: water for Baker, snow optional for Test 219 / Tsar. Verify that switching does not break the others.

## 8. Sound (procedural)

Synthesize everything in GDScript (WAV / AudioStream); no external recordings are needed. Layers: the sharp "crack" of the front, a low-frequency thump (subsonic), a rumble with terrain echo lasting 5–30 s, the hiss/roar of the fireball, the sound of airflow as the cloud rises, distant "thunder". **Delay = distance / 343 m/s** (or the blast-wave arrival time for strong explosions); **ground tremor** arrives before the air wave. A stronger low-pass filter with distance; for megatons, an infrasonic "thump" and temporary "ringing in the ears" (the master bus is muffled for a few seconds after a close explosion). Keep the master ≤ 0 dB (Limiter). Bunker ambience: ventilation, a light electrical hum. In-flight bomb sound: the rocket launch, the whistle of the fall.

## 9. Performance

Target: ≥ 60 fps at 1440p in a typical scene, ≥ 30 fps in the worst case (Tsar Bomba, night, cloud peak) on the target GPU in real time, with automatic quality adaptation (raymarch steps, volume resolution, particle count) and manual presets (Low / Medium / High / Cinematic). Measure FPS in a separate windowed run (`--write-movie` does not measure real FPS). The first launch must warm up shaders with no noticeable hitches at the moment of an explosion (pre-compilation / warm-up at load).

## 10. Project structure (recommended)

```
res://scenes/    main.tscn, bunker.tscn, range.tscn, ui/...
res://scripts/   core/, physics/blast_physics.gd, bombs/, fx/, world/, ui/, audio/, tools/
res://shaders/   fireball.gdshader, cloud.gdshader, shockwave.gdshader, terrain.gdshader, sky.gdshader, post.gdshader ...
res://data/      bombs.json, locale.json
res://tools/     shoot.gd (screenshots), selftest.gd, usage_report.ps1
docs/            00_TASK_PROMPT.md, 01..03_*_REFERENCE.md, RESEARCH_NOTES.md, DECISIONS.md, PROGRESS.md, TIMELOG.md, QA_REPORT.md, PROJECT_STATS.md, refs/
run.bat          launch the game windowed (relative path or variable for godot.exe, with a fallback search)
run_cinematic.bat  launch recording mode
README.md, CREDITS.md
```

## 11. Verification: without it the work is not done

You cannot "see" or "hear" without tooling, so build it.

1. **Deterministic test rig.** Arguments after `--`: `--bomb N --dist KM --tod dawn|noon|dusk|night --humidity 0..1 --quality low..cine --shots t1,t2,... --out DIR --quit`. The scene runs windowed, waits for warm-up, fires, sets the time to the given `age` values and saves PNGs via `await RenderingServer.frame_post_draw` + `get_viewport().get_texture().get_image().save_png(...)`. For video use `--write-movie`.
2. **Frame schedule** for every bomb (explosion "age" in seconds; scale to the real explosion timings): 0.002; 0.02; 0.1; 0.5; 1; 2; 5; 10; 20; 40; 90; 180; 360 (nuclear); shorter for small bombs but covering the same stages. At least 3 viewpoints: the recommended distance, 3× closer, 3× farther; plus an outside cinematic camera; plus day and night.
3. **Contact sheets:** stitch a series of frames into one PNG (via `Image.blit_rect` in Godot) so you can review an explosion's development at a glance.
4. **Look at the frames yourself** (open the PNGs with the image-reading tool) and compare them with the references in `docs/refs/`. Then give an independent art-director subagent the task "find everything that looks unrealistic / ugly / physically wrong" and fix it. For **each** bomb do **at least 3 full cycles of "fix → render → look"**; a first version is never accepted.
5. **Quantitative checks** (automated tests in `selftest.gd`, output `READY`/`FAIL`): ball radius vs formula (±15%), cloud height vs table (±20%), blast arrival time vs calculation (±5%), peak pressures at the bunker, monotonic yield ordering across bombs, no NaN/∞, no errors in the log, no leaks (nodes/memory do not grow over 20 consecutive launches).
6. **QA matrix:** 20 bombs × 3 distances × 2 times of day, with no crashes and no errors in the log; repeat launches without restarting the game; switching time of day, slow motion, pause, cinematographer camera, HUD on/off, RU/EN.
7. **Performance:** an FPS report per scenario (summary in `docs/QA_REPORT.md`).
8. **Godot traps** (see `03_GODOT_REFERENCE.md`): the first `--import`, `visibility_aabb` on particles, `extra_cull_margin` on mesh proxies, `await frame_post_draw`, absolute paths, `set_shader_parameter`, reversed-Z, return values on overridden methods in 4.7, unreliable exit codes.

Acceptance criteria: the game launches via `run.bat` with no manual steps; the menu works; all 20 bombs launch at any distance; each bomb's explosion is visibly different; the numbers agree with the physics; no errors in the log; FPS is in the target range; the documentation is up to date.

## 12. Order of work (stages)

0. Start time in `TIMELOG.md`, a copy of the prompt in `docs/00_TASK_PROMPT.md`, `PROGRESS.md`; read `docs/01..03`.
1. Research (section 3), refine the dossiers, download references; write to `RESEARCH_NOTES.md`.
2. Skeleton, engine import, driver selection, empty scene and screenshot checks. Verify saved frames contain a rendered scene.
3. World: terrain, sky, lighting, the bunker with its window, camera, scale/precision; render test frames.
4. The `blast_physics` module + `bombs.json` + automated tests.
5. **Bring ONE reference explosion up to full quality** (I recommend Trinity at dawn or "Little Boy"), then replicate the system for the other 19: fireball/cloud shaders, blast wave, dust, light, sound, bunker.
6. The remaining bombs in ascending order: profiles, special types (camouflet, thermobaric, water, underground, low air, megatons), object destruction.
7. Menu, range slider, model previews, HUD, cinematographer mode, keys, localization.
8. Sound.
9. Polish (section 6.5), optimization, auto-quality.
10. The full QA matrix, independent review, fixes, final frames.
11. Documentation (`README.md`, `CREDITS.md`, `QA_REPORT.md`), project cleanup.
12. Final statistics (section 14).

Update PROGRESS.md and TIMELOG.md before and after each stage. Keep recoverable checkpoints in the project.

## 13. Practices that save time

- Do many small runs with a log instead of one big one. Run long commands in the background and poll the log.
- Keep a recoverable checkpoint before editing shared shaders or scripts. Retest a few reference scenes afterwards.
- Do not spend time on bomb models or UI decoration before the explosions look good.
- If a feature depends on an API that does not exist in 4.7.2, check the docs, find a workaround, and log it in `DECISIONS.md`.
- Introduce anything risky (long shader compilation, unstable effects) step by step and check FPS.

## 14. What to deliver, and the FINAL REPORT (mandatory)

Deliver: a working project, `run.bat`, `run_cinematic.bat`, `README.md` (how to run, controls, architecture, known limitations), `CREDITS.md`, `docs/*`, a set of the best screenshots in `docs/screens/` (2–3 per bomb), and `docs/QA_REPORT.md`.

**At the very end of the work, calculate and show:**
1. **Time spent:** the start time from `docs/TIMELOG.md`, the end time (`Get-Date -Format o`), total duration, and a per-stage breakdown. State how much time went to waiting on background processes if that is measurable.
2. **Token count.** Use only aggregate usage data supplied for this project. Report unavailable values as unknown. Do not open private account or session histories.
3. **Cost in dollars at API-equivalent prices:** look up the **current Anthropic API prices** for the models used (Claude Opus 5.5 and any other subagent models) on the official pricing page (input, output, cache write, cache read per 1M tokens; account for the 5-minute / 1-hour cache tiers and long-context pricing if applicable). Compute the cost per category and the total. Show the formula, the prices and the assumptions. If you cannot find the prices, say so and do not invent numbers.
Write all of this to `docs/PROJECT_STATS.md` and repeat it in the final message. The numbers must be measured, not invented; where something is an estimate, say so.

In the final message, briefly state: what was done, what was verified (and how), known limitations, where the best frames are, and how to run it.

## 15. Completion condition (the "done" checklist)

You may finish only when ALL of the following are met. Check them one by one and mark them in `docs/PROGRESS.md`.

1. All 20 bombs launch from the menu at the recommended, near and far distances, and each has the status `verified` (at least 3 full cycles of "fix → render → look", frames in `docs/screens/`).
2. The explosions are visibly different in character (section 6.3), and the numbers agree with the physics (the `selftest.gd` automated tests print `READY` and do not print `FAIL`).
3. The QA matrix from section 11 passes with no crashes and no errors in the log; `docs/QA_REPORT.md` is filled in.
4. FPS has been measured and the section 9 targets are met, or the deviations are honestly described.
5. The game has been cleanly launched from scratch via `run.bat`: it starts, the menu works, the range slider works, and launch and explosion run with no manual steps. `run_cinematic.bat` is also tested.
6. `README.md`, `CREDITS.md`, `docs/RESEARCH_NOTES.md`, `docs/DECISIONS.md`, `docs/PROGRESS.md`, `docs/TIMELOG.md` and `docs/PROJECT_STATS.md` are ready.
7. A recoverable project checkpoint is ready.
8. As the last step, the time / token / cost calculation (section 14) has been done and its result shown in the final message.

Record completed checks, outstanding limitations and the next step for any blocked item.
````

### 1.03 · Перевод задания V1 на русский

V1 · Задание Opus · Публичная редакция

Перевод первого задания появился после запуска V1.

````text
> Публичный перевод английского задания V1. Английский текст находится в соседнем файле PROMPT_atomic_bombs.md.

# Atomic Bombs · Игра на Godot 4.7.2 · Публичная редакция

Ты отвечаешь за разработку игры, графику и проверку качества. Начни с пустого проекта Godot в выделенной папке.
Результат войдёт в YouTube-ролик о том, на что способен Claude Opus 5.5 с одного промпта, поэтому главный приоритет — **зрелищность и реалистичность взрывов**. Всё остальное подчинено этому.

Примечание: справочные документы в `docs/` (01, 02, 03) написаны на русском. Читай их как есть. Весь код, комментарии, имена файлов и документацию, которые ты пишешь, делай на английском, кроме текста интерфейса, который видит игрок (см. раздел 4).

## 0. Порядок работы

Выполни пункты из раздела 15 в рамках текущего проекта. Если что-то мешает, запиши причину и оставшиеся шаги. Учитывай просьбы остановить работу.
- После сброса контекста прочитай задание и заметки о прогрессе. Проверь результаты предыдущих этапов.
- Работу других участников проверяй по кадрам и результатам тестов.
- Прежде чем закончить, открой `docs/PROGRESS.md` и пройди по чек-листу раздела 15. Любой пункт без отметки `verified` означает, что работа продолжается.

1. Записывай принятые решения в docs/DECISIONS.md. Дополнительный доступ, расходы и необратимые изменения согласуй отдельно.
2. **ПЕРВОЕ действие, раньше всего остального:** выполни в PowerShell `Get-Date -Format o` и запиши строку `START <time>` в `docs/TIMELOG.md`. Затем добавляй строку с временной меткой в начале и в конце каждого этапа. Это нужно для финального отчёта (раздел 14).
3. **Память о задаче.** Твой контекст будет сжиматься. Поэтому: сразу сохрани копию этого промпта в `docs/00_TASK_PROMPT.md` (если её ещё нет), веди `docs/PROGRESS.md` (чек-лист этапов и всех 20 бомб со статусами: не начато / в работе / готово / проверено), а после любого сжатия контекста всегда первым делом перечитывай `docs/00_TASK_PROMPT.md` и `docs/PROGRESS.md`.
4. По возможности создавай материалы процедурно. Используй материалы с подходящей лицензией. В CREDITS.md указывай источник и лицензию.
5. Работай в папке проекта. Сохрани сторонние изменения и настройки системы. Не публикуй файлы, не устанавливай системные программы и не останавливай чужие процессы.
6. Создавай модели в коде из примитивов ArrayMesh, CSGShape, MeshInstance3D и других узлов Godot.
7. Можно и нужно использовать субагентов и воркфлоу: параллельные исследования, независимый просмотр скриншотов свежим взглядом («арт-директор», чья задача — найти всё, что выглядит фальшиво), поиск багов. Интегрируй код последовательно и избегай конфликтующих правок одних и тех же файлов.
8. Это визуализация известных публичных исторических и научных данных. Технические детали устройства оружия не нужны; не добавляй их.

## 1. Окружение

- Целевая платформа проекта · Windows и PowerShell.
- Используй редактор Godot 4.7.2 и консольную сборку. Определи пути к ним в своей среде.
- В проекте уже есть `project.godot` (Forward+, Jolt Physics, драйвер d3d12). Протестируй и `--rendering-driver vulkan`, и `d3d12`, выбери более стабильный/быстрый и закрепи его в проекте.
- Записывай кадры и видео в оконном режиме. Для проверок без отрисовки используй headless.
- Кодам выхода Godot доверять нельзя: считай запуск успешным, только если в логе есть твой собственный маркер `READY` и нет `SCRIPT ERROR` / `ERROR:` / `Parse Error`. Сначала выполни `--headless --import` и повторяй его после добавления новых `class_name` или ассетов.
- Подробные сведения о CLI, рендеринге, частицах, звуке и подводных камнях GDScript — в `docs/03_GODOT_REFERENCE.md`. **Прочитай его целиком, прежде чем писать код.**

## 2. Справочные материалы, уже имеющиеся в проекте

- docs/01_BOMBS_REFERENCE.md · визуальные ориентиры для 20 игровых сцен.
- docs/02_PHYSICS_REFERENCE.md · материалы для масштаба, освещения, облаков, звука и внешнего вида разрушений.
- `docs/03_GODOT_REFERENCE.md`: технические сведения о Godot 4.7.2.
Это стартовые данные, собранные из открытых источников. Они не заменяют твоё собственное исследование (раздел 3), а ускоряют его.

## 3. ОБЯЗАТЕЛЬНОЕ исследование в интернете

Пользуйся интернетом **в начале и на протяжении всей разработки**; не полагайся на память. Записывай результаты в `docs/RESEARCH_NOTES.md` (факт → источник/URL → как использован).

А. **Визуальные ориентиры.** Сопоставь открытые съёмки для каждой сцены. Отметь, что видно на кадрах и где понадобилась художественная интерпретация. Для распространяемых материалов используй только разрешённые источники.
Храни референсы отдельно от файлов экспортируемой игры. Записывай отличия в DECISIONS.md.

Б. **О разработке.** Изучи современные техники: объёмные взрывы и облака-грибы в реальном времени (рэймарчинг в spatial-шейдере, fBM/curl-шум, перевод плотности в цвет излучения абсолютно чёрного тела, SDF-тор и ножка гриба), ударные волны с рефракцией, пыль и базисные волны, кинематографичный постпроцессинг в Godot 4.7, террейн на клипмапах без аддонов в Godot, большие (сотни км) сцены на float32, процедурный синтез низкочастотного звука. Ссылки на материалы — в конце `docs/03_GODOT_REFERENCE.md`. Всегда проверяй, что API действительно существует в 4.7.2 (`docs.godotengine.org/en/stable`).

## 4. Концепция игры

- Игрок находится в **бетонном бункере** на краю огромного **испытательного полигона**. Перед ним — гигантское панорамное окно (смотровое стекло в раме: слегка загрязнённое, с отражениями интерьера; широкое поле зрения, FOV по умолчанию 75–90°). Снаружи — пустыня и горизонт в десятках километров, вдали в дымке — горные хребты.
- В бункере есть терминал с выбором одной из 20 игровых сцен. Для каждой покажи название, краткую историческую справку и превью. Помечай художественные реконструкции.
- Добавь ползунок дистанции наблюдения и рекомендуемый ракурс для каждой сцены. Предусмотри ближний, средний и дальний виды.
- За окном покажи полёт вымышленного объекта. Проработай силуэт на фоне неба, тающий след и вид через бинокль.
- Остальное управление: `R` — сброс, `Tab` — меню, `Space` — пауза, `[` / `]` — замедлить / ускорить время (0.05×–4×), `C` — **режим кинооператора** (свободная камера снаружи бункера, HUD скрыт, `WASD` + мышь + `Shift`), `T` — время суток (рассвет, полдень, сумерки, ночь), `H` — влажность (влияет на конденсационные купола), `F12` — скриншот, `Esc` — выход. Подсказки по клавишам показываются в меню.
- HUD после пуска (можно скрыть): T+ в секундах, дистанция, обратный отсчёт до прихода света / тепла / ударной волны / звука, текущая стадия (вспышка, огненный шар, отрыв ударного фронта, подъём, стабилизация).
- Бункер должен ощущаться живым: с приходом ударной волны — тряска камеры (амплитуда зависит от расчётного давления в точке наблюдателя), пыль, сыплющаяся с потолка, мигающие/гаснущие лампы, трещины на стекле при превышении порога, затемнение или засветка. Оконное стекло рассчитано на 10 psi; выше этого оно трескается, а при ≥ 25 psi вылетает, и появляется экран «БУНКЕР УНИЧТОЖЕН» с кнопкой повтора. Перед пуском на опасной дистанции показывай предупреждение (но не запрещай пуск).
- Язык интерфейса: по умолчанию русский; названия бомб показываются на русском + в оригинале. Сделай переключатель RU/EN (все строки — в таблице локализации).

## 5. Двадцать игровых сцен по возрастанию масштаба

Сохрани все 20 вариантов сцен. У каждой должен быть свой узнаваемый облик. Ориентируйся на художественные различия из раздела 6.3.

**Игровые модели.** Используй простые вымышленные силуэты и разные цвета. Основное внимание удели окружению и визуальным эффектам.

Храни идентификаторы сцен, локализованные названия, описания для интерфейса, цвета и параметры эффектов в data/bombs.json или ресурсе Godot. Отделяй данные от кода.

## 6. Взрывы: главный приоритет

### 6.1. Архитектура
- Один физический модуль `blast_physics` (формулы из `02_PHYSICS_REFERENCE.md`: радиус и время огненного шара, тепловой импульс, зависимость давления от расстояния, время прихода, высота и ширина облака, скорость подъёма, воронка, радиусы ожогов) плюс **профиль взрыва** (`ExplosionProfile`) для каждой бомбы. Все стадии управляются «возрастом» взрыва в секундах, который шейдеры получают как uniform или глобальный параметр, а не через `TIME`. Это даёт замедление, паузу, перемотку и детерминированный офлайн-рендер.
- Типы подрыва: `CONVENTIONAL_SURFACE`, `CONVENTIONAL_BURIED` (камуфлет), `THERMOBARIC`, `NUCLEAR_AIR`, `NUCLEAR_LOW_AIR` (предвестник), `NUCLEAR_TOWER`, `NUCLEAR_SURFACE`, `NUCLEAR_BURIED` (Sedan), `NUCLEAR_UNDERWATER` (Baker), `NUCLEAR_HIGH_AIR` (класс Царь-бомбы). Для Baker локально создай воду (водоём радиусом примерно 3–5 km вокруг цели); для Sedan — грунтовый купол и воронку.
- Все размеры эффектов вычисляются по формулам (из мощности и типа подрыва), а не подбираются на глаз. Художественные параметры (цветовые градиенты, масштаб шума, форма шапки) накладываются поверх физики, в профиле каждой бомбы.

### 6.2. Слои эффектов (сделай их все, а не только огненный шар)
1. **Вспышка:** белая HDR-сфера, мощный направленный/точечный источник света, глобальная вспышка экспозиции (автоэкспозиция падает на 3–8 ступеней и восстанавливается за 5–20 s), блум, ореол объектива; кривая яркости, верная по времени (двойной тепловой импульс, провал в t_min, пик в t₂).
2. **Огненный шар:** объёмный рэймарчинг (fBM + curl-шум, плотность → температура → цвет излучения чёрного тела, остывание 8000 K → 2000 K), «рапатронная» бугристая ранняя оболочка, отрыв ударного фронта, тороидальный вихрь внутри во время подъёма. Размеры и времена берутся из формул.
3. **Ударная волна:** видимая расширяющаяся сферическая оболочка с рефракцией (искажение фона), кольцо вдоль земли, сметающее пыль; **ножка Маха** и термический предвестник (рваный, низкий фронт) при низких подрывах; пылевая «юбка»; волна проходит по рельефу и по-настоящему разрушает объекты полигона по порогам psi из `02_PHYSICS_REFERENCE.md` (раздел 6): стёкла / деревья / дома / техника / вышки / мосты — в правильном порядке.
4. **Конденсационный купол (облако Вильсона):** белая оболочка на 1–2 s во влажном воздухе (зависит от настройки влажности).
5. **Пыль, обломки, базисная волна:** GPU-частицы, сталкивающиеся с рельефом (карта высот), крупные обломки на баллистических траекториях, стелющаяся базисная волна при подводных / подземных / низких подрывах.
6. **Облако:** тороидальный вихрь + шапка + ножка (SDF + рэймарчинг + шум) и/или многослойные GPU-частицы; подъём по реальной кривой скорости; структура «цветной капусты»; в начале красно-бурый цвет от оксидов азота → белый/серый по мере остывания; втягивающие потоки вдоль ножки; ледяные шапки и кольцевые «юбки» у мегатонных взрывов; проскок выше равновесной высоты и оседание; освещение солнцем с самозатенением, подсветка изнутри раскалённым ядром, освещение от облаков над бункером; тень облака на земле.
7. **Свет на ландшафте:** вспышка освещает рельеф; резкие тени бегут по полигону, пока огненный шар растёт и поднимается; в сумерках / ночью — драматичное освещение сцены самим взрывом.
8. **Жар и пожары:** по порогам ожогов и воспламенения (раздел 4 физического справочника) загораются деревья / трава / здания, земля обугливается (декаль выжженной зоны), над землёй дрожит тепловое марево.
9. **Воронка и следы:** воронка правильного размера, выброшенный грунт, следы осколков.
10. **Звук** (раздел 8) и **бункер** (тряска, пыль, свет, трещины).
11. **Атмосфера:** воздушная перспектива, дымка на расстоянии, горизонт; у мегатонных взрывов — видимое свечение неба и, по желанию, кольцевые облака, выбитые ударной волной.

### 6.3. У каждой бомбы ОБЯЗАН быть собственный узнаваемый почерк (а не масштабированные копии одного облака)
1 Mk 82: резкая вспышка, небольшое чёрно-серое облако грязи, веер осколков, воронка 5–8 m.
2 Mk 84: крупнее: оранжевый шар и чёрно-бурый столб, пылевое кольцо, видимое кольцо ударной волны на сухом грунте.
3 Tallboy: без огненного шара: вспучивание грунта, гейзер земли и дыма, камуфлетная воронка, дрожание земли.
4 Grand Slam: то же, но глубже и шире, похожий на вулкан выброс газов из воронки, умеренная оранжевая вспышка.
5 MOAB: яркое оранжевое пламя и много чёрного дыма, мини-гриб, видимое кольцо волны, конденсация.
6 Davy Crockett: крошечный ядерный взрыв: белая вспышка, шар ≈15 m, грязная небольшая шапка на 3 km.
7 «Отец всех бомб»: термобарическая: огромный клубящийся оранжевый шар ≈110 m, живущий 8–9 s, мало пыли, зарождающийся гриб.
8 B61 (0.3 kt): яркий белый шар ≈40 m, небольшое чистое облако на 1.5–2 km, купол Вильсона.
9 Little Boy: воздушный взрыв на 580 m: вспышка, шар ≈200 m, ударная волна с конденсацией, тёмное клубящееся облако на 9–12 km, «чёрный дождь».
10 Grable: низкий подрыв на 160 m: ножка Маха, предвестник, рваный пыльный фронт.
11 Trinity: башня, рассвет: смена цветов от пурпурного через зелёный к белому, «пузырь» ранней фазы, пылевая юбка, трёхслойное красно-бурое облако, тринитит.
12 Baker: без шара: купол брызг, полусфера облака Вильсона ≈1.6 km в поперечнике, полый водяной столб 1.8 km, базисная волна до 5 km, волны на воде.
13 Sedan: грунтовый купол, вспышка, прорывающаяся сквозь него, базисная волна, пылевой столб без настоящей шапки, воронка ≈380 × 100 m.
14 Ivy «King»: ослепительно белый шар радиусом ≈0.7 km, облако 20+ km, пробивающее тропопаузу.
15 B83: наземный мегатонный взрыв: тёмная грязная ножка, огромная воронка, бурое облако.
16 РДС-37: высокий воздушный взрыв: гигантский белый шар, облако 14+ km, конденсационное кольцо на ножке, прозрачная «юбка», двойной «гром».
17 Ivy «Mike»: гигантский наземный взрыв: шар ≈5 km, широкая шапка 100+ km, водяная завеса у основания, воронка в рифе.
18 Castle «Bravo»: наземный взрыв: конденсационные кольца и ледяные шапки, багровое небо, тёмная ножка 7 km.
19 Испытание № 219: класс Царь-бомбы: воздушный взрыв на 3.75 km, шар у самой земли, зимняя сцена (по желанию — снег на полигоне).
20 «Царь-бомба»: предел: шар ≈8 km, касающийся земли, вспышка до горизонта, двухъярусная шапка 95/70 km, ударная волна, видимая в небе.

### 6.4. Чек-лист реализма: проверяй по нему каждый взрыв
Двойной тепловой импульс и правильный цвет огненного шара; провал яркости в t_min; шар не «пластилиновый»: рваная, бугристая поверхность с мелкой турбулентностью; мелкие детали (протуберанцы, вихри) на шапке; у облака есть тор и структура «цветной капусты»; правильные пропорции ножки и шапки; **правильные размеры и времена** (сверяй числа с таблицами физического справочника: радиус шара, высота облака, время прихода); задержка звука и дрожание земли; тень облака; освещение сцены; экспозиция глаза; пыль и волна вдоль земли; разрушение объектов в правильном порядке; никаких артефактов (бэндинг рэймарчинга, мерцание, пиксельные квадраты, резкие швы LOD), никакой «ступенчатости» времени.

### 6.5. Дополнительные усилители (делай там, где позволяет производительность)
- Время суток: рассвет (Trinity!), полдень, сумерки, ночь; ночью взрыв освещает весь полигон — это самые зрелищные кадры. Пресеты влажности и дымки.
- Режим кинооператора: замедление (0.05×), свободная камера, ручной фокус/зум, фиксированные «режиссёрские» ракурсы (бункер, вид сбоку на ударную волну, нижний ракурс на облако, облёт по орбите).
- Офлайн-рендер для видео: режим `--write-movie` с последовательностью PNG (60 fps, 4K) и максимальным качеством (больше шагов рэймарчинга, выше разрешение частиц), включается через `OS.has_feature("movie")`.
- Аккуратный постпроцессинг: HDR-свечение (glow), тонмаппер (AgX/ACES), лёгкая хроматическая аберрация и плёночное зерно (отключаемые), виньетка, деликатный блик объектива от вспышки, тепловое марево.
- Рядом с целью — сооружения с датчиками и испытательные объекты, расставленные кольцами по дальности (деревянные и кирпичные дома, танки, грузовики, вышки, мост, бетонные бункеры, ангар, самолёты на стоянке, ряды деревьев), чтобы ударная волна «читалась» и разрушения были видны. Используй `MultiMeshInstance3D` и процедурные модели. Объектов должно быть достаточно, чтобы сцена выглядела живой, но не ценой FPS.
- Звуковой дизайн (раздел 8) и тактильная реакция бункера создают ощущение масштаба; не пропускай их.

## 7. Мир и масштаб

- Реальный масштаб 1:1: полигон до 200 km, цель на ползунке — на 0.5–200 km, облако высотой до 67 km. Камера и бункер находятся в начале координат (0,0,0); вершины и эффекты используют локальные координаты (см. `03_GODOT_REFERENCE.md`: float32, reversed-Z, дальняя плоскость отсечения 200–300 km, ближняя 1–5 m снаружи бункера; отдельный слой/камера с маленькой ближней плоскостью для интерьера бункера).
- Террейн без аддонов: клипмап или чанки с LOD по карте высот (процедурные низкочастотные хребты на горизонте, сухое озеро / плайя вокруг цели, сухие русла, дороги), нормали в шейдере, воздушная перспектива, текстурирование по высоте/уклону с макровариацией. Для запросов высоты на CPU (разрушения, расстановка объектов) используй ту же функцию шума.
- Небо: процедурный шейдер неба (рассеяние Рэлея/Ми, солнце, звёзды ночью); облака на высоте не должны закрывать взрыв (опция вкл/выкл).
- Окружение для особых бомб: вода для Baker, снег (по желанию) для испытания № 219 / Царь-бомбы. Проверь, что переключение не ломает остальные бомбы.

## 8. Звук (процедурный)

Синтезируй всё в GDScript (WAV / AudioStream); внешние записи не нужны. Слои: резкий «треск» фронта, низкочастотный удар (инфразвуковой), раскатистый гул с эхом от рельефа длительностью 5–30 s, шипение/рёв огненного шара, шум воздушного потока при подъёме облака, далёкий «гром». **Задержка = расстояние / 343 m/s** (или время прихода ударной волны для мощных взрывов); **дрожание земли** приходит раньше воздушной волны. Чем больше расстояние, тем сильнее фильтр нижних частот; для мегатонных взрывов — инфразвуковой «удар» и временный «звон в ушах» (мастер-шина приглушается на несколько секунд после близкого взрыва). Держи мастер ≤ 0 dB (Limiter). Звуковой фон бункера: вентиляция, лёгкий электрический гул. Звуки полёта бомбы: старт ракеты, свист падения.

## 9. Производительность

Цель: ≥ 60 fps в 1440p в типичной сцене, ≥ 30 fps в худшем случае (Царь-бомба, ночь, пик развития облака) на целевой видеокарте в реальном времени, с автоматической адаптацией качества (шаги рэймарчинга, разрешение объёма, количество частиц) и ручными пресетами (Low / Medium / High / Cinematic). Измеряй FPS в отдельном оконном запуске (`--write-movie` не показывает реальный FPS). При первом запуске шейдеры должны прогреваться так, чтобы в момент взрыва не было заметных подвисаний (предкомпиляция / прогрев при загрузке).

## 10. Структура проекта (рекомендуемая)

```
res://scenes/    main.tscn, bunker.tscn, range.tscn, ui/...
res://scripts/   core/, physics/blast_physics.gd, bombs/, fx/, world/, ui/, audio/, tools/
res://shaders/   fireball.gdshader, cloud.gdshader, shockwave.gdshader, terrain.gdshader, sky.gdshader, post.gdshader ...
res://data/      bombs.json, locale.json
res://tools/     shoot.gd (скриншоты), selftest.gd, usage_report.ps1
docs/            00_TASK_PROMPT.md, 01..03_*_REFERENCE.md, RESEARCH_NOTES.md, DECISIONS.md, PROGRESS.md, TIMELOG.md, QA_REPORT.md, PROJECT_STATS.md, refs/
run.bat          запуск игры в окне (относительный путь или переменная для godot.exe, с запасным поиском)
run_cinematic.bat  запуск режима записи
README.md, CREDITS.md
```

## 11. Проверка: без неё работа не считается выполненной

Без инструментов ты не можешь ни «видеть», ни «слышать», поэтому создай их.

1. **Детерминированный тестовый стенд.** Аргументы после `--`: `--bomb N --dist KM --tod dawn|noon|dusk|night --humidity 0..1 --quality low..cine --shots t1,t2,... --out DIR --quit`. Сцена запускается в окне, ждёт прогрева, производит пуск, выставляет время на заданные значения `age` и сохраняет PNG через `await RenderingServer.frame_post_draw` + `get_viewport().get_texture().get_image().save_png(...)`. Для видео используй `--write-movie`.
2. **График кадров** для каждой бомбы («возраст» взрыва в секундах; масштабируй под реальные временные характеристики взрыва): 0.002; 0.02; 0.1; 0.5; 1; 2; 5; 10; 20; 40; 90; 180; 360 (ядерные); для малых бомб — короче, но с охватом тех же стадий. Не меньше 3 точек обзора: рекомендуемая дистанция, в 3 раза ближе, в 3 раза дальше; плюс внешняя кинематографичная камера; плюс день и ночь.
3. **Контактные листы:** склеивай серию кадров в один PNG (через `Image.blit_rect` в Godot), чтобы оценивать развитие взрыва с одного взгляда.
4. **Смотри на кадры сам** (открывай PNG инструментом чтения изображений) и сравнивай их с референсами в `docs/refs/`. Затем дай независимому субагенту-арт-директору задачу «найти всё, что выглядит нереалистично / некрасиво / физически неверно» и исправь найденное. Для **каждой** бомбы сделай **не меньше 3 полных циклов «исправить → отрендерить → посмотреть»**; первая версия не принимается никогда.
5. **Количественные проверки** (автотесты в `selftest.gd`, вывод `READY`/`FAIL`): радиус шара против формулы (±15%), высота облака против таблицы (±20%), время прихода ударной волны против расчёта (±5%), пиковое давление у бункера, монотонный рост мощности от бомбы к бомбе, отсутствие NaN/∞, отсутствие ошибок в логе, отсутствие утечек (число узлов и память не растут за 20 пусков подряд).
6. **QA-матрица:** 20 бомб × 3 дистанции × 2 времени суток, без падений и ошибок в логе; повторные пуски без перезапуска игры; переключение времени суток, замедление, пауза, камера кинооператора, HUD вкл/выкл, RU/EN.
7. **Производительность:** отчёт о FPS по каждому сценарию (сводка в `docs/QA_REPORT.md`).
8. **Ловушки Godot** (см. `03_GODOT_REFERENCE.md`): первый `--import`, `visibility_aabb` у частиц, `extra_cull_margin` у прокси-мешей, `await frame_post_draw`, абсолютные пути, `set_shader_parameter`, reversed-Z, возвращаемые значения переопределённых методов в 4.7, ненадёжные коды выхода.

Критерии приёмки: игра запускается через `run.bat` без ручных действий; меню работает; все 20 бомб запускаются на любой дистанции; взрыв каждой бомбы заметно отличается от других; числа согласуются с физикой; в логе нет ошибок; FPS в целевом диапазоне; документация актуальна.

## 12. Порядок работы (этапы)

0. Время старта в `TIMELOG.md`, копия промпта в `docs/00_TASK_PROMPT.md`, `PROGRESS.md`; прочитать `docs/01..03`.
1. Исследование (раздел 3), уточнение досье, загрузка референсов; записи в `RESEARCH_NOTES.md`.
2. Создай каркас проекта, импортируй ресурсы и выбери драйвер. Проверь, что снимки экрана содержат отрисованную сцену.
3. Мир: рельеф, небо, освещение, бункер с окном, камера, масштаб/точность; рендер тестовых кадров.
4. Модуль `blast_physics` + `bombs.json` + автотесты.
5. **Довести ОДИН эталонный взрыв до полного качества** (рекомендую Trinity на рассвете или «Little Boy»), затем распространить систему на остальные 19: шейдеры огненного шара/облака, ударная волна, пыль, свет, звук, бункер.
6. Остальные бомбы по возрастанию мощности: профили, особые типы (камуфлет, термобарический, водный, подземный, низкий воздушный, мегатонные), разрушение объектов.
7. Меню, ползунок дальности, превью моделей, HUD, режим кинооператора, клавиши, локализация.
8. Звук.
9. Полировка (раздел 6.5), оптимизация, автоматическая настройка качества.
10. Полная QA-матрица, независимое ревью, исправления, финальные кадры.
11. Документация (`README.md`, `CREDITS.md`, `QA_REPORT.md`), очистка проекта.
12. Итоговая статистика (раздел 14).

До и после каждого этапа обновляй PROGRESS.md и TIMELOG.md. Сохраняй промежуточные версии в проекте.

## 13. Приёмы, экономящие время

- Делай много маленьких запусков с логом вместо одного большого. Долгие команды запускай в фоне и периодически проверяй лог.
- Перед правками общих шейдеров или скриптов сохрани рабочую версию. После правок проверь несколько контрольных сцен.
- Не трать время на модели бомб и украшение интерфейса, пока взрывы не выглядят хорошо.
- Если функция зависит от API, которого нет в 4.7.2, сверься с документацией, найди обходной путь и запиши его в `DECISIONS.md`.
- Всё рискованное (долгая компиляция шейдеров, нестабильные эффекты) вводи постепенно и проверяй FPS.

## 14. Что сдать и ФИНАЛЬНЫЙ ОТЧЁТ (обязательно)

Сдать: рабочий проект, `run.bat`, `run_cinematic.bat`, `README.md` (как запустить, управление, архитектура, известные ограничения), `CREDITS.md`, `docs/*`, набор лучших скриншотов в `docs/screens/` (2–3 на бомбу) и `docs/QA_REPORT.md`.

**В самом конце работы посчитай и покажи:**
1. **Затраченное время:** время старта из `docs/TIMELOG.md`, время окончания (`Get-Date -Format o`), общую длительность и разбивку по этапам. Укажи, сколько времени ушло на ожидание фоновых процессов, если это можно измерить.
2. **Токены.** Используй только сводные данные, предоставленные для проекта. Если счётчиков нет, так и укажи. Не открывай личные журналы и историю аккаунтов.
3. **Стоимость в долларах по ценам API:** найди на официальной странице цен **актуальные цены Anthropic API** для использованных моделей (Claude Opus 5.5 и любых других моделей субагентов): ввод, вывод, запись в кэш, чтение из кэша за 1M токенов; учти 5-минутный / 1-часовой уровни кэша и тарифы для длинного контекста, если они применимы. Посчитай стоимость по категориям и итог. Покажи формулу, цены и допущения. Если цены найти не удалось, так и скажи и не выдумывай числа.
Запиши всё это в `docs/PROJECT_STATS.md` и повтори в финальном сообщении. Числа должны быть измерены, а не выдуманы; где что-то является оценкой, так и укажи.

В финальном сообщении кратко изложи: что сделано, что проверено (и как), известные ограничения, где лежат лучшие кадры и как запустить игру.

## 15. Условие завершения (чек-лист «готово»)

Закончить можно, только когда выполнено ВСЁ перечисленное ниже. Проверь пункты по одному и отметь их в `docs/PROGRESS.md`.

1. Все 20 бомб запускаются из меню на рекомендуемой, ближней и дальней дистанциях, и у каждой статус `verified` (не меньше 3 полных циклов «исправить → отрендерить → посмотреть», кадры в `docs/screens/`).
2. Взрывы заметно различаются по характеру (раздел 6.3), а числа согласуются с физикой (автотесты `selftest.gd` печатают `READY` и не печатают `FAIL`).
3. QA-матрица из раздела 11 проходит без падений и без ошибок в логе; `docs/QA_REPORT.md` заполнен.
4. FPS измерен, и цели из раздела 9 достигнуты либо отклонения честно описаны.
5. Игра начисто запущена с нуля через `run.bat`: стартует, меню работает, ползунок дальности работает, пуск и взрыв проходят без ручных действий. `run_cinematic.bat` тоже проверен.
6. `README.md`, `CREDITS.md`, `docs/RESEARCH_NOTES.md`, `docs/DECISIONS.md`, `docs/PROGRESS.md`, `docs/TIMELOG.md` и `docs/PROJECT_STATS.md` готовы.
7. Сохранена рабочая версия проекта, к которой можно вернуться.
8. Последним шагом выполнен расчёт времени / токенов / стоимости (раздел 14), и его результат показан в финальном сообщении.

Перечисли выполненные проверки, известные ограничения и следующий шаг для каждого незакрытого пункта.
````

### 1.04 · Запуск работы над V2

V2 · Задание Opus · Публичная редакция

Для продолжения разработки в существующем проекте Godot.

````text
ultracode

Read PROMPT_atomic_bombs_v2.md in the project root and carry out the task through the completion checklist in section 15. Use the existing Godot 4.7.2 game as the baseline. Preserve V1.

Respect the project render limits in section 0.1. Run only one rendering Godot instance at a time. The brief covers Blender assets, sound design, a detailed destructible environment, visual effects, independent art-direction reviews and matched V1/V2 comparisons. Preserve unrelated work.

Record the start time in docs/v2/TIMELOG_V2.md. Keep the work on the project branch and do not push. At the end, report verified results, remaining limitations and the available time, token and cost figures.
````

### 1.05 · Основное задание V2 на английском

V2 · Задание Opus · Публичная редакция

Во второй версии больший акцент сделали на атмосфере, звуке и разрушениях.

````text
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
````

<a id="part-2"></a>

## 2. Запросы автора к GPT-6.3 Astra

Автор попросил закончить V2 после Opus, затем добавил город рядом с бункером, разрушения и запись с разных точек.

### 2.01 · Знакомство с проектом

V2 · Автор → GPT · Публичная редакция

````text
Изучи проект и все относящиеся к нему заметки.
````

### 2.02 · Закончить работу Opus и предложить улучшения

V2 · Автор → GPT · Публичная редакция

````text
Твоя задача сейчас доделать то что не доделал Opus. А также существенно улучшить игру после этого ещё. Подумай что ещё можно улучшить, чтобы игра воспринималась ещё страшнее, а взрывы, звуки и разрушения эффектнее. Если для этого нужно перенести игру на другой движок, то без проблем. Главное — добиться максимального качества.

Итак, подумай, проанализируй что можно улучшить в игре ещё и напиши мне.
````

### 2.03 · Переработка графики

V2 · Автор → GPT · Без изменений

````text
графику ты можешь тоже полностью переработать, если это будет необходимо
````

### 2.04 · Начало разработки

V2 · Автор → GPT · Публичная редакция

````text
Отлично. Начинай работу по своему плану.
````

### 2.05 · Параллельная работа и проверки

V2 · Автор → GPT · Без изменений

````text
Да, подключи агентов для разработки и проверок
````

### 2.06 · Выбор агента в Dots

V2 · Автор → GPT · Публичная редакция

````text
Запусти работу над проектом через Dots. Агент должен быть GPT 6.3 Astra в режиме «Непрерывный».
````

### 2.07 · Плоские эффекты, город и режим «Кино»

V3 · Автор → GPT · Публичная редакция

С этого запроса началась V3. Уточнения о деталях улиц и обрушении домов поступили позже.

````text
Нужно пофиксить вот эти странные 2д эффекты при взрыве.

Также нужно сделать больше обьектов на карте, думаю все таки нужно добавить небольшой город на этой же карте. По размерам примерно как город в гта 5. Можешь использовать модели и текстуры с подходящей лицензией либо генерировать их самостоятельно, если получится качественнее. Город расположи рядом с бункером. Продумай для начала план работы.

Также нужно продумать режим синематика для записи видео, чтобы можно было смотреть на ракету и взрыв с разных сторон и чтобы это выглядело эпично и эффектно.

Работать также должно все через того же субагента в дотс.

Упор опять же в визуал и эфпичность. Нужно чтобы выглядело как полноценная AAA игра.
````

![Плоские полосы пыли в исходном кадре V2.](images/flat-effects.png)

### 2.08 · Переход от плана к разработке

V3 · Автор → GPT · Публичная редакция

````text
Если агент в Dots ещё не начал работу над игрой, пусть начинает.
````

### 2.09 · Проработка домов и улиц

V3 · Автор → GPT · Без изменений

````text
учти что дома и улицы в городе должны быть очень хорошо проработаны. Это не должна быть просто декорация
````

### 2.10 · Разрушаемый город

V3 · Автор → GPT · Без изменений

````text
и конечно же город должен разрушаться.
````

<a id="part-3"></a>

## 3. Задания и правки через Dots

Задачи, переданные в Dots во время работы над игрой. В V3 планирование сменилось серией проверок по кадрам.

### 3.01 · Передача задач V2

V2 · Codex → Dots · Публичная редакция

````text
Продолжай работу над Atomic Bombs V2 через Dot. Сначала изучи задание, режиссёрский план и текущее состояние игры. Цель — закончить работу Opus, сделать игру заметно страшнее, доработать графику, игровые эффекты, разрушения и звук, протестировать и собрать итоговую версию Windows. Сохрани незакоммиченные правки, версию v1 и пользовательские файлы.
````

### 3.02 · Независимая проверка

V2 · Codex → Dots · Публичная редакция

````text
Попроси субагента провести независимую проверку свежих игровых кадров, звука и незавершённых пунктов ТЗ. Пока основной исполнитель занят, ограничь проверку чтением и анализом без параллельных правок.
````

### 3.03 · Доработка и сборка для Windows

V2 · Codex → Dots · Публичная редакция

````text
Продолжи с текущего состояния проекта. Сохрани незакоммиченные правки и файлы пользователя. Доведи незавершённое после Opus, сделай игру заметно страшнее, улучши визуальные эффекты, художественные разрушения и звук, протестируй и собери финальную версию Windows. Запуски игры и Godot только через защитный скрипт проекта, по одному графическому процессу. Без публикации, покупок и изменений системы. Не останавливайся на отчёте о проверке.
````

### 3.04 · Город и кино

V3 · Codex → Dots · Публичная редакция

На этапе планирования сначала нужно было найти причины визуального дефекта.

````text
Atomic Bombs — новый этап «Город и кино». Сначала изучи прилагаемый кадр из V2 и составь план. Обрати внимание на плоские полупрозрачные полосы, пылевые веера и повторяющиеся столбики на виде сверху. Сверить с реальным кодом и материалами v2, различить доказанные источники и гипотезы, предложить способ проверки с движущейся камерой и поочерёдным выключением слоёв. Спланировать объёмные эффекты и масштабные кинематографичные разрушения. На этой же карте рядом с бункером разместить оригинальный город, по впечатлению и протяжённости ориентир — городской масштаб GTA V, без копирования карты и чужих игровых ассетов. Нужны правдоподобные улицы и ориентиры, плотность объектов, виды из бункера, с воздуха и с улиц, реалистичные материалы, план детализации, производительности и генерации или легального подбора моделей. Сделать замысел игрового режима «Кино» для записи эпичных сцен. Разные планы вымышленного летящего объекта и взрыва, город, камера, монтаж, управление, повтор, запись без интерфейса со звуком, один выразительный короткий сценарий с таймкодами. Только игровая режиссура, никакой реальной техники оружия. Сохрани русскоязычный план и понятную визуальную схему размещения города и точек съёмки, привязанную к карте проекта. Приведи этапы, первый показательный фрагмент, измеримые критерии готовности и риски с учётом реальных замеров v2. Пока без правок игры, загрузок ассетов, публикаций и изменения сборки. Сообщи о проверке кадра и кода, затем пришли пути к результатам.
````

![Плоские полосы пыли в исходном кадре V2.](images/flat-effects.png)

### 3.05 · Интерактивная концепция

V3 · Codex → Dots · Публичная редакция

````text
Подготовь наглядную схему для плана «Город и кино». Желательно, чтобы схему можно было открыть как автономный локальный HTML на русском, без сети. Покажи контуры районов, масштаб, сохранённый обзор из бункера, ключевые ракурсы и первый участок, переключение по кадрам короткого синематика. Если полезно, добавь отдельный разбор исходного скриншота с переключаемыми маркерами мест, где заметны 2D-артефакты. Схема должна честно отличать существующие объекты карты от предложений. Для города нужны конкретные целевые длина и ширина, плотность и характер районов. Сопоставь крупные планы, улицу и дальний пролёт и предложи, как проверить, что эффект не раскрывает плоскую геометрию в любом из ракурсов. Игру не меняй.
````

### 3.06 · Связь с «Последним фонарём»

V3 · Codex → Dots · Публичная редакция

````text
Для плана Atomic Bombs «Город и кино» сохрани связь с идеей предыдущей версии «Последний фонарь». Предложи кадр, где видимые из бункера кварталы теряют свет один за другим, а то же событие удаётся снять с улицы и крыши в повторе. Впиши это, если уместно, в уже готовящийся пример монтажа. По готовности коротко сообщи выбранное размещение города и статус материалов.
````

### 3.07 · Видимость города из бункера

V3 · Codex → Dots · Публичная редакция

````text
Проверь читаемость силуэтов в постановке «Соляного света». При черновом расчёте для исходного вида 2560×1440 вокзал выходит примерно 56 px по высоте. У фонаря на (1904;2308) весь столб займёт около 5 px, сам свет ещё меньше. В плане и на схеме прошу учесть это для читаемости. Оставить узкий просвет от бункера через передние дома для видимости арки, показать отключение света именно массивом окон, с фонарём дать монтажную склейку на ближний план. Не рисовать огромную точку сквозь дома. Одновременно проверь вход в город и ближнее пустое пространство между старыми домами и первой улицей: какие мелкие объекты, свет и детали дадут ощущение, что город действительно рядом.
````

### 3.08 · Постановка кадров полёта

V3 · Codex → Dots · Публичная редакция

````text
В текущем черновике «Соляного света» нужно исправить один важный пропуск. Пользователь явно просит в режиме «Кино» смотреть на игровую ракету и на взрыв с разных сторон. Стеклянный осколок вместо игрового объекта не выполняет запрос. Отразите эту просьбу непосредственно в План.md, в визуальных кадрах интерфейса и на схеме. Нужна только художественная съёмка в вымышленной игре. Без реальных моделей, характеристик, устройства или управления оружием. Как минимум три ракурса на полёт стилизованной игровой ракеты (например, боковая проводка над крышами, дальний силуэт на фоне неба с тротуара, вид сзади в три четверти) и три ракурса на одну и ту же игровую вспышку, растущее облако и разрушение, включая вид сверху и из города. Смена камер в одном повторе, возможность сохранить свой монтаж, стабильный кадр без интерфейса и звук. «Последний фонарь» хорош как камерная история, сохрани её и добавь к ней эпичный вариант с упором на полёт, объём, масштаб облака и город. Сделай доступными оба в HTML. Учитывай то, что сейчас уже есть в коде съёмки v2. Это всё тот же этап планирования.
````

### 3.09 · Финальная проверка плана

V3 · Codex → Dots · Публичная редакция

````text
Для финальной вычитки плана Atomic Bombs v3. Сохрани серьёзный визуальный тон игры и страх. Придуманную крупную светящуюся звезду на игровой ракете и стилизацию под рисованную афишу в черновике убери. Достаточно тёмного вымышленного силуэта, естественного контрового света, облаков и отражений. Художественная камера и монтаж, без технических подробностей оружия. В плане не забудь свободную орбиту камеры в повторе даже на паузе, выбор ракурса вокруг визуального объекта или облака, ключевые кадры и плавные движения, скорость вплоть до 0,1×, чистую офлайн-запись в 4K/60 как цель, без обещания реального времени. Удали возможные противоречия предыдущих версий об осколке и фонаре. По-прежнему только план и автономная схема. Сообщи, когда оба файла проверены и готовы.
````

### 3.10 · Запуск реализации V3

V3 · Codex → Dots · Публичная редакция

План согласован. Следующий шаг — прототип квартала и проверка в игре.

````text
Atomic Bombs V3 — запуск реализации. Перейди от плана «Город и кино» к разработке. Сохрани исходники, незавершённые правки и рабочие сборки. Запускай по одному графическому процессу через штатный скрипт проекта. Работай локально без публикаций и покупок.

Первым делом зафиксируй исходный вид, проверь слои и исправь плоские полосы, веера и повторяющиеся столбики на кадре владельца. Затем квартал с аркой и «Последним фонарём», объёмная пыль, эффектные художественные разрушения и звук, полноценный город у бункера, игровой режим «Кино» с разными ракурсами вымышленного полёта и взрыва, повтором, монтажом и чистой записью. Приоритет — кинематографичный визуал и качество в движении. Доведи до проверенной отдельной сборки Windows V3. Не останавливайся после диагностики или демонстрации одного квартала. Веди журнал в проекте, сравнивай кадры до и после, проверяй производительность и звук.
````

![Ночная улица и вокзал в игровой сцене V3.4.](images/station-v3.png)

### 3.11 · Улицы и дома крупным планом

V3 · Codex → Dots · Публичная редакция

````text
Atomic Bombs V3 — улицы и дома крупным планом. «Дома и улицы в городе должны быть очень хорошо проработаны. Это не должна быть просто декорация». Считай это критерием готовности V3. Не ограничивайся отчётом и общими планами. Оцени реальную застройку на высоте глаз вблизи, доработай код и ассеты, а затем пересобери игру в новую папку. Сделай улицы связными и правдоподобными при свободном движении камеры, с подъездами к домам, проездами, дворами, нормальными перекрёстками, тротуарами и бордюрами, разметкой, переходами, освещением, парковками, мелкими объектами повседневной жизни и материалами с фактурой. Дома должны выглядеть убедительно с улицы, с боков, с тыла и с крыш. Нужны разные силуэты и планировки районов, настоящие углубления дверей и окон, витрины с видимой глубиной и интерьерами там, где их видно в кадре, детали крыш и фасадов. На близких планах должны читаться масштаб, тени и отражения. Окна, вывески, фонари и части зданий должны реагировать на происходящее, оставлять последствия и корректно перематываться. Сохрани художественный стиль и производительность через подгрузку деталей. Не ограничивай качество только вокзалом. Проверь обычные жилые, торговые и промышленные улицы вне постановочных камер днём и ночью, пройди с камерой с уровня тротуара через перекрёсток во двор до и после события. Сохрани сравнимые кадры до/после, отчёт с проверками и пути к новой Windows-сборке. Предыдущие сборки сохрани. Сообщи, что увидел на текущих улицах и какую доработку начнёшь первой, и продолжай работу.
````

### 3.12 · Проверка первых кадров города

V3 · Codex → Dots · Публичная редакция

````text
Проверил три игровых кадра из режима «Кино» в Atomic Bombs V3. В roof.png бордюры и линии разметки прямо пересекают проезжую часть крестами, дороги обрываются и накладываются, здания стоят среди пустого грунта, один фонарь освещает маленький прямоугольник. В overhead.png видна голая решётка дорог, одинаковые крыши и большие ничем не занятые участки. В street.png почти одинаковые первые этажи, пустые синие витрины, угловатые деревья, трамвай как коробка, провода визуально без опор. Устрани эти дефекты в реальной геометрии и материалах, проверь, что тротуары и входы соединены, что есть логичные и разнообразные участки между домами, а последствия события и свет видны в обычных районах. Проверь с тех же трёх точек и произвольных улиц в дневном свете, где не скрыть дефекты, и непосредственно у дверей и витрин. Для камер в городе важны глубина комнаты за окном, пространственный звук и перемены от события. Приоритет — выразительная реалистичная среда крупным планом. Нужен честный отчёт, что доступно в обычной игре вне заготовленных кадров. Продолжай самостоятельно в рамках уже начатой доработки.
````

### 3.13 · Уточнение требований к улицам

V3 · Codex → Dots · Публичная редакция

````text
Ещё один критерий проверки улиц Atomic Bombs V3. В нынешнем коде salt_town.gd использует BoxMesh с отключёнными тенями, а в salt_surface.gdshader фасады в основном плоские. Визуально это чувствуется. Покажи, что город работает и за пределами постановки у вокзала: близкая камера проходит с улицы в настоящий двор, под арку или в открытое помещение с видимой глубиной и обратно. У соседних зданий при одном событии должны быть различимые состояния, например меняется свет в комнатах, повреждаются стёкла, отделяются элементы фасада и остаются обломки, в том числе в обычной игре вне «Кино». Проверь на одних и тех же местах до, во время, после и при возврате назад. Нет задачи делать доступным каждое помещение, важны правдоподобие и работающий город везде, где может оказаться камера. Внеси эти пожелания вместе с присланными замечаниями к roof.png, street.png, overhead.png.
````

### 3.14 · Разрушаемый город

V3 · Codex → Dots · Публичная редакция

Обрушение должно влиять на проходимость улиц и дворов.

````text
Atomic Bombs V3 — город должен разрушаться. Пользователь только что прямо добавил «и конечно же город должен разрушаться». Это обязательное дополнение к проработке улиц. Сделать видимое разрушение застройки по всему городу, во всех шести районах, в основной игре и в «Кино». На общих планах меняется силуэт кварталов, на улице у обычных зданий есть частичные и сильные обрушения секций, перекрытий и крыш с раскрытием внутреннего объёма, выбитые окна, падающие детали и остатки стен. Разнообразие по домам, разные моменты и степени разрушений, часть зданий уцелела. Остаются завалы на земле и тротуарах, повреждённые уличные объекты и видимые последствия после того, как пыль рассеялась. Нужны объёмные эффекты с глубиной и звуковой отклик. Одного затемнения окон, замены цвета, мгновенного исчезновения коробок или повреждения одного вокзала недостаточно. Работать в рамках художественных игровых эффектов. Состояние должно воспроизводиться при перемотке, смене ракурса и выгрузке с подгрузкой района. Сверить на тех же контрольных точках до, в процессе, после и после возврата, с высоты и у фасадов, без привязки к тестовой камере. Сделать проверяемую выборку из каждого района, показать итоги по домам и производительности, обычный игровой прогон и новую сборку. На исходном A_07_1200 почти нет изменений, а на 43-roads-day/A_01_0540 виден висящий в воздухе светильник. Проверь и это.
````

### 3.15 · Дальние модели зданий

V3 · Codex → Dots · Публичная редакция

````text
Atomic Bombs V3 — заметки по первой проверке дальних моделей. В 49-blocks-day/A_01_1200 несколько домов слева сложены как сжатые резиновые коробки. Целые крыши, растянутые глухие окна на наклонной плоскости, чистый тротуар, крупные одинокие камни, нет слоя мелкого мусора. На A_04_1200 очень крупный фрагмент перекрыл передний план. Справа на A_01 газон залез на тротуар. В roof_0960 у основания маленького треугольного островка с фонарём остался отрезок бордюра прямо в проезде, вдоль главной дороги за вокзалом тянутся очень крупные пустые участки, слева плоские глухие окна, здания мало отличаются. Вижу, что в прогоне ещё выключены ближние детали. Для итогового сравнения с включённым ближним уровнем и для дальней модели важно сохранить размер окон на обломках и толщину перекрытий. Нужны расколотые секции крыши, неровные края провалов, остатки стен разной высоты, обнажённые комнаты, россыпь разноразмерных фрагментов и следы пыли вокруг крупных плит. Издалека разрушенный квартал должен отличаться от ряда сплюснутых целых домов. Для видео хорошо показать одним непрерывным проездом вдоль жилого квартала целые дома, последовательность обрушений и оставшиеся руины с теми же ориентирами. Проверь остальное по текущему плану.
````

### 3.16 · Осколки до события

V3 · Codex → Dots · Публичная редакция

````text
Atomic Bombs V3 — конкретный дефект до события в 52-near. На A_04_0540 справа у стёкол, под вывеской, и на B_05_0540 на уровне окон видны мелкие обломки, висящие в воздухе до начала действия. В salt_shopkit.gd функция _fallout создаёт их с track 3. В salt_beat.gdshaderinc SLpose возвращает v ещё до события. Проверь этот случай, в том числе у слабо повреждённых зданий при повторе и возврате назад. На A_07_1200 выделяются белые светящиеся волны в остатках окон и разрозненные круглые пятна поверх газона. Нужны правдоподобные кромки стекла и налёт крошки вокруг завалов. Также обрати внимание на листву в B_05_0540 и A_04_0540, сейчас это крупные слитные многогранники с растянутой фактурой. На ближнем плане важны просветы, ветки и неодинаковые кроны. Большая просьба дать игроку удобный доступ к проработанным улицам из самой сборки, например переход в район и режим съёмки с высоты глаз с проходом через арку во двор, с учётом стен и препятствий. Сохрани имеющуюся свободную камеру. Без потребности в ручной подстановке координат или параметрах теста. Это обеспечит возможность увидеть всё проделанное в движении. Продолжай прежний план.
````

### 3.17 · Проходимость после обвала и повтора

V3 · Codex → Dots · Публичная редакция

````text
Atomic Bombs V3 — проверка проходимости после обвала и повтора. Подтверждаю, что осколки до события исчезли в обоих ракурсах 54, в 56 появился звук. Есть одно важное расхождение для игрового режима. На 56-listener/ordinary_after.png тяжёлые плиты висят поперёк прохода прямо у лица. В salt_pavement.gd сейчас центральная арка оставлена проходимой при любых завалах. Сделай последствия осязаемыми. Если после сильного обрушения арка физически перекрыта, движение должно остановиться перед плитами, нужно иметь возможность отступить и обойти дом, а при возврате времени проход снова свободен. При небольшом повреждении сохрани реальный просвет. Учти случай, когда камера в момент перемены находилась внутри. Добавь поведенческую проверку прохода до события, преграды после, повторной загрузки района и восстановления после Home. Для повторной съёмки проверь ещё одну находку. У 54-branches-panes при возврате на 540 кадр 15/20 PNG совпали, у A_02 разошлись 1373 пикселя на дальнем плане. Подробных моделей было 43 и 50. В salt_blocks.gd радиус зависит от ранее загруженного. Нужен предсказуемый вид в тех же координатах для кино и чистой записи. Не убирай плавную подгрузку в живой игре. Продолжай разработку и проверку сборки.
````

### 3.18 · Проработка облика города

V3 · Codex → Dots · Публичная редакция

````text
Atomic Bombs — проверка художественного качества города по 72-cinema. Спасибо за исправление проходимости и повторов, они подтверждены. Я изучил три контрольных ракурса новой сборки. С улицы прогресс есть. Нужен ещё один адресный проход по качеству графики, чтобы выполнить исходный запрос на убедительный город и зрелищное разрушение. В roof.png у вокзала к горизонту тянутся пустые тёмные участки с сеткой дорог, около треугольного островка есть разрывы бордюра. В overhead.png много одиноких коробок на голом синем грунте, зелёные одинаковые прямоугольники, участки и дороги обрываются. Сделай город цельным и обжитым с высоты и с крыш. Нужны логичные кварталы, второстепенная застройка и дворы, скверы, проезды, стоянки, линии фонарей и пятна света, разная фактура земли и крыш, на незастраиваемых участках правдоподобный ландшафт. Сохрани вид на ориентиры из бункера. В street.png в тёмную ночь весь вокзал, навесы, трамвай и дальние здания слишком равномерно светятся, почти нет разницы между освещённой и теневой стороной. Нужны объём за счёт контактных теней и света, выразительные материалы и атмосферная перспектива, локальные тёплые окна на холодных улицах, внятная смена освещения и последующее отключение. Во время и после обвала сами улицы пока слишком чистые. На участке рядом с разрушающимися домами нужны убедительные остатки мелких и крупных обломков, следы пыли и повреждённые предметы обстановки, чтобы и на общем плане был виден путь от живого города к разрушенному. Проверь в том числе исходные 3 ракурса до, во время и после, с земли и с крыш днём и ночью. Доделай это в игре, пересобери в отдельной папке и проверь уже исправленную версию. Обязательны рабочие F8, F10, повтор и запись со звуком, производительность. Оставь короткий видеопроход по разрушению улицы и понятные ссылки на кадры до и после.
````

### 3.19 · Проверка 14-секундного проезда

V3 · Codex → Dots · Публичная редакция

````text
Atomic Bombs — замечания по фактической 14-секундной записи 92-atlas-drive. Прогон F8/F10 и синхронность записи подтверждаю. Смотрю реальные стоп-кадры Gardens_14s_1080p60, где ещё видны конкретные артефакты и упрощения. Нужна завершающая доработка именно этого близкого плана в игре и на обычных улицах перед выдачей. 1. В первом кадре salt_000000 от верха до низа торчит непрозрачный чёрный столб, дальше камера идёт у так близко стоящих объектов. Начни с чистого выразительного ракурса, покажи улицу и несколько узнаваемых зданий в момент обрушения и после, сохрани непрерывность и удобный для съёмки проезд. 2. В salt_000406 под обломками резкая линейная граница большой прямоугольной заплатки пыли поверх газона. Убрать видимую плоскость и углы, дать естественный распад края, неровные сколы у плит и контакт с землёй. Чтобы обломки крупных стен не пересекались крестами и не зависали. 3. На salt_000820 две одинаковые ярко-зелёные машины из коробок, солнце почти не читается на гранях, у плитки с землёй длинный чёрный шов, а велосипед и уцелевшие предметы выглядят невесомыми. Для ближних планов сделай нормальную геометрию транспорта с узнаваемыми разными силуэтами и пропорциями, профилированным кузовом, арками, колёсами, стёклами, отражениями и деталями. Разнообразие цвета, приминания и выбитые стёкла возле сильных обвалов. Можно собственные процедурные модели или законные подходящие ассеты. Сохрани производительность, уличные коллизии, свет, запись и перемотку. Не подменяй игровой вид монтажом. Правки на общей карте. Проверить те же точки в движении, готовую новую отдельную Windows-сборку и новый MP4 со звуком, включая кадры начала, обвала и конца. Также сохрани полноценные замеры производительности и остальные подтверждённые раньше проверки. По возможности передай единый понятный индекс для сравнения и запуска. Дальше завершай с отчётом по состоянию проекта и честными ограничениями.
````

### 3.20 · Надёжность первого запуска

V3 · Codex → Dots · Публичная редакция

````text
Atomic Bombs — замечание к надёжности запуска 87-atlas-walk. В 87-atlas-walk.log при высокой нагрузке worker_ms=65411.801 и ERROR Salt Light geometry unavailable after 60s, затем всё же 121/121. В salt_town.gd settle делит один таймер между сборкой мира и подгрузкой улицы. Если ещё не учтено, обеспечь корректное ожидание готовности карты при медленной загрузке, с понятным состоянием для игрока и обработкой реальной ошибки без зависания, не скрывай ошибку. Проверь F8/F10 и повторную загрузку в новой сборке без искусственной нагрузки.
````

### 3.21 · Кадры улиц и галерей

V3 · Codex → Dots · Публичная редакция

````text
Atomic Bombs — визуальная проверка 105-promenade-views. Замечаю прогресс с пылью и транспортом. На реальных PNG остаются очевидные повторы именно разрушения. В lane_000326 одинаковые чёрные синусоиды на всех стенах похожи на нарисованные змейки. В 380 повёрнутые на один угол прямоугольники с такими же целыми окнами и целая крыша падают как меха гармошки. В 406 и на заднем плане 820 кучи уложены как аккуратный штабель одинаковых рам. У 820 слева от оранжевой машины зависла зелёная полоска, светлый предмет на земле у её переднего колеса, проверь опору. Важнее всего кадры 300–540. Приоритет именно ощущению тяжёлого обрушения вместо повторяющегося узора. Нужны разный рваный излом, выбитые проёмы, оголённые внутренние поверхности, естественная несимметричная осыпь и разновременное падение секций со сколами, более выразительная объёмная взвесь у основания, тени и оседающая мелочь. Чтобы было видно смену узнаваемого жилого дома на руины, а не стек одинаковых окон. Оставить проход, движение, повторяемость и производительность, без плоских спрайтов. Проверь в том же проезде V до выдачи финальной сборки и ролика. Довести до результата с отчётом по прежнему заданию.
````

### 3.22 · Обрушение башен

V3 · Codex → Dots · Публичная редакция

````text
Atomic Bombs — обнаружен воспроизводимый дефект именно общегородского обрушения в 114-promenade-districts. 14 с «Садов» и арки подтверждаю, 30/30 совпадений при перемотке, но посмотри на D_sky_0540.png и D_sky_1380.png, также D_g3_1380.png из 114. После исчезновения многих высоток в Башнях из каждого участка торчит гребёнка невероятно длинных, плоских, белых прямоугольных шпилек, а поперёк улиц от них до соседей тянутся длинные тонкие плиты. При взгляде с земли слева нависает полоса, на переднем плане три осколка висят на ребре. Это очень заметный артефакт в исходно запрошенных ракурсах сверху и с улицы. Вероятно, высота яруса обломков в salt_parcels.gd привязана к неограниченной высоте башни, видны повторяемые вставки kind 12. Устрани причину в общей геометрии, дальних и ближних вариантах. Вместо торчащих прямоугольников, просвечивающих стенок и пролётов через дороги нужны фрагменты этажей с реальной толщиной, рваная силуэтная линия, разная высота гребней, заметная масса завалов под высотками и контакт с площадкой. Сохрани проходимость и сверь все районы на архитектурных и ночных кадрах. Если есть возможность, разбей одинаковость плоских фасадов и крыш района D разными типами верхних этажей и надстроек, оставь адекватное быстродействие. Это значимый дефект для видео. После текущих проверок сделай отдельный исправленный Windows-комплект и индекс, проверь D_sky и D_g3 до и после в том же ракурсе, F8/V/арки, F10, повтор и производительность. Сохрани предыдущий 14-секундный ролик для сравнения. Для проверки кинорежима в исправленной версии сохрани также один законченный 24-секундный MP4 со звуком из F10 «Небо над крышами» через обычный защищённый вывод, если хватает диска и ресурсов. В конце сообщи результаты и реальные ограничения.
````

<a id="part-4"></a>

## 4. От замысла до передачи проекта

Ранние запросы к Claude Opus 5.5. Вначале обсуждались две дополнительные карты. В итоге детали и город добавляли на существующую карту.

### 4.01 · Замысел игры и выбор движка

V1 · Автор → Opus · Без изменений

````text
Привет. Ты в этой сессии будешь моим консультантом по этому проекту. 

Я хочу создать видео для своего ютуб канала. В нем я покажу результат работы модели Claude Opus 5.5. Я хочу сделать игру про взрывы бомб. В игре должно быть 20 бомб и они должны идти по возрастанию. Сначала это маленькие бомбы, а самые последние это самые мощные ядерные бомбы, которые только создавало человечество. Я представляю себе это как огромный полигон. Мы как персонаж находимся в бункере и наблюдаем через огромное окно на гигантский полигон, прорисовка должна быть очень огромной. Через меню можно выбрать бомбу и она запустится с нашей базы где мы находимся далеко на полигон и мы сможем увидеть взрыв. Дальность отправки бомбы должна быть возможность регулировать. Весь упор в проекте должен идти на эффектность и реалистичность взрыва. У каждой бомбы он должен отличаться и соответствовать реальности.

Первый вопрос к тебе. Какой движок лучше всего юзать для таких проектов и нужно ли использовать блендер для создания 3д моделей?
````

### 4.02 · Сравнение трёх движков

V1 · Автор → Opus · Без изменений

````text
Я хочу сделать это как игру, поэтому я выбираю между Unreal Engine 5, Unity и Godot. Что лучше всего выбрать?
````

### 4.03 · Один промпт для автономной разработки

V1 · Автор → Opus · Без изменений

````text
Я буду создавать проект с помощью агента Claude Opus 5.5 Extra в режиме Ultracode. Я хочу скормить ему один промпт и чтобы они мне дал готовый проект после работы. Никакой ручной работы я не планирую. Что в таком случае выбирать?
````

### 4.04 · Выбор Godot

V1 · Автор → Opus · Без изменений

````text
Окей. Фиксируем годот.
````

### 4.05 · Подготовка первого задания

V1 · Автор → Opus · Публичная редакция

````text
Я создал проект Godot. Именно эту папку я открою в агенте. Блендера нет, как и договаривались.

Для 3D-моделей в игре достаточно простых, отличающихся по силуэту, размеру и цвету вариантов. В кадре они будут едва заметны. До написания промпта изучи открытые визуальные референсы и технологии создания игровых эффектов.

В конце промпта должна быть просьба посчитать время, затраченное на проект, количество токенов и цену в долларах в API-эквиваленте.

Подумай ещё сам, что можно добавить в промпт, чтобы в конечном итоге взрывы были как можно более красочные и реалистичные.
````

### 4.06 · Стартовая команда и продолжение работы

V1 · Автор → Opus · Без изменений

````text
Промпт я положил в папку проекта. Скинь мне сюда вступительный промпт для агента.

Ещё укажи в мастер промпте чтобы агенты не останавливались пока не доделают проект до конца.
````

### 4.07 · Язык двух промптов

V1 · Автор → Opus · Без изменений

````text
и мастер промпт и вступительный должны быть на английском
````

### 4.08 · Продолжение первой версии

V1 · Автор → Opus · Без изменений

````text
Изучи на чем остановился прошлый агент и продолжай работу над проектом. Доведи его до конца
````

### 4.09 · Реалистичный звук

V1 · Автор → Opus · Без изменений

````text
Обязательно нужно проработать звуки запуска и взрыва бомб. Они должны быть очень реалистичные. Изучи в интернете реальные звуки этих бомб и сделай качественные звуки.
````

### 4.10 · Первая сборка

V1 · Автор → Opus · Без изменений

````text
сбилди игру
````

### 4.11 · Проверка звука на малых сценах

V1 · Автор → Opus · Без изменений

````text
Нужно доработать звуки взрыва. На маленьких бомбах доходящего звука вообще нет, только какое-то странное шипение. Звуки должны соответствовать реальным звукам этих бомб.
````

### 4.12 · Запрос на звуки для ElevenLabs

V1 · Автор → Opus · Без изменений

Параметры записей приведены в разделе ElevenLabs.

````text
Я сгенерирую звуки взрывов через ElevenLabs. И скину тебе. Твоя задача написать мне промпты под звуки каждой бомбы, которая есть у нас в игре. Промпты должны быть на английском. Настройки в Eleven Labs я включил такие. Дай мне промпты под каждую бомбу. Я их скачаю и скину тебе, ты их интегрируешь в игру
````

### 4.13 · Звук запуска в игре

V1 · Автор → Opus · Без изменений

````text
Дай мне ещё промпт для генерации звука запуска ракеты
````

### 4.14 · Интеграция готовых записей

V1 · Автор → Opus · Публичная редакция

````text
Всё, все звуки я загрузил в папку проекта.

Интегрируй их в игру. Адаптируй их под разные расстояния взрыва и прочих факторов. Заверши игру.
````

### 4.15 · Пересборка и отчёт

V1 · Автор → Opus · Без изменений

````text
Пересобери билд, если ещё этого не сделал и подсчитай общие затраты времени активной работы, токенов и цену в API
````

### 4.16 · Убрать писк

V1 · Автор → Opus · Без изменений

````text
а и убери из игры ещё этот пищащий звук при запуске ракеты
````

### 4.17 · Меню выхода и полный экран

V1 · Автор → Opus · Без изменений

````text
Сделай чтобы на Esc открывалось меню выхода, а не сразу закрывалась игра. И почему-тоя не могу на F11 открыть игру на полный экран
````

### 4.18 · Проверка зависания после публикации

V1 · Автор → Opus · Публичная редакция

````text
Многие пишут что качают с гитхаба игру и она виснет, Проверь в чем проблема.
````

### 4.19 · Масштаб, звук и первоначальная идея двух карт

V2 · Автор → Opus · Без изменений

Идея двух новых карт была пересмотрена в следующем сообщении.

````text
Я хочу снять ещё один ролик с этой игрой. Я хочу сделать её ещё лучше, страшнее, завораживающее и масшатабнее. Главный упор именнго в визуал, сами взрывы и обязательно звуки. Игра должна прям вселять ужас, а также взрывы должны работать правильно по физике. 

Также нужно добавить ещё 2 карты помимо нашего полигона. Одна должна быть болшой мегаполис по типу нью юрка, а вторая с гористой местностью. Между картами должна быть возможность переключаться.

Это такие примерные мои идеи как доработать игру.

Теперь ты проведи ресерч, изучи что можно добавит чтобы улучить игру и как лучше всего реализовать мои дополнения. Жду результат твоего анализа.
````

### 4.20 · Отказ от двух карт и детализация полигона

V2 · Автор → Opus · Публичная редакция

````text
слушай, давай тогда от 2 карт пока откажется, но тогда на полигоне нужно будет сделать больше домов, разных обьектов и тд. И сделать их более детализированными. По остальным пунктам согласен, давай делать так.

Учитывай, что агент может делать модели в Blender, генерировать модели и текстуры процедурно или использовать готовые материалы с подходящей лицензией.
````

### 4.21 · Источники звуков

V2 · Автор → Opus · Публичная редакция

````text
Для звуков можно также использовать записи из открытых библиотек с подходящей лицензией.
````

### 4.22 · Звук для ПК и ElevenLabs

V2 · Автор → Opus · Публичная редакция

````text
бас для телефонов

каких телефонов? На телефон мы игру не делаем

Для звуков рассмотри ElevenLabs.
````

### 4.23 · Передача проекта GPT-6.3 Astra

V2 · Автор → Opus · Публичная редакция

````text
Заверши работу на этом этапе. Запиши в заметках проекта, что уже сделано и что предстоит сделать.

Я продолжу разработку с другим агентом на GPT 6.3 Astra. Она должна будет доработать что сделал ты и + существенно улучшить игру ещё.
````

### 4.24 · Подготовка к знакомству GPT с проектом

V2 · Автор → Opus · Без изменений

````text
Дай промпт для агента GPT 6.3 Astra вступительный на то чтобы он изучил весь проект. Пока что просто изучил. Промпт на русском
````

<a id="part-5"></a>

## 5. Концепция бункера

Текст для ImageGen и исходный кадр бункера, на который опирались при разработке нового образа.

### 5.01 · Бункер на рассвете

V2 · ImageGen · Без изменений

К запросу был приложен исходный кадр из игры.

````text
Create a single 16:9 art direction keyframe for an original immersive first-person game. The input is a rough in-engine blockout from the author's game, reference for the basic layout only. Reimagine it as a high-end photorealistic playable game environment with understated documentary art direction. No UI, no logo, no written labels or readable text, no humans, no weapons, no gore. 

A split second of unbearable stillness. Through a broad three-pane observation window in a low concrete monitoring room, on a vast flat empty desert testing ground just before sunrise, we watch a distant, truly gigantic, already rising mushroom-shaped cloud. Compose it in the middle pane, head fully visible with sky above, the entire cloud from the dusty ground to the anvil fits in the glass. The crown spans about a third of the entire frame width and feels colossal. A continuous asymmetric ascending stem, a dense broad rolling cauliflower top of layered smoke, a few embers of deep muted furnace orange peering through a fold on its underside and amber sidelight on the top rim. Much of it in cool ink-blue shadow with fine tonal variation, lit from within, an ultra-thin horizontal layer of low pale natural clouds passing in front of the stem gives altitude. A dirty low wall of windblown dust in the far distance. No flames in the foreground. Pale cold blue hour with atmospheric perspective, very fine detail, restrained highlights, physically plausible exposure, no blown highlights.

Preserve the recognisable bunker POV and geometry of the reference. Increase the vertical window opening dramatically, limit concrete ceiling to about 8 percent of image height, two heavy slim dark mullions at sides, straight horizon, natural 30 mm lens. Lower quarter of frame a worn olive painted steel desk with scuffed edges and three old recessed analogue instrument panels, dim green glowing CRT traces and a couple of dim amber incandescent lights. A small simple glass of water near the front right catches the orange glint, an ordinary pencil has rolled up against it, a hydraulic door chain just inside left edge. Faint reflection of an instrument low on the thick glass. The viewer looks straight across the empty plain. An unassuming two-lane road with a row of amber sodium lamps, a utility pole, small distant test houses and a lattice water tower give human scale. Only the near half of the row of lamps still lights the road, further out it fades into darkness. Deep distance layers. Quiet, credible, terrifying, no exaggerated disaster poster, no giant fireball sphere, no fisheye or film bars.
````

![Исходный игровой кадр для работы с ImageGen.](images/bunker-reference.png)

<a id="part-6"></a>

## 6. Звуки V1

24 текста для ElevenLabs Sound Effects v3. Настройки вынесены за пределы самих запросов.

### 6.01 · Mk 82

V1 · ElevenLabs · Без изменений

Sound Effects v3 · 8 с · Influence 45% · Loop off

````text
Real outdoor field recording of a single 500-pound bomb set off on the ground at a military range, heard 2 km away. Starts instantly with one loud, sharp, hard crack-boom like a big cannon shot heard across a valley, with a short, thick, solid boom body. Then a few sharp echo claps slap back from the hills one after another, each one darker, fading into a short low rumble and silence. Clean, natural, full-bodied sound.
````

### 6.02 · Mk 84

V1 · ElevenLabs · Без изменений

Sound Effects v3 · 10 с · Influence 45% · Loop off

````text
Real outdoor field recording of a single 2000-pound bomb set off on the ground at a military range, heard 3 km away. Starts instantly with a sharp crack that opens into a heavier, deeper, longer boom with a thick, solid body, and a fainter second thump right behind it. Then rolling echoes return from the surrounding hills and darken into a low rumble that slowly fades to silence. Clean, natural, full-bodied sound.
````

### 6.03 · Tallboy

V1 · ElevenLabs · Без изменений

Sound Effects v3 · 10 с · Influence 45% · Loop off

````text
Real outdoor field recording of a single huge bomb exploding deep underground, heard 4 km away. Starts instantly with a dull, rounded, heavy whump like a big quarry blast, soft-edged but thick and solid, then a moment later a second, weaker thud as the crater vents. Then a few seconds of low, soft rumble as earth and rock fall back, with low rolling echoes, fading to silence. Clean, natural, full-bodied sound.
````

### 6.04 · Grand Slam

V1 · ElevenLabs · Без изменений

Sound Effects v3 · 12 с · Influence 45% · Loop off

````text
Real outdoor field recording of a single enormous 10-ton bomb exploding deep underground, heard 5 km away. Starts instantly with a massive, slow, muffled THUD like a giant demolition charge going off inside a hill, heavier and lower than a quarry blast, then a second, weaker and slightly sharper whump as the crater vents. Then several seconds of low rumble as tons of earth fall back, slow echoes dying away. Clean, natural, full-bodied sound.
````

### 6.05 · MOAB

V1 · ElevenLabs · Без изменений

Sound Effects v3 · 16 с · Influence 55% · Loop off

````text
Real outdoor field recording of a single massive air-blast bomb exploding just above the ground, heard 8 km away across flat country. Starts instantly with a deep, powerful double boom, two heavy reports almost on top of each other, like a sonic boom with a much deeper, fuller tone. Then a long, deep rolling rumble like distant thunder, swelling once and slowly fading to silence. Clean, natural, full-bodied sound.
````

### 6.06 · Davy Crockett

V1 · ElevenLabs · Без изменений

Sound Effects v3 · 14 с · Influence 45% · Loop off

````text
Real outdoor field recording of a single powerful explosion at a test range in a wide valley ringed by mountains, heard 8 km away. Starts instantly with one clean, deep, heavy boom with a crisp edge and a short, tight low thump, fuller and longer than a cannon shot. Then a smooth, dark rumble rolls back off the surrounding mountains and slowly dies away to silence. Clean, natural, full-bodied sound.
````

### 6.07 · FOAB

V1 · ElevenLabs · Без изменений

Sound Effects v3 · 18 с · Influence 55% · Loop off

````text
Real outdoor field recording of a single giant thermobaric bomb exploding, heard 10 km away. Starts instantly with a long, heavy, pushing whump-boom with a hard edge and a thick, rounded body, a second heavy boom right behind it, then a sustained low rumbling shudder. Then a long, deep rolling rumble like distant thunder, swelling and fading in two slow waves until silence. Clean, natural, full-bodied sound.
````

### 6.08 · B61-12

V1 · ElevenLabs · Без изменений

Sound Effects v3 · 22 с · Influence 45% · Loop off

````text
Real outdoor field recording of a single very large explosion high in the air, heard 12 km away. Starts instantly with a sharp, loud crack riding on a huge, deep, heavy thump that fills the whole valley, then a softer, duller echo boom about a second later. Then deep thunder-like rumble rolls and swells across the landscape, slowly fading to silence. Clean, natural, full-bodied sound.
````

### 6.09 · Grable

V1 · ElevenLabs · Без изменений

Sound Effects v3 · 30 с · Influence 45% · Loop off

````text
Real outdoor field recording of a single immense explosion in the air above a flat desert basin ringed by bare mountains, heard 20 km away. Starts instantly with a very loud, sharp bang like a thunderclap overhead, then a deep, heavy shudder lasting over a second. Then a long thundering growl echoes back and forth between the bare mountain ranges, slowly fading. Clean, natural, full-bodied sound.
````

### 6.10 · Little Boy

V1 · ElevenLabs · Без изменений

Sound Effects v3 · 30 с · Influence 45% · Loop off

````text
Real outdoor field recording of a single immense explosion high in the air, heard 20 km away among green wooded hills near a wide bay. Starts instantly with one tremendous, crisp boom like a giant thunderclap overhead, then a heavy shudder lasting over a second. Then a deep, soft rumble rolls away over the wooded hills and out across the bay, slowly fading. Clean, natural, full-bodied sound.
````

### 6.11 · Trinity

V1 · ElevenLabs · Без изменений

Sound Effects v3 · 30 с · Influence 55% · Loop off

````text
Real outdoor field recording of a single immense explosion at a test range, heard 25 km away in a wide valley between mountain ranges, in still, cool air. Starts instantly with two deep, dull, soft-edged thuds in quick succession, then a few seconds later one more muffled thud. Then long rolling thunder rumbles back and forth between the ranges, swelling and fading again and again. Clean, natural, full-bodied sound.
````

### 6.12 · Baker

V1 · ElevenLabs · Без изменений

Sound Effects v3 · 30 с · Influence 55% · Loop off

````text
Real outdoor field recording of a single enormous underwater explosion in a lagoon, heard 8 km away across open water. Starts instantly with a heavy, deep, rounded concussion like a big naval gun fired nearby, then a low rumble. After several seconds a vast, deep, thundering roar builds as an immense mass of water crashes back into the lagoon, rumbling on and slowly easing away. Clean, natural, full-bodied sound.
````

### 6.13 · Sedan

V1 · ElevenLabs · Без изменений

Sound Effects v3 · 30 с · Influence 55% · Loop off

````text
Real outdoor field recording of a single gigantic explosion buried deep under a desert basin, heard 12 km away. Starts instantly with a deep, muffled, colossal thud, dull and soft-edged but thick and heavy; a few seconds later a second deep, rolling whump as the ground bursts open. Then a long, low, landslide-like rumble as millions of tons of rock and soil fall back, echoing off far mountains. Clean, natural, full-bodied sound.
````

### 6.14 · Ivy King

V1 · ElevenLabs · Без изменений

Sound Effects v3 · 30 с · Influence 45% · Loop off

````text
Real outdoor field recording of a single immense explosion high in the air, heard 50 km away across open sea. Starts instantly with a sharp, loud, crisp thunderclap like a big gun fired close by, then a long, low, heavy pressure surge of several seconds and a soft, low rush of moving air. Then a long, smooth, deep rumble rolls in from far out at sea, darker and darker, still rolling at the end. Clean, natural, full-bodied sound.
````

### 6.15 · B83

V1 · ElevenLabs · Без изменений

Sound Effects v3 · 30 с · Influence 45% · Loop off

````text
Real outdoor field recording of a single colossal explosion at ground level in a desert basin, heard 55 km away. Starts instantly with one sharp, heavy thunderclap, then a deep, slow pressure surge lasting about five seconds, a heavy low throb. Then long, deep rolling thunder with a few heavy echo thumps returning from distant mountain ranges, still rolling at the end. Clean, natural, full-bodied sound.
````

### 6.16 · RDS-37

V1 · ElevenLabs · Без изменений

Sound Effects v3 · 30 с · Influence 55% · Loop off

````text
Real outdoor field recording of a single colossal explosion high in the air over a flat, open plain, heard 60 km away. Starts instantly with two sharp thunderclaps close together, a few seconds later another heavy blow as strong as the first, and a long pressure surge with a low, buffeting rush of air. Then a long, many-layered deep rumble rolls across the plain in broken waves, still rolling at the end. Clean, natural, full-bodied sound.
````

### 6.17 · Ivy Mike

V1 · ElevenLabs · Без изменений

Sound Effects v3 · 30 с · Influence 45% · Loop off

````text
Real outdoor field recording of a single colossal explosion on a distant island, heard 90 km away across open sea. Starts instantly with one sharp, loud report, then an enormous, slow pressure surge lasting about ten seconds, a deep, heavy low throb. Then a long, broken, very deep rumble rolls in over the water, with several separate distant bangs arriving within it, still rolling at the end. Clean, natural, full-bodied sound.
````

### 6.18 · Castle Bravo

V1 · ElevenLabs · Без изменений

Sound Effects v3 · 30 с · Influence 55% · Loop off

````text
Real outdoor field recording of a single gigantic explosion on a distant reef, heard 100 km away across open sea. Starts instantly with a heavy crack swallowed by a deep, tumbling roar like overlapping avalanches, then a run of heavy bangs, bang, bang, bang, bang. A huge, slow pressure surge throbs on for over ten seconds beneath a very deep rolling rumble, still rolling at the end. Clean, natural, full-bodied sound.
````

### 6.19 · Test 219

V1 · ElevenLabs · Без изменений

Sound Effects v3 · 30 с · Influence 55% · Loop off

````text
Real outdoor field recording of a single gigantic explosion high over snow-covered mountains, heard 120 km away in still, cold air. Starts instantly with a sharp, crisp thunderclap that breaks into a rapid series of further sharp bangs over a few seconds, then a long, deep pressure surge with a low, buffeting rush of air. Then an immense, very low rumble rolls on and on, still rolling at the end. Clean, natural, full-bodied sound.
````

### 6.20 · Tsar Bomba

V1 · ElevenLabs · Без изменений

Sound Effects v3 · 30 с · Influence 55% · Loop off

````text
Real outdoor field recording of a single gigantic explosion high over snow-covered mountains, heard 150 km away. Starts instantly with one immense, deep, heavy blow, a second heavy blow a moment later, then distant thuds rolling in. An enormous, slow pressure surge with a strong, low, buffeting rush of air goes on for many seconds, beneath the deepest, longest rumble, still rolling at the end. Clean, natural, full-bodied sound.
````

### 6.21 · rumble tail mega

V1 · ElevenLabs · Без изменений

Sound Effects v3 · 30 с · Influence 50% · Loop off

````text
Real outdoor field recording of a steady, endless, very deep rolling rumble, like thunder from a gigantic explosion more than 100 km away still rolling in long after the blast: continuous, dark and low, with slow surging waves and soft, faint distant rolls, even in level from start to end. Clean, natural, full-bodied sound.
````

### 6.22 · bunker rattle

V1 · ElevenLabs · Без изменений

Sound Effects v3 · 3 с · Influence 55% · Loop off

````text
Close-up recording inside a quiet concrete room: a large window of thick panes in a heavy steel frame and metal ceiling lamps suddenly buzz and rattle in their fittings for about a second, a short, dense, dry rattling chatter that dies away into a few last small rattles, then silence.
````

### 6.23 · rocket ignite

V1 · ElevenLabs · Без изменений

Sound Effects v3 · 6 с · Influence 45% · Loop off

````text
Real outdoor field recording of a large solid-fuel rocket igniting and lifting off from a launch pad 400 m away. Starts instantly with a hard, deep ignition thump, then within a second a fierce roar builds into a violent, crackling, tearing rumble full of sharp pops and snaps over a heavy, ground-shaking low end, holding steady and strong to the end. Clean, natural, full-bodied sound.
````

### 6.24 · rocket loop

V1 · ElevenLabs · Без изменений

Sound Effects v3 · 10 с · Influence 45% · Loop off

````text
Real outdoor field recording of the sustained roar of a large solid-fuel rocket in powered flight a few hundred metres away: a continuous, violent, crackling, ripping rumble with irregular sharp pops and snaps over a deep, heavy low end, even and unchanging in level and character from start to end. Clean, natural, full-bodied sound.
````

<a id="part-7"></a>

## 7. Звуковые слои V2

23 запроса к ElevenLabs Sound Effects v3. Из этих записей в V2 вошли 22. Звук лампы позднее синтезировали программно.

### 7.01 · bunker_thump

V2 · ElevenLabs · Без изменений

Sound Effects v3 · 2,5 с · Influence 45% · Loop off

````text
Massive low thump of a pressure wave hitting a thick concrete bunker, heard from inside, deep and short, no explosion crack
````

### 7.02 · bunker_door_ring

V2 · ElevenLabs · Без изменений

Sound Effects v3 · 4 с · Influence 45% · Loop off

````text
Heavy steel blast door struck hard from outside, long low metallic ring and shudder, inside a small concrete room
````

### 7.03 · door_groan_back

V2 · ElevenLabs · Без изменений

Sound Effects v3 · 3,5 с · Influence 45% · Loop off

````text
Heavy steel door slowly creaking and groaning under suction, deep metallic groan, small concrete room
````

### 7.04 · dust_trickle

V2 · ElevenLabs · Без изменений

Sound Effects v3 · 5 с · Influence 45% · Loop off

````text
Fine dust and small concrete grit trickling from a ceiling onto a concrete floor, close, quiet room
````

### 7.05 · debris_on_roof

V2 · ElevenLabs · Без изменений

Sound Effects v3 · 4 с · Influence 45% · Loop off

````text
Rocks and gravel raining onto a thick concrete roof, heard from inside the room below, dull thuds
````

### 7.06 · lamp_flicker

V2 · ElevenLabs · Без изменений

Sound Effects v3 · 4 с · Influence 45% · Loop off · В итоговой версии эффект лампы синтезирован программно.

````text
Incandescent bulb flickering on a hanging cable, filament buzz and relay clicks, small concrete room
````

### 7.07 · ground_rattle

V2 · ElevenLabs · Без изменений

Sound Effects v3 · 5 с · Influence 45% · Loop off

````text
Metal shelves, tools and glass jars rattling from a ground tremor in a concrete room, no impact
````

### 7.08 · seismic_far

V2 · ElevenLabs · Без изменений

Sound Effects v3 · 8 с · Influence 35% · Loop off

````text
Deep distant earth rumble rolling through rock, very low, slow rise and fade, no explosion
````

### 7.09 · concrete_creak

V2 · ElevenLabs · Без изменений

Sound Effects v3 · 4 с · Influence 45% · Loop off

````text
Thick concrete walls creaking and groaning under strain, small cracks ticking, inside a bunker
````

### 7.10 · reverse_wind

V2 · ElevenLabs · Без изменений

Sound Effects v3 · 5 с · Influence 45% · Loop off

````text
Strong gust of wind rushing back past a bunker entrance, low howl, sudden change of direction
````

### 7.11 · afterwind

V2 · ElevenLabs · Без изменений

Sound Effects v3 · 10 с · Influence 45% · Loop off

````text
Steady strong wind rushing across open desert, low roar, heard from inside a concrete shelter
````

### 7.12 · distant_fires

V2 · ElevenLabs · Без изменений

Sound Effects v3 · 10 с · Influence 45% · Loop off

````text
Many large fires burning far away across open land, low crackling roar, distant
````

### 7.13 · fuel_tank_rupture

V2 · ElevenLabs · Без изменений

Sound Effects v3 · 3 с · Influence 45% · Loop off

````text
Large steel fuel tank tearing open, metal rip, pressure hiss and liquid gush, outdoors at 200 meters
````

### 7.14 · wire_snap

V2 · ElevenLabs · Без изменений

Sound Effects v3 · 1,5 с · Influence 45% · Loop off

````text
Tensioned steel cable snapping, sharp twang and whip, outdoors
````

### 7.15 · powerline_snap

V2 · ElevenLabs · Без изменений

Sound Effects v3 · 2,5 с · Influence 45% · Loop off

````text
Overhead power line snapping, electric arc crackle and hum dying, outdoors at a distance
````

### 7.16 · glass_wave_far

V2 · ElevenLabs · Без изменений

Sound Effects v3 · 5 с · Influence 45% · Loop off

````text
Many windows shattering one after another across a distant town, glass cascade, outdoors
````

### 7.17 · wood_house_far

V2 · ElevenLabs · Без изменений

Sound Effects v3 · 5 с · Influence 45% · Loop off

````text
Wooden house torn apart by a violent wind, cracking beams and falling debris, heard from 500 meters
````

### 7.18 · masonry_far

V2 · ElevenLabs · Без изменений

Sound Effects v3 · 6 с · Influence 45% · Loop off

````text
Brick building collapsing, rumbling masonry and dust, heard from far away
````

### 7.19 · tree_snap

V2 · ElevenLabs · Без изменений

Sound Effects v3 · 2 с · Influence 45% · Loop off

````text
Tree trunk snapping in a violent gust, sharp wood crack and swish, outdoors
````

### 7.20 · tower_groan

V2 · ElevenLabs · Без изменений

Sound Effects v3 · 5 с · Influence 45% · Loop off

````text
Steel lattice tower bending and groaning under load, metal stress, outdoors
````

### 7.21 · vehicle_tumble

V2 · ElevenLabs · Без изменений

Sound Effects v3 · 4 с · Influence 45% · Loop off

````text
Car tumbled and crushed by a violent wind, metal scraping and breaking glass, at a distance
````

### 7.22 · heartbeat_inner

V2 · ElevenLabs · Без изменений

Sound Effects v3 · 6 с · Influence 55% · Loop off

````text
Slow human heartbeat heard from inside the body, deep muffled thumps, close
````

### 7.23 · breath_held

V2 · ElevenLabs · Без изменений

Sound Effects v3 · 5 с · Influence 45% · Loop off

````text
Sharp frightened inhale, breath held, then a slow shaky exhale, close, quiet concrete room
````
