extends Node2D

signal score_changed(new_score: int, delta_points: int)
signal time_changed(time_left: float)
signal level_finished(final_score: int)
signal floor_trash_spawned(trash_node: Node2D)
signal floor_trash_cleaned(trash_node: Node2D)
signal gaseada_started
signal gaseada_ended
signal petro_event_started
signal petro_arrived

@export var customer_scene: PackedScene
@export var spawn_point: Marker2D
@export var counter_pickup_point: Marker2D
@export var pickup_item_scene: PackedScene
@export var near_customer_click_radius: float = 52.0
@export var force_drink_on_spawn: bool = false
@export_file("*.tscn") var next_level_scene_path: String = "res://SCENES/Level2.tscn"

@export_group("Customer Auto Spawn")
@export var auto_spawn_customers: bool = true
@export var spawn_first_customer_immediately: bool = true
@export var min_customer_spawn_interval: float = 5.5
@export var max_customer_spawn_interval: float = 8.5
@export var min_spawn_separation_px: float = 76.0
@export var unattended_customer_lifetime: float = 12.0

@export_group("Level Timer")
@export var level_duration_seconds: float = 90.0
@export var timer_label: Label
@export var timer_prefix: String = "Tiempo: "

@export_group("Score HUD")
@export var score_label: Label
@export var score_prefix: String = "Puntos: "
@export var allow_negative_score: bool = false

@export_group("Event: Limpiar Piso")
@export var navigation_region: NavigationRegion2D
@export var trash_scene: PackedScene
@export var trash_texture: Texture2D
@export var trash_scale: float = 0.25
@export var trash_click_radius: float = 66.0
@export var min_trash_spawn_interval: float = 16.0
@export var max_trash_spawn_interval: float = 24.0
@export var max_active_trash_piles: int = 2
@export var trash_penalty_interval: float = 3.0
@export var trash_penalty_points: int = 1
@export var owl_clean_duration: float = 1.6

@export_group("Event: La Gaseada")
@export var enable_gaseada_event: bool = true
@export var gaseada_first_delay: float = 22.0
@export var gaseada_interval: float = 34.0
@export var gaseada_duration: float = 18.0
@export var gaseada_patience_multiplier: float = 1.2
@export var mask_station_node: Node2D
@export var mask_station_default_pos: Vector2 = Vector2(1420.0, 560.0)
@export var mask_station_extra_right_px: float = 380.0
@export var move_assigned_mask_station_right: bool = true
@export var mask_station_scale: float = 0.2625
@export var mask_station_click_radius: float = 32.0
@export var mask_icon_texture: Texture2D
@export var gaseada_alert_text: String = "¡LA GASEADA! Da máscaras a los clientes en fila (recarga en el escenario)"

@export_group("Event: Llegada Petro")
@export var enable_petro_event: bool = false
@export var petro_event_delay: float = 18.0
@export var petro_event_duration: float = 16.0
@export var customer_exit_point: Marker2D
@export var customer_walk_out_speed: float = 190.0
@export var petro_scene: PackedScene
@export var petro_sprite_frames: SpriteFrames
@export var petro_anim_prefix: String = ""
@export var petro_spawn_point: Marker2D
@export var petro_service_point: Marker2D
@export var petro_order_type: int = 0
@export var petro_alert_text: String = "¡LLEGA PETRO! Haz que los clientes salgan uno por uno antes de que acabe el tiempo"

@export_group("Station / Counter Visuals")
@export var food_station_visual: CanvasItem
@export var drink_station_visual: CanvasItem

@onready var queue_manager: Node2D = get_node_or_null("QueueManager") as Node2D
@onready var owl_player: Node2D = get_node_or_null("OwlPlayer") as Node2D

var score: int = 0
var time_left: float = 90.0
var _level_ended: bool = false

var _spawn_index: int = 0
var _customer_spawn_cooldown: float = 6.0
var _unattended_timers: Dictionary = {}
var _pending_customer: Node2D = null
var _pending_station: Node2D = null
var _pending_trash: Node2D = null
var _pending_mask_customer: Node2D = null
var _cleaning_trash: Node2D = null
var _deliver_target_customer: Node2D = null
var _active_order_customer: Node2D = null
var _ready_order_customer: Node2D = null
var _ready_order_type: int = -1

# Cola de pedidos: cada elemento es { "customer": Node2D, "order_type": int, "status": String }
var _order_queue: Array[Dictionary] = []
var _ready_orders_by_customer: Dictionary = {}
var _pickup_visual: Node2D = null
var _pickup_visuals_by_customer: Dictionary = {}
var _customer_orders: Dictionary = {}
var _customer_origins: Dictionary = {}

# Cada entrada guarda { "node": Node2D, "timer": float, "being_cleaned": bool }
var _active_trash_entries: Array[Dictionary] = []
var _trash_spawn_cooldown: float = 18.0

# Estado evento La Gaseada
var _gaseada_active: bool = false
var _gaseada_cooldown: float = 22.0
var _gaseada_remaining: float = 0.0
var _fallback_mask_station: Node2D = null

# Estado evento Llegada Petro
var _petro_event_active: bool = false
var _petro_event_triggered: bool = false
var _petro_cooldown: float = 18.0
var _petro_time_remaining: float = 0.0
var _petro_evict_queue: Array[Node2D] = []
var _petro_current_evict_customer: Node2D = null
var _exiting_customers: Array[Dictionary] = []
var _petro_node: Node2D = null
var _petro_arrived_and_ordered: bool = false

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

var _hud_layer: CanvasLayer = null
var _game_over_panel: PanelContainer = null
var _game_over_title_label: Label = null
var _game_over_summary_label: Label = null
var _next_level_button: Button = null
var _gaseada_banner: PanelContainer = null
var _gaseada_banner_label: Label = null
var _mask_hud_label: Label = null

func _ready() -> void:
	_rng.randomize()

	if queue_manager == null:
		queue_manager = get_node_or_null("Queues") as Node2D
	if navigation_region == null:
		navigation_region = _find_navigation_region()

	if customer_scene == null and ResourceLoader.exists("res://Customer.tscn"):
		customer_scene = load("res://Customer.tscn") as PackedScene

	time_left = maxf(1.0, level_duration_seconds)
	_level_ended = false
	_reset_customer_spawn_cooldown()
	_trash_spawn_cooldown = _rng.randf_range(min_trash_spawn_interval, max_trash_spawn_interval)
	_gaseada_cooldown = maxf(2.0, gaseada_first_delay)
	_petro_cooldown = maxf(1.0, petro_event_delay)

	_ensure_top_hud()
	_ensure_mask_station_node()
	_refresh_score_label()
	_refresh_timer_label()
	_refresh_mask_hud_label()

	_set_station_visuals(-1, false)
	_clear_all_pickup_visuals()

	if not enable_gaseada_event and _gaseada_active:
		_stop_gaseada_event(false)

	if queue_manager != null and queue_manager.has_signal("customer_reached_front"):
		if not queue_manager.customer_reached_front.is_connected(_on_customer_reached_front):
			queue_manager.customer_reached_front.connect(_on_customer_reached_front)

	for child in get_children():
		if child != null and is_instance_valid(child) and child is Node2D and child.has_signal("clicked"):
			_register_customer_origin(child as Node2D)
			_register_unattended_customer(child as Node2D)
			_connect_customer(child)

	if owl_player != null:
		if owl_player.has_signal("arrived_at_goal") and not owl_player.arrived_at_goal.is_connected(_on_owl_arrived_at_goal):
			owl_player.arrived_at_goal.connect(_on_owl_arrived_at_goal)
		if owl_player.has_signal("masks_changed") and not owl_player.masks_changed.is_connected(_on_owl_masks_changed):
			owl_player.masks_changed.connect(_on_owl_masks_changed)

	if auto_spawn_customers and spawn_first_customer_immediately:
		spawn_test_customer()

func _reset_customer_spawn_cooldown() -> void:
	var low: float = maxf(0.5, min_customer_spawn_interval)
	var high: float = maxf(low, max_customer_spawn_interval)
	_customer_spawn_cooldown = _rng.randf_range(low, high)

func _register_unattended_customer(customer: Node2D) -> void:
	if customer == null or not is_instance_valid(customer):
		return
	if _is_petro_customer(customer):
		return
	if not _unattended_timers.has(customer):
		_unattended_timers[customer] = maxf(1.0, unattended_customer_lifetime)

func _is_customer_already_attended(customer: Node2D) -> bool:
	if customer == null or not is_instance_valid(customer):
		return true
	if _is_petro_customer(customer):
		return true
	if _pending_customer == customer or _active_order_customer == customer or _ready_order_customer == customer or _deliver_target_customer == customer:
		return true
	if _ready_orders_by_customer.has(customer):
		return true
	var stage_val: Variant = customer.get("order_stage")
	if stage_val != null and stage_val != &"" and stage_val != &"none":
		return true
	var st_val: Variant = customer.get("state")
	if st_val != null and int(st_val) >= 3:
		return true
	return false

