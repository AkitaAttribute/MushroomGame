# Iteration 4 — tighter spreading, smooth growth, dormant colonies

Preserve every previous checklist requirement except where explicitly superseded here.

- [ ] CL4-01: Spread candidates are 0.30–0.72 m from parent, never the previous 0.65–1.45 m. Minimum separation is 0.28 m. Candidate must satisfy parent and neighboring mushroom crowd limits and surface validity. Regression: no grass spreading, generated mushrooms never spread, offspring inherit genes.
- [ ] CL4-02: Successful stage growth starts a five-second continuous visual scale transition. Stage does not finalize until transition finishes; no new growth tick can accumulate while transitioning. Supports arbitrary stage counts and existing crowding headroom rules.
- [ ] CL4-03: Mature mushroom with no valid nearby spread positions becomes dormant and is excluded from subsequent spread work until relevant nearby mushroom removal. Harvest wakes affected dormant mushrooms, but the next scheduled tick revalidates adult crowding and positions before spreading.
- [ ] CL4-04: Event-driven bounded growth queue retained. Avoid scanning all mushrooms per spread attempt: spatially index neighbors and dormant adults; ensure removal invalidates the index. Verify no regression in previous checklist tests, updater smoke, Windows and Android exports.

Test mapping: `checklist/iteration_4.gd` exercises CL4-01/02/03/04. `scripts/world.gd` implements all four. The previous `GROW-01` test's immediate stage-completion assumption is superseded by CL4-02 and must test five-second completion instead.

Tests must fail on the old implementation before changing gameplay code. CI success on final commit is required.
