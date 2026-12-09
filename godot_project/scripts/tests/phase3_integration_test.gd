extends SceneTree

## Phase 3 headless integration test (standalone SceneTree script).
## Run:
##   godot --headless --path godot_project --script res://scripts/tests/phase3_integration_test.gd
##
## Verifies the full loop:
##   mine ore -> time/stamina advance -> start furnace -> change zones and
##   advance time off-screen -> collect refined bars -> sell at dynamic
##   prices -> save -> mutate state -> load back exact state.

var _failures: int = 0
var _checks: int = 0


func _init() -> void:
	_install_autoloads(root)
	# Load the real playable world so all Phase-3 systems are exercised.
	var main_scene: PackedScene = load("res://scenes/main.tscn")
	var world: Node2D = main_scene.instantiate()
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
	var bus := root.get_node("EventBus")
	var time_mgr := root.get_node("TimeManager")
	var econ := root.get_node("EconomyManager")
	var save_mgr := root.get_node("SaveManager")

	print("=== Phase 3 integration test ===")

	# --- Setup: world built, player on surface --------------------------------
	await process_frame
	_check(world.player != null, "player exists in main world")
	_check(world.machines.has("copper_furnace"), "copper_furnace built")
	_check(world.machines.has("gold_smelter"), "gold_smelter built")
	var player: Player = world.player

	# --- 1. Mine an ore node -----------------------------------------------------
	var copper_node: OreNode = world._get_or_build_mine_zone(1).spawn_ore(Vector2(60, 40), "copper_ore")
	_check(not copper_node.harvested_flag, "ore node starts unharvested")
	var stamina_before: float = player.stamina
	var minutes_before: int = time_mgr.total_minutes
	var inv_before: int = player.inventory.count("copper_ore")

	copper_node._on_interacted(player)  # first swing
	_check(player.stamina < stamina_before, "mining consumed stamina")
	_check(time_mgr.total_minutes > minutes_before, "mining advanced game time")

	# Swing until depleted (tool power 2 vs hardness*10 HP).
	var guard := 0
	while not copper_node.harvested_flag and guard < 20:
		copper_node._on_interacted(player)
		guard += 1
	_check(copper_node.harvested_flag, "ore node depleted after repeated mining")
	_check(player.inventory.count("copper_ore") > inv_before, "ore units awarded to inventory")

	# --- 2. Start a furnace batch from player inventory -------------------------
	var furnace: SmeltingMachine = world.machines["copper_furnace"]
	# Player mined 1-2 copper ore; give enough coal + ore for one batch.
	player.inventory.add_item("copper_ore", 3)
	player.inventory.add_item("coal", 2)
	var machine_panel := root.get_node("Main").get_node("MachinePanel") if root.get_node_or_null("Main") != null else null
	# Direct open (panel needs refs).
	var panel: CanvasLayer = _find_machine_panel(root)
	if panel != null:
		panel.open_for(furnace, player)
	_check(panel != null and panel.visible, "machine panel opens for furnace")

	var player_copper := player.inventory.count("copper_ore")
	var player_coal := player.inventory.count("coal")
	_check(player_copper >= 2 and player_coal >= 1, "player holds inputs for smelt_copper_bar")

	var panel2: CanvasLayer = panel
	panel2.recipe_list.select(0)  # pick smelt_copper_bar (first furnace recipe)
	panel2._on_start()
	_check(not furnace.processor.is_idle(), "furnace batch started from panel")
	_check(furnace.processor.active_recipe_id == "smelt_copper_bar", "correct recipe active")
	var finish_at: int = furnace.processor.finish_at_minute
	_check(furnace.machine_inventory.count("copper_ore") == 0, "inputs moved into machine")

	# --- 3. Zone transition + off-screen time advance ---------------------------
	world._enter_zone("mine_2")
	_check(world.current_zone == "mine_2", "entered mine floor 2")
	_check(world._get_or_build_mine_zone(2).get_child_count() > 0, "floor 2 generated ore nodes")

	time_mgr.advance_minutes(200)  # far past finish_at (90 min process)
	_check(time_mgr.total_minutes >= finish_at, "clock passed batch finish tick")
	_check(furnace.processor.is_idle(), "batch completed off-screen via catch-up")
	_check(int(furnace.processor.output_storage.get("copper_bar", 0)) == 1, "copper bar waiting in output")

	# --- 4. Collect refined bars ---------------------------------------------------
	world._enter_zone("surface")
	_check(world.current_zone == "surface", "returned to surface")
	var collected: Dictionary = furnace.processor.collect_output(player.inventory)
	_check(int(collected.get("copper_bar", 0)) == 1, "collected 1 copper bar")
	_check(player.inventory.count("copper_bar") == 1, "bar in player inventory")

	# --- 5. Sell at dynamic market prices --------------------------------------------
	var gold_base: float = econ.get_base_price("gold_bar")
	econ.prices["gold_bar"] = gold_base  # ensure known state
	player.inventory.add_item("gold_bar", 2)
	var cash_before: float = econ.cash
	var market_panel: CanvasLayer = _find_market_panel(root)
	if market_panel != null:
		market_panel.open(player)
		market_panel.item_list.select(0)
		market_panel._selected_id = "gold_bar"
		market_panel._sell(2)
	_check(absf(econ.cash - (cash_before + 2.0 * gold_base)) < 0.02, "sold 2 gold bars at live price")
	_check(player.inventory.count("gold_bar") == 0, "gold bars left inventory")

	# --- 6. Save -> mutate -> load exact state ----------------------------------------
	var ok_save: bool = save_mgr.save_game()
	_check(ok_save, "save_game wrote user://savegame.json")

	var time_at_save: int = time_mgr.total_minutes
	var cash_at_save: float = econ.cash
	var price_at_save: float = econ.get_price("gold_bar")
	var inv_at_save: Dictionary = player.inventory.items.duplicate(true)
	var pos_at_save: Vector2 = player.global_position

	# Mutate everything to prove load restores.
	time_mgr.advance_minutes(500)
	econ.add_cash(9999.0)
	econ.prices["gold_bar"] = 1.23
	player.inventory.add_item("iron_ore", 5)
	player.inventory.remove_item("copper_bar", 1)
	player.global_position = Vector2(1234, 567)

	var ok_load: bool = save_mgr.load_game()
	_check(ok_load, "load_game restored from file")
	_check(time_mgr.total_minutes == time_at_save, "clock restored exactly")
	_check(absf(econ.cash - cash_at_save) < 0.001, "cash restored exactly")
	_check(absf(econ.get_price("gold_bar") - price_at_save) < 0.001, "prices restored exactly")
	var saved_norm := _normalize(inv_at_save)
	var loaded_norm := _normalize(player.inventory.items)
	_check(saved_norm == loaded_norm, "inventory restored exactly")
	_check(player.global_position.distance_to(pos_at_save) < 0.01, "player position restored")

	# --- Summary --------------------------------------------------------------------
	print("")
	if _failures == 0:
		print("OK: all %d checks passed" % _checks)
	else:
		print("FAILED: %d of %d checks failed" % [_failures, _checks])
	print("=== end integration test ===")
	quit(1 if _failures > 0 else 0)


func _normalize(d: Dictionary) -> Dictionary:
	var out := {}
	for k: String in d:
		out[k] = int(d[k])
	return out


func _find_machine_panel(tree_root: Node) -> CanvasLayer:
	return _find_in_group(tree_root, "machine_panel")


func _find_market_panel(tree_root: Node) -> CanvasLayer:
	return _find_in_group(tree_root, "market_panel")


func _find_in_group(node: Node, group: String) -> CanvasLayer:
	if node.is_in_group(group) and node is CanvasLayer:
		return node
	for child in node.get_children():
		var found := _find_in_group(child, group)
		if found != null:
			return found
	return null


func _check(condition: bool, label: String) -> void:
	_checks += 1
	if condition:
		print("  PASS  %s" % label)
	else:
		_failures += 1
		print("  FAIL  %s" % label)
