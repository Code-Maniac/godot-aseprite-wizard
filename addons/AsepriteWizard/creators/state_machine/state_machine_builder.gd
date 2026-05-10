@tool
extends RefCounted

# Builds / reconciles an AnimationNodeStateMachine on a given AnimationTree
# from the animations available on its AnimationPlayer.
#
# Behaviour on re-import:
#   - Existing transitions between states are preserved (they're stored by
#     node name, so replacing a node by name keeps them intact).
#   - The BlendSpace2D nodes themselves are rebuilt from scratch each time
#     so renamed source animations / new directions are picked up.
#   - New tag groups become new state machine nodes, spread out on a grid.
#   - States that no longer have a matching tag group are left in place
#     with a warning printed (so transition work isn't accidentally lost
#     when a user temporarily renames a tag).

const DirectionGrouper := preload("res://addons/AsepriteWizard/creators/state_machine/direction_grouper.gd")

const _GRID_SPACING := Vector2(260, 180)
const _GRID_COLUMNS := 4
const _GRID_ORIGIN := Vector2(100, 100)

# Standard 4-direction blend point coordinates.
const _DIR_POINTS := {
	"Up":    Vector2(0, -1),
	"Down":  Vector2(0,  1),
	"Left":  Vector2(-1, 0),
	"Right": Vector2(1,  0),
}


# Result returned by build():
#   {
#     "ok": bool,
#     "message": String,
#     "created": Array[String],   # state names freshly created this run
#     "updated": Array[String],   # state names rebuilt this run
#     "orphans": Array[String],   # state names with no matching group
#   }
static func build(
	animation_tree: AnimationTree,
	sprite_node_path: NodePath = NodePath(".."),
) -> Dictionary:
	var result := {
		"ok": false,
		"message": "",
		"created": [],
		"updated": [],
		"orphans": [],
	}

	if animation_tree == null:
		result.message = "AnimationTree is null"
		return result

	var player := _resolve_player(animation_tree)
	if player == null:
		result.message = "AnimationTree has no valid AnimationPlayer assigned"
		return result

	var anim_names := _collect_animation_names(player)
	var filtered := _filter_synthesized(anim_names)
	var groups := DirectionGrouper.group(filtered)

	if groups.is_empty():
		result.message = "No direction-suffixed animation groups found"
		return result

	# Ensure mirrored animations exist on the AnimationPlayer before we
	# reference them in blend spaces.
	_ensure_mirrored_animations(player, groups, sprite_node_path)

	# Get or create the state machine.
	var root := animation_tree.tree_root
	var state_machine: AnimationNodeStateMachine
	if root is AnimationNodeStateMachine:
		state_machine = root
	else:
		state_machine = AnimationNodeStateMachine.new()
		animation_tree.tree_root = state_machine

	var existing_node_names := state_machine.get_node_list()
	var group_names := []
	for g in groups:
		group_names.append(g.base)

	# Track positions already occupied so new states don't overlap.
	var occupied_positions := {}
	for node_name in existing_node_names:
		occupied_positions[state_machine.get_node_position(node_name)] = true

	for group in groups:
		var base_name: String = group.base
		var blend_space := _build_blend_space(group, player)

		if state_machine.has_node(base_name):
			var old_position: Vector2 = state_machine.get_node_position(base_name)
			state_machine.replace_node(base_name, blend_space)
			# replace_node preserves position in current Godot, but set
			# explicitly to be safe across versions.
			state_machine.set_node_position(base_name, old_position)
			result.updated.append(base_name)
		else:
			var pos := _find_free_position(occupied_positions)
			state_machine.add_node(base_name, blend_space, pos)
			occupied_positions[pos] = true
			result.created.append(base_name)

	# Identify orphans — existing BlendSpace2D nodes we previously created
	# that no longer match any tag group. Leave them in place but warn.
	for node_name in existing_node_names:
		if node_name in ["Start", "End"]:
			continue
		if node_name in group_names:
			continue
		var node := state_machine.get_node(node_name)
		if node is AnimationNodeBlendSpace2D:
			result.orphans.append(node_name)
			push_warning(
				"AsepriteStateMachineBuilder: state '%s' has no matching tag group; left in place." % node_name
			)

	result.ok = true
	result.message = "Created %d, updated %d, %d orphan(s)" % [
		result.created.size(), result.updated.size(), result.orphans.size()
	]
	return result


static func _build_blend_space(group: Dictionary, player: AnimationPlayer) -> AnimationNodeBlendSpace2D:
	var bs := AnimationNodeBlendSpace2D.new()
	bs.blend_mode = AnimationNodeBlendSpace2D.BLEND_MODE_DISCRETE

	for dir_name in group.directions.keys():
		if not _DIR_POINTS.has(dir_name):
			continue
		var dir_info: Dictionary = group.directions[dir_name]
		var anim_ref := _resolve_target_animation_ref(dir_info, player)
		if anim_ref.is_empty():
			continue

		var anim_node := AnimationNodeAnimation.new()
		anim_node.animation = anim_ref
		bs.add_blend_point(anim_node, _DIR_POINTS[dir_name])

	return bs


