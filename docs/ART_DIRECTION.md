# Art Direction - DEAD AIR: 03:17

Cold, dark, damp. Everything procedural (no assets). Light is scarce: a flashlight cone, a few tired fixtures, red alarm light once power is restored.

## Palette
- Shell: zone-tinted wall paint (entrance green-grey, admin teal, research blue, signal grey, chamber near-black blue), dark lower band, thin red stripe.
- Props: gunmetal `C_METAL`, near-black `C_DARK`, cardboard/wood browns, hazard amber (`C_AMBER`), alarm red (`C_RED`).
- Emissives only for small things: LEDs (green/blue/amber/red), monitor teal, exit sign green, mast beacon red.
- Yard: moonlight (0.5, 0.6, 0.85) at 0.42 energy, only enabled while the camera is outdoors; night-sky dome (assets/shaders/sky.gdshader); rain.

## Prop catalogue (scripts/world/facility_dressing.gd, all visual-only, MultiMesh batches)
- Corridors/all rooms: ceiling pipes, cable trays, ribs, hanging cables, conduit, vents, panels, signs, bulletin boards, stripes, pipe bundles, light-fixture housings at each facility light.
- Reception/office/security: counter, desks (monitor, papers, mug), cabinets, lockers, coat on hook, child's drawing pinned to wall.
- Storage/electrical/generator/relay: shelves, crates, barrels, cabinets, transformers, generator units, pillars.
- Lab/observation: foam wedge walls, benches, observation glass (transparent batch), consoles.
- Archive: tape-reel shelving. Server: racks with LEDs. Control: consoles with screens.
- Chamber (9 m): overhead catwalks with rails along walls, transmitter mast with beacon and cable run, sparse cool uplights (shadowless).
- Yard: gate with sign, guard booth with lit windows, boom barrier, fences, jersey barriers, barrels.
- Atmosphere: puddles, <=7 falling drips, <=6 rare spark sites, one camera-following dust system, one rain system (exterior cells only).

Placement rules: deterministic from cell coordinates; never in door cells or adjacent, never on OBJECTS / spawn / checkpoint / patrol / marker cells; no colliders.

## Ending screen
scripts/ui/ending_screen.gd: fade, six text cards per ending ("broadcast" ambiguous, "silence" bittersweet), music id `ending_<name>`, rolling credits, Return to menu button, auto leave.

## Performance (RTX 4050 laptop, 1080p windowed, Forward+)
Measured in a throwaway probe (chamber, lab, yard): 165 FPS (display-capped), prop geometry batched into ~20 MultiMeshes. The probe's draw-call counter was read outside the render frame and is not trustworthy; treat as unmeasured.
