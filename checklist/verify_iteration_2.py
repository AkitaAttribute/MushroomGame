#!/usr/bin/env python3
from pathlib import Path
m=Path("scripts/main.gd").read_text()
w=Path("scripts/world.gd").read_text()
assert Path("checklist/iteration_2.md").is_file()
for token in ["KEY_ESCAPE","toggle_pause()","Resume","Check for Updates","Quit","update_node.check_now()","crosshair_target(","material_overlay","cell_at_crosshair(","placement_marker","aim_ray()","use_animation = 0.35"]:
    assert token in m, token
for token in ["func spread_tick(","func valid_spread_location(","generated","next_spread_ticks","genes.duplicate(true)","func footprint(","terrain_deformation"]:
    assert token in w, token
print("ITERATION2_STRUCTURE_PASS")
