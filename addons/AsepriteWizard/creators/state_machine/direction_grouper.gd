@tool
extends RefCounted

# Parses animation names into (base_name, direction) groups.
# Handles H (Left + mirrored Right via flip_h) and V (Up + mirrored Down via flip_v).
#
# Supported direction suffixes (case-sensitive):
#   Up, Down, Left, Right, H, V

const DIRECTIONS := ["Up", "Down", "Left", "Right", "H", "V"]

# Result row produced by group():
#   {
#     "base": "Idle",
#     "directions": {
#       "Up":    { "source_anim": "IdleUp",   "mirror": "" },
#       "Down":  { "source_anim": "IdleV",    "mirror": "flip_v" },  # synthesized
#       "Left":  { "source_anim": "IdleH",    "mirror": "" },
#       "Right": { "source_anim": "IdleH",    "mirror": "flip_h" },  # synthesized
#     }
#   }
#
# `source_anim` is the animation name in the AnimationPlayer that should be
# referenced. `mirror` is "", "flip_h", or "flip_v" — the consumer is
# responsible for ensuring a mirrored copy exists in the AnimationPlayer.

static func group(animation_names: Array) -> Array:
	var groups := {}

	for anim_name in animation_names:
		var parsed := _parse(anim_name)
		if parsed.is_empty():
			continue

		var base: String = parsed.base
		var dir: String = parsed.direction

		if not groups.has(base):
			groups[base] = {
				"base": base,
				"directions": {},
			}

		var dirs: Dictionary = groups[base].directions

		# Expand H -> Left (source) + Right (flip_h)
		if dir == "H":
			# Don't overwrite an explicit Left / Right if one was already registered.
			if not dirs.has("Left"):
				dirs["Left"] = { "source_anim": anim_name, "mirror": "" }
			if not dirs.has("Right"):
				dirs["Right"] = { "source_anim": anim_name, "mirror": "flip_h" }
		elif dir == "V":
			# V represents Up (source) + Down (flip_v).
			if not dirs.has("Up"):
				dirs["Up"] = { "source_anim": anim_name, "mirror": "" }
			if not dirs.has("Down"):
				dirs["Down"] = { "source_anim": anim_name, "mirror": "flip_v" }
		else:
			# Explicit directions take priority — overwrite any synthesized entry.
			dirs[dir] = { "source_anim": anim_name, "mirror": "" }

	# Only return groups with at least 2 directions — a single direction
	# doesn't justify a BlendSpace2D.
	var result := []
	for base in groups.keys():
		if groups[base].directions.size() >= 2:
			result.append(groups[base])
	return result


# Returns { "base": "Idle", "direction": "Up" } or {} if not parseable.
static func _parse(anim_name: String) -> Dictionary:
	# Match longest suffixes first so e.g. "Down" wins over "n".
	var sorted_dirs := DIRECTIONS.duplicate()
	sorted_dirs.sort_custom(func(a, b): return a.length() > b.length())

	# ends_with is case-sensitive in Godot, so "shutdown" won't match "Down".
	# This means we don't need a CamelCase boundary check.
	for d in sorted_dirs:
		if anim_name.ends_with(d) and anim_name.length() > d.length():
			var base := anim_name.substr(0, anim_name.length() - d.length())
			return { "base": base, "direction": d }
	return {}
