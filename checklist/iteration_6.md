# Iteration 6 — crowding regression fix

- [x] CL6-01: Keep the existing 0.30–0.72 m spread range unchanged. Restore 0.48 m minimum mushroom separation to prevent nearly overlapping offspring. Test actual distance constraint.
- [x] CL6-02: During the five-second transition, crowding must continue to block progress and stage completion. Growth resumes only after nearby space becomes available, without rolling additional growth ticks. Test blocked transition and harvest recovery.
- [x] CL6-03: Run all existing acceptance suites and exports successfully on the final SHA.

Acceptance tests are appended to `checklist/iteration_4.gd` and remain mandatory.
