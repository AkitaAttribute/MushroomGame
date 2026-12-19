# MushroomGame

Godot 4.7.1 Windows-first mushroom simulation, using **StorageGame's actual** humanoid retargeter, natural-gait, secondary-collision, step-up/camera code, directional animation donor, auto-updater and dual-platform build pipeline. No wardrobe customization UI is included.

## Controls

WASD to move, Space to jump, E to harvest mushrooms ahead or plant the selected mushroom on dirt/mud, left-click to consume a selected mushroom, R to rotate individual mushrooms within a same-kind stack, keys 1–9 or mouse wheel to select a hotbar slot, Tab to toggle a 5-row by 9-column inventory. In the inventory, click one stack then a destination slot to move, merge or swap it; the first row is the always-visible hotbar. A floating panel shows **the selected instance's** genetics, yield and growth values.

## Simulation

The test world initially generates 25 independent 12x12-cell chunks. `generate_chunk(coord)` is idempotent and accepts arbitrary new coordinates for a future infinite-world streamer. A tile has a 60% chance to be dirt, 20% mud, and 20% grass, rendered as batched low-poly geometry with low-poly grass tufts. Dirt and mud retain walking footprints; mud has larger/darker prints with rims. Each eligible dirt/mud tile has a 2% chance to spawn a cluster of 2–4 dirt or 4–6 mud mushrooms.

Copper mushrooms are orange with blue accents; iron mushrooms are silver with orange accents. Their individual natural genetics determine capacity (4 common; 5 at 5%, 6 at 1%), radius, growth rate and material yield. Planted mushrooms deliberately receive fixed baseline genes; no crossbreeding UI exists yet. Mushrooms have configurable stage counts (initially 3), 1–5 random growth ticks per stage at one tick/second, and stop growing when the neighboring count reaches their individual capacity. Eating mushrooms has a base 1/20 chance for copper and 1/50 for iron to produce a nugget, modified by the mushroom's yield gene.

## Build and updates

Run `python3 tools/fetch_assets.py` before opening the project (Node.js/npx is required for the original StorageGame directional-animation conversion). The Actions workflow runs Godot import, avatar/gameplay and updater smoke tests, and then exports Windows EXE and Android APK. Main-branch builds publish the versioned PCK updates and recovery installers. The Android UI remains a preview; all gameplay logic is Godot-platform-independent.
