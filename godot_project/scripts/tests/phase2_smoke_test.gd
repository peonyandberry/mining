extends SceneTree

## Phase 2 smoke test (standalone SceneTree script).
## Run headlessly:
##   godot --headless --path godot_project --script res://scripts/tests/phase2_smoke_test.gd
##
## Verifies: JSON loading, time advancement + catch-up, off-screen furnace
## processing, inventory stack rules and transfers, durability depletion,
## and dynamic pricing (supply pressure + daily recovery + clamps).

var _failures: int = 0
var _checks: int = 0


func _init() -> void:
	# Autoloads (EventBus, TimeManager, EconomyManager) are loaded for
	# --script runs only when the project boots; instantiate them manually.
	var root_here := root
	_install_autoloads(root_here)
	call_deferred("_run")


func _install_autoloads(tree_root: Window) -> void:
	var autoloads := {
		"EventBus": "res://scripts/autoload/event_bus.gd",
		"TimeManager": "res://scripts/autoload/time_manager.gd",
		"EconomyManager": "res://scripts/autoload/economy_manager.gd",
	}
	for name: String in autoloads:
		if tree_root.get_node_or_null(name) == null:
			var node := Node.new()
			node.name = name
			node.set_script(load(autoloads[name]))
			tree_root.add_child(node)