func _update_unattended_customers(delta: float) -> void:
	if unattended_customer_lifetime <= 0.0:
		return

	var to_expire: Array[Node2D] = []
	var dead_keys: Array = []

	for raw_c in _unattended_timers.keys():
		if raw_c == null or not is_instance_valid(raw_c) or not (raw_c is Node2D):
			dead_keys.append(raw_c)
			continue
		var c_node := raw_c as Node2D
		if _is_petro_customer(c_node) or _is_customer_already_attended(c_node) or _is_customer_already_exiting(c_node):
			dead_keys.append(raw_c)
			continue

		var rem: float = float(_unattended_timers[raw_c]) - delta
		if rem <= 0.0:
			to_expire.append(c_node)
		else:
			_unattended_timers[raw_c] = rem

	for dk in dead_keys:
		_unattended_timers.erase(dk)

	for exp_c in to_expire:
		_unattended_timers.erase(exp_c)
		if is_instance_valid(exp_c):
			_cleanup_customer_tracking(exp_c)
			exp_c.queue_free()

func _is_spawn_spot_occupied(start_pos: Vector2) -> bool:
	var sep: float = maxf(24.0, min_spawn_separation_px)
	for child in get_children():
		if child == null or not is_instance_valid(child) or not (child is Node2D):
			continue
		var c_node := child as Node2D
		if c_node.has_signal("clicked") and not _is_customer_already_exiting(c_node):
			if c_node.global_position.distance_to(start_pos) < sep:
				return true
	return false

func _update_customer_auto_spawn(delta: float) -> void:
	if not auto_spawn_customers or _petro_event_active:
		return
	_customer_spawn_cooldown -= delta
	if _customer_spawn_cooldown <= 0.0:
		var start_pos: Vector2 = spawn_point.global_position if spawn_point != null else Vector2(160, 460)
		if _is_spawn_spot_occupied(start_pos):
			_customer_spawn_cooldown = 0.75
			return
		_reset_customer_spawn_cooldown()
		spawn_test_customer()

func _register_customer_origin(customer: Node2D, origin_pos: Vector2 = Vector2.ZERO) -> void:
	if customer == null or not is_instance_valid(customer):
		return
	var resolved_origin: Vector2 = origin_pos
	if resolved_origin == Vector2.ZERO and customer.has_method("get_spawn_origin"):
		resolved_origin = customer.call("get_spawn_origin")
	if resolved_origin == Vector2.ZERO:
		resolved_origin = customer.global_position
	_customer_origins[customer] = resolved_origin
	if customer.has_method("set_spawn_origin"):
		customer.call("set_spawn_origin", resolved_origin)

func _find_navigation_region() -> NavigationRegion2D:
	for child in get_children():
		if child == null or not is_instance_valid(child):
			continue
		if child is NavigationRegion2D:
			return child as NavigationRegion2D
		for grand_child in child.get_children():
			if grand_child != null and is_instance_valid(grand_child) and grand_child is NavigationRegion2D:
				return grand_child as NavigationRegion2D
	return null

func _ensure_mask_station_node() -> void:
	var s: float = maxf(0.02, mask_station_scale)
	if mask_station_node != null and is_instance_valid(mask_station_node):
		if move_assigned_mask_station_right:
			mask_station_node.global_position.x += mask_station_extra_right_px
		if mask_station_node is Area2D:
			var area := mask_station_node as Area2D
			area.input_pickable = true
			if not area.input_event.is_connected(_on_mask_station_input_event):
				area.input_event.connect(_on_mask_station_input_event)
		var custom_spr := mask_station_node.get_node_or_null("Sprite2D") as Sprite2D
		if custom_spr != null:
			custom_spr.scale = Vector2(s, s)
		return

	var fallback := Node2D.new()
	fallback.name = "MaskRefillStation"
	fallback.global_position = mask_station_default_pos
	fallback.z_index = 3

	var spr := Sprite2D.new()
	spr.name = "Sprite2D"
	if mask_icon_texture != null:
		spr.texture = mask_icon_texture
		spr.scale = Vector2(s, s)
	fallback.add_child(spr)

	var area := Area2D.new()
	area.name = "ClickArea"
	area.input_pickable = true
	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = mask_station_click_radius
	shape.shape = circle
	area.add_child(shape)
	area.input_event.connect(_on_mask_station_input_event)
	fallback.add_child(area)

	add_child(fallback)
	_fallback_mask_station = fallback
	mask_station_node = fallback

func _on_mask_station_input_event(_vp: Node, event: InputEvent, _idx: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if not _level_ended and enable_gaseada_event and not _petro_event_active:
			get_viewport().set_input_as_handled()
			_go_refill_masks()

func _get_mask_station_pos() -> Vector2:
	if mask_station_node != null and is_instance_valid(mask_station_node):
		return mask_station_node.global_position
	if _fallback_mask_station != null and is_instance_valid(_fallback_mask_station):
		return _fallback_mask_station.global_position
	return mask_station_default_pos

func _ensure_top_hud() -> void:
	var existing_hud := get_node_or_null("ScoreHUD") as CanvasLayer
	if existing_hud != null:
		_hud_layer = existing_hud
		if score_label == null:
			score_label = existing_hud.get_node_or_null("ScorePanel/TopBar/ScoreLabel") as Label
		if timer_label == null:
			timer_label = existing_hud.get_node_or_null("ScorePanel/TopBar/TimerLabel") as Label

	if _hud_layer == null:
		var hud := CanvasLayer.new()
		hud.name = "ScoreHUD"
		hud.layer = 10

		var panel := PanelContainer.new()
		panel.name = "ScorePanel"
		panel.set_anchors_preset(Control.PRESET_TOP_WIDE)
		panel.offset_left = 16.0
		panel.offset_right = -16.0
		panel.offset_top = 12.0
		panel.offset_bottom = 54.0
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE

		var bar := HBoxContainer.new()
		bar.name = "TopBar"
		bar.alignment = BoxContainer.ALIGNMENT_CENTER
		bar.add_theme_constant_override("separation", 48)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE

		if score_label == null:
			var s_lbl := Label.new()
			s_lbl.name = "ScoreLabel"
			s_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			s_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			s_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			s_lbl.add_theme_font_size_override("font_size", 24)
			bar.add_child(s_lbl)
			score_label = s_lbl

		if timer_label == null:
			var t_lbl := Label.new()
			t_lbl.name = "TimerLabel"
			t_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			t_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			t_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			t_lbl.add_theme_font_size_override("font_size", 24)
			bar.add_child(t_lbl)
			timer_label = t_lbl

		var m_lbl := Label.new()
		m_lbl.name = "MaskLabel"
		m_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		m_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		m_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		m_lbl.add_theme_font_size_override("font_size", 22)
		bar.add_child(m_lbl)
		_mask_hud_label = m_lbl

		panel.add_child(bar)
		hud.add_child(panel)
		add_child(hud)
		_hud_layer = hud
	elif _mask_hud_label == null:
		var existing_bar := _hud_layer.get_node_or_null("ScorePanel/TopBar") as HBoxContainer
		if existing_bar != null:
			var m_lbl := Label.new()
			m_lbl.name = "MaskLabel"
			m_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			m_lbl.add_theme_font_size_override("font_size", 22)
			existing_bar.add_child(m_lbl)
			_mask_hud_label = m_lbl

	_ensure_gaseada_banner()
	_ensure_game_over_overlay()

func _ensure_gaseada_banner() -> void:
	if _hud_layer == null or _gaseada_banner != null:
		return

	var banner := PanelContainer.new()
	banner.name = "GaseadaBanner"
	banner.visible = false
	banner.set_anchors_preset(Control.PRESET_TOP_WIDE)
	banner.offset_left = 48.0
	banner.offset_right = -48.0
	banner.offset_top = 62.0
	banner.offset_bottom = 104.0
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var lbl := Label.new()
	lbl.name = "GaseadaAlertLabel"
	lbl.text = gaseada_alert_text
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_size_override("font_size", 20)

	banner.add_child(lbl)
	_hud_layer.add_child(banner)
	_gaseada_banner = banner
	_gaseada_banner_label = lbl

func _ensure_game_over_overlay() -> void:
	if _hud_layer == null or _game_over_panel != null:
		return

	var overlay := PanelContainer.new()
	overlay.name = "LevelEndPanel"
	overlay.visible = false
	overlay.set_anchors_preset(Control.PRESET_CENTER)
	overlay.custom_minimum_size = Vector2(400, 210)
	overlay.position = Vector2(-200, -105)

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 16)

	var title := Label.new()
	title.name = "TitleLabel"
	title.text = "¡Tiempo agotado!"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)

	var summary := Label.new()
	summary.name = "SummaryLabel"
	summary.text = "Puntos finales: 0"
	summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	summary.add_theme_font_size_override("font_size", 22)

	var restart_btn := Button.new()
	restart_btn.text = "Reiniciar nivel"
	restart_btn.custom_minimum_size = Vector2(170, 44)
	restart_btn.pressed.connect(_restart_level)

	var next_btn := Button.new()
	next_btn.name = "NextLevelButton"
	next_btn.text = "Siguiente nivel"
	next_btn.custom_minimum_size = Vector2(170, 44)
	next_btn.visible = false
	next_btn.pressed.connect(_go_to_next_level)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 14)
	btn_row.add_child(restart_btn)
	btn_row.add_child(next_btn)

	vbox.add_child(title)
	vbox.add_child(summary)
	vbox.add_child(btn_row)
	overlay.add_child(vbox)
	_hud_layer.add_child(overlay)

	_game_over_panel = overlay
	_game_over_title_label = title
	_game_over_summary_label = summary
	_next_level_button = next_btn

