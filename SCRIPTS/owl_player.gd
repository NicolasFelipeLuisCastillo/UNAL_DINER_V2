extends Node2D

signal arrived_at_goal(goal: StringName)
signal clean_animation_finished
signal masks_changed(new_count: int, max_count: int)

enum HeldItem { NONE, FOOD, DRINK }

@export var move_speed: float = 240.0
@export var arrival_distance: float = 18.0
@export var nav_agent: NavigationAgent2D

@export_group("Movement Animations")
@export var idle_anim: StringName = &"idle"
@export var walk_anim: StringName = &"walk"
@export var clean_anim: StringName = &"cleaning"
@export var clean_duration: float = 1.6

@export_group("Owl Held Item Visuals")
@export var owl_sprite: Sprite2D
@export var owl_anim_sprite: AnimatedSprite2D
@export var idle_texture: Texture2D
@export var holding_food_texture: Texture2D
@export var holding_drink_texture: Texture2D

@export_subgroup("Food Animations")
@export var walk_food_anim: StringName = &"walk_food"
@export var idle_food_anim: StringName = &"idle_food"

@export_subgroup("Drink Animations")
@export var walk_drink_anim: StringName = &"walk_drink"
@export var idle_drink_anim: StringName = &"idle_drink"

@export_group("Gas Mask Event")
@export var max_masks: int = 3
@export var starting_masks: int = 0

var held_item: HeldItem = HeldItem.NONE
var mask_count: int = 0

var _has_target: bool = false
var _is_cleaning: bool = false
var _raw_target: Vector2 = Vector2.ZERO
var _nav_target: Vector2 = Vector2.ZERO
var _current_goal: StringName = &""
var _path_synced: bool = false
var _physics_frames: int = 0
var _clean_token: int = 0

func _ready() -> void:
	if nav_agent == null:
		nav_agent = get_node_or_null("NavigationAgent2D") as NavigationAgent2D
	if owl_sprite == null:
		owl_sprite = get_node_or_null("Sprite2D") as Sprite2D
	if owl_anim_sprite == null:
		owl_anim_sprite = _find_animated_sprite()
	if idle_texture == null and owl_sprite != null:
		idle_texture = owl_sprite.texture

	if nav_agent != null:
		nav_agent.path_desired_distance = 8.0
		nav_agent.target_desired_distance = max(8.0, arrival_distance)
		if not nav_agent.navigation_finished.is_connected(_on_nav_finished):
			nav_agent.navigation_finished.connect(_on_nav_finished)

	mask_count = clampi(starting_masks, 0, max_masks)
	_refresh_visuals(false)
	masks_changed.emit(mask_count, max_masks)

func _find_animated_sprite() -> AnimatedSprite2D:
	for child in get_children():
		if child is AnimatedSprite2D:
			return child as AnimatedSprite2D
	return null

func _get_nav_map() -> RID:
	if nav_agent != null:
		var agent_map: RID = nav_agent.get_navigation_map()
		if agent_map.is_valid():
			return agent_map
	return get_world_2d().navigation_map

func _is_nav_ready() -> bool:
	var nav_map: RID = _get_nav_map()
	return nav_map.is_valid() and NavigationServer2D.map_get_iteration_id(nav_map) > 0

func _closest_nav_point(point: Vector2) -> Vector2:
	if not _is_nav_ready():
		return point
	var closest: Vector2 = NavigationServer2D.map_get_closest_point(_get_nav_map(), point)
	return closest if closest != Vector2.ZERO else point

func _sync_nav_target() -> void:
	if not _is_nav_ready():
		return
	_nav_target = _closest_nav_point(_raw_target)
	if nav_agent != null:
		nav_agent.target_position = _nav_target
	_path_synced = true

func is_near_point(point: Vector2) -> bool:
	var target_on_nav: Vector2 = _closest_nav_point(point) if _is_nav_ready() else point
	return global_position.distance_to(target_on_nav) <= max(arrival_distance, 22.0)

func move_to(point: Vector2, goal: StringName = &"") -> void:
	_is_cleaning = false
	_raw_target = point
	_current_goal = goal
	_has_target = true
	_path_synced = false
	_physics_frames = 0

	if _is_nav_ready():
		_sync_nav_target()
	else:
		_nav_target = point

	var dir_x: float = _nav_target.x - global_position.x
	if abs(dir_x) > 0.5:
		_set_flip_h(dir_x < 0.0)

	_refresh_visuals(true)

