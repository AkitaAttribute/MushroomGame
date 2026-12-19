from pathlib import Path
m=Path("scripts/main.gd").read_text()
w=Path("scripts/world.gd").read_text()
assert 'inventory[0].append({"id": -1, "kind": "harvest_tool"' in m
assert "func holding_harvest_tool()" in m
assert "if not holding_harvest_tool():" in m
assert 'str(item["kind"]) not in ["copper", "iron"]' in m
assert "Timer.new()" in w and "timeout.connect(on_growth_timeout)" in w
assert "func process_growth_batch()" in w and "GROWTH_BUDGET" in w
assert "color.darkened(0.22)" in w
assert "surface_materials[batch" not in w[w.index("func rebuild_deformed_tile"):], "footprint must not cover tile with base material"
print("ITERATION3_STRUCTURE_PASS")
