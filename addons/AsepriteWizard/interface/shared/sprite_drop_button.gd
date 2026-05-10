@tool
extends Button

signal node_dropped(node_path)

func _can_drop_data(_pos, data):
	if data.type == "nodes":
		var node = get_node(data.nodes[0])
		return node is Sprite2D or node is Sprite3D or node is TextureRect
	return false


func _drop_data(_pos, data):
	var path = data.nodes[0]
	node_dropped.emit(path)