# Returns the library-qualified animation reference (e.g. "lib_name/AnimName"
# or just "AnimName" if in the global library) to put in AnimationNodeAnimation.
static func _resolve_target_animation_ref(dir_info: Dictionary, player: AnimationPlayer) -> String:
	if dir_info.mirror == "":
		return _find_anim_in_libraries(player, dir_info.source_anim)

	var src: String = dir_info.source_anim
	var synth_name := _synthetic_name_for(src, dir_info.mirror)
	return _find_anim_in_libraries(player, synth_name)


static func _synthetic_name_for(source_anim: String, mirror: String) -> String:
	# source_anim ends in "H" or "V". Replace with the resolved direction.
	if mirror == "flip_h" and source_anim.ends_with("H"):
		return source_anim.substr(0, source_anim.length() - 1) + "Right"
	if mirror == "flip_v" and source_anim.ends_with("V"):
		return source_anim.substr(0, source_anim.length() - 1) + "Down"
	return source_anim


# AnimationPlayer animations are stored in libraries; the global library uses
# an empty name. The reference string is "library_name/anim_name" (or just
# "anim_name" for the global library).
static func _find_anim_in_libraries(player: AnimationPlayer, anim_name: String) -> String:
	for lib_name in player.get_animation_library_list():
		var lib := player.get_animation_library(lib_name)
		if lib.has_animation(anim_name):
			if lib_name == "":
				return anim_name
			return "%s/%s" % [lib_name, anim_name]
	return ""


# Ensures mirrored animations (IdleRight from IdleH, IdleDown from IdleV) exist
# on the AnimationPlayer. Mirrored anims are exact duplicates of the source
# with one extra track that sets flip_h or flip_v on the sprite.
static func _ensure_mirrored_animations(
	player: AnimationPlayer,
	groups: Array,
	sprite_node_path: NodePath,
) -> void:
	for group in groups:
		for dir_name in group.directions.keys():
			var dir_info: Dictionary = group.directions[dir_name]
			if dir_info.mirror == "":
				continue

			var src_name: String = dir_info.source_anim
			var synth_name := _synthetic_name_for(src_name, dir_info.mirror)
			var src_lib_ref := _find_anim_in_libraries(player, src_name)
			if src_lib_ref.is_empty():
				push_warning("AsepriteStateMachineBuilder: source animation '%s' not found, skipping mirror" % src_name)
				continue

			var src_anim := player.get_animation(src_lib_ref)
			var mirrored := _make_mirrored_animation(src_anim, dir_info.mirror, sprite_node_path)

			# Place the mirrored anim in the same library as the source.
			var lib_name := _library_of(src_lib_ref)
			var lib := player.get_animation_library(lib_name)

			if lib.has_animation(synth_name):
				# Refresh — the source may have changed since last run.
				lib.remove_animation(synth_name)
			lib.add_animation(synth_name, mirrored)


static func _library_of(anim_ref: String) -> String:
	var slash := anim_ref.find("/")
	if slash == -1:
		return ""
	return anim_ref.substr(0, slash)


static func _make_mirrored_animation(
	source: Animation,
	mirror_kind: String,
	sprite_node_path: NodePath,
) -> Animation:
	var dup: Animation = source.duplicate(true)
	var property := "flip_h" if mirror_kind == "flip_h" else "flip_v"

	# Add a value track that sets the flip property at time 0.
	var track_idx := dup.add_track(Animation.TYPE_VALUE)
	dup.track_set_path(track_idx, "%s:%s" % [String(sprite_node_path), property])
	dup.track_set_interpolation_type(track_idx, Animation.INTERPOLATION_NEAREST)
	dup.track_insert_key(track_idx, 0.0, true)

	return dup


static func _resolve_player(tree: AnimationTree) -> AnimationPlayer:
	var path := tree.anim_player
	if path.is_empty():
		return null
	var node := tree.get_node_or_null(path)
	if node is AnimationPlayer:
		return node
	return null


static func _collect_animation_names(player: AnimationPlayer) -> Array:
	var names := []
	for lib_name in player.get_animation_library_list():
		var lib := player.get_animation_library(lib_name)
		for anim_name in lib.get_animation_list():
			names.append(anim_name)
	return names


# If both "FooH" and "FooRight" exist in the player, drop "FooRight" so that
# H is treated as authoritative and Right is re-derived from it. This makes
# re-runs idempotent — the synthesised Right from a previous run isn't
# treated as a separate authoritative animation.
static func _filter_synthesized(names: Array) -> Array:
	var name_set := {}
	for n in names:
		name_set[n] = true

	var result := []
	for n in names:
		if n.ends_with("Right"):
			var base := n.substr(0, n.length() - 5)
			if name_set.has(base + "H"):
				continue
		if n.ends_with("Down"):
			var base := n.substr(0, n.length() - 4)
			if name_set.has(base + "V"):
				continue
		result.append(n)
	return result


static func _find_free_position(occupied: Dictionary) -> Vector2:
	for row in range(100):
		for col in range(_GRID_COLUMNS):
			var pos := Vector2(col * _GRID_SPACING.x, row * _GRID_SPACING.y) + _GRID_ORIGIN
			if not occupied.has(pos):
				return pos
	return Vector2(0, 0)
