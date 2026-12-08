extends Node2D

signal customer_queued(customer: Node2D, queue_id: StringName, slot_index: int)
signal queue_full(customer: Node2D, queue_id: StringName)
signal customer_reached_front(customer: Node2D, queue_id: StringName)

@export var rushing_slots_parent: Node2D
@export var normal_slots_parent: Node2D
@export var professor_slots_parent: Node2D
@export var sort_slots_right_to_left: bool = true

@export_group("Depth Layers (z_index)")
@export var rushing_z_index: int = 10
@export var normal_z_index: int = 20
@export var professor_z_index: int = 30

var _rushing_slots: Array[Marker2D] = []
var _normal_slots: Array[Marker2D] = []
var _professor_slots: Array[Marker2D] = []

var _queues: Dictionary = {
	&"rushing": [],
	&"normal": [],
	&"professor": []
}

var _notified_front: Dictionary = {}

func _ready() -> void:
	if rushing_slots_parent == null:
		rushing_slots_parent = get_node_or_null("RushingSlots") as Node2D
	if normal_slots_parent == null:
		normal_slots_parent = get_node_or_null("NormalSlots") as Node2D
	if professor_slots_parent == null:
		professor_slots_parent = get_node_or_null("ProfessorSlots") as Node2D

	_rushing_slots = _collect_markers(rushing_slots_parent)
	_normal_slots = _collect_markers(normal_slots_parent)
	_professor_slots = _collect_markers(professor_slots_parent)

	_queues[&"rushing"].resize(_rushing_slots.size())
	_queues[&"normal"].resize(_normal_slots.size())
	_queues[&"professor"].resize(_professor_slots.size())

func _process(_delta: float) -> void:
	for queue_id in _queues.keys():
		var front: Node2D = get_front_customer(queue_id)
		if front == null:
			continue
		var markers: Array[Marker2D] = _get_markers_for_queue(queue_id)
		if markers.is_empty():
			continue
		var front_pos: Vector2 = markers[0].global_position
		if front.global_position.distance_to(front_pos) <= 8.0 and not _notified_front.has(front):
			_notified_front[front] = true
			if front.has_method("set_status"):
				front.call("set_status", &"at_front")
			customer_reached_front.emit(front, queue_id)

func _collect_markers(parent: Node2D) -> Array[Marker2D]:
	var result: Array[Marker2D] = []
	if parent == null:
		return result
	for child in parent.get_children():
		if child is Marker2D:
			result.append(child as Marker2D)

	if sort_slots_right_to_left:
		result.sort_custom(func(a: Marker2D, b: Marker2D) -> bool:
			return a.global_position.x > b.global_position.x
		)

	return result

func get_queue_id_for_type(customer_type: int) -> StringName:
	match customer_type:
		0: # RUSHING
			return &"rushing"
		2: # PROFESSOR
			return &"professor"
		_: # NORMAL
			return &"normal"

func _get_markers_for_queue(queue_id: StringName) -> Array[Marker2D]:
	match queue_id:
		&"rushing":
			return _rushing_slots
		&"professor":
			return _professor_slots
		_:
			return _normal_slots

func _get_z_index_for_queue(queue_id: StringName) -> int:
	match queue_id:
		&"rushing":
			return rushing_z_index
		&"professor":
			return professor_z_index
		_:
			return normal_z_index

func _build_route_to_slot(markers: Array[Marker2D], from_pos: Vector2, target_slot_index: int) -> Array[Vector2]:
	var route: Array[Vector2] = []
	if markers.is_empty():
		route.append(from_pos)
		return route

	var clamped_target: int = clampi(target_slot_index, 0, markers.size() - 1)
	var start_idx: int = markers.size() - 1

	for idx in range(markers.size() - 1, clamped_target - 1, -1):
		if markers[idx].global_position.x >= from_pos.x - 16.0:
			start_idx = idx
			break

	for idx in range(start_idx, clamped_target - 1, -1):
		var pt: Vector2 = markers[idx].global_position
		if route.is_empty() or route[route.size() - 1].distance_to(pt) > 2.0:
			route.append(pt)

	return route

func try_add_customer(customer: Node2D) -> bool:
	if customer == null or not is_instance_valid(customer):
		return false

	var c_type: int = int(customer.get("customer_type"))
	var queue_id: StringName = get_queue_id_for_type(c_type)
	var queue_arr: Array = _queues[queue_id]
	var markers: Array[Marker2D] = _get_markers_for_queue(queue_id)

	for i in range(queue_arr.size()):
		if queue_arr[i] == null or not is_instance_valid(queue_arr[i]):
			queue_arr[i] = customer
			var layer_z: int = _get_z_index_for_queue(queue_id)
			if customer.has_method("set_depth_layer"):
				customer.call("set_depth_layer", layer_z)
			else:
				customer.z_as_relative = false
				customer.z_index = layer_z

			var route: Array[Vector2] = _build_route_to_slot(markers, customer.global_position, i)
			customer.call("set_queue_route", route, queue_id, i)
			customer_queued.emit(customer, queue_id, i)
			return true

	queue_full.emit(customer, queue_id)
	return false

func get_front_customer(queue_id: StringName) -> Node2D:
	var queue_arr: Array = _queues.get(queue_id, [])
	if queue_arr.size() > 0:
		var front = queue_arr[0]
		if front != null and is_instance_valid(front):
			return front as Node2D
	return null

func remove_customer(customer: Node2D) -> void:
	if customer == null:
		return
	_notified_front.erase(customer)
	for queue_id in _queues.keys():
		var queue_arr: Array = _queues[queue_id]
		var idx: int = queue_arr.find(customer)
		if idx != -1:
			queue_arr[idx] = null
			_compact_queue(queue_id)
			return

func _compact_queue(queue_id: StringName) -> void:
	var queue_arr: Array = _queues[queue_id]
	var markers: Array[Marker2D] = _get_markers_for_queue(queue_id)
	var write_idx: int = 0

	for read_idx in range(queue_arr.size()):
		var c = queue_arr[read_idx]
		if c != null and is_instance_valid(c):
			if write_idx != read_idx:
				queue_arr[write_idx] = c
				queue_arr[read_idx] = null
				var route: Array[Vector2] = _build_route_to_slot(markers, c.global_position, write_idx)
				c.call("set_queue_route", route, queue_id, write_idx)
			write_idx += 1