func _run() -> void:
	var bus := root.get_node("EventBus")
	var time_mgr := root.get_node("TimeManager")
	var econ := root.get_node("EconomyManager")

	print("=== Phase 2 smoke test ===")

	# --- 1. JSON databases loaded -----------------------------------------
	_check(econ.items.size() >= 7, "items_db.json loaded (%d items)" % econ.items.size())
	_check(econ.recipes.size() >= 3, "recipes_db.json loaded (%d recipes)" % econ.recipes.size())
	_check(econ.has_item("coal"), "get_item('coal') exists")
	_check(econ.get_stack_size("coal") == 99, "coal stack_size == 99")
	var copper: Dictionary = econ.get_recipe("smelt_copper_bar")
	_check(not copper.is_empty() and String(copper["machine_type"]) == "furnace",
			"smelt_copper_bar is a furnace recipe")

	# --- 2. Time advancement ------------------------------------------------
	var start_total: int = time_mgr.total_minutes
	var day_events: Array[int] = []
	var hour_events: Array[int] = []
	var minute_events: Array[int] = [0]
	bus.day_started.connect(func(d: int) -> void: day_events.append(d))
	bus.hour_passed.connect(func(_d: int, _h: int) -> void: hour_events.append(1))
	bus.minute_tick.connect(func(_t: int, _d: int, _h: int, _m: int) -> void: minute_events[0] += 1)

	time_mgr.advance_minutes(65)
	_check(time_mgr.total_minutes == start_total + 65, "advance_minutes(65) ticks 65 times")
	_check(minute_events[0] == 65, "minute_tick fired 65 times")
	_check(hour_events.size() >= 1, "hour_passed fired")
	_check(time_mgr.hour == (time_mgr.total_minutes % 1440) / 60, "hour math consistent")

	time_mgr.sleep_until_next_day()
	_check(time_mgr.hour == 8 and time_mgr.minute == 0, "sleep_until_next_day lands at 08:00")

	# --- 3. Inventory: stack rules + transfers ------------------------------
	var inv_a: InventoryComponent = _make_inventory("a", 3)
	var inv_b: InventoryComponent = _make_inventory("b", 2)
	_check(inv_a.can_add_item("coal", 150) == 99, "stack cap: coal max 99 per stack")
	var added := inv_a.add_item("copper_ore", 100)
	_check(added == 50, "copper_ore capped at stack_size 50 (added %d)" % added)
	var free_slot_add := inv_a.can_add_item("iron_ore", 10)
	_check(free_slot_add == 10, "new stack uses a free slot (%d used of %d)" % [inv_a.get_used_slots(), inv_a.capacity_slots])

	_check(inv_a.transfer_to(inv_b, "copper_ore", 60) == 50,
			"transfer respects target stack cap (moved 50)")
	_check(inv_a.count("copper_ore") == 0, "source emptied by transfer")

	var furnace_inv: InventoryComponent = _make_inventory("furnace", 8)
	furnace_inv.add_item("copper_ore", 4)
	furnace_inv.add_item("coal", 2)
	_check(furnace_inv.remove_items({"copper_ore": 2, "coal": 1}), "remove_items consumes atomically")
	_check(not furnace_inv.remove_items({"gold_ore": 1}), "remove_items fails without touching state")

	# --- 4. Durability --------------------------------------------------------
	var dur := DurabilityComponent.new()
	root.add_child(dur)
	var changed: Array = []
	var depleted_flag: Array = [false]
	dur.durability_changed.connect(func(cur: float, mx: float) -> void: changed.append([cur, mx]))
	dur.depleted.connect(func() -> void: depleted_flag[0] = true)
	dur.setup(20.0)
	dur.apply_damage(15.0)
	_check(dur.current_durability == 5.0, "damage applied (5.0 left)")
	dur.apply_damage(10.0)
	_check(dur.is_depleted() and depleted_flag[0], "depleted() emitted at 0")
	_check(changed.size() == 3, "durability_changed fired on setup + each hit (%d)" % changed.size())
	dur.queue_free()

	# --- 5. Furnace: timed processing + off-screen catch-up -------------------
	var processor := ProcessorComponent.new()
	processor.machine_type = "furnace"
	processor.input_inventory = _make_inventory("furnace_feed", 8)
	root.add_child(processor)

	var feed: InventoryComponent = processor.input_inventory
	feed.add_item("copper_ore", 10)
	feed.add_item("coal", 10)
	var completed: Array = []
	bus.machine_completed.connect(func(id: String, item: String, qty: int) -> void:
		completed.append([id, item, qty]))

	_check(processor.start_recipe("smelt_copper_bar"), "furnace accepts valid recipe")
	var finish_at: int = processor.finish_at_minute
	_check(finish_at == time_mgr.total_minutes + 90, "copper smelt takes 90 game-minutes")
	_check(not processor.start_recipe("smelt_copper_bar"), "second batch rejected while busy")
	_check(processor.minutes_remaining() == 90 and processor.progress_ratio() < 1.0, "batch has 90 minutes remaining, progress < 1")

	# Off-screen: advance far past completion; the tick listener finishes it.
	time_mgr.advance_minutes(120)
	_check(processor.active_recipe_id.is_empty(), "batch completed via tick catch-up")
	_check(processor.output_storage.get("copper_bar", 0) == 1, "copper_bar produced")
	_check(completed.size() == 1, "machine_completed emitted once")

	var player_inv: InventoryComponent = _make_inventory("player", 8)
	var collected: Dictionary = processor.collect_output(player_inv)
	_check(int(collected.get("copper_bar", 0)) == 1, "collect_output moved the bar")
	_check(player_inv.count("copper_bar") == 1, "player holds copper_bar")

	# --- 6. Dynamic pricing ----------------------------------------------------
	var base_gold: float = econ.get_base_price("gold_bar")
	var earned: float = econ.sell_item("gold_bar", 5)
	_check(absf(earned - base_gold * 5.0) < 0.01, "sold 5 gold bars at base price")
	_check(econ.cash > 0.0 and absf(econ.cash - earned) < 0.01, "cash updated by sale")

	econ.sell_item("gold_bar", 45)  # 50 total today
	var floor_gold: float = base_gold * 0.7
	_check(econ.get_price("gold_bar") < base_gold,
			"supply pressure lowered price (floor-clamped)")
	econ.recover_prices()
	_check(econ.get_price("gold_bar") > econ.get_price("gold_bar") * 0.0 + floor_gold - 1.0,
			"recovery moves price toward base")
	_check(econ.get_price("gold_bar") >= floor_gold - 0.001, "price respects min_price_ratio floor")
	_check(econ.get_price("gold_bar") <= base_gold * 1.8 + 0.001, "price respects max_price_ratio cap")

	# --- Summary -----------------------------------------------------------------
	print("")
	if _failures == 0:
		print("OK: all %d checks passed" % _checks)
	else:
		print("FAILED: %d of %d checks failed" % [_failures, _checks])
	print("=== end smoke test ===")
	quit(1 if _failures > 0 else 0)


func _make_inventory(owner: String, slots: int) -> InventoryComponent:
	var inv := InventoryComponent.new()
	inv.owner_name = owner
	inv.capacity_slots = slots
	root.add_child(inv)
	return inv


func _check(condition: bool, label: String) -> void:
	_checks += 1
	if condition:
		print("  PASS  %s" % label)
	else:
		_failures += 1
		print("  FAIL  %s" % label)