func _format_time(seconds_val: float) -> String:
	var clamped_sec: int = maxi(0, int(ceil(seconds_val)))
	var mins: int = clamped_sec / 60
	var secs: int = clamped_sec % 60
	return "%02d:%02d" % [mins, secs]

func _refresh_timer_label() -> void:
	if timer_label != null and is_instance_valid(timer_label):
		if _petro_event_active and not _petro_arrived_and_ordered:
			timer_label.text = "Petro en: %s" % _format_time(_petro_time_remaining)
		else:
			timer_label.text = "%s%s" % [timer_prefix, _format_time(time_left)]

func _refresh_score_label() -> void:
	if score_label != null and is_instance_valid(score_label):
		score_label.text = "%s%d" % [score_prefix, score]

func _refresh_mask_hud_label() -> void:
	if _mask_hud_label == null or not is_instance_valid(_mask_hud_label):
		return
	if _petro_event_active and not _petro_arrived_and_ordered:
		var remaining_c: int = _count_remaining_non_petro_customers()
		_mask_hud_label.text = "Clientes por salir: %d" % remaining_c
		return
	var current_m: int = 0
	var max_m: int = 3
	if owl_player != null and is_instance_valid(owl_player):
		if owl_player.has_method("get_mask_count"):
			current_m = int(owl_player.call("get_mask_count"))
		if owl_player.get("max_masks") != null:
			max_m = int(owl_player.get("max_masks"))
	_mask_hud_label.text = "Máscaras: %d/%d" % [current_m, max_m]

func _on_owl_masks_changed(_new_count: int, _max_count: int) -> void:
	_refresh_mask_hud_label()

func _process(delta: float) -> void:
	if _level_ended:
		return

	_update_exiting_customers(delta)
	_update_unattended_customers(delta)

	if _petro_event_active and not _petro_arrived_and_ordered:
		_petro_time_remaining = maxf(0.0, _petro_time_remaining - delta)
		_refresh_timer_label()
		_refresh_mask_hud_label()

		if _count_remaining_non_petro_customers() == 0:
			_on_restaurant_cleared_for_petro()
			return

		if _petro_time_remaining <= 0.0:
			_fail_level_petro_not_empty()
			return

		return

	time_left = maxf(0.0, time_left - delta)
	_refresh_timer_label()
	time_changed.emit(time_left)

	if time_left <= 0.0:
		_finish_level()
		return

	_update_customer_auto_spawn(delta)
	_update_floor_trash_event(delta)
	_update_gaseada_event(delta)
	_update_petro_event_trigger(delta)

func _finish_level(custom_title: String = "¡Tiempo agotado!", show_next_button: bool = true) -> void:
	if _level_ended:
		return
	_level_ended = true
	time_left = 0.0
	_refresh_timer_label()
	_stop_gaseada_event(false)
	if _gaseada_banner != null:
		_gaseada_banner.visible = false

	_pending_customer = null
	_pending_station = null
	_pending_trash = null
	_pending_mask_customer = null
	_cleaning_trash = null
	_deliver_target_customer = null
	_petro_current_evict_customer = null

	if owl_player != null and owl_player.has_method("stop_movement"):
		owl_player.call("stop_movement")

	if _game_over_title_label != null:
		_game_over_title_label.text = custom_title
	if _game_over_summary_label != null:
		_game_over_summary_label.text = "Puntos finales: %d" % score
	if _next_level_button != null:
		var clean_path: String = next_level_scene_path.strip_edges()
		_next_level_button.visible = show_next_button and not clean_path.is_empty()
	if _game_over_panel != null:
		_game_over_panel.visible = true

	level_finished.emit(score)

func _fail_level_petro_not_empty() -> void:
	_petro_event_active = false
	_finish_level("¡Perdiste! Aún había clientes cuando llegó Petro", false)

func _restart_level() -> void:
	var tree := get_tree()
	if tree != null:
		tree.reload_current_scene()

func _go_to_next_level() -> void:
	var clean_path: String = next_level_scene_path.strip_edges()
	if clean_path.is_empty():
		return
	if not ResourceLoader.exists(clean_path):
		push_warning("Main: no existe la escena '%s'." % clean_path)
		return
	var tree := get_tree()
	if tree != null:
		tree.change_scene_to_file(clean_path)

func add_score(points: int) -> void:
	if _level_ended:
		return
	var gained: int = maxi(0, points)
	score += gained
	_refresh_score_label()
	score_changed.emit(score, gained)

func deduct_score(points: int) -> void:
	if _level_ended:
		return
	var lost: int = maxi(0, points)
	if lost == 0:
		return
	var previous_score: int = score
	score = (score - lost) if allow_negative_score else maxi(0, score - lost)
	var actual_delta: int = score - previous_score
	_refresh_score_label()
	score_changed.emit(score, actual_delta)

func _on_customer_order_scored(_customer: Node2D, points: int) -> void:
	add_score(points)

# --- EVENTO: LLEGADA PETRO ---

func _update_petro_event_trigger(delta: float) -> void:
	if not enable_petro_event or _petro_event_triggered or _petro_event_active:
		return
	_petro_cooldown -= delta
	if _petro_cooldown <= 0.0:
		start_petro_event()

func start_petro_event() -> void:
	if _level_ended or not enable_petro_event or _petro_event_triggered or _petro_event_active:
		return

	_petro_event_triggered = true
	_petro_event_active = true
	_petro_arrived_and_ordered = false
	_petro_time_remaining = maxf(3.0, petro_event_duration)
	_petro_evict_queue.clear()
	_petro_current_evict_customer = null
	_pending_customer = null

	if _gaseada_active:
		_stop_gaseada_event(false)

	if _gaseada_banner != null:
		_gaseada_banner.visible = true
	if _gaseada_banner_label != null:
		_gaseada_banner_label.text = petro_alert_text

	_refresh_timer_label()
	_refresh_mask_hud_label()
	petro_event_started.emit()

func _is_petro_customer(node: Node) -> bool:
	return _petro_node != null and is_instance_valid(_petro_node) and node == _petro_node

func _count_remaining_non_petro_customers() -> int:
	var count: int = 0
	for child in get_children():
		if child != null and is_instance_valid(child) and child is Node2D and child.has_signal("clicked"):
			var c := child as Node2D
			if not _is_petro_customer(c) and not _is_customer_already_exiting(c):
				var st_val: Variant = c.get("state")
				if st_val == null or int(st_val) != 4: # 4 = State.LEAVING
					count += 1
	return count

func _request_petro_evict_customer(customer: Node2D) -> void:
	if customer == null or not is_instance_valid(customer):
		return
	if _is_petro_customer(customer) or _is_customer_already_exiting(customer):
		return

	var st_val: Variant = customer.get("state")
	if st_val != null and int(st_val) == 4: # State.LEAVING
		return

	if _petro_current_evict_customer != null and is_instance_valid(_petro_current_evict_customer):
		return

	_petro_current_evict_customer = customer
	_pending_customer = customer
	_pending_station = null
	_pending_trash = null
	_pending_mask_customer = null

	if owl_player == null or not is_instance_valid(owl_player):
		var c_no_owl: Node2D = _petro_current_evict_customer
		_petro_current_evict_customer = null
		_pending_customer = null
		_send_customer_walking_out(c_no_owl)
		return

	var target_pos: Vector2 = _get_customer_service_pos(customer)
	if owl_player.has_method("is_near_point") and owl_player.call("is_near_point", target_pos):
		var c_now: Node2D = _petro_current_evict_customer
		_petro_current_evict_customer = null
		_pending_customer = null
		_send_customer_walking_out(c_now)
		return

	if owl_player.has_method("move_to"):
		owl_player.call("move_to", target_pos, &"evict_customer_petro")

func _is_customer_already_exiting(customer: Node2D) -> bool:
	if customer == null or not is_instance_valid(customer):
		return false
	for entry in _exiting_customers:
		var raw_n: Variant = entry.get("node")
		if raw_n != null and is_instance_valid(raw_n) and raw_n == customer:
			return true
	return false

