extends SceneTree
## Memasang BoneMap (SkeletonProfileHumanoid) ke opsi impor farmer.glb dan
## base_character.glb supaya keduanya punya kerangka bernama sama
## (%GeneralSkeleton). Dengan begitu animasi mannequin (lompat, duduk, renang,
## dorong, dansa, jongkok) bisa diputar di karakter Farmer.
##
## Jalankan sekali lalu impor ulang:
##   godot --headless --path . --script tools/setup_character_retarget.gd
##   godot --headless --path . --import

const TARGETS := {
	"res://assets/models/characters/farmer.glb": {
		"skeleton": "PATH:RootNode/CharacterArmature/Skeleton3D",
		# Kaki Farmer menempel ke tulang "Body", jadi Body yang dianggap pinggul (Hips).
		"map": {
			"Root": "Root", "Hips": "Body", "Spine": "Abdomen", "Chest": "Torso",
			"UpperChest": "Chest", "Neck": "Neck", "Head": "Head",
			"LeftUpperLeg": "UpperLeg.L", "LeftLowerLeg": "LowerLeg.L", "LeftFoot": "Foot.L",
			"RightUpperLeg": "UpperLeg.R", "RightLowerLeg": "LowerLeg.R", "RightFoot": "Foot.R",
		},
		"arm": ["Shoulder", "UpperArm", "LowerArm", "Wrist"],
		"fingers": {"Thumb": ["Thumb1", "Thumb2", "Thumb3"], "Index": ["Index1", "Index2", "Index3"],
			"Middle": ["Middle1", "Middle2", "Middle3"], "Ring": ["Ring1", "Ring2", "Ring3"],
			"Little": ["Pinky1", "Pinky2", "Pinky3"]},
		"side": [".L", ".R"],
	},
	"res://assets/models/characters/base_character.glb": {
		"skeleton": "PATH:RootNode/Rig/Skeleton3D",
		"map": {
			"Root": "root", "Hips": "DEF-hips", "Spine": "DEF-spine.001", "Chest": "DEF-spine.002",
			"UpperChest": "DEF-spine.003", "Neck": "DEF-neck", "Head": "DEF-head",
			"LeftUpperLeg": "DEF-thigh.L", "LeftLowerLeg": "DEF-shin.L", "LeftFoot": "DEF-foot.L",
			"LeftToes": "DEF-toe.L",
			"RightUpperLeg": "DEF-thigh.R", "RightLowerLeg": "DEF-shin.R", "RightFoot": "DEF-foot.R",
			"RightToes": "DEF-toe.R",
		},
		"arm": ["DEF-shoulder", "DEF-upper_arm", "DEF-forearm", "DEF-hand"],
		"fingers": {"Thumb": ["DEF-thumb.01", "DEF-thumb.02", "DEF-thumb.03"],
			"Index": ["DEF-f_index.01", "DEF-f_index.02", "DEF-f_index.03"],
			"Middle": ["DEF-f_middle.01", "DEF-f_middle.02", "DEF-f_middle.03"],
			"Ring": ["DEF-f_ring.01", "DEF-f_ring.02", "DEF-f_ring.03"],
			"Little": ["DEF-f_pinky.01", "DEF-f_pinky.02", "DEF-f_pinky.03"]},
		"side": [".L", ".R"],
	},
}

const ARM_PROFILE := ["Shoulder", "UpperArm", "LowerArm", "Hand"]
const FINGER_PROFILE := {"Thumb": ["Metacarpal", "Proximal", "Distal"]}
const FINGER_DEFAULT := ["Proximal", "Intermediate", "Distal"]


func _init() -> void:
	for path in TARGETS:
		var t: Dictionary = TARGETS[path]
		var bone_map := BoneMap.new()
		bone_map.profile = SkeletonProfileHumanoid.new()
		var map: Dictionary = t.map.duplicate()
		for i in 2:
			var prefix: String = ["Left", "Right"][i]
			var suffix: String = t.side[i]
			for k in ARM_PROFILE.size():
				map[prefix + ARM_PROFILE[k]] = t.arm[k] + suffix
			for finger in t.fingers:
				var parts: Array = FINGER_PROFILE.get(finger, FINGER_DEFAULT)
				for k in parts.size():
					map[prefix + finger + parts[k]] = t.fingers[finger][k] + suffix
		for profile_bone in map:
			bone_map.set_skeleton_bone_name(StringName(profile_bone), StringName(map[profile_bone]))

		var cfg := ConfigFile.new()
		var import_path: String = path + ".import"
		if cfg.load(import_path) != OK:
			push_error("Tidak bisa membaca " + import_path)
			continue
		var subresources: Dictionary = cfg.get_value("params", "_subresources", {})
		var nodes: Dictionary = subresources.get("nodes", {})
		nodes[t.skeleton] = {
			"retarget/bone_map": bone_map,
			"retarget/bone_renamer/unique_node/make_unique": true,
			"retarget/bone_renamer/unique_node/skeleton_name": "GeneralSkeleton",
			"retarget/rest_fixer/fix_silhouette/enable": false,
		}
		subresources["nodes"] = nodes
		cfg.set_value("params", "_subresources", subresources)
		cfg.save(import_path)
		print("BoneMap dipasang: ", path, " (", map.size(), " tulang)")
	quit()
