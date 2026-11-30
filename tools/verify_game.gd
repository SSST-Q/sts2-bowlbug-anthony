extends SceneTree
## Run against the game's executable in an isolated game directory:
## SlayTheSpire2.exe --headless --script <absolute path to this file> -- <absolute PCK path>

const SCENES := "res://scenes/creature_visuals/bowlbug_"
const VANILLA := "res://animations/monsters/bowlbug/bowlbug_skel_data.tres"
const ANTHONY := "res://BowlbugAnthony/art/bowlbug_anthony_skel_data.tres"
const CLIPS := ["idle_loop", "buff", "headbutt", "headbutt_stunned", "hurt", "hurt_stunned",
	"stun", "stunned_loop", "wake_up", "die"]


func _initialize() -> void:
	call_deferred(&"_verify")


func _verify() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		_fail("Expected the absolute path of the mod PCK after --")
		return
	var original := ResourceLoader.load(SCENES + "rock.tscn", "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if original == null or not ProjectSettings.load_resource_pack(args[0]):
		_fail("Could not find the base rock scene or mount the mod PCK")
		return
	var modified := load(SCENES + "rock.tscn") as PackedScene
	if modified == null:
		_fail("Could not load the patched rock scene")
		return
	var vanilla_instance := original.instantiate()
	var anthony_instance := modified.instantiate()
	root.add_child(vanilla_instance)
	root.add_child(anthony_instance)
	var baseline = vanilla_instance.get_node("Visuals")
	var anthony = anthony_instance.get_node("Visuals")
	var ash := anthony_instance.get_node_or_null("AnthonyAsh")
	if baseline.get_skeleton_data_res().resource_path != VANILLA or anthony.get_skeleton_data_res().resource_path != ANTHONY or ash == null:
		_fail("Rock visual overlay or ash script missing")
		return
	for variant in ["nectar", "egg", "silk"]:
		var scene := load(SCENES + variant + ".tscn") as PackedScene
		var instance := scene.instantiate()
		var unaffected = instance.get_node("Visuals").get_skeleton_data_res().resource_path == VANILLA and not instance.has_node("AnthonyAsh")
		instance.free()
		if not unaffected:
			_fail(variant + " must keep its vanilla visual")
			return

	for sprite in [baseline, anthony]:
		var skeleton = sprite.get_skeleton()
		var data = skeleton.get_data()
		skeleton.set_skin(data.find_skin("rock"))
		skeleton.set_to_setup_pose()
		var cargo = skeleton.find_slot("items")
		var cargo_bone = cargo.get_bone() if cargo != null else null
		var cargo_bone_data = cargo_bone.get_data() if cargo_bone != null else null
		if cargo_bone_data == null or cargo_bone_data.get_bone_name() != "item" or cargo.get_attachment() == null:
			_fail("Cargo must use the original items slot on the item bone")
			return
	var names := PackedStringArray()
	var original_skeleton = baseline.get_skeleton()
	var original_data = original_skeleton.get_data()
	var modified_skeleton = anthony.get_skeleton()
	var modified_data = modified_skeleton.get_data()
	for bone in original_skeleton.get_bones():
		var data = bone.get_data()
		names.append(data.get_bone_name())
	for clip in CLIPS:
		var baseline_clip = original_data.find_animation(clip)
		var modified_clip = modified_data.find_animation(clip)
		if baseline_clip == null or modified_clip == null or not is_equal_approx(baseline_clip.get_duration(), modified_clip.get_duration()):
			_fail("Original animation is missing or has a different duration: " + clip)
			return
		for sprite in [baseline, anthony]:
			sprite.get_animation_state().clear_tracks()
			sprite.get_skeleton().set_to_setup_pose()
			sprite.get_animation_state().set_animation(clip, false, 0)
		for step in 13:
			var delta: float = baseline_clip.get_duration() / 12.0 if step > 0 else 0.0
			baseline.update_skeleton(delta)
			anthony.update_skeleton(delta)
			for bone in names:
				if not baseline.get_global_bone_transform(bone).is_equal_approx(anthony.get_global_bone_transform(bone)):
					_fail("Bone %s moved differently during %s (sample %d)" % [bone, clip, step])
					return
		print("[Bowlbug verification] %s: %d vanilla bone poses matched at each of 13 samples" % [clip, names.size()])

	var png_bytes := FileAccess.get_file_as_bytes("res://BowlbugAnthony/art/anthony_silhouette.png")
	var image := Image.new()
	var loaded := image.load_png_from_buffer(png_bytes) == OK
	var texture := load("res://animations/monsters/bowlbug/bowlbug_anthony.ctex") as Texture2D
	if not loaded or texture == null or image.get_size() != Vector2i(texture.get_size()):
		_fail("Cargo texture failed to load or differs in size from the ash silhouette")
		return
	for locale in ["zhs", "zht"]:
		var path := "res://BowlbugAnthony/localization/" + str(locale) + "/monsters.json"
		var expected := "盛碗虫（安）" if locale == "zhs" else "盛碗蟲（安）"
		var table: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if not ResourceLoader.exists(path) or not table is Dictionary or table.get("BOWLBUG_ROCK.name") != expected:
			_fail("Invalid monster name override for " + locale)
			return
	print("[Bowlbug verification] all variant, texture, and localization checks passed")
	vanilla_instance.free()
	anthony_instance.free()
	quit(0)


func _fail(message: String) -> void:
	printerr("[Bowlbug verification] FAILED: ", message)
	quit(1)