func stop_movement() -> void:
	_has_target = false
	_is_cleaning = false
	_clean_token += 1
	_current_goal = &""
	_path_synced = false
	_physics_frames = 0
	if nav_agent != null and _is_nav_ready():
		nav_agent.target_position = global_position
	_refresh_visuals(false)

func _resolve_clean_duration(override_duration: float) -> float:
	if override_duration > 0.0:
		return override_duration
	if clean_duration > 0.0:
		return clean_duration
	if owl_anim_sprite != null and owl_anim_sprite.sprite_frames != null:
		var sf: SpriteFrames = owl_anim_sprite.sprite_frames
		var anim_name: StringName = _find_existing_anim(sf, [clean_anim, &"cleaning", &"clean"], &"")
		if anim_name != &"" and sf.has_animation(anim_name):
			var count: int = sf.get_frame_count(anim_name)
			var fps: float = sf.get_animation_speed(anim_name)
			if count > 0 and fps > 0.0:
				return float(count) / fps
	return 1.6

func play_clean_animation(duration: float = -1.0) -> float:
	_has_target = false
	_is_cleaning = true
	_clean_token += 1
	var token: int = _clean_token
	var total_time: float = _resolve_clean_duration(duration)

	_refresh_visuals(false)
	if owl_anim_sprite != null and owl_anim_sprite.sprite_frames != null:
		var sf: SpriteFrames = owl_anim_sprite.sprite_frames
		var target_anim: StringName = _find_existing_anim(sf, [clean_anim, &"cleaning", &"clean"], idle_anim)
		if sf.has_animation(target_anim):
			owl_anim_sprite.stop()
			owl_anim_sprite.play(target_anim)

	var timer := get_tree().create_timer(total_time, false)
	timer.timeout.connect(_on_clean_timer_timeout.bind(token), CONNECT_ONE_SHOT)
	return total_time

func _on_clean_timer_timeout(token: int) -> void:
	_on_clean_anim_finished(token)

func _on_clean_anim_finished(token: int) -> void:
	if not is_inside_tree() or token != _clean_token:
		return
	_is_cleaning = false
	_refresh_visuals(_has_target)
	clean_animation_finished.emit()

func get_mask_count() -> int:
	return mask_count

func has_masks() -> bool:
	return mask_count > 0

func is_masks_full() -> bool:
	return mask_count >= max_masks

func refill_masks(amount: int = -1) -> void:
	if amount < 0:
		mask_count = max_masks
	else:
		mask_count = clampi(mask_count + amount, 0, max_masks)
	masks_changed.emit(mask_count, max_masks)

func consume_mask() -> bool:
	if mask_count <= 0:
		return false
	mask_count -= 1
	masks_changed.emit(mask_count, max_masks)
	return true

func set_held_item(item: int) -> void:
	held_item = item as HeldItem
	_refresh_visuals(_has_target)

func clear_held_item() -> void:
	held_item = HeldItem.NONE
	_refresh_visuals(_has_target)

func has_held_item() -> bool:
	return held_item != HeldItem.NONE

func _set_flip_h(flip: bool) -> void:
	if owl_sprite != null:
		owl_sprite.flip_h = flip
	if owl_anim_sprite != null:
		owl_anim_sprite.flip_h = flip

func _find_existing_anim(sf: SpriteFrames, candidates: Array[StringName], fallback: StringName) -> StringName:
	for anim_name in candidates:
		if anim_name != &"" and sf.has_animation(anim_name):
			return anim_name
	if fallback != &"" and sf.has_animation(fallback):
		return fallback
	var anim_list: PackedStringArray = sf.get_animation_names()
	return StringName(anim_list[0]) if anim_list.size() > 0 else fallback

