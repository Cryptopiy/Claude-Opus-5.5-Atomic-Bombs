# Atomic Bombs 3.4 · Salt Light

## Launch

1. Download the [Windows x64 game](https://github.com/Cryptopiy/Claude-Opus-5.5-Atomic-Bombs/releases/download/v3.4.0/AtomicBombs-3.4-Windows-x64.zip). Extract the entire ZIP to a writable folder.
2. Run **`Play v3.bat`**. Keep both EXEs, `runtime` and `tools` in this folder. Python and psutil are included. Keep the launcher window open while playing.
3. Wait for the city to load. Press **L** for English, **F8** to walk the city or **F10** for Cinema.

Start with low volume. **F9** in the main menu opens comfort options. The scene includes sudden changes in light and sound. Disabling ringing selects the room mix. Monitoring volume does not normalise or scale the offline master.

## Walk into town

Choose **Explore on foot · F8** at the title, then an area or a number: 1 Gardens, 2 Market, 3 North depot, 4 Towers, 5 Weavers, 6 Quays, 7 Salt station. This is regular play, separate from the editing desk.

- Start in Gardens, walk along the pavement and through a passage into a courtyard. W/A/S/D move, Shift speeds up, hold the right mouse button and drag to look. You can see rooms beyond shop windows; buildings are not fully enterable.
- Enter starts the fictional scene at 12 s. Space pauses or continues time. Keep walking on pause. Left/right moves one frame, Shift+left/right one second. A collapsed lintel blocks the front entrance: back away and walk around, or, if already inside, leave through the yard. Lightly affected entrances remain open. Home restores the intact town without moving you.
- L switches day and night. R returns to the street start, Tab selects another area without resetting time. H hides or restores hints. Esc returns to the menu. U during live observation opens the same walk without local time control. The free camera remains separate in Cinema.

## Watch and edit

- Choose **Cinema / Salt Light** or press **F10** at the title. Space plays or pauses. Tab switches between The Last Lamp and Sky over the Roofs. The regular opening watch from V2 remains on the first menu item.
- T pauses at frame 960. Compare Post, Street, Roof, Aerial and Lamp without changing time. Buttons or F1…F9, 9 and 0 choose a view. J returns to your edit. H hides or restores the desk. Esc returns to the menu.
- Left/right: frame step. Brackets: neighbouring cut. Home/End: selected range. I/O: first and last included frame; Out on the desk is exclusive. Ctrl+Backspace clears the range. R loops. M cycles 1×, 0.5×, 0.25×, 0.1×. B marks time; N returns, Shift+N restores a selected view too.
- While paused, use right-drag to orbit, wheel for distance, Ctrl+wheel for field of view. F cycles focus across the station, cloud, fictional silhouette, lamp and a free point. Shift+F places a point in front of the camera. W/A/S/D, Q/E translate the point, Shift accelerates. The microphone is independent of the view.
- X inserts a cut. K stores a camera key. Set two keys at different times for an eased move. Shift+Left/Right swaps neighbouring camera assignments without rescheduling events. Delete removes a cut except the first one. Ctrl+Z undoes changes.
- Ctrl+S writes a new local edit. Ctrl+L opens the latest compatible version, Ctrl+Shift+L steps to an older one. Save before leaving Cinema.

## Render

Press J to review your edit, check speed and In/Out, then Ctrl+R or Record. The title shows progress; Esc cancels the take. It uses the running game, never a second renderer. This is offline 3840 × 2160 at 60 fps, not a real-time guarantee. Cost depends on framing, nearby geometry and available memory. A full normal-speed take needs up to 49 GB free for the conservative preflight check, actual PNG size varies.

Open **%APPDATA%\Godot\app_userdata\Atomic Bombs V3 Terrace\SaltLight\Terrace34\Renders**. Edits are in **Cuts** alongside it. Each take has a new folder. Import salt_000000.png onward as a 60 fps sequence, align sound.wav to the first image, and check result.json for success. A 24-second take at 1× contains 1440 PNGs, a 48 kHz stereo WAV with 1,152,000 sample frames, frames.csv and cuts.json. Slow motion changes playback pitch as well as time.

Optional: from PowerShell in this folder, run `& ".\Play v3.bat" --render-lamp ".\First take"` or `& ".\Play v3.bat" --render-roofs ".\Second take"` with a new destination. Each goes through the guarded launcher and records a full 24-second cut without playing sound through your speakers. Run one at a time.

For a clean, continuous residential tracking shot use `& ".\Play v3.bat" --render-street ".\My walk"` with a new folder. It records a 14-second, 1920 × 1080/60 uncut walk from before the scene to its aftermath. Look in the Renders subfolder for PNGs, a stereo WAV, frame list and result. If the watchdog reports memory pressure, retry when resources are available; do not bypass it.

Verify the main executable against SHA256.txt. PACKAGE.sha256 lists the other supplied files, excluding user captures and later logs.

## Continuous view in Gardens

From the title choose **F8 → V** or the Gardens travelling button. This is a 14-second uninterrupted walk on the ordinary map, not a cutscene loaded in its place. Space pauses, left/right steps; move with WASD or hold RMB to walk from this point. Home restores the intact street. After the last frame, V restarts. This preset is in the independent walk from the title, not a live observation already in progress.

To record this shot, quit and use **Record Gardens.bat**. It calls Play v3.bat. Leave 8 GB free. Each run creates **Recordings/Gardens_V34_…/Renders** with 1920 × 1080 / 60 PNGs, a WAV, frame table and result; this is a source sequence, not an MP4. Wait for the process to finish.

The startup indicator reports city and street readiness separately. If the map fails rather than simply taking a while, press Esc, check available resources and restart with Play v3.bat. Keep the log if the error recurs. Do not bypass the guard.