func _get_customer_exit_destination(customer: Node2D) -> Vector2:
	var cur_pos: Vector2 = customer.global_position if (customer != null and is_instance_valid(customer)) else Vector2(400.0, 460.0)
	var candidate: Vector2 = Vector2(-160.0, cur_pos.y)

	if customer_exit_point != null and is_instance_valid(customer_exit_point):
		candidate = Vector2(customer_exit_point.global_position.x, cur_pos.y)
	elif spawn_point != null and is_instance_valid(spawn_point):
		candidate = Vector2(spawn_point.global_position.x, cur_pos.y)
	elif customer != null and is_instance_valid(customer):
		var origin: Vector2 = customer.call("get_spawn_origin") if customer.has_method("get_spawn_origin") else Vector2.ZERO
		if origin != Vector2.ZERO:
			candidate = Vector2(origin.x, cur_pos.y)

	if cur_pos.distance_to(candidate) < 90.0:
		candidate.x = cur_pos.x - 240.0 if cur_pos.x > 120.0 else cur_pos.x + 240.0

	return candidate

func _orient_customer_towards(customer: Node2D, dest_pos: Vector2) -> void:
	if customer == null or not is_instance_valid(customer):
		return
	var dx: float = dest_pos.x - customer.global_position.x
	if absf(dx) < 2.0:
		return
	var body := customer.get_node_or_null("BodySprite") as AnimatedSprite2D
	if body != null:
		body.flip_h = dx < 0.0
	var spr := customer.get_node_or_null("Sprite2D") as Sprite2D
	if spr != null:
		spr.flip_h = dx < 0.0

func _send_customer_walking_out(customer: Node2D) -> void:
	if customer == null or not is_instance_valid(customer):
		return
	if _is_customer_already_exiting(customer):
		return

	var exit_pos: Vector2 = _get_customer_exit_destination(customer)
	_cleanup_customer_tracking(customer)
	_orient_customer_towards(customer, exit_pos)

	if customer.has_method("walk_to"):
		customer.call("walk_to", exit_pos)
		_exiting_customers.append({
			"node": customer,
			"destination": exit_pos,
			"managed_by_method": true
		})
		return

	if customer.has_method("walk_back_to_origin"):
		customer.call("walk_back_to_origin")
		_exiting_customers.append({
			"node": customer,
			"destination": exit_pos,
			"managed_by_method": true
		})
		return

	_exiting_customers.append({
		"node": customer,
		"destination": exit_pos,
		"managed_by_method": false
	})

func _update_exiting_customers(delta: float) -> void:
	for i in range(_exiting_customers.size() - 1, -1, -1):
		var entry: Dictionary = _exiting_customers[i]
		var raw_c: Variant = entry.get("node")
		if raw_c == null or not is_instance_valid(raw_c):
			_exiting_customers.remove_at(i)
			continue
		var c_node: Node2D = raw_c as Node2D
		if c_node == null:
			_exiting_customers.remove_at(i)
			continue

		var dest: Vector2 = entry.get("destination", Vector2(-160.0, c_node.global_position.y))
		_orient_customer_towards(c_node, dest)

		if not bool(entry.get("managed_by_method", false)):
			var to_dest: Vector2 = dest - c_node.global_position
			var dist: float = to_dest.length()
			var step: float = maxf(60.0, customer_walk_out_speed) * delta
			if dist <= step:
				c_node.global_position = dest
				c_node.queue_free()
				_exiting_customers.remove_at(i)
				continue
			c_node.global_position += to_dest.normalized() * step
		elif c_node.global_position.distance_to(dest) <= 18.0:
			c_node.queue_free()
			_exiting_customers.remove_at(i)

func _on_restaurant_cleared_for_petro() -> void:
	if _petro_arrived_and_ordered:
		return
	_petro_arrived_and_ordered = true
	_petro_event_active = false
	_petro_current_evict_customer = null

	if _gaseada_banner_label != null:
		_gaseada_banner_label.text = "¡Petro ha llegado a la fila de profesores!"

	_refresh_timer_label()
	_refresh_mask_hud_label()
	_spawn_and_order_petro()

func _spawn_and_order_petro() -> void:
	if _petro_node != null and is_instance_valid(_petro_node):
		return

	var inst: Node2D = null
	if petro_scene != null:
		inst = petro_scene.instantiate() as Node2D
	elif customer_scene != null:
		inst = customer_scene.instantiate() as Node2D

	if inst == null:
		return

	var start_pos: Vector2 = Vector2(120.0, 460.0)
	if petro_spawn_point != null and is_instance_valid(petro_spawn_point):
		start_pos = petro_spawn_point.global_position
	elif spawn_point != null and is_instance_valid(spawn_point):
		start_pos = spawn_point.global_position

	var p_order: int = 0 if petro_order_type not in [0, 1] else petro_order_type

	inst.name = "PetroCustomer"
	inst.global_position = start_pos
	inst.visible = true
	add_child(inst)
	_petro_node = inst
	_unattended_timers.erase(inst)
	_register_customer_origin(inst, start_pos)

	_customer_orders[inst] = p_order
	inst.set("customer_type", 2) # CustomerType.PROFESSOR
	inst.set("order_type", p_order)
	inst.set("state", 0) # State.WAITING_FOR_CLICK para que QueueManager lo enrute a la fila
	inst.set("order_stage", &"none")

	var chosen_frames: SpriteFrames = petro_sprite_frames
	if chosen_frames == null and inst.get("professor_sprite_frames") != null:
		chosen_frames = inst.get("professor_sprite_frames") as SpriteFrames
	if chosen_frames != null and inst.has_method("set_custom_sprite_frames"):
		inst.call("set_custom_sprite_frames", chosen_frames)
	if petro_anim_prefix != "" and inst.get("professor_anim_prefix") != null:
		inst.set("professor_anim_prefix", petro_anim_prefix)

	if inst.has_method("setup"):
		inst.call("setup", 2, p_order)
	if inst.has_method("set_order_type"):
		inst.call("set_order_type", p_order)

	if inst.has_method("set_patience_drain_multiplier"):
		inst.call("set_patience_drain_multiplier", 0.0)
	if inst.has_method("set_infinite_patience"):
		inst.call("set_infinite_patience", true)
	if inst.get("patience_drain_rate") != null:
		inst.set("patience_drain_rate", 0.0)
	if inst.get("drain_patience") != null:
		inst.set("drain_patience", false)

	_connect_customer(inst)

	var queued: bool = false
	if queue_manager != null and is_instance_valid(queue_manager) and queue_manager.has_method("try_add_customer"):
		queued = bool(queue_manager.call("try_add_customer", inst))

	if not queued:
		var service_pos: Vector2 = _get_counter_pos() + Vector2(0.0, 72.0)
		if petro_service_point != null and is_instance_valid(petro_service_point):
			service_pos = petro_service_point.global_position
		_orient_customer_towards(inst, service_pos)
		inst.global_position = service_pos
		if inst.get("state") != null:
			inst.set("state", 2) # WAITING_IN_QUEUE

	petro_arrived.emit()

# --- EVENTO: LA GASEADA ---

func start_gaseada_event() -> void:
	if _level_ended or not enable_gaseada_event or _petro_event_active:
		return
	_gaseada_active = true
	_gaseada_remaining = maxf(2.0, gaseada_duration)
	if _gaseada_banner != null:
		_gaseada_banner.visible = true
	if _gaseada_banner_label != null:
		_gaseada_banner_label.text = gaseada_alert_text
	_apply_gaseada_patience_to_customers()
	gaseada_started.emit()

func _stop_gaseada_event(emit_signal_flag: bool = true) -> void:
	var was_active: bool = _gaseada_active
	_gaseada_active = false
	_gaseada_remaining = 0.0
	_gaseada_cooldown = maxf(4.0, gaseada_interval)
	if _gaseada_banner != null and not _petro_event_active:
		_gaseada_banner.visible = false
	_reset_gaseada_patience_on_customers()
	if was_active and emit_signal_flag:
		gaseada_ended.emit()

func _update_gaseada_event(delta: float) -> void:
	if not enable_gaseada_event or _petro_event_active:
		if _gaseada_active:
			_stop_gaseada_event(false)
		return

	if _gaseada_active:
		_gaseada_remaining -= delta
		_apply_gaseada_patience_to_customers()
		if _gaseada_remaining <= 0.0:
			_stop_gaseada_event(true)
		return

	_gaseada_cooldown -= delta
	if _gaseada_cooldown <= 0.0:
		start_gaseada_event()

func _apply_gaseada_patience_to_customers() -> void:
	for child in get_children():
		if child != null and is_instance_valid(child) and child is Node2D and child.has_method("set_patience_drain_multiplier"):
			if _is_petro_customer(child):
				child.call("set_patience_drain_multiplier", 0.0)
				continue
			var has_m: bool = bool(child.get("has_mask")) if child.get("has_mask") != null else false
			var mult: float = 1.0 if has_m else gaseada_patience_multiplier
			child.call("set_patience_drain_multiplier", mult)

