extends Node2D

signal clicked(customer: Node2D)
signal patience_depleted(customer: Node2D)
signal reached_queue_slot(customer: Node2D)
signal served_finished(customer: Node2D)
signal order_scored(customer: Node2D, points: int)

enum CustomerType { RUSHING, NORMAL, PROFESSOR }
enum OrderType { FOOD, DRINK }
enum State { WAITING_FOR_CLICK, MOVING_TO_QUEUE, WAITING_IN_QUEUE, SERVED, LEAVING }

@export var customer_type: CustomerType = CustomerType.NORMAL
@export var order_type: OrderType = OrderType.FOOD
@export var max_patience: float = 100.0
@export var served_duration: float = 1.2

@export_group("Patience Bar Position")
@export var sync_patience_bar_layout: bool = true
@export var patience_bar_offset: Vector2 = Vector2(0.0, -76.0)
@export var patience_bar_size: Vector2 = Vector2(64.0, 16.0)

@export_group("Score / Speed Bonus")
@export var max_points: int = 100
@export var min_points: int = 20
@export var time_to_lose_points: float = 25.0

@export_group("Patience Countdown Speed (por segundo)")
@export var rushing_patience_drain: float = 4.5
@export var normal_patience_drain: float = 5.0
@export var professor_patience_drain: float = 12.0

@export_group("Movement Speeds")
@export var rushing_move_speed: float = 190.0
@export var normal_move_speed: float = 190.0
@export var professor_move_speed: float = 180.0

@export_group("Customer Animations (walk / idle / happy)")
@export var walk_anim: StringName = &"walk"
@export var wait_anim: StringName = &"idle"
@export var served_anim: StringName = &"happy"
@export var professor_sprite_frames: SpriteFrames
@export var professor_anim_prefix: String = "prof_"

@export_group("Order Bubble (NUBE_POLLO / NUBE_DRINK)")
@export var pollo_anim_name: StringName = &"NUBE_POLLO"
@export var drink_anim_name: StringName = &"NUBE_DRINK"
@export var nube_pollo_texture: Texture2D
@export var nube_drink_texture: Texture2D

@export_group("Type / Urgency Indicators")
@export var rushing_icon: Texture2D
@export var professor_icon: Texture2D
@export var exclamation_anim_name: StringName = &"default"

@export_group("Gas Mask Indicator")
@export var mask_above_offset: Vector2 = Vector2(0.0, -104.0)
@export var mask_icon_scale: float = 0.2296875

@onready var body_sprite: AnimatedSprite2D = _find_body_sprite()
@onready var order_bubble_node: Node = _find_order_bubble_node()
@onready var exclamation_node: Node = _find_exclamation_node()
@onready var patience_bar: ProgressBar = get_node_or_null("PatienceBar") as ProgressBar
@onready var click_area: Area2D = get_node_or_null("ClickArea") as Area2D

var patience: float = 100.0
var state: State = State.WAITING_FOR_CLICK
var order_stage: StringName = &"none" # &"none", &"preparing", &"ready", &"served"
var has_mask: bool = false
var patience_drain_multiplier: float = 1.0

var _route_points: Array[Vector2] = []
var target_slot_pos: Vector2 = Vector2.ZERO
var assigned_queue_id: StringName = &""
var assigned_slot_index: int = -1
var _served_timer: float = 0.0
var _elapsed_order_time: float = 0.0
var _default_sprite_frames: SpriteFrames
var _mask_visual_node: CanvasItem = null
var _spawn_origin: Vector2 = Vector2.ZERO
var _has_spawn_origin: bool = false
var _exit_target_pos: Vector2 = Vector2.ZERO
var _has_exit_target: bool = false

func _find_body_sprite() -> AnimatedSprite2D:
	for node_name in ["BodySprite", "AnimatedSprite2D", "SpriteAnim", "AnimSprite"]:
		var found := get_node_or_null(node_name) as AnimatedSprite2D
		if found != null:
			return found
	for child in get_children():
		if child is AnimatedSprite2D:
			return child as AnimatedSprite2D
	return null

