# Item and interactable visuals

All models are procedural (`scripts/world/props/item_models.gd`, class `ItemModels`): primitives plus lathe (ArrayMesh) surfaces, cached meshes and materials, built on clients only (`Interactable.add_model` returns an empty node on the headless server). No collider, prompt, hold time or node position was changed. Items are drawn up to 1.5x real size so they read at 1-3 m.

In-game shots are 1280x720 real client captures taken at roughly 1.5-2 m (the camera sits further back than the requested stand-off). Turntable sheets: `tests/logs/items_sheet_1..5.png` (1 pickups on stands, 2 close-ups, 3 terminal / fuse panel / generator / locker, 4 switch / sync / dial / frequency lever / decision consoles, 5 transmitter); highlight overlay: `tests/logs/items_highlight.png`.

| Object | Model | Screenshot | Verdict |
|---|---|---|---|
| Stand under pickups | small steel table: top, drawer front, legs, lower shelf | all item_*.png | recognisable |
| Loose bolts / scrap (distraction) | pile of 3 hex bolts with ridged threads, 2 hex nuts, bent washer | item_bolts.png | recognisable; small at 2 m |
| Thrown bolt | single bolt (tumbles) | sheet_1/2 only (needs a live throw) | recognisable in sheet, not seen in flight |
| Fuse | ceramic cartridge, brass caps, red band | item_fuse.png | recognisable |
| Access card | yellow card, magstripe, scratched photo, clip + strap | item_card.png | recognisable but tiny in game |
| Research key | brass key, ring bow, teeth, paper tag | item_research_key.png | recognisable |
| Transmitter key | red-capped barrel, T-handle, yellow collar, two-stage pin | item_tx_key.png | distinctive; reads as a handled tool more than a key |
| Master recording | reel on cradle, 3 spokes, brown tape, label 0317 | item_reel.png | recognisable |
| Medkit | white case, red crosses, latches, handle | item_medkit.png | recognisable |
| Decoy | olive box, grille, knobs, LED, antenna | item_decoy.png | recognisable |
| Document | manila folder, fanned sheets, text lines, red stamp | item_doc.png | recognisable |
| Tape | cassette recorder + loose cassette | item_tape.png | recognisable |
| Terminal | CRT, green text screen, keyboard, drawer desk | item_terminal.png | recognisable |
| Fuse panel | open breaker box, two fuse bays (fuses show per state.fuses), breakers, conduit | item_fusepanel.png | recognisable; empty bays read as plain pale slabs |
| Generator | skid, red tank, muffler, gauges, lever | item_generator.png | recognisable (lever not visible in the shot, shown in sheet) |
| Locker | tall door, vents, handle, lock | item_locker.png | recognisable |
| Switch / sync panel / dial / frequency lever / decision consoles | lever or sliding bar, lamp, scale and knob with digits 0-9 | item_sync.png, item_dial.png, item_decision.png | recognisable; dial pointer matches digit |
| Transmitter | plinth, machine body, core cage, mast, 3 spinning emitter rings | item_transmitter.png | recognisable |

Highlight: `Interactable.set_highlight(on)` applies a faint fresnel additive `material_overlay`, called from `local_player._update_focus()`. It is deliberately subtle; verified only on the sheet (the screenshot mode disables the focus ray).

Weak points: items are small against the stand at 2 m; the plain `switch` model was only checked on the sheet; thrown bolt and decoy-in-world were not seen live.