func _reset_gaseada_patience_on_customers() -> void:
	for child in get_children():
		if child != null and is_instance_valid(child) and child is Node2D and child.has_method("set_patience_drain_multiplier"):
			if _is_petro_customer(child):
				child.call("set_patience_drain_multiplier", 0.0)
				continue
			child.call("set_patience_drain_multiplier", 1.0)

func _owl_has_masks() -> bool:
	if not enable_gaseada_event:
		return false
	if owl_player == null or not is_instance_valid(owl_player):
		return false
	if owl_player.has_method("has_masks"):
		return bool(owl_player.call("has_masks"))
	return int(owl_player.get("mask_count")) > 0 if owl_player.get("mask_count") != null else false

func _owl_held_item() -> int:
	if owl_player == null or not is_instance_valid(owl_player):
		return 0
	var held: Variant = owl_player.get("held_item")
	return int(held) if held != null else 0

func _go_refill_masks() -> void:
	if _level_ended or not enable_gaseada_event or owl_player == null or not is_instance_valid(owl_player):
		return
	var station_pos: Vector2 = _get_mask_station_pos()
	if owl_player.has_method("is_near_point") and owl_player.call("is_near_point", station_pos):
		_refill_masks_now()
		return

	_pending_customer = null
	_pending_station = null
	_pending_trash = null
	_pending_mask_customer = null
	if owl_player.has_method("move_to"):
		owl_player.call("move_to", station_pos, &"refill_masks")

func _refill_masks_now() -> void:
	if owl_player != null and is_instance_valid(owl_player) and owl_player.has_method("refill_masks"):
		owl_player.call("refill_masks", -1)
	_refresh_mask_hud_label()

func _is_customer_eligible_for_mask(customer: Node2D) -> bool:
	if customer == null or not is_instance_valid(customer):
		return false
	var st_val: Variant = customer.get("state")
	var st: int = int(st_val) if st_val != null else -1
	if st not in [0, 1, 2]:
		return false
	var has_m: bool = bool(customer.get("has_mask")) if customer.get("has_mask") != null else false
	return not has_m

func _go_give_mask_to_customer(customer: Node2D) -> void:
	if _level_ended or not enable_gaseada_event or not _is_customer_eligible_for_mask(customer):
		return
	if not _owl_has_masks():
		return

	if owl_player == null or not is_instance_valid(owl_player):
		_give_mask_now(customer)
		return

	var target_pos: Vector2 = _get_customer_service_pos(customer)
	if owl_player.has_method("is_near_point") and owl_player.call("is_near_point", target_pos):
		_give_mask_now(customer)
		return

	_pending_customer = null
	_pending_station = null
	_pending_trash = null
	_pending_mask_customer = customer
	if owl_player.has_method("move_to"):
		owl_player.call("move_to", target_pos, &"give_mask")

func _give_mask_now(customer: Node2D) -> void:
	if customer == null or not is_instance_valid(customer):
		return
	if not _is_customer_eligible_for_mask(customer):
		return

	var consumed: bool = true
	if owl_player != null and is_instance_valid(owl_player) and owl_player.has_method("consume_mask"):
		consumed = bool(owl_player.call("consume_mask"))

	if not consumed:
		return

	if customer.has_method("set_has_mask"):
		customer.call("set_has_mask", true, mask_icon_texture)
	else:
		customer.set("has_mask", true)

	if customer.has_method("set_patience_drain_multiplier"):
		var m_val: float = 0.0 if _is_petro_customer(customer) else 1.0
		customer.call("set_patience_drain_multiplier", m_val)

	_refresh_mask_hud_label()

# --- EVENTO: LIMPIAR PISO ---

func _update_floor_trash_event(delta: float) -> void:
	for i in range(_active_trash_entries.size() - 1, -1, -1):
		var entry: Dictionary = _active_trash_entries[i]
		var raw_t: Variant = entry.get("node")
		if raw_t == null or not is_instance_valid(raw_t):
			_active_trash_entries.remove_at(i)
			continue

		if bool(entry.get("being_cleaned", false)):
			continue

		var acc: float = float(entry.get("timer", 0.0)) + delta
		while acc >= trash_penalty_interval:
			acc -= trash_penalty_interval
			deduct_score(trash_penalty_points)
		entry["timer"] = acc
		_active_trash_entries[i] = entry

	if _active_trash_entries.size() >= max_active_trash_piles:
		return

	_trash_spawn_cooldown -= delta
	if _trash_spawn_cooldown <= 0.0:
		_trash_spawn_cooldown = _rng.randf_range(min_trash_spawn_interval, max_trash_spawn_interval)
		spawn_floor_trash()

func _pick_nav_region_point() -> Vector2:
	if navigation_region == null:
		navigation_region = _find_navigation_region()

	if navigation_region != null and navigation_region.navigation_polygon != null:
		var poly: NavigationPolygon = navigation_region.navigation_polygon
		if poly.get_polygon_count() > 0:
			var verts: PackedVector2Array = poly.get_vertices()
			if verts.size() >= 3:
				for _attempt in range(18):
					var p_idx: int = _rng.randi_range(0, poly.get_polygon_count() - 1)
					var indices: PackedInt32Array = poly.get_polygon(p_idx)
					if indices.size() >= 3:
						var a: Vector2 = navigation_region.to_global(verts[indices[0]])
						var b: Vector2 = navigation_region.to_global(verts[indices[1]])
						var c: Vector2 = navigation_region.to_global(verts[indices[2]])
						var r1: float = sqrt(_rng.randf())
						var r2: float = _rng.randf()
						var candidate: Vector2 = (1.0 - r1) * a + r1 * (1.0 - r2) * b + r1 * r2 * c
						if _is_valid_trash_position(candidate):
							return candidate

	var nav_map: RID = get_world_2d().navigation_map
	if nav_map.is_valid() and NavigationServer2D.map_get_iteration_id(nav_map) > 0:
		for _attempt in range(18):
			var sample: Vector2 = Vector2(_rng.randf_range(260.0, 920.0), _rng.randf_range(340.0, 560.0))
			var closest: Vector2 = NavigationServer2D.map_get_closest_point(nav_map, sample)
			if _is_valid_trash_position(closest):
				return closest

	return Vector2(540.0, 430.0)

func _is_valid_trash_position(pos: Vector2) -> bool:
	for entry in _active_trash_entries:
		var raw_o: Variant = entry.get("node")
		if raw_o != null and is_instance_valid(raw_o):
			var other := raw_o as Node2D
			if other != null and other.global_position.distance_to(pos) < 56.0:
				return false
	if owl_player != null and is_instance_valid(owl_player):
		if owl_player.global_position.distance_to(pos) < 48.0:
			return false
	return true

func _apply_trash_scale(trash_node: Node2D, from_custom_scene: bool) -> void:
	var s: float = maxf(0.05, trash_scale)
	if from_custom_scene:
		var spr := trash_node.get_node_or_null("Sprite2D") as Sprite2D
		if spr != null:
			spr.scale = Vector2(s, s)
		else:
			trash_node.scale = Vector2(s, s)
	else:
		trash_node.scale = Vector2(s, s)

func spawn_floor_trash() -> Node2D:
	if _level_ended or _active_trash_entries.size() >= max_active_trash_piles:
		return null

	var pos: Vector2 = _pick_nav_region_point()
	var trash_node: Node2D = null
	var from_custom_scene: bool = false

	if trash_scene != null:
		trash_node = trash_scene.instantiate() as Node2D
		from_custom_scene = (trash_node != null)

	if trash_node == null:
		trash_node = _create_default_trash_node()

	trash_node.global_position = pos
	trash_node.z_index = 2
	_apply_trash_scale(trash_node, from_custom_scene)
	add_child(trash_node)

	_active_trash_entries.append({
		"node": trash_node,
		"timer": 0.0,
		"being_cleaned": false
	})
	floor_trash_spawned.emit(trash_node)
	return trash_node

func _create_default_trash_node() -> Node2D:
	var root := Node2D.new()
	root.name = "FloorTrash"

	var spr := Sprite2D.new()
	spr.name = "Sprite2D"
	if trash_texture != null:
		spr.texture = trash_texture
	root.add_child(spr)

	var area := Area2D.new()
	area.name = "ClickArea"
	area.input_pickable = true

	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = trash_click_radius
	shape.shape = circle
	area.add_child(shape)

	area.input_event.connect(func(_vp: Node, event: InputEvent, _idx: int) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			if not _level_ended and is_instance_valid(root):
				get_viewport().set_input_as_handled()
				_go_clean_trash(root)
	)
	root.add_child(area)
	return root

