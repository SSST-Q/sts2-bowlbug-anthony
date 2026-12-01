extends SceneTree
## Run against the game's executable in an isolated game directory:
## SlayTheSpire2.exe --headless --script <absolute path to this file> -- <absolute PCK path>

const SCENES := "res://scenes/creature_visuals/bowlbug_"
const VANILLA := "res://animations/monsters/bowlbug/bowlbug_skel_data.tres"
const NORMAL := "res://BowlbugAnthony/art/anthony_normal.ctex"
const ANGRY := "res://BowlbugAnthony/art/anthony_angry.ctex"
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
	var overlay := anthony_instance.get_node_or_null("AnthonyOverlay")
	if baseline.get_skeleton_data_res().resource_path != VANILLA or anthony.get_skeleton_data_res().resource_path != VANILLA or ash == null or overlay == null:
		_fail("Rock visual overlay or ash script missing")
		return
	for variant in ["nectar", "egg", "silk"]:
		var scene := load(SCENES + variant + ".tscn") as PackedScene
		var instance := scene.instantiate()
		var unaffected = instance.get_node("Visuals").get_skeleton_data_res().resource_path == VANILLA and not instance.has_node("AnthonyAsh") and not instance.has_node("AnthonyOverlay")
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

	var normal := load(NORMAL) as Texture2D
	var angry := load(ANGRY) as Texture2D
	if normal == null or angry == null or normal.get_size() != angry.get_size() or normal.get_image().get_data() == angry.get_image().get_data():
		_fail("The two cargo textures must differ and share one fit")
		return
	var cargo := anthony.get_node_or_null("AnthonyItemLayer/AnthonyCargo") as Sprite2D
	if cargo == null:
		_fail("Native cargo follower was not created")
		return
	var state = anthony.get_animation_state()
	for item in [["idle_loop", NORMAL], ["stun", ANGRY], ["stunned_loop", ANGRY],
			["hurt_stunned", ANGRY], ["wake_up", ANGRY], ["idle_loop", NORMAL],
			["stun", ANGRY], ["die", ANGRY]]:
		state.set_animation(item[0], false, 0)
		anthony.update_skeleton(0.05)
		if not cargo.visible or cargo.texture.resource_path != item[1]:
			_fail("Unexpected cargo expression during " + item[0])
			return
		if item[0] == "wake_up":
			# Keep the native wake-up track active even after the expression changes.
			anthony.update_skeleton(0.74)
			if cargo.texture.resource_path != ANGRY:
				_fail("Anthony calmed down before the last shake ended")
				return
			anthony.update_skeleton(0.010001)
			var track = state.get_current(0)
			if cargo.texture.resource_path != NORMAL or track.get_animation().get_name() != "wake_up":
				_fail("Anthony must calm down at the last shake, before idle")
				return
	for _frame in 15:
		anthony.update_skeleton(1.0 / 30.0)
	if ash.get("_next_grain") < 1 or cargo.material == null:
		_fail("Death did not start the cargo dissolve and ash")
		return
	for locale in ["zhs", "zht"]:
		var path := "res://BowlbugAnthony/localization/" + str(locale) + "/monsters.json"
		var expected := "盛碗虫（安）" if locale == "zhs" else "盛碗蟲（安）"
		var table: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if not ResourceLoader.exists(path) or not table is Dictionary or table.get("BOWLBUG_ROCK.name") != expected:
			_fail("Invalid monster name override for " + locale)
			return
	print("[Bowlbug verification] all variant, texture, expression, death, and localization checks passed")
	vanilla_instance.free()
	anthony_instance.free()
	quit(0)


func _fail(message: String) -> void:
	printerr("[Bowlbug verification] FAILED: ", message)
	quit(1)
