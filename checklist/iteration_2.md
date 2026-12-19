# Iteration 2 — persistent acceptance checklist

All prior requirements in [../ACCEPTANCE_CHECKLIST.md](../ACCEPTANCE_CHECKLIST.md) remain in force. Never delete a checklist item unless another item explicitly supersedes it.

- [x] CL-01: Create a dedicated checklist folder; preserve prior requirements.
- [x] CL-02: Footprint deformation must never remove a terrain tile. Preserve underlying MultiMesh geometry; test before/after footprint.
- [x] CL-03: Escape toggles pause UI with Resume, Check for Updates, Quit; movement and interactions suspended.
- [x] CL-04: Manual update button calls the exact existing updater check_now() path.
- [x] CL-05: Center-screen crosshair, closest-in-ray mushroom selection and single highlighted target; use animation points toward aim.
- [x] CL-06: Crosshair-derived ground placement marker; E plants at marker rather than character feet.
- [x] CL-07: Mature non-generated mushrooms attempt random-tick spread when uncrowded, on dirt/mud only; offspring inherit complete genes; generated mushrooms never spread.

Completion requires successful Godot acceptance, runtime smoke, updater smoke, and Windows/Android exports on the final commit. Checked items mean implemented; release is gated by CI.