func _find_nearest_trash(pos: Vector2, max_dist: float) -> Node2D:
	var best: Node2D = null
	var best_d: float = max_dist
	for entry in _active_trash_entries:
		if bool(entry.get("being_cleaned", false)):
			continue
		var raw_t: Variant = entry.get("node")
		if raw_t != null and is_instance_valid(raw_t):
			var t_node := raw_t as Node2D
			if t_node != null:
				var d: float = t_node.global_position.distance_to(pos)
				if d <= best_d:
					best_d = d
					best = t_node
	return best

func _go_clean_trash(trash_node: Node2D) -> void:
	if _level_ended or trash_node == null or not is_instance_valid(trash_node):
		return
	if _cleaning_trash != null and is_instance_valid(_cleaning_trash):
		return

	if owl_player == null:
		_finalize_trash_removal(trash_node)
		return

	var target_pos: Vector2 = trash_node.global_position
	if owl_player.has_method("is_near_point") and owl_player.call("is_near_point", target_pos):
		_start_cleaning_trash(trash_node)
		return

	_pending_customer = null
	_pending_station = null
	_pending_trash = trash_node
	_pending_mask_customer = null
	if owl_player.has_method("move_to"):
		owl_player.call("move_to", target_pos, &"clean_trash")

func _start_cleaning_trash(trash_node: Node2D) -> void:
	if trash_node == null or not is_instance_valid(trash_node):
		return
	if _cleaning_trash != null and is_instance_valid(_cleaning_trash):
		return

	for i in range(_active_trash_entries.size()):
		var entry: Dictionary = _active_trash_entries[i]
		if entry.get("node") == trash_node:
			if bool(entry.get("being_cleaned", false)):
				return
			entry["being_cleaned"] = true
			_active_trash_entries[i] = entry
			break

	_cleaning_trash = trash_node
	var wait_time: float = maxf(1.6, owl_clean_duration)

	if owl_player != null and is_instance_valid(owl_player):
		if owl_player.has_signal("clean_animation_finished"):
			if not owl_player.clean_animation_finished.is_connected(_on_owl_clean_animation_finished):
				owl_player.clean_animation_finished.connect(_on_owl_clean_animation_finished, CONNECT_ONE_SHOT)
		if owl_player.has_method("play_clean_animation"):
			var returned_duration: Variant = owl_player.call("play_clean_animation", wait_time)
			if typeof(returned_duration) in [TYPE_FLOAT, TYPE_INT] and float(returned_duration) > 0.0:
				wait_time = float(returned_duration)
			return

	var timer := get_tree().create_timer(wait_time, false)
	timer.timeout.connect(_on_owl_clean_animation_finished, CONNECT_ONE_SHOT)

func _on_owl_clean_animation_finished() -> void:
	var target_trash: Node2D = _cleaning_trash
	_cleaning_trash = null
	if target_trash != null and is_instance_valid(target_trash):
		_finalize_trash_removal(target_trash)

func _finalize_trash_removal(trash_node: Node2D) -> void:
	if trash_node == null or not is_instance_valid(trash_node):
		return

	for i in range(_active_trash_entries.size() - 1, -1, -1):
		var entry: Dictionary = _active_trash_entries[i]
		if entry.get("node") == trash_node:
			_active_trash_entries.remove_at(i)
			break

	floor_trash_cleaned.emit(trash_node)
	trash_node.queue_free()

func _set_station_visuals(order_type: int, active: bool) -> void:
	var show_food: bool = active and (order_type == 0)
	var show_drink: bool = active and (order_type == 1)

	if food_station_visual != null and is_instance_valid(food_station_visual):
		if show_food and food_station_visual.has_method("set_order_type"):
			food_station_visual.call("set_order_type", 0)
		if food_station_visual.has_method("set_item_visible"):
			food_station_visual.call("set_item_visible", show_food)
		else:
			food_station_visual.visible = show_food

	if drink_station_visual != null and is_instance_valid(drink_station_visual):
		if show_drink and drink_station_visual.has_method("set_order_type"):
			drink_station_visual.call("set_order_type", 1)
		if drink_station_visual.has_method("set_item_visible"):
			drink_station_visual.call("set_item_visible", show_drink)
		else:
			drink_station_visual.visible = show_drink

func _unhandled_input(event: InputEvent) -> void:
	if _level_ended:
		return

	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_C:
		spawn_test_customer()
		get_viewport().set_input_as_handled()
		return

	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_B:
		spawn_floor_trash()
		get_viewport().set_input_as_handled()
		return

	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_G:
		if enable_gaseada_event and not _petro_event_active:
			if _gaseada_active:
				_stop_gaseada_event(true)
			else:
				start_gaseada_event()
		get_viewport().set_input_as_handled()
		return

	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_P:
		if enable_petro_event and not _petro_event_triggered:
			start_petro_event()
		get_viewport().set_input_as_handled()
		return

	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var click_pos: Vector2 = get_global_mouse_position()

		if enable_gaseada_event and not _petro_event_active and click_pos.distance_to(_get_mask_station_pos()) <= mask_station_click_radius:
			_go_refill_masks()
			get_viewport().set_input_as_handled()
			return

		if _has_any_ready_order():
			if click_pos.distance_to(_get_counter_pos()) <= 64.0 or _clicked_active_station(click_pos):
				_go_pick_counter_order()
				get_viewport().set_input_as_handled()
				return

		var near_trash: Node2D = _find_nearest_trash(click_pos, trash_click_radius)
		if near_trash != null:
			_go_clean_trash(near_trash)
			get_viewport().set_input_as_handled()
			return

		var near_cust: Node2D = _find_nearest_customer(click_pos, near_customer_click_radius)
		if near_cust != null:
			_on_customer_clicked(near_cust)
			get_viewport().set_input_as_handled()
			return

		_pending_customer = null
		_pending_station = null
		_pending_trash = null
		_pending_mask_customer = null
		if owl_player != null and is_instance_valid(owl_player) and owl_player.has_method("move_to"):
			owl_player.call("move_to", click_pos, &"free_move")

func _clicked_active_station(click_pos: Vector2) -> bool:
	var target_node: CanvasItem = food_station_visual if _ready_order_type == 0 else drink_station_visual
	if target_node != null and is_instance_valid(target_node) and target_node is Node2D:
		return (target_node as Node2D).global_position.distance_to(click_pos) <= 64.0
	return false

func _find_nearest_customer(pos: Vector2, max_dist: float) -> Node2D:
	var best: Node2D = null
	var best_d: float = max_dist
	for child in get_children():
		if child != null and is_instance_valid(child) and child is Node2D and child.has_signal("clicked"):
			var c_node := child as Node2D
			var d: float = c_node.global_position.distance_to(pos)
			if d <= best_d:
				best_d = d
				best = c_node
	return best

func _get_counter_pos() -> Vector2:
	if counter_pickup_point != null and is_instance_valid(counter_pickup_point):
		return counter_pickup_point.global_position
	var active_visual: CanvasItem = food_station_visual if _ready_order_type == 0 else drink_station_visual
	if active_visual != null and is_instance_valid(active_visual) and active_visual is Node2D:
		return (active_visual as Node2D).global_position
	return Vector2(640, 290)

func _get_customer_service_pos(customer: Node2D) -> Vector2:
	if customer == null or not is_instance_valid(customer):
		return Vector2.ZERO
	if customer.has_method("get_service_position"):
		return customer.call("get_service_position")
	var service_marker := customer.get_node_or_null("ServicePoint") as Node2D
	if service_marker != null and is_instance_valid(service_marker):
		return service_marker.global_position
	return customer.global_position

func _on_customer_reached_front(customer: Node2D, _queue_id: StringName = &"") -> void:
	if customer == null or not is_instance_valid(customer):
		return
	if customer.has_method("set_status"):
		customer.call("set_status", &"at_front")

func _go_take_order(customer: Node2D) -> void:
	if _level_ended or _petro_event_active or customer == null or not is_instance_valid(customer):
		return
	if _active_order_customer != null and is_instance_valid(_active_order_customer):
		return

	_unattended_timers.erase(customer)

	if owl_player == null:
		_take_order_and_spawn_now(customer)
		return

	var target_pos: Vector2 = _get_customer_service_pos(customer)
	if owl_player.has_method("is_near_point") and owl_player.call("is_near_point", target_pos):
		_take_order_and_spawn_now(customer)
		return

	_pending_station = null
	_pending_trash = null
	_pending_mask_customer = null
	_pending_customer = customer
	if owl_player.has_method("move_to"):
		owl_player.call("move_to", target_pos, &"take_order")

func _resolve_customer_order_type(customer: Node2D) -> int:
	if customer != null and is_instance_valid(customer):
		if _ready_orders_by_customer.has(customer):
			return int(_ready_orders_by_customer[customer])
		if _customer_orders.has(customer):
			return int(_customer_orders[customer])
		if customer.get("order_type") != null:
			return int(customer.get("order_type"))
	return 0