func _find_order_bubble_node() -> Node:
	for node_name in ["OrderBubble", "Bubble", "OrderCloud", "Nube"]:
		var found := get_node_or_null(node_name)
		if found != null:
			return found
	return null

func _find_exclamation_node() -> Node:
	for node_name in ["Exclamation", "ExclamationMark", "UrgencyIcon", "AlertIcon"]:
		var found := get_node_or_null(node_name)
		if found != null:
			return found
	return null

func _find_mask_visual_node() -> CanvasItem:
	for node_name in ["MaskIcon", "GasMask", "MaskSprite", "Mask"]:
		var found := get_node_or_null(node_name) as CanvasItem
		if found != null:
			return found
	return null

func _position_patience_bar_above_customer() -> void:
	if not sync_patience_bar_layout:
		return
	if patience_bar == null or not is_instance_valid(patience_bar):
		return

	patience_bar.set_anchors_preset(Control.PRESET_TOP_LEFT)
	var bar_w: float = patience_bar_size.x if patience_bar_size.x > 0.0 else 64.0
	var bar_h: float = patience_bar_size.y if patience_bar_size.y > 0.0 else 16.0
	patience_bar.custom_minimum_size = Vector2(bar_w, bar_h)
	patience_bar.set_size(Vector2(bar_w, bar_h))
	patience_bar.pivot_offset = Vector2.ZERO

	var target_x: float = -bar_w * 0.5 + patience_bar_offset.x
	var target_y: float = patience_bar_offset.y
	patience_bar.set_position(Vector2(target_x, target_y))

func _compute_mask_position_above_customer() -> Vector2:
	return mask_above_offset

func set_spawn_origin(origin_pos: Vector2) -> void:
	_spawn_origin = origin_pos
	_has_spawn_origin = true

func get_spawn_origin() -> Vector2:
	return _spawn_origin if _has_spawn_origin else global_position

func _cache_default_frames() -> void:
	if body_sprite == null:
		body_sprite = _find_body_sprite()
	if body_sprite != null and _default_sprite_frames == null and body_sprite.sprite_frames != null:
		if customer_type != CustomerType.PROFESSOR or body_sprite.sprite_frames != professor_sprite_frames:
			_default_sprite_frames = body_sprite.sprite_frames

func _ready() -> void:
	if not _has_spawn_origin:
		_spawn_origin = global_position
		_has_spawn_origin = true

	_cache_default_frames()
	_mask_visual_node = _find_mask_visual_node()
	patience = max_patience
	_elapsed_order_time = 0.0
	_position_patience_bar_above_customer()
	if patience_bar != null:
		patience_bar.max_value = max_patience
		patience_bar.value = patience
		patience_bar.visible = true

	_apply_sprite_frames_for_type()
	_refresh_visuals()
	_update_body_animation()

	if click_area != null:
		click_area.input_pickable = true
		if not click_area.input_event.is_connected(_on_click_area_input_event):
			click_area.input_event.connect(_on_click_area_input_event)

func setup(p_type: int, p_order: int) -> void:
	_cache_default_frames()
	if not _has_spawn_origin:
		_spawn_origin = global_position
		_has_spawn_origin = true
	customer_type = p_type as CustomerType
	order_type = p_order as OrderType
	order_stage = &"none"
	has_mask = false
	patience_drain_multiplier = 1.0
	_elapsed_order_time = 0.0
	_position_patience_bar_above_customer()
	_apply_sprite_frames_for_type()
	_refresh_visuals()
	_update_body_animation()

func set_custom_sprite_frames(frames: SpriteFrames) -> void:
	_cache_default_frames()
	if frames != null:
		professor_sprite_frames = frames
	if body_sprite != null and frames != null:
		body_sprite.sprite_frames = frames
	_update_body_animation()

