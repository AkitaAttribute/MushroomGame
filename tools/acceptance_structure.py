#!/usr/bin/env python3
"""Fail-closed structural acceptance tests; run after Godot runtime tests."""
from pathlib import Path
import re
import sys
ROOT = Path(__file__).resolve().parents[1]
failures = []
def check(id, ok, detail):
    if not ok:
        failures.append(f"{id}: {detail}")
def read(p):
    path = ROOT / p
    check("RELEASE-01", path.is_file(), f"missing {p}")
    return path.read_text(encoding="utf-8") if path.is_file() else ""
main = read("scripts/main.gd")
world = read("scripts/world.gd")
workflow = read(".github/workflows/build.yml")
project = read("project.godot")
for action, key in [("move_up","KEY_W"),("move_down","KEY_S"),("move_left","KEY_A"),("move_right","KEY_D"),("jump","KEY_SPACE"),("use","KEY_E"),("inventory","KEY_TAB")]:
    check("INTERACT-01", f'["{action}", {key}]' in main, f"binding {action}")
check("INTERACT-01", "MOUSE_BUTTON_LEFT" in main, "left click")
check("INVENTORY-01", "range(45)" in main and "range(9)" in main, "45 slots/9 hotbar")
check("INVENTORY-01", "inventory_open" in main and "inventory_panel" in main, "Tab inventory panel")
check("INVENTORY-02", "held_stack" in main and '["id"]' in main, "stack identity")
check("INVENTORY-03", "stats_label" in main and "yield_multiplier" in main and "crowd_radius" in main, "individual stats")
check("YIELD-01", "1.0 / 20.0" in main and "1.0 / 50.0" in main and "yield_multiplier" in main, "base yield chances")
check("SG-02", "use_animation" in main and "retargeter" in main and "natural_gait" in main, "avatar movement and use")
check("SG-02", "wardrobe.gd" not in main, "no wardrobe")
check("WORLD-03", "func footprint" in world and "footprint(" in main, "footprint entrypoints")
check("WORLD-03", "height = 0.025 if mud else 0.012" in world, "mud deeper than dirt (visual proxy only)")
check("SPAWN-01", "CLUSTER_CHANCE := 0.02" in world and "for cell in eligible:" in world, "2% eligible plots")
check("SPAWN-02", "randi_range(4, 6)" in world and "randi_range(2, 4)" in world, "mud/dirt clump sizes")
check("GROW-01", "TICK_SECONDS := 1.0" in world and "STAGES := 3" in world, "default lifecycle")
check("BUILD-01", 'name: Export Windows executable' in workflow, "Windows export")
check("BUILD-02", 'name: Export Android debug APK' in workflow, "Android export")
check("SG-01", "updater_smoke.gd" in workflow and "manifest.json" in workflow, "update smoke and manifest")
check("RELEASE-01", "acceptance_core.gd" in workflow and "acceptance_structure.py" in workflow, "CI executes acceptance tests")
# These are intentionally mandatory until actual behavior can be demonstrated.
check("WORLD-03", "terrain_deformation" in world, "actual terrain depression, not a decal/proxy")
check("YIELD-01", "func nugget_chance(" in main, "pure injectable probability function for deterministic boundary tests")
check("SPAWN-02", "spawn_census" in world, "seeded per-surface spawn census exposing clump sizes")
if failures:
    print("ACCEPTANCE_STRUCTURE_FAILED")
    print("\n".join(failures))
    sys.exit(1)
print("ACCEPTANCE_STRUCTURE_PASS")
