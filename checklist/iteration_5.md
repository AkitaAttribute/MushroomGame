# Iteration 5 — performance diagnostics, event-driven simulation, pause, merge

All previous checklists and tests remain mandatory.

- [x] CL5-01: Maintain bounded, copyable, timestamped diagnostic logs with per-second counters for active animations, tick scheduling, queue size, scans, candidate checks, spawns, harvests, and slow frames; avoid per-mushroom per-frame logging overhead.
- [x] CL5-02: Replace periodic full-population growth scans with individually scheduled eligible mushroom events and bounded processing. Dormant and animating mushrooms do not reschedule until woken/completed. Harvest wakes only nearby mushrooms, whose eligibility is revalidated at next event. Preserve deterministic acceptance helper.
- [x] CL5-03: Pause menu contains "Copy Logs" button that copies diagnostics to clipboard and shows a visible success indication; logs should be usable to diagnose lag.
- [x] CL5-04: Pause stops all simulation, including world timers, growth animations and physics; pause UI and copy action remain functional; resume restores simulation.
- [x] CL5-05: All previous CI checks and new tests pass on exact final SHA; create PR to main and merge after successful verification.

Tests: `checklist/iteration_5.gd` plus all prior suites, runtime smoke and platform exports. Verify failing acceptance tests before implementation.