func set_order_type(p_order: int) -> void:
	order_type = p_order as OrderType
	_update_order_bubble()

func set_depth_layer(layer_z: int) -> void:
	z_as_relative = false
	z_index = layer_z

func mark_order_preparing() -> void:
	order_stage = &"preparing"

func mark_order_ready() -> void:
	order_stage = &"ready"

func walk_to(dest_pos: Vector2) -> void:
	_exit_target_pos = dest_pos
	_has_exit_target = true
	_route_points.clear()
	state = State.LEAVING
	order_stage = &"none"
	_update_order_bubble()
	_update_type_indicator()
	_refresh_mask_visual()
	if patience_bar != null:
		patience_bar.visible = false
	_update_body_animation(dest_pos.x - global_position.x)

func walk_back_to_origin() -> void:
	walk_to(get_spawn_origin())

func set_has_mask(enabled: bool, mask_tex: Texture2D = null) -> void:
	has_mask = enabled
	if _mask_visual_node == null and enabled and mask_tex != null:
		var spr := Sprite2D.new()
		spr.name = "MaskIcon"
		spr.texture = mask_tex
		spr.scale = Vector2(mask_icon_scale, mask_icon_scale)
		spr.z_index = 4
		add_child(spr)
		_mask_visual_node = spr
	elif _mask_visual_node != null:
		if mask_tex != null and _mask_visual_node is Sprite2D:
			(_mask_visual_node as Sprite2D).texture = mask_tex
		if _mask_visual_node is Node2D:
			(_mask_visual_node as Node2D).scale = Vector2(mask_icon_scale, mask_icon_scale)

	if _mask_visual_node != null and _mask_visual_node is Node2D:
		(_mask_visual_node as Node2D).position = _compute_mask_position_above_customer()

	_refresh_mask_visual()

func set_patience_drain_multiplier(mult: float) -> void:
	patience_drain_multiplier = maxf(0.1, mult)

func _refresh_mask_visual() -> void:
	if _mask_visual_node != null and is_instance_valid(_mask_visual_node):
		if _mask_visual_node is Node2D:
			(_mask_visual_node as Node2D).scale = Vector2(mask_icon_scale, mask_icon_scale)
			(_mask_visual_node as Node2D).position = _compute_mask_position_above_customer()
		_mask_visual_node.visible = has_mask and (state not in [State.SERVED, State.LEAVING])

func _apply_sprite_frames_for_type() -> void:
	if body_sprite == null:
		body_sprite = _find_body_sprite()
	if body_sprite == null:
		return
	if customer_type == CustomerType.PROFESSOR:
		if professor_sprite_frames != null:
			body_sprite.sprite_frames = professor_sprite_frames
		elif _default_sprite_frames != null:
			body_sprite.sprite_frames = _default_sprite_frames
	elif _default_sprite_frames != null:
		body_sprite.sprite_frames = _default_sprite_frames

func _get_patience_drain_rate() -> float:
	match customer_type:
		CustomerType.PROFESSOR:
			return professor_patience_drain
		CustomerType.RUSHING:
			return rushing_patience_drain
		_:
			return normal_patience_drain

func _get_current_move_speed() -> float:
	match customer_type:
		CustomerType.PROFESSOR:
			return professor_move_speed
		CustomerType.RUSHING:
			return rushing_move_speed
		_:
			return normal_move_speed

func _calculate_earned_points() -> int:
	if time_to_lose_points <= 0.0:
		return max_points
	var progress: float = clampf(_elapsed_order_time / time_to_lose_points, 0.0, 1.0)
	var exact_points: float = lerpf(float(max_points), float(min_points), progress)
	return maxi(min_points, int(round(exact_points)))

func _refresh_visuals() -> void:
	_update_order_bubble()
	_update_type_indicator()
	_refresh_mask_visual()