func _resolve_anim_name(is_moving: bool) -> StringName:
	if owl_anim_sprite == null or owl_anim_sprite.sprite_frames == null:
		return walk_anim if is_moving else idle_anim

	var sf: SpriteFrames = owl_anim_sprite.sprite_frames

	if _is_cleaning:
		var clean_candidates: Array[StringName] = [
			clean_anim,
			&"cleaning",
			&"clean",
			&"sweep",
			&"mop",
			&"work",
			idle_anim
		]
		return _find_existing_anim(sf, clean_candidates, idle_anim)

	match held_item:
		HeldItem.FOOD:
			if is_moving:
				var walk_food_candidates: Array[StringName] = [
					walk_food_anim,
					&"walk_food",
					&"carry_food_walk",
					&"walk_pollo",
					&"carry_food"
				]
				return _find_existing_anim(sf, walk_food_candidates, walk_anim)
			else:
				var idle_food_candidates: Array[StringName] = [
					idle_food_anim,
					&"idle_food",
					&"carry_food_idle",
					&"idle_pollo",
					&"carry_food"
				]
				return _find_existing_anim(sf, idle_food_candidates, idle_anim)

		HeldItem.DRINK:
			if is_moving:
				var walk_drink_candidates: Array[StringName] = [
					walk_drink_anim,
					&"walk_drink",
					&"carry_drink_walk",
					&"walk_bebida",
					&"carry_drink"
				]
				return _find_existing_anim(sf, walk_drink_candidates, walk_anim)
			else:
				var idle_drink_candidates: Array[StringName] = [
					idle_drink_anim,
					&"idle_drink",
					&"carry_drink_idle",
					&"idle_bebida",
					&"carry_drink"
				]
				return _find_existing_anim(sf, idle_drink_candidates, idle_anim)

		_:
			if is_moving:
				var walk_candidates: Array[StringName] = [walk_anim, &"walk", &"run", &"move"]
				return _find_existing_anim(sf, walk_candidates, idle_anim)

			var idle_candidates: Array[StringName] = [idle_anim, &"idle", &"stand"]
			return _find_existing_anim(sf, idle_candidates, walk_anim)

func _refresh_visuals(is_moving: bool) -> void:
	if _is_cleaning:
		if owl_anim_sprite != null and owl_anim_sprite.sprite_frames != null:
			owl_anim_sprite.visible = true
			var clean_target: StringName = _resolve_anim_name(false)
			if owl_anim_sprite.sprite_frames.has_animation(clean_target):
				if owl_anim_sprite.animation != clean_target or not owl_anim_sprite.is_playing():
					owl_anim_sprite.play(clean_target)
		return

	if owl_sprite != null:
		match held_item:
			HeldItem.FOOD:
				if holding_food_texture != null:
					owl_sprite.texture = holding_food_texture
			HeldItem.DRINK:
				if holding_drink_texture != null:
					owl_sprite.texture = holding_drink_texture
			_:
				if idle_texture != null:
					owl_sprite.texture = idle_texture

	if owl_anim_sprite != null and owl_anim_sprite.sprite_frames != null:
		owl_anim_sprite.visible = true
		var target_anim: StringName = _resolve_anim_name(is_moving)
		if owl_anim_sprite.sprite_frames.has_animation(target_anim):
			if owl_anim_sprite.animation != target_anim or not owl_anim_sprite.is_playing():
				owl_anim_sprite.play(target_anim)

func _finish_current_goal() -> void:
	if not _has_target:
		return
	var reached_goal: StringName = _current_goal
	_has_target = false
	_current_goal = &""
	_path_synced = false
	_physics_frames = 0
	_refresh_visuals(false)
	arrived_at_goal.emit(reached_goal)

func _on_nav_finished() -> void:
	if not _has_target or not _path_synced or _physics_frames < 2:
		return
	_finish_current_goal()

func _physics_process(delta: float) -> void:
	if not _has_target:
		return

	_physics_frames += 1

	if not _is_nav_ready():
		var fallback_diff: Vector2 = _raw_target - global_position
		var fallback_dist: float = fallback_diff.length()
		if abs(fallback_diff.x) > 0.5:
			_set_flip_h(fallback_diff.x < 0.0)
		if fallback_dist > 0.5:
			global_position += fallback_diff.normalized() * min(move_speed * delta, fallback_dist)
			_refresh_visuals(true)
		elif _physics_frames >= 2:
			_finish_current_goal()
		return

	if not _path_synced:
		_sync_nav_target()

	if nav_agent == null:
		return

	if _physics_frames >= 2 and nav_agent.is_navigation_finished():
		_finish_current_goal()
		return

	var next_point: Vector2 = nav_agent.get_next_path_position()
	if next_point == Vector2.ZERO:
		return

	var diff: Vector2 = next_point - global_position
	var step: float = move_speed * delta

	if abs(diff.x) > 0.5:
		_set_flip_h(diff.x < 0.0)

	if diff.length() > 0.5:
		global_position += diff.normalized() * min(step, diff.length())
		_refresh_visuals(true)
	elif _physics_frames >= 2 and global_position.distance_to(_nav_target) <= max(arrival_distance, 18.0):
		_finish_current_goal()
