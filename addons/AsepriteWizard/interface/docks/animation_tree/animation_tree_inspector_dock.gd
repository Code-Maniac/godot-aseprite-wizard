@tool
extends MarginContainer

const StateMachineBuilder = preload("res://addons/AsepriteWizard/creators/state_machine/state_machine_builder.gd")

var target_node: AnimationTree

@onready var _sprite_path_field: LineEdit = $VBoxContainer/sprite_path/path_edit
@onready var _generate_button: Button = $VBoxContainer/generate_button
@onready var _status_label: Label = $VBoxContainer/status_label


func _ready() -> void:
	if target_node == null:
		return

	# Default sprite path is "..", which is correct when AnimationTree, AnimationPlayer,
	# and Sprite2D are all siblings under a common parent.
	_sprite_path_field.text = ".."

	_generate_button.pressed.connect(_on_generate_pressed)
	_status_label.text = ""


func _on_generate_pressed() -> void:
	if target_node == null:
		return

	var sprite_path_text: String = _sprite_path_field.text.strip_edges()
	if sprite_path_text == "":
		sprite_path_text = ".."

	var sprite_path := NodePath(sprite_path_text)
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
