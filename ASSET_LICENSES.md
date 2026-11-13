# Asset and Dependency Licenses

## Game assets

| Asset | Source | License |
|---|---|---|
| All sound effects, ambience, music, voice beds (`assets/sounds/*.wav`) | Synthesized by `tools/audio/generate_audio.py` (written for this project) | Original work, project-owned |
| All 3D geometry, materials, textures, shaders | Generated procedurally in GDScript / Godot shaders in this repository | Original work, project-owned |
| Story text, documents, dialogue | Written for this project | Original work, project-owned |
| Fonts | Godot engine default font (Open Sans, bundled with the engine) | SIL Open Font License 1.1 |

No third-party models, textures, sounds or music are used. No paid or copyrighted game
assets are used.

## Engine and tools (not redistributed in the repository)

| Component | License |
|---|---|
| Godot Engine 4.7.2 + export templates (downloaded to `tools/`, git-ignored) | MIT (plus third-party notices shipped with the engine; exported builds must include Godot's license text — see the Credits screen) |

## Backend dependencies (`backend/requirements.txt`)

| Package | License |
|---|---|
| FastAPI | MIT |
| Starlette | BSD-3-Clause |
| Pydantic | MIT |
| Uvicorn | BSD-3-Clause |
| SQLAlchemy | MIT |
| psycopg2-binary (PostgreSQL driver, production only) | LGPL-3.0 with exceptions |
| pytest, httpx (tests only) | MIT / BSD-3-Clause |

## Audio generator

| Package | License |
|---|---|
| NumPy | BSD-3-Clause |