func _enqueue_order(customer: Node2D, order_type: int) -> void:
	if customer == null or not is_instance_valid(customer):
		return
	for entry in _order_queue:
		var raw_c: Variant = entry.get("customer")
		if raw_c != null and is_instance_valid(raw_c) and raw_c == customer and int(entry.get("order_type", -1)) == order_type:
			return
	_order_queue.append({
		"customer": customer,
		"order_type": order_type,
		"status": "ready"
	})

func _dequeue_order_for_customer(customer: Node2D, order_type: int = -1) -> void:
	for i in range(_order_queue.size() - 1, -1, -1):
		var entry: Dictionary = _order_queue[i]
		var raw_c: Variant = entry.get("customer")
		if raw_c == null or not is_instance_valid(raw_c):
			_order_queue.remove_at(i)
			continue
		var c_node := raw_c as Node2D
		var c_order: int = int(entry.get("order_type", -1))
		if c_node != null and (customer == null or c_node == customer) and (order_type == -1 or c_order == order_type):
			_order_queue.remove_at(i)

func _peek_next_ready_order() -> Dictionary:
	for i in range(_order_queue.size() - 1, -1, -1):
		var entry: Dictionary = _order_queue[i]
		var raw_c: Variant = entry.get("customer")
		if raw_c == null or not is_instance_valid(raw_c):
			_order_queue.remove_at(i)
			continue
		var c_node := raw_c as Node2D
		if c_node != null and _ready_orders_by_customer.has(c_node):
			return entry
	return {}

func _has_any_ready_order() -> bool:
	if not _peek_next_ready_order().is_empty():
		return true
	if _ready_order_customer != null and is_instance_valid(_ready_order_customer) and _ready_orders_by_customer.has(_ready_order_customer):
		return true
	var bad_keys: Array = []
	var found_valid: bool = false
	for k in _ready_orders_by_customer.keys():
		if k == null or not is_instance_valid(k):
			bad_keys.append(k)
			continue
		if k is Node2D and not found_valid:
			found_valid = true
	for bk in bad_keys:
		_ready_orders_by_customer.erase(bk)
	return found_valid

func _take_order_and_spawn_now(customer: Node2D) -> void:
	if _level_ended or customer == null or not is_instance_valid(customer):
		return
	if _active_order_customer != null and is_instance_valid(_active_order_customer):
		return

	_unattended_timers.erase(customer)
	var order_type: int = _resolve_customer_order_type(customer)
	_spawn_order_at_counter(customer, order_type)

func _spawn_order_at_counter(customer: Node2D, order_type: int) -> void:
	if customer == null or not is_instance_valid(customer):
		return
	_enqueue_order(customer, order_type)
	_ready_orders_by_customer[customer] = order_type
	_ready_order_customer = customer
	_ready_order_type = order_type
	_active_order_customer = null

	_set_station_visuals(order_type, true)

	_clear_pickup_visual_for_customer(customer)
	if pickup_item_scene != null:
		var inst := pickup_item_scene.instantiate() as Node2D
		if inst != null:
			inst.global_position = _get_counter_pos()
			if inst.has_method("setup_item"):
				inst.call("setup_item", order_type)
			add_child(inst)
			_pickup_visuals_by_customer[customer] = inst
			_pickup_visual = inst

	if customer.has_method("mark_order_ready"):
		customer.call("mark_order_ready")

func _go_pick_counter_order() -> void:
	if _level_ended or owl_player == null or not is_instance_valid(owl_player):
		return
	if _ready_order_customer == null or not is_instance_valid(_ready_order_customer) or not _ready_orders_by_customer.has(_ready_order_customer):
		var next_entry: Dictionary = _peek_next_ready_order()
		if not next_entry.is_empty():
			var raw_c: Variant = next_entry.get("customer")
			_ready_order_customer = (raw_c as Node2D) if (raw_c != null and is_instance_valid(raw_c)) else null
			_ready_order_type = int(next_entry.get("order_type", 0))
		else:
			for k in _ready_orders_by_customer.keys():
				if k != null and is_instance_valid(k) and k is Node2D:
					_ready_order_customer = k as Node2D
					_ready_order_type = int(_ready_orders_by_customer[k])
					break

	if _ready_order_customer == null or not is_instance_valid(_ready_order_customer):
		return

	var counter_pos: Vector2 = _get_counter_pos()
	if owl_player.has_method("is_near_point") and owl_player.call("is_near_point", counter_pos):
		_collect_counter_order()
		return

	_deliver_target_customer = _ready_order_customer
	_pending_customer = _ready_order_customer
	_pending_station = null
	_pending_trash = null
	_pending_mask_customer = null
	if owl_player.has_method("move_to"):
		owl_player.call("move_to", counter_pos, &"pick_counter_order")

func _go_deliver_held_order(customer: Node2D) -> void:
	if _level_ended or customer == null or not is_instance_valid(customer):
		return
	_deliver_target_customer = customer
	if owl_player == null:
		_deliver_order_to_customer(customer)
		return
	var deliver_pos: Vector2 = _get_customer_service_pos(customer)
	if owl_player.has_method("is_near_point") and owl_player.call("is_near_point", deliver_pos):
		_deliver_order_to_customer(customer)
		return
	_pending_customer = customer
	_pending_station = null
	_pending_trash = null
	_pending_mask_customer = null
	if owl_player.has_method("move_to"):
		owl_player.call("move_to", deliver_pos, &"deliver_order")

func _collect_counter_order() -> void:
	var target_cust: Node2D = _ready_order_customer
	if target_cust == null or not is_instance_valid(target_cust) or not _ready_orders_by_customer.has(target_cust):
		var next_entry: Dictionary = _peek_next_ready_order()
		if not next_entry.is_empty():
			var raw_c: Variant = next_entry.get("customer")
			target_cust = (raw_c as Node2D) if (raw_c != null and is_instance_valid(raw_c)) else null
		else:
			for k in _ready_orders_by_customer.keys():
				if k != null and is_instance_valid(k) and k is Node2D:
					target_cust = k as Node2D
					break

	if target_cust == null or not is_instance_valid(target_cust):
		_clear_all_pickup_visuals()
		_set_station_visuals(-1, false)
		_ready_order_customer = null
		return

	var picked_order_type: int = int(_ready_orders_by_customer.get(target_cust, _ready_order_type if _ready_order_type != -1 else _resolve_customer_order_type(target_cust)))
	_ready_order_type = picked_order_type
	_deliver_target_customer = target_cust

	if owl_player != null and is_instance_valid(owl_player) and owl_player.has_method("set_held_item"):
		var held_enum: int = 1 if picked_order_type == 0 else 2
		owl_player.call("set_held_item", held_enum)

	_clear_pickup_visual_for_customer(target_cust)
	_ready_orders_by_customer.erase(target_cust)

	var remaining_entry: Dictionary = _peek_next_ready_order()
	if not remaining_entry.is_empty():
		var raw_rem: Variant = remaining_entry.get("customer")
		_ready_order_customer = (raw_rem as Node2D) if (raw_rem != null and is_instance_valid(raw_rem)) else null
		_ready_order_type = int(remaining_entry.get("order_type", 0))
		_set_station_visuals(_ready_order_type, _ready_order_customer != null)
	elif _ready_orders_by_customer.is_empty():
		_set_station_visuals(-1, false)
		_ready_order_customer = null
	else:
		var found_next: bool = false
		for next_k in _ready_orders_by_customer.keys():
			if next_k != null and is_instance_valid(next_k) and next_k is Node2D:
				_ready_order_customer = next_k as Node2D
				_ready_order_type = int(_ready_orders_by_customer[next_k])
				_set_station_visuals(_ready_order_type, true)
				found_next = true
				break
		if not found_next:
			_set_station_visuals(-1, false)
			_ready_order_customer = null

	var deliver_pos: Vector2 = _get_customer_service_pos(target_cust)
	_pending_customer = target_cust
	if owl_player != null and is_instance_valid(owl_player) and owl_player.has_method("move_to"):
		owl_player.call("move_to", deliver_pos, &"deliver_order")

func _deliver_order_to_customer(customer: Node2D) -> void:
	var target: Node2D = customer
	if target == null or not is_instance_valid(target):
		target = _deliver_target_customer
	if target == null or not is_instance_valid(target):
		target = _ready_order_customer
	if target == null or not is_instance_valid(target):
		return

	var order_to_send: int = int(_ready_orders_by_customer.get(target, _ready_order_type if _ready_order_type != -1 else _resolve_customer_order_type(target)))

	if target.has_method("receive_order"):
		target.call("receive_order", order_to_send)

	if owl_player != null and is_instance_valid(owl_player) and owl_player.has_method("clear_held_item"):
		owl_player.call("clear_held_item")

	_customer_orders.erase(target)
	_ready_orders_by_customer.erase(target)
	_dequeue_order_for_customer(target, order_to_send)
	_clear_pickup_visual_for_customer(target)

	if queue_manager != null and is_instance_valid(queue_manager) and queue_manager.has_method("remove_customer"):
		queue_manager.call("remove_customer", target)

	if target == _ready_order_customer:
		_ready_order_customer = null
		_ready_order_type = -1
		var next_entry: Dictionary = _peek_next_ready_order()
		if not next_entry.is_empty():
			var raw_next: Variant = next_entry.get("customer")
			_ready_order_customer = (raw_next as Node2D) if (raw_next != null and is_instance_valid(raw_next)) else null
			_ready_order_type = int(next_entry.get("order_type", 0))
			_set_station_visuals(_ready_order_type, _ready_order_customer != null)
		elif _ready_orders_by_customer.is_empty():
			_set_station_visuals(-1, false)

	if target == _deliver_target_customer:
		_deliver_target_customer = null