func _update_order_bubble() -> void:
	if order_bubble_node == null:
		return

	var should_show: bool = state not in [State.SERVED, State.LEAVING]
	var is_food: bool = (order_type == OrderType.FOOD)

	if order_bubble_node is AnimatedSprite2D:
		var anim_bubble := order_bubble_node as AnimatedSprite2D
		anim_bubble.visible = should_show
		if not should_show:
			return

		var target_anim: StringName = pollo_anim_name if is_food else drink_anim_name
		if anim_bubble.sprite_frames != null and anim_bubble.sprite_frames.has_animation(target_anim):
			if anim_bubble.animation != target_anim or not anim_bubble.is_playing():
				anim_bubble.play(target_anim)
		return

	if order_bubble_node is Sprite2D:
		var sprite_bubble := order_bubble_node as Sprite2D
		var chosen_tex: Texture2D = nube_pollo_texture if is_food else nube_drink_texture
		if chosen_tex != null:
			sprite_bubble.texture = chosen_tex
		sprite_bubble.visible = should_show and (sprite_bubble.texture != null)
		return

	if order_bubble_node is CanvasItem:
		(order_bubble_node as CanvasItem).visible = should_show

func _update_type_indicator() -> void:
	if exclamation_node == null:
		return

	var active_state: bool = state not in [State.SERVED, State.LEAVING]
	var show_badge: bool = active_state and (customer_type in [CustomerType.RUSHING, CustomerType.PROFESSOR])

	if exclamation_node is Sprite2D:
		var spr := exclamation_node as Sprite2D
		if customer_type == CustomerType.PROFESSOR and professor_icon != null:
			spr.texture = professor_icon
		elif customer_type == CustomerType.RUSHING and rushing_icon != null:
			spr.texture = rushing_icon
		spr.visible = show_badge and (spr.texture != null)
		return

	if exclamation_node is AnimatedSprite2D:
		var anim := exclamation_node as AnimatedSprite2D
		anim.visible = show_badge
		if show_badge and anim.sprite_frames != null and anim.sprite_frames.has_animation(exclamation_anim_name):
			anim.play(exclamation_anim_name)
		return

	if exclamation_node is CanvasItem:
		(exclamation_node as CanvasItem).visible = show_badge

func _resolve_body_anim_name(base_anim: StringName) -> StringName:
	if body_sprite == null or body_sprite.sprite_frames == null:
		return base_anim

	var sf: SpriteFrames = body_sprite.sprite_frames
	if customer_type == CustomerType.PROFESSOR and professor_anim_prefix != "":
		var prefixed := StringName(professor_anim_prefix + String(base_anim))
		if sf.has_animation(prefixed):
			return prefixed

	if sf.has_animation(base_anim):
		return base_anim

	for fallback_name in [&"walk", &"idle", &"default"]:
		if sf.has_animation(fallback_name):
			return fallback_name

	var all_anims: PackedStringArray = sf.get_animation_names()
	return StringName(all_anims[0]) if all_anims.size() > 0 else base_anim

func _update_body_animation(move_dir_x: float = 0.0) -> void:
	if body_sprite == null:
		body_sprite = _find_body_sprite()
	if body_sprite == null or body_sprite.sprite_frames == null:
		return

	if abs(move_dir_x) > 0.5:
		body_sprite.flip_h = move_dir_x < 0.0

	var desired_base: StringName
	match state:
		State.MOVING_TO_QUEUE, State.LEAVING:
			desired_base = walk_anim
		State.SERVED:
			desired_base = served_anim
		_:
			desired_base = wait_anim

	var desired: StringName = _resolve_body_anim_name(desired_base)
	if body_sprite.sprite_frames.has_animation(desired):
		if body_sprite.animation != desired or not body_sprite.is_playing():
			body_sprite.play(desired)

