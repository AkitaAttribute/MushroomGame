# MushroomGame acceptance checklist

**Release gate:** Every requirement below must have an automated assertion, and every assertion must pass in GitHub Actions on the exact release commit. A passing build alone is insufficient. Tests must fail closed: missing assets, missing methods, missing behavior, or skipped checks are failures. Do not mark a requirement complete based only on code inspection.

| ID | Requirement | Test / evidence | Implementation |
|---|---|---|---|
| SG-01 | StorageGame updater/bootstrap behavior, including safe patch activation and recovery | updater transaction smoke; exact donor comparison of shared updater files; Windows/Android update manifest and release checks | scripts/update_*.gd, scripts/update_bridge.gd, tools/updater_smoke.gd, .github/workflows/build.yml |
| SG-02 | StorageGame avatar and animation rig, walking, turning and hand-use; no wardrobe | imported asset and runtime animation smoke; exact donor comparison for shared rig files; runtime hand-use verification | scripts/main.gd, scripts/humanoid_retarget.gd, scripts/natural_gait.gd, scripts/secondary_collision.gd |
| WORLD-01 | Configurable finite test area and repeat-safe, extensible chunk generation | initial 25 chunks/3600 tiles, idempotence and extra-chunk test | scripts/world.gd |
| WORLD-02 | Low-poly dirt 60%, mud 20%, grass 20%, with walkable collision | statistical surface distribution, three mesh/material categories and physics tests | scripts/world.gd |
| WORLD-03 | Dirt and mud footprints; mud impressions deeper than dirt | footprint mesh/depth and terrain-deformation assertions | scripts/world.gd, scripts/main.gd |
| SPAWN-01 | Spawn chance 2% per eligible dirt/mud plot, never grass | deterministic seeded population test with statistical bounds | scripts/world.gd |
| SPAWN-02 | Dirt clusters 2–4; mud clusters 4–6; low-poly copper-orange/blue and iron-silver/orange | seeded spawn census, bounds and mesh/material checks | scripts/world.gd |
| GENE-01 | Independent per-mushroom crowd limits: 4 default, 5 at 5%, 6 at 1%; independent of cluster size | 10,000 seeded gene rolls, distribution bounds and independence check | scripts/world.gd |
| GENE-02 | Per-instance yield, growth speed, radius, limit, stage count and stage timing | schema, independent object identity and parameter override tests | scripts/world.gd |
| GROW-01 | Three stages by default; 1–5 random one-second ticks per stage; configurable stages and timing | seeded roll bounds, stage progression, custom stages and multiplier tests | scripts/world.gd |
| GROW-02 | Growth stops at crowd threshold inside configurable radius and resumes when cleared | deterministic crowding and unblocking tests | scripts/world.gd |
| INTERACT-01 | WASD, Space jump, E harvest/plant, left click consume, use-hand animation | input binding and runtime pickup/plant/consume tests | scripts/main.gd, scripts/world.gd |
| INVENTORY-01 | 9 visible hotbar slots, 5x9 total inventory, Tab toggle | runtime scene/UI/input assertions | scripts/main.gd |
| INVENTORY-02 | Same-kind mushrooms stack but retain individual IDs/genes; movable between slots | runtime stack/move/identity assertions | scripts/main.gd |
| INVENTORY-03 | Small floating selected-item stats UI shows instance genes | runtime label and per-instance selection assertions | scripts/main.gd |
| PLANT-01 | E plants only on dirt/mud, not grass; fixed planted genes, independent of donor mushroom | planting rejection, accepted surface and planted gene checks | scripts/world.gd, scripts/main.gd |
| YIELD-01 | Consume copper 1/20, iron 1/50; per-instance yield multiplier affects chance | deterministic probability/boundary tests (injectable RNG or pure chance helper) | scripts/main.gd |
| BUILD-01 | Godot import/runtime tests and Windows export | GitHub Actions successful jobs and nonempty artifacts | .github/workflows/build.yml |
| BUILD-02 | Android export with same gameplay logic; no Windows-only gameplay code | GitHub Actions successful Android APK, portability scan | .github/workflows/build.yml, scripts/*.gd |
| RELEASE-01 | Do not merge or publish until all checks pass | CI job fails on any acceptance failure; no skipped checks | .github/workflows/build.yml |

## Development protocol

1. Implement or repair **tests before gameplay changes**. Every changed gameplay section must reference one or more IDs above in its commit description and must be exercised by a corresponding automated assertion.
2. Run acceptance tests, updater smoke, original game smoke, Windows export and Android export. Inspect failures; fix implementation rather than weakening expectations.
3. Run the full suite again on the final commit SHA. Record pass/fail and the Actions run URL.
4. **Never claim completion while any check is missing, skipped, failing or unverified.** Do not merge checklist into main without a green release gate.
