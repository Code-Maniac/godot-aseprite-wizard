@tool
extends MarginContainer

const StateMachineBuilder = preload("res://addons/AsepriteWizard/creators/state_machine/state_machine_builder.gd")

var target_node: AnimationTree

var _sprite_path: String = ""

@onready var _sprite_field: OptionButton = $VBoxContainer/sprite/options
@onready var _generate_button: Button = $VBoxContainer/generate_button
@onready var _status_label: Label = $VBoxContainer/status_label


func _ready() -> void:
	if target_node == null:
		return

	_generate_button.pressed.connect(_on_generate_pressed)
	_sprite_field.node_dropped.connect(_on_sprite_node_dropped)
	_sprite_field.button_down.connect(_on_sprite_button_down)
	_sprite_field.item_selected.connect(_on_sprite_item_selected)

	_status_label.text = ""
	_refresh_sprites()


func _on_sprite_button_down() -> void:
	_refresh_sprites()


func _refresh_sprites() -> void:
	var sprites: Array = []
	var root := get_tree().get_edited_scene_root()
	if root == null:
		return
	_find_sprites(root, root, sprites)

	var current := 0
	_sprite_field.clear()
	_sprite_field.add_item("[empty]")

	for s in sprites:
		_sprite_field.add_item(s)
		if s.get_concatenated_names() == _sprite_path:
			current = _sprite_field.get_item_count() - 1

	_sprite_field.select(current)


func _find_sprites(root: Node, node: Node, out: Array) -> void:
	if node is Sprite2D or node is Sprite3D or node is TextureRect:
		out.push_back(root.get_path_to(node))

	for c in node.get_children():
		_find_sprites(root, c, out)


func _on_sprite_item_selected(index: int) -> void:
	if index == 0:
		_sprite_path = ""
		return
	_sprite_path = _sprite_field.get_item_text(index)


func _on_sprite_node_dropped(node_path) -> void:
	_sprite_path = String(node_path)
	_refresh_sprites()


func _on_generate_pressed() -> void:
	if target_node == null:
		return

	if _sprite_path == "":
		_status_label.modulate = Color(1.0, 0.6, 0.6)
		_status_label.text = "Error: pick a sprite node first"
		return

	# The stored _sprite_path is relative to the edited scene root (that's
	# what get_path_to returns). The state machine builder needs a path
	# relative to the AnimationTree's root_node, since that's what
	# AnimationPlayer uses to resolve track paths at playback time.
	var sprite_path := _resolve_sprite_path_for_tree(_sprite_path)
	if sprite_path.is_empty():
		_status_label.modulate = Color(1.0, 0.6, 0.6)
		_status_label.text = "Error: could not resolve sprite path relative to AnimationTree root"
		return

	var result: Dictionary = StateMachineBuilder.build(target_node, sprite_path)

	if not result.ok:
		_status_label.modulate = Color(1.0, 0.6, 0.6)
		_status_label.text = "Error: %s" % result.message
		return

	_status_label.modulate = Color(0.7, 1.0, 0.7)
	var lines := []
	if result.created.size() > 0:
		lines.append("Created: %s" % ", ".join(result.created))
	if result.updated.size() > 0:
		lines.append("Updated: %s" % ", ".join(result.updated))
	if result.orphans.size() > 0:
		lines.append("Orphan (left in place): %s" % ", ".join(result.orphans))
	if lines.is_empty():
		lines.append("No changes")
	_status_label.text = "\n".join(lines)


# `scene_relative` is a path from the edited scene root to the chosen sprite
# (e.g. "Player/Sprite2D"). Returns the path from the AnimationTree's
# root_node to the sprite (e.g. "../Sprite2D").
func _resolve_sprite_path_for_tree(scene_relative: String) -> NodePath:
	var scene_root := get_tree().get_edited_scene_root()
	if scene_root == null:
		return NodePath("")

	var sprite_node := scene_root.get_node_or_null(NodePath(scene_relative))
	if sprite_node == null:
		return NodePath("")

	var tree_root_path := target_node.root_node
	if tree_root_path.is_empty():
		tree_root_path = NodePath("..")

	var tree_root := target_node.get_node_or_null(tree_root_path)
	if tree_root == null:
		return NodePath("")

	return tree_root.get_path_to(sprite_node)
