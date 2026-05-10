@tool
extends EditorInspectorPlugin

const ATInspectorDock = preload("./animation_tree_inspector_dock.tscn")


func _can_handle(object):
	return object is AnimationTree


func _parse_end(object):
	var dock = ATInspectorDock.instantiate()
	dock.target_node = object
	add_custom_control(dock)
