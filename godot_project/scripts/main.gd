extends Node2D

## Main playable world: Surface Base + Underground Mine floors 1-3.
## Routes hotspot interactions (bed, mine entrance, market terminal),
## owns zone switching (only the active zone is in the tree, so off-screen
## machines exercise the elapsed-time catch-up path), and daily resets.

const PLAYER_SCENE := preload("res://scenes/entities/player.tscn")
const MACHINE_SCENE := preload("res://scenes/entities/smelting_machine.tscn")
const HOTSPOT_SCENE := preload("res://scenes/entities/interaction_hotspot.tscn")
const MINE_ZONE_SCRIPT := preload("res://scripts/world/mine_zone.gd")
const HUD_SCENE := preload("res://scenes/ui/hud.tscn")
const MARKET_PANEL_SCENE := preload("res://scenes/ui/market_panel.tscn")
const MACHINE_PANEL_SCENE := preload("res://scenes/ui/machine_panel.tscn")

const MACHINE_DEFS := [
	{"id": "copper_furnace", "kind": "furnace", "position": Vector2(220, -60)},
	{"id": "iron_furnace", "kind": "furnace", "position": Vector2(320, -60)},
	{"id": "gold_smelter", "kind": "smelter", "position": Vector2(420, -60)},
]

var player: Player
var current_zone: String = "surface"  # "surface" | "mine_1" | "mine_2" | "mine_3"
var machines: Dictionary = {}  # machine_id -> SmeltingMachine
var mine_zones: Dictionary = {}  # "mine_1".. -> MineZone (built lazily)

# Surface node refs
var _surface: Node2D
var _bed: Area2D
var _market_terminal: Area2D
var _mine_entrance: Area2D
var _mine_root: Node2D
var _active_zone_node: Node2D


func _ready() -> void:
	add_to_group("main_world")
	_savemanager().set_world(self)
	_build_surface()
	_build_hud()
	_event_bus().day_started.connect(_on_day_started)
	_enter_zone("surface")


# --- Surface base construction -------------------------------------------------


func _build_surface() -> void:
	_surface = Node2D.new()
	_surface.name = "SurfaceBase"
	add_child(_surface)

	# Decorative ground.
	var ground := Polygon2D.new()
	ground.name = "Ground"
	ground.color = Color(0.24, 0.3, 0.2)
	ground.polygon = PackedVector2Array([-560, -320, 560, -320, 560, 320, -560, 320])
	_surface.add_child(ground)

	# Machines.
	for def: Dictionary in MACHINE_DEFS:
		var machine: SmeltingMachine = MACHINE_SCENE.instantiate()
		machine.position = def["position"]
		machine.machine_kind = def["kind"]
		machine.machine_id = def["id"]
		_surface.add_child(machine)
		machines[String(def["id"])] = machine

	# Bed.
	_bed = HOTSPOT_SCENE.instantiate()
	_bed.position = Vector2(-450, 120)
	_bed.action = "bed"
	_bed.prompt = "Sleep until next day"
	(_bed.get_node("Visual") as Polygon2D).color = Color(0.55, 0.35, 0.5)
	_surface.add_child(_bed)

	# Market terminal.
	_market_terminal = HOTSPOT_SCENE.instantiate()
	_market_terminal.position = Vector2(-300, -150)
	_market_terminal.action = "market"
	_market_terminal.prompt = "Open market"
	(_market_terminal.get_node("Visual") as Polygon2D).color = Color(0.2, 0.7, 0.45)
	_surface.add_child(_market_terminal)

	# Mine entrance.
	_mine_entrance = HOTSPOT_SCENE.instantiate()
	_mine_entrance.position = Vector2(0, -240)
	_mine_entrance.action = "enter_mine"
	_mine_entrance.prompt = "Enter the mine"
	(_mine_entrance.get_node("Visual") as Polygon2D).color = Color(0.35, 0.3, 0.3)
	_surface.add_child(_mine_entrance)

	# Player (with a follow camera so the world is always visible).
	player = PLAYER_SCENE.instantiate()
	player.position = Vector2(-100, 0)
	var cam := Camera2D.new()
	cam.name = "FollowCamera"
	cam.zoom = Vector2(2.0, 2.0)
	player.add_child(cam)
	cam.make_current()
	_surface.add_child(player)


func _build_hud() -> void:
	var hud: CanvasLayer = HUD_SCENE.instantiate()
	add_child(hud)
	var market: CanvasLayer = MARKET_PANEL_SCENE.instantiate()
	add_child(market)
	var machine_panel: CanvasLayer = MACHINE_PANEL_SCENE.instantiate()
	add_child(machine_panel)


# --- Zones -----------------------------------------------------------------------


