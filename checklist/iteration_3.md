# Iteration 3 — persistent acceptance checklist

All items in [iteration_2.md](iteration_2.md) and [../ACCEPTANCE_CHECKLIST.md](../ACCEPTANCE_CHECKLIST.md) remain mandatory.

- [x] CL3-01: Footprints must never recolor entire tiles. Preserve original MultiMesh material and transform; footprint color/depth is localized to small stamped geometry.
- [x] CL3-02: Replace blocking global growth loop with Timer.timeout event scheduling and a bounded number of mushroom updates per frame. Preserve deterministic growth_tick() for tests.
- [x] CL3-03: First hotbar slot starts with harvest_tool; E harvesting requires that tool selected. E planting requires a mushroom selected. Tool cannot merge into mushroom stacks.

Acceptance: new tests plus all prior tests, updater smoke, Windows and Android exports must pass on the final SHA.
