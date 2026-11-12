# Audio - DEAD AIR: 03:17

The monster ("The Listener") is blind and hunts by sound, so the mix is built
around two ideas: **every noise the players make is audible and positional**,
and **silence is a level**. Ambience sits low, incidental sounds are sparse, and
the ambience bus is ducked as the creature approaches.

## Provenance and licence

All audio in `assets/sounds/` is **original, procedurally generated work**
produced by `tools/audio/generate_audio.py` (numpy synthesis: filtered noise,
modal resonators, formant synthesis, feedback-delay reverb). Nothing is sampled,
recorded, downloaded or derived from third-party material.
Licence: **project-owned** - covered by the project's own licence; no
attribution or third-party terms apply.

Regenerate everything (deterministic, about 35 s) from the project root:

    python tools/audio/generate_audio.py

See `tools/audio/README.md` for options and the venv setup. The generator
prints a peak/RMS table and fails on missing, silent or clipped files.

## Honest limitations

- **There is no voice acting and no TTS.** `voice_radio_1..8` are "radio voice
  beds": 2.4-5.8 s of speech-rhythm formant garble (syllables, pauses, falling
  intonation) band-passed and overdriven like a failing radio under static.
  They have a clearly voice-like cadence but are **deliberately
  unintelligible**; the game carries all meaning in subtitles. Bed length does
  not match subtitle length; `play_dialogue()` returns the bed's length so the
  caller can time the subtitle. Odd ids are lower voices (92-132 Hz), even ids
  higher (176-228 Hz).
- The same applies to `listener_vocal_*`, `whisper_*` and the voice at the end
  of `ending_broadcast`: synthetic and wordless by design.
- Everything is synthesized, so it sounds stylised/industrial rather than like
  field recordings. Nobody has auditioned these by ear in this pipeline: they
  were checked numerically (level, clipping, loop seams, spectral balance) and
  by loading them in Godot, not in a listening session. Expect to tune
  per-sound volumes in gameplay code.
- All files are mono. Stereo width comes only from 3D panning and the SFX bus
  reverb. Music is mono.
- `listener_presence_loop` lives at 33-41 Hz (with soft-clip harmonics up to
  about 120 Hz). It is felt on headphones/subwoofers and nearly inaudible on
  laptop speakers.
- No occlusion/raycast muffling. Distance muffling is only AudioStreamPlayer3D's
  attenuation low-pass.
- UI and local-player sounds go through the SFX bus, so they pick up its light
  room reverb (wet 0.11).

## Buses (`default_bus_layout.tres`)

| bus | sends to | effects |
|-----|----------|---------|
| Master | - | HardLimiter (ceiling -0.6 dB, release 0.15 s) |
| Music | Master | - |
| Ambience | Master | - (ducked by tension) |
| SFX | Master | Reverb (room 0.5, damping 0.62, wet 0.11, dry 1.0) |
| Dialogue | Master | - |

## AudioManager (`scripts/autoload/audio_manager.gd`, autoload `AudioManager`)

On a headless dedicated server `enabled` is false and every method returns
immediately: no streams are loaded and no player nodes exist. Streams are
loaded lazily from `res://assets/sounds/<id>.wav` and cached; a missing id
warns once and is ignored afterwards. `*_loop` ids get
`loop_mode = LOOP_FORWARD` with `loop_end` = frame count when loaded, so looping
does not depend on `.import` settings.

    play_3d(id, pos, volume_db = 0.0, pitch = 1.0, bus = &"SFX")
    play_ui(id, volume_db = 0.0)
    play_variant_3d(prefix, count, pos, volume_db = 0.0)   # prefix_1..count, random pitch, no immediate repeats
    footstep(surface, pos, loudness, is_local)             # concrete|metal|grate|gravel|rubber
    start_loop_3d(key, id, pos, volume_db = 0.0, max_distance = 40.0)
    move_loop(key, pos)
    set_loop_volume(key, volume_db, fade = 0.3)
    stop_loop(key, fade = 0.5)
    set_ambience(zone)            # exterior entrance admin research signal chamber menu none
    set_tension(t)                # 0..1
    set_radio_interference(t)     # 0..1
    play_music(id, fade = 2.0) / stop_music(fade = 2.0)
    play_dialogue(id, pos = null, volume_db = 0.0) -> float   # stream length in s, 0.0 if disabled/missing
    set_bus_volume(bus, linear) / get_bus_volume(bus) -> float
    stop_all()
    var enabled: bool
    var incidentals_enabled: bool = true

Behaviour notes:

- **Positional one-shots** use a pool of 24 `AudioStreamPlayer3D` (inverse-square,
  unit_size 4, max_distance 45, attenuation low-pass 3.2 kHz). When the pool is
  full the oldest voice is stolen. Non-positional one-shots use a pool of 8.
- **footstep**: `loudness` 0..1 maps to about -26..-3 dB; unknown surfaces fall
  back to concrete; the local player's steps are non-positional and 4 dB lower.
- **start_loop_3d** with an existing key and the same id just moves/re-levels
  it; with a different id it replaces the loop.
- **Ambience zones** crossfade over 2 s. Layers and levels (dB):
  exterior wind -8 + rain -11; entrance wind -20 + hum -18; admin hum -16 +
  vent -17; research vent -16 + deep -13 + static -30; signal hum -15 +
  static -23 + deep -14; chamber chamber -10 + deep -13 + static_tuned -25;
  menu wind -16 + deep -12; none = silence. Unknown zones warn and act as none.
- **Tension** is smoothed (about 1 s). It ducks the Ambience bus linearly in dB
  down to -14 dB at t = 1 (combined with the user's Ambience volume), and above
  0.5 fades in `listener_presence_loop` and `heartbeat_loop` non-positionally
  on the SFX bus (the heartbeat also speeds up to 1.3x).
- **Radio interference** is a non-positional `static_loop` on the SFX bus at
  `linear_to_db(t) - 6` dB.
- **Music**: one track at a time, crossfaded; calling `play_music` with the
  track already playing does nothing. Ids not ending in `_loop`
  (`ending_broadcast`, `ending_silence`) play once.
- **Dialogue**: non-positional lines use one dedicated player (a new line cuts
  the previous one); positional lines use the 3D pool on the Dialogue bus.
- **Incidentals**: while a zone other than none/menu is active, every 8-25 s
  one of drip (34%), creak (24%), distant_metal (20%), distant_steps (15%),
  whisper (7%) plays 10-25 m around `get_viewport().get_camera_3d()` on the
  Ambience bus (so tension ducks them too). Skipped when there is no camera,
  the tree is paused, or `incidentals_enabled` is false.
- `set_bus_volume` / `get_bus_volume` work from the moment the autoload is
  constructed, so an earlier autoload (Settings) can call them in its own
  `_ready()`. All other methods do nothing until AudioManager's `_ready()` ran.
- The node uses `PROCESS_MODE_ALWAYS`, so UI sounds and fades work while paused.

## Sound ids (103 files)

One-shots are 0.15-2.5 s; loops are seamless.

| group | ids |
|-------|-----|
| Footsteps | `footstep_{concrete,metal,grate,gravel,rubber}_1..4` |
| Doors / world | `door_metal_open`, `door_metal_close`, `door_locked`, `pickup`, `fuse_insert`, `switch_heavy`, `generator_start`, `generator_loop` (8 s), `elevator_loop` (8 s), `impact_metal_1..3`, `throw_whoosh`, `decoy_beep_loop` (6 s), `spark_1..2`, `dial_click`, `puzzle_ok`, `puzzle_fail`, `panel_arm`, `transmitter_loop` (8 s), `array_destroy` |
| The Listener | `listener_step_1..4`, `listener_breath_loop` (8 s), `listener_vocal_1..4`, `listener_alert`, `listener_hunt_loop` (6 s), `listener_attack`, `listener_presence_loop` (8 s) |
| Ambience loops | `amb_wind_loop` (12 s), `amb_rain_loop` (10 s), `amb_hum_loop` (8 s), `amb_vent_loop` (10 s), `amb_deep_loop` (12 s), `amb_chamber_loop` (12 s), `static_loop` (6 s), `static_tuned_loop` (8 s) |
| Ambience one-shots | `drip_1..4`, `creak_1..3`, `distant_metal_1..3`, `distant_steps_1..2`, `whisper_1..3` |
| Player / co-op | `downed_hit`, `heartbeat_loop` (6 s, 90 bpm), `revive_loop` (6 s), `revive_done`, `ping`, `death_sting`, `flashlight_click` |
| UI | `ui_click`, `ui_hover`, `ui_back`, `autosave_tick`, `countdown_tick`, `countdown_go` |
| Music | `music_menu_loop` (24 s), `music_tension_loop` (16 s), `ending_broadcast` (20 s one-shot), `ending_silence` (20 s one-shot) |
| Dialogue beds | `voice_radio_1..8` (2.4-5.8 s) |

Files are normalised per sound (most one-shots peak around -2.5 dBFS, loops
around -6 dBFS, quiet UI ticks lower), so relative loudness is set in code via
`volume_db`, not baked into the assets.