func _enter_zone(zone: String) -> void:
	if _active_zone_node != null:
		_active_zone_node.remove_from_group("active_zone")
		_active_zone_node.visible = false
		# Keep machine/process nodes ticking: only visuals hide. We detach
		# the mine zone from processing by removing it from the tree only in
		# serialize-heavy paths; here we just hide, and rely on TimeManager
		# ticks firing globally while ProcessorComponent listens via EventBus.

	_active_zone_node = _zone_node(zone)
	_active_zone_node.visible = true
	current_zone = zone

	# Player placement: reparent player into the active zone at its spawn.
	var spawn := Vector2(0, 0)
	if zone != "surface":
		spawn = Vector2(0, 260)
		_mine_entrance.visible = false
	else:
		_mine_entrance.visible = true
	player.get_parent().remove_child(player)
	_active_zone_node.add_child(player)
	player.global_position = _active_zone_node.to_global(spawn) if _active_zone_node != _surface else spawn
	get_tree().call_group("hud", "set_zone", zone)


func _zone_node(zone: String) -> Node2D:
	match zone:
		"surface":
			return _surface
		"mine_1", "mine_2", "mine_3":
			return _get_or_build_mine_zone(int(zone.substr(5)))
	push_error("unknown zone '%s'" % zone)
	return _surface


func _get_or_build_mine_zone(floor_index: int) -> Node2D:
	var key := "mine_%d" % floor_index
	if mine_zones.has(key):
		return mine_zones[key]
	if _mine_root == null:
		_mine_root = Node2D.new()
		_mine_root.name = "MineRoot"
		add_child(_mine_root)
	var zone := Node2D.new()
	zone.name = key
	zone.set_script(MINE_ZONE_SCRIPT)
	_mine_root.add_child(zone)
	zone.floor_index = floor_index
	zone.rock_count = 12
	zone.visible = false
	# Add a "return to surface" hotspot.
	var exit_hotspot: Area2D = HOTSPOT_SCENE.instantiate()
	exit_hotspot.position = Vector2(0, 280)
	exit_hotspot.action = "surface"
	exit_hotspot.prompt = "Return to surface"
	(exit_hotspot.get_node("Visual") as Polygon2D).color = Color(0.8, 0.7, 0.4)
	zone.add_child(exit_hotspot)
	mine_zones[key] = zone
	return zone


# --- Hotspot routing --------------------------------------------------------------


func on_hotspot(action: String, player_node: Node) -> void:
	match action:
		"bed":
			player.restore_stamina_to_full()
			_timemanager().sleep_until_next_day()
			get_tree().call_group("hud", "show_toast", "Slept until 08:00 - stamina restored")
		"market":
			get_tree().call_group("market_panel", "open", player)
		"enter_mine":
			_enter_zone("mine_1")
		"surface":
			_enter_zone("surface")


# --- Daily reset --------------------------------------------------------------------


func _on_day_started(_day: int) -> void:
	for key: String in mine_zones:
		(mine_zones[key] as MineZone).reset_for_new_day()


# --- Save/load bridges (called by SaveManager) ----------------------------------------


func serialize_player() -> Dictionary:
	var data := player.serialize()
	data["zone"] = current_zone
	return data


func deserialize_player(data: Dictionary) -> void:
	player.deserialize(data)
	_enter_zone(String(data.get("zone", "surface")))


func serialize_machines() -> Array:
	var out: Array = []
	for machine_id: String in machines:
		out.append((machines[machine_id] as SmeltingMachine).serialize())
	return out


func deserialize_machines(list: Array) -> void:
	for entry: Dictionary in list:
		var machine_id := String(entry.get("machine_id", ""))
		if machines.has(machine_id):
			(machines[machine_id] as SmeltingMachine).deserialize(entry)


func serialize_mine() -> Dictionary:
	var floors: Dictionary = {}
	for key: String in mine_zones:
		floors[key] = (mine_zones[key] as MineZone).serialize()
	return {"floors": floors, "built": mine_zones.keys()}


func deserialize_mine(data: Dictionary) -> void:
	var floors: Dictionary = data.get("floors", {})
	for key: String in floors:
		var floor_index := int(key.substr(5))
		var zone := _get_or_build_mine_zone(floor_index)
		zone.deserialize(floors[key])


# --- Helpers ----------------------------------------------------------------------------


func _event_bus() -> Node:
	return get_node_or_null("/root/EventBus")

## Runtime-resolved autoload (identifiers are not compile-time visible in
## `--script` runs).
func _timemanager() -> Node:
	return get_node_or_null("/root/TimeManager")

## Runtime-resolved autoload (identifiers are not compile-time visible in
## `--script` runs).
func _savemanager() -> Node:
	return get_node_or_null("/root/SaveManager")