func _on_click_area_input_event(_viewport: Node, event: InputEvent, _shape_idx: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if state in [State.WAITING_FOR_CLICK, State.WAITING_IN_QUEUE, State.MOVING_TO_QUEUE]:
			get_viewport().set_input_as_handled()
			clicked.emit(self)

func set_queue_route(route: Array[Vector2], queue_id: StringName, slot_index: int) -> void:
	assigned_queue_id = queue_id
	assigned_slot_index = slot_index
	_route_points = route.duplicate()
	if _route_points.is_empty():
		target_slot_pos = global_position
		state = State.WAITING_IN_QUEUE
		_update_body_animation()
		_update_order_bubble()
		_refresh_mask_visual()
		reached_queue_slot.emit(self)
		return

	target_slot_pos = _route_points[_route_points.size() - 1]
	state = State.MOVING_TO_QUEUE
	_update_order_bubble()
	_refresh_mask_visual()
	_update_body_animation(_route_points[0].x - global_position.x)

func assign_queue_slot(slot_pos: Vector2, queue_id: StringName, slot_index: int) -> void:
	var single_route: Array[Vector2] = [slot_pos]
	set_queue_route(single_route, queue_id, slot_index)

func update_slot_position(slot_pos: Vector2, new_slot_index: int) -> void:
	assigned_slot_index = new_slot_index
	if state == State.MOVING_TO_QUEUE and not _route_points.is_empty():
		_route_points[_route_points.size() - 1] = slot_pos
		target_slot_pos = slot_pos
	else:
		var single_route: Array[Vector2] = [slot_pos]
		set_queue_route(single_route, assigned_queue_id, new_slot_index)

func receive_order(delivered_order: int) -> bool:
	if state in [State.SERVED, State.LEAVING]:
		return false
	if delivered_order != int(order_type):
		return false

	var points: int = _calculate_earned_points()
	state = State.SERVED
	order_stage = &"served"
	_served_timer = served_duration
	_update_order_bubble()
	_refresh_mask_visual()
	if patience_bar != null:
		patience_bar.visible = false
	_update_type_indicator()
	_update_body_animation()
	order_scored.emit(self, points)
	return true

func _process(delta: float) -> void:
	_position_patience_bar_above_customer()
	_refresh_mask_visual()

	if state == State.LEAVING and _has_exit_target:
		var diff: Vector2 = _exit_target_pos - global_position
		var step: float = _get_current_move_speed() * delta
		if diff.length() <= step:
			global_position = _exit_target_pos
			_has_exit_target = false
			queue_free()
		else:
			global_position += diff.normalized() * step
			_update_body_animation(diff.x)
		return

	if state in [State.WAITING_FOR_CLICK, State.MOVING_TO_QUEUE, State.WAITING_IN_QUEUE]:
		_elapsed_order_time += delta
		var drain: float = _get_patience_drain_rate() * patience_drain_multiplier
		patience = max(0.0, patience - drain * delta)
		if patience_bar != null:
			patience_bar.value = patience

		if patience <= 0.0:
			state = State.LEAVING
			_update_order_bubble()
			_update_type_indicator()
			_refresh_mask_visual()
			patience_depleted.emit(self)
			queue_free()
			return

	if state == State.MOVING_TO_QUEUE:
		if _route_points.is_empty():
			state = State.WAITING_IN_QUEUE
			_update_body_animation()
			reached_queue_slot.emit(self)
			return

		var current_waypoint: Vector2 = _route_points[0]
		var diff: Vector2 = current_waypoint - global_position
		var step: float = _get_current_move_speed() * delta

		if diff.length() <= step:
			global_position = current_waypoint
			_route_points.remove_at(0)
			if _route_points.is_empty():
				state = State.WAITING_IN_QUEUE
				_update_body_animation()
				reached_queue_slot.emit(self)
			else:
				_update_body_animation(_route_points[0].x - global_position.x)
		else:
			global_position += diff.normalized() * step
			_update_body_animation(diff.x)
		return

	if state == State.SERVED:
		_served_timer -= delta
		if _served_timer <= 0.0:
			state = State.LEAVING
			served_finished.emit(self)
			if not _has_exit_target:
				queue_free()
