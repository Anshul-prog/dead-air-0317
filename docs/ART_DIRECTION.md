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

## The Listener

Silhouette first: ~2.5 m, thin to the point of wrong. Narrow shoulders (one lower), a four-segment
spine with a permanent slight S-curve, a three-segment neck, arms that hang below the knee (one 7 %
longer), four-finger hands with three-segment fingers, and a long egg skull held tilted. There are
no eyes - only two smooth, shallow mounds of skin - and the face is a lipless vertical slit that opens
with its state. The listening is on the outside: deep flared ear funnels with black pits. Ribs, collarbones and
the vertebra ridge are modelled, never gore.

Skin (`assets/shaders/listener_skin.gdshader`): desaturated grey, damp rather than glossy, two noise
lookups for mottling / veins / damaged patches, a faint warm back-scatter in the thin parts
(fingers, ears) and a cold fresnel rim plus a very small self-light, so it reads at the edge of
the torch and against emergency red without ever glowing. A faint cold omni (0.18 energy, 3.5 m) rides on it.

Motion is all procedural (`listener_visual.gd`, feet solved by two-bone IK so steps match travel
speed): patrol is a slow, off-beat, dragging gait; listen is a sudden freeze, head whip, ear-first tilt,
splayed fingers and tremor; investigate is low and craned; search stops and starts with sharp head turns, spine
twists, an occasional full-body snap turn and one hand scraping a wall; hunt is a low lope with arms
reaching and jaw open; attack is a lunge with snapping jaws. Twitches (shoulder, neck, finger) fire at
irregular intervals in every state and are voiced with `listener_joint_*`; wall touches use
`listener_scrape_*`; `listener_search_loop` plays during LISTEN and SEARCH.
