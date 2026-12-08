extends Node2D

@export var sprite_node: Sprite2D
@export var food_texture: Texture2D
@export var drink_texture: Texture2D
@export var item_visual: CanvasItem

func _ready() -> void:
	if sprite_node == null:
		sprite_node = get_node_or_null("Sprite2D") as Sprite2D
	if food_texture == null and ResourceLoader.exists("res://ASSETS/COMIDA/CHICKEN.png"):
		food_texture = load("res://ASSETS/COMIDA/CHICKEN.png") as Texture2D
	if drink_texture == null and ResourceLoader.exists("res://ASSETS/COMIDA/DRINK.png"):
		drink_texture = load("res://ASSETS/COMIDA/DRINK.png") as Texture2D
	if item_visual == null:
		item_visual = sprite_node if sprite_node != null else (get_node_or_null("Area2D") as CanvasItem)
	set_item_visible(false)

func set_order_type(order_type: int) -> void:
	if sprite_node == null:
		sprite_node = get_node_or_null("Sprite2D") as Sprite2D
	if sprite_node == null:
		return
	if order_type == 1:
		if drink_texture != null:
			sprite_node.texture = drink_texture
	else:
		if food_texture != null:
			sprite_node.texture = food_texture

func set_item_visible(show_item: bool) -> void:
	if item_visual != null:
		item_visual.visible = show_item
	else:
		visible = show_item