func _on_owl_arrived_at_goal(goal: StringName) -> void:
	if _level_ended:
		return
	match goal:
		&"take_order":
			if _pending_customer != null and is_instance_valid(_pending_customer):
				_take_order_and_spawn_now(_pending_customer)
			_pending_customer = null
		&"pick_counter_order":
			_collect_counter_order()
			_pending_customer = null
		&"deliver_order":
			var to_deliver: Node2D = _pending_customer if (_pending_customer != null and is_instance_valid(_pending_customer)) else _deliver_target_customer
			_deliver_order_to_customer(to_deliver)
			_pending_customer = null
		&"clean_trash":
			var target_trash: Node2D = _pending_trash
			_pending_trash = null
			if target_trash != null and is_instance_valid(target_trash):
				_start_cleaning_trash(target_trash)
		&"refill_masks":
			_refill_masks_now()
		&"give_mask":
			var mask_cust: Node2D = _pending_mask_customer
			_pending_mask_customer = null
			if mask_cust != null and is_instance_valid(mask_cust):
				_give_mask_now(mask_cust)
		&"evict_customer_petro":
			var evict_c: Node2D = _petro_current_evict_customer if (_petro_current_evict_customer != null and is_instance_valid(_petro_current_evict_customer)) else _pending_customer
			_pending_customer = null
			_petro_current_evict_customer = null
			if evict_c != null and is_instance_valid(evict_c):
				_send_customer_walking_out(evict_c)
		&"assign_customer":
			if _pending_customer != null and is_instance_valid(_pending_customer):
				_assign_customer_to_queue(_pending_customer)
			_pending_customer = null
		&"pick_station_item":
			if _pending_station != null and is_instance_valid(_pending_station):
				_pending_station.call("collect_by_owl", owl_player)
			_pending_station = null

func _clear_pickup_visual_for_customer(customer: Node2D) -> void:
	if customer != null and _pickup_visuals_by_customer.has(customer):
		var vis: Variant = _pickup_visuals_by_customer[customer]
		if vis != null and is_instance_valid(vis) and vis is Node2D:
			(vis as Node2D).queue_free()
		_pickup_visuals_by_customer.erase(customer)

func _clear_all_pickup_visuals() -> void:
	for k in _pickup_visuals_by_customer.keys():
		var vis: Variant = _pickup_visuals_by_customer[k]
		if vis != null and is_instance_valid(vis) and vis is Node2D:
			(vis as Node2D).queue_free()
	_pickup_visuals_by_customer.clear()
	if _pickup_visual != null and is_instance_valid(_pickup_visual):
		_pickup_visual.queue_free()
	_pickup_visual = null

func spawn_test_customer() -> void:
	if _level_ended or _petro_event_active:
		return
	if customer_scene == null:
		push_warning("Main: no se encontró customer_scene.")
		return

	var start_pos: Vector2 = spawn_point.global_position if spawn_point != null else Vector2(160, 460)
	if _is_spawn_spot_occupied(start_pos):
		return

	var customer := customer_scene.instantiate() as Node2D
	if customer == null:
		return

	var c_type: int = _spawn_index % 3
	var o_type: int = 1 if force_drink_on_spawn else (_spawn_index % 2)
	_spawn_index += 1

	_customer_orders[customer] = o_type

	customer.global_position = start_pos
	customer.visible = true
	add_child(customer)
	_register_customer_origin(customer, start_pos)
	_register_unattended_customer(customer)

	if customer.has_method("setup"):
		customer.call("setup", c_type, o_type)
	else:
		customer.set("customer_type", c_type)
		customer.set("order_type", o_type)

	if customer.has_method("set_order_type"):
		customer.call("set_order_type", o_type)

	if _gaseada_active and customer.has_method("set_patience_drain_multiplier"):
		customer.call("set_patience_drain_multiplier", gaseada_patience_multiplier)

	_connect_customer(customer)

func request_pick_from_station(station: Node2D) -> void:
	if _level_ended or station == null or not is_instance_valid(station):
		return
	if owl_player == null:
		station.call("collect_by_owl", null)
		return
	var target_pos: Vector2 = station.global_position
	if owl_player.has_method("is_near_point") and owl_player.call("is_near_point", target_pos):
		station.call("collect_by_owl", owl_player)
		return
	_pending_customer = null
	_pending_station = station
	_pending_trash = null
	_pending_mask_customer = null
	if owl_player.has_method("move_to"):
		owl_player.call("move_to", target_pos, &"pick_station_item")

func _connect_customer(customer: Node2D) -> void:
	if customer == null or not is_instance_valid(customer):
		return
	if customer.has_signal("clicked") and not customer.clicked.is_connected(_on_customer_clicked):
		customer.clicked.connect(_on_customer_clicked)
	if customer.has_signal("patience_depleted") and not customer.patience_depleted.is_connected(_on_customer_patience_depleted):
		customer.patience_depleted.connect(_on_customer_patience_depleted)
	if customer.has_signal("served_finished") and not customer.served_finished.is_connected(_on_customer_served_finished):
		customer.served_finished.connect(_on_customer_served_finished)
	if customer.has_signal("order_scored") and not customer.order_scored.is_connected(_on_customer_order_scored):
		customer.order_scored.connect(_on_customer_order_scored)

func _on_customer_clicked(customer: Node2D) -> void:
	if _level_ended or customer == null or not is_instance_valid(customer):
		return

	if _petro_event_active and not _petro_arrived_and_ordered and not _is_petro_customer(customer):
		_request_petro_evict_customer(customer)
		return

	if _gaseada_active and _owl_has_masks() and _is_customer_eligible_for_mask(customer):
		_go_give_mask_to_customer(customer)
		return

	if _owl_held_item() != 0 and _deliver_target_customer == customer:
		_go_deliver_held_order(customer)
		return

	var stage: Variant = customer.get("order_stage")
	var st: Variant = customer.get("state")

	if stage == &"ready" and _ready_orders_by_customer.has(customer):
		_ready_order_customer = customer
		_ready_order_type = int(_ready_orders_by_customer[customer])
		_deliver_target_customer = customer
		_set_station_visuals(_ready_order_type, true)
		_go_pick_counter_order()
		return

	if (st == 2 or st == 1) and (stage == null or stage == &"" or stage == &"none"):
		_go_take_order(customer)
		return

	if st == 0:
		_assign_customer_to_queue(customer)

func _assign_customer_to_queue(customer: Node2D) -> void:
	if customer != null and is_instance_valid(customer) and queue_manager != null and is_instance_valid(queue_manager) and queue_manager.has_method("try_add_customer"):
		queue_manager.call("try_add_customer", customer)

func _cleanup_customer_tracking(customer: Node2D) -> void:
	if customer == null:
		return
	_unattended_timers.erase(customer)
	_customer_orders.erase(customer)
	_customer_origins.erase(customer)
	_ready_orders_by_customer.erase(customer)
	_dequeue_order_for_customer(customer)
	_clear_pickup_visual_for_customer(customer)
	_petro_evict_queue.erase(customer)
	if _petro_current_evict_customer == customer:
		_petro_current_evict_customer = null
	if _pending_customer == customer:
		_pending_customer = null
	if _pending_mask_customer == customer:
		_pending_mask_customer = null
	if _deliver_target_customer == customer:
		_deliver_target_customer = null
	if _active_order_customer == customer:
		_active_order_customer = null
	if _ready_order_customer == customer:
		_ready_order_customer = null
		_ready_order_type = -1
		var next_entry: Dictionary = _peek_next_ready_order()
		if not next_entry.is_empty():
			var raw_next: Variant = next_entry.get("customer")
			_ready_order_customer = (raw_next as Node2D) if (raw_next != null and is_instance_valid(raw_next)) else null
			_ready_order_type = int(next_entry.get("order_type", 0))
			_set_station_visuals(_ready_order_type, _ready_order_customer != null)
		elif _ready_orders_by_customer.is_empty():
			_set_station_visuals(-1, false)
	if queue_manager != null and is_instance_valid(queue_manager) and queue_manager.has_method("remove_customer"):
		queue_manager.call("remove_customer", customer)

func _on_customer_patience_depleted(customer: Node2D) -> void:
	_cleanup_customer_tracking(customer)

func _on_customer_served_finished(customer: Node2D) -> void:
	_cleanup_customer_tracking(customer)
