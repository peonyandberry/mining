extends SceneTree

## Phase 4 (in-repo numbering: Phase 6) tool upgrade integration test.
## Run:
##   godot --headless --path godot_project --script res://scripts/tests/phase4_upgrade_test.gd
##
## Verifies:
##   - tool_tiers_db.json loads and forms the rusty->copper->iron->gold chain
##   - EconomyManager tier helpers (get/next/can_upgrade/purchase)
##   - upgrading reduces effective stamina cost (stamina_discount)
##   - higher tiers deal more mining damage (faster rock depletion)
##   - SaveManager persists tool_tier_id + tool_power across save/load

var _failures: int = 0
var _checks: int = 0


func _init() -> void:
	_install_autoloads(root)
	var scene: PackedScene = load("res://scenes/main.tscn")
	var world: Node2D = scene.instantiate()
	root.add_child(world)
	call_deferred("_run", world)


func _install_autoloads(tree_root: Window) -> void:
	var autoloads := {
		"EventBus": "res://scripts/autoload/event_bus.gd",
		"TimeManager": "res://scripts/autoload/time_manager.gd",
		"EconomyManager": "res://scripts/autoload/economy_manager.gd",
		"SaveManager": "res://scripts/autoload/save_manager.gd",
	}
	for name: String in autoloads:
		if tree_root.get_node_or_null(name) == null:
			var node := Node.new()
			node.name = name
			node.set_script(load(autoloads[name]))
			tree_root.add_child(node)


func _run(world: Node2D) -> void:
	var econ := root.get_node("EconomyManager")
	var save_mgr := root.get_node("SaveManager")

	print("=== Phase 4 (tool upgrade) integration test ===")
	await process_frame

	# --- 1. Tier DB loaded -------------------------------------------------
	_check(econ.tool_tiers.size() == 4, "tool_tiers_db.json loaded (4 tiers)")
	var chain: Array[String] = econ.get_tool_tier_chain()
	_check(chain == ["rusty_pickaxe", "copper_pickaxe", "iron_pickaxe", "gold_pickaxe"],
			"tier chain order rusty->copper->iron->gold")
	var rusty: Dictionary = econ.get_tool_tier("rusty_pickaxe")
	_check(absf(float(rusty["mining_power"]) - 2.0) < 0.001, "rusty mining_power 2.0")
	var copper: Dictionary = econ.get_next_tool_tier("rusty_pickaxe")
	_check(String(copper.get("id", "")) == "copper_pickaxe", "next tier after rusty is copper")

	# --- 2. Player starts at rusty; stamina cost undiscounted ----------------
	var player: Player = world.player
	player.stamina = 100.0
	player.max_stamina = 100.0
	_check(player.tool_tier_id == "rusty_pickaxe", "player starts with rusty_pickaxe")
	_check(absf(player.effective_stamina_cost(3.0) - 3.0) < 0.001,
			"rusty has no stamina discount")

	# --- 3. Upgrade refused without resources --------------------------------
	econ.cash = 0.0
	var refused: String = player.purchase_tool_upgrade()
	_check(refused.is_empty(), "upgrade refused with no cash/materials")
	_check(player.tool_tier_id == "rusty_pickaxe", "tier unchanged after refusal")

	# --- 4. Fund copper upgrade; reduced stamina + more damage ----------------
	econ.cash = 500.0
	player.inventory.add_item("copper_bar", 3)
	var can_upgrade: bool = econ.can_upgrade_tool(player.tool_tier_id, econ.cash, player.inventory)
	_check(can_upgrade, "can_upgrade_tool true with 500c + 3 copper bars")
	var stamina_before_hit: float = player.stamina

	var ore: OreNode = world._get_or_build_mine_zone(1).spawn_ore(Vector2(90, 30), "copper_ore")
	var hp_before: float = ore.durability.current_durability
	ore._on_interacted(player)  # one rusty swing
	var rusty_damage := hp_before - ore.durability.current_durability
	var rusty_cost := stamina_before_hit - player.stamina
	_check(rusty_damage > 0.0, "rusty swing deals damage")
	player.stamina = 100.0

	var upgraded: String = player.purchase_tool_upgrade()
	_check(upgraded == "copper_pickaxe", "upgraded to copper_pickaxe")
	_check(absf(player.tool_power - 3.5) < 0.001, "tool_power synced to 3.5")
	_check(econ.cash < 500.0, "upgrade cost deducted from cash")
	_check(player.inventory.count("copper_bar") == 0, "materials consumed")

	_check(absf(player.effective_stamina_cost(3.0) - 2.7) < 0.001,
			"copper discount 10%%: 3.0 -> 2.7 stamina")
	var cost_before_copper_swing: float = player.stamina
	ore._on_interacted(player)
	var copper_cost := cost_before_copper_swing - player.stamina
	_check(copper_cost < rusty_cost, "copper swing costs less stamina than rusty")

	var copper_damage := hp_before - ore.durability.current_durability - rusty_damage
	_check(copper_damage > rusty_damage, "copper swing deals more damage than rusty")

	# --- 5. Persistence across save/load ---------------------------------------
	var tier_at_save: String = player.tool_tier_id
	var power_at_save: float = player.tool_power
	var ok_save: bool = save_mgr.save_game()
	_check(ok_save, "save_game wrote state")

	# Mutate to prove restoration.
	player.tool_tier_id = "rusty_pickaxe"
	player.tool_power = 2.0
	var ok_load: bool = save_mgr.load_game()
	_check(ok_load, "load_game restored state")
	_check(player.tool_tier_id == tier_at_save, "tool_tier_id persisted (copper_pickaxe)")
	_check(absf(player.tool_power - power_at_save) < 0.001, "tool_power persisted (3.5)")

	# --- Summary -----------------------------------------------------------------
	print("")
	if _failures == 0:
		print("OK: all %d checks passed" % _checks)
	else:
		print("FAILED: %d of %d checks failed" % [_failures, _checks])
	print("=== end upgrade test ===")
	quit(1 if _failures > 0 else 0)


func _check(condition: bool, label: String) -> void:
	_checks += 1
	if condition:
		print("  PASS  %s" % label)
	else:
		_failures += 1
		print("  FAIL  %s" % label)
