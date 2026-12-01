extends Node2D
## Runs only on the rock Bowlbug. The stock animations drive the expression and ash.

const NORMAL_TEXTURE: Texture2D = preload("res://BowlbugAnthony/art/anthony_normal.ctex")
const ANGRY_TEXTURE: Texture2D = preload("res://BowlbugAnthony/art/anthony_angry.ctex")
const FIT := "res://BowlbugAnthony/art/anthony_silhouette.json"
const DISSOLVE_START := 0.075
const DISSOLVE_END := 0.49
const PARTICLE_END := 1.65
const ITEM_CENTER := Vector2(-26.730831, 80.160645)
const ITEM_SIZE := Vector2(329.0, 286.0)
## The last head-shake blur in wake_up clears at frame 24 (30 fps).
const WAKE_SHAKE_END := 24.0 / 30.0
const ANGRY_CLIPS := ["stun", "stunned_loop", "hurt_stunned", "headbutt_stunned", "wake_up"]
static var _flake := PackedVector2Array([Vector2(-1.0, -0.2), Vector2(-0.2, -0.78),
	Vector2(0.88, -0.41), Vector2(0.63, 0.32), Vector2(-0.31, 0.53)])

class Grain:
	var uv: Vector2
	var source: Color
	var rank: float
	var start := -1.0
	var origin: Vector2
	var velocity: Vector2
	var size: float
	var age_limit: float
	var phase: float
	var spin: float
	var haze: bool

var _spine: Node2D
var _overlay: Node2D
var _track: Object
var _waiting_for_last_shake := false
var _silhouette: Image
var _angry_silhouette: Image
var _angry := false
var _fit: Dictionary = {}
var _haze: Texture2D
var _grains: Array[Grain] = []
var _next_grain := 0
var _time := 0.0


func _ready() -> void:
	_spine = get_parent().get_node_or_null("Visuals") as Node2D
	_overlay = get_parent().get_node_or_null("AnthonyOverlay") as Node2D
	if _spine == null or _overlay == null or not _spine.has_signal(&"animation_started"):
		return
	# Render airborne ash in front of the creature, while the dissolving cargo stays in its native slot.
	z_index = 2
	_spine.connect(&"animation_started", _animation_started)
	_spine.connect(&"animation_ended", _animation_ended)


func _animation_started(_sprite: Object, _state: Object, entry: Object) -> void:
	if int(entry.call(&"get_track_index")) != 0:
		return
	var name := _animation_name(entry)
	if name != "die":
		_set_angry(name in ANGRY_CLIPS)
	_reset()
	if name == "wake_up":
		_waiting_for_last_shake = true
		_watch_pose(entry)
		return
	if name != "die" or not _prepare():
		return
	_watch_pose(entry)


func _watch_pose(entry: Object) -> void:
	_track = entry
	_spine.connect(&"world_transforms_changed", _pose_updated)


func _animation_ended(_sprite: Object, state: Object, entry: Object) -> void:
	if int(entry.call(&"get_track_index")) != 0:
		return
	# Replaced tracks may end later than their successor has started blending. A
	# track-zero clear has no successor and must restore the ordinary appearance.
	if state.call(&"get_current", 0) == null:
		_set_angry(false)
		_reset()


func _animation_name(entry: Object) -> String:
	var animation := entry.call(&"get_animation") as Object
	return "" if animation == null else String(animation.call(&"get_name"))


func _set_angry(angry: bool) -> void:
	if _angry != angry:
		_angry = angry
		_overlay.call(&"set_angry", angry)


func _prepare() -> bool:
	if _silhouette == null:
		var silhouette := NORMAL_TEXTURE.get_image()
		if silhouette == null or silhouette.is_empty():
			push_warning("Bowlbug Anthony ash: could not read the cargo texture.")
			return false
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(FIT))
		if not parsed is Dictionary or float(parsed.get("original_width", 0.0)) <= 0.0 or float(parsed.get("original_height", 0.0)) <= 0.0:
			push_warning("Bowlbug Anthony ash: could not read the attachment fit.")
			return false
		_silhouette = silhouette
		_fit = parsed
		_haze = _make_haze()
	if _angry and _angry_silhouette == null:
		var silhouette := ANGRY_TEXTURE.get_image()
		if silhouette != null and silhouette.get_size() == _silhouette.get_size():
			_angry_silhouette = silhouette
	_make_grains()
	return true


func _reset() -> void:
	_disconnect_pose()
	_overlay.call(&"set_dissolve_progress", -0.045)
	_next_grain = 0
	_time = 0.0
	if not _grains.is_empty():
		_grains.clear()
		queue_redraw()


func _disconnect_pose() -> void:
	if _spine != null and _spine.is_connected(&"world_transforms_changed", _pose_updated):
		_spine.disconnect(&"world_transforms_changed", _pose_updated)
	_track = null
	_waiting_for_last_shake = false


func _pose_updated(_sprite: Object) -> void:
	if _track == null:
		return
	if _waiting_for_last_shake:
		# Use the Spine animation clock so the swap follows speed changes and pauses.
		if float(_track.call(&"get_animation_time")) >= WAKE_SHAKE_END - 0.0001:
			_set_angry(false)
			_disconnect_pose()
		return
	_time = float(_track.call(&"get_animation_time"))
	var progress := lerpf(-0.045, 1.035, smoothstep(DISSOLVE_START, DISSOLVE_END, _time))
	_overlay.call(&"set_dissolve_progress", progress)
	if _next_grain < _grains.size() and _grains[_next_grain].rank <= progress:
		var skeleton := _spine.call(&"get_skeleton") as Object
		if skeleton != null:
			var bone := skeleton.call(&"find_bone", "item") as Object
			if bone != null:
				_emit_grains(bone, progress)
	if _time >= PARTICLE_END:
		_grains.clear()
		_disconnect_pose()  # Keep the cargo hidden until track zero starts a different animation.
	queue_redraw()


func _emit_grains(bone: Object, progress: float) -> void:
	# local_to_world includes Spine's Y-down conversion and its full scale/shear matrix.
	# Sampling three points avoids creating a wrapper for every airborne fragment.
	var p0 := _bone_to_canvas(bone, Vector2.ZERO)
	var p_x := _bone_to_canvas(bone, Vector2(1.0, 0.0)) - p0
	var p_y := _bone_to_canvas(bone, Vector2(0.0, 1.0)) - p0
	var logical := Vector2(float(_fit["original_width"]), float(_fit["original_height"]))
	var offset := Vector2(float(_fit.get("offset_x", 0.0)), float(_fit.get("offset_y", 0.0)))
	var size := Vector2(_silhouette.get_size())
	while _next_grain < _grains.size() and _grains[_next_grain].rank <= progress:
		var g: Grain = _grains[_next_grain]
		var point := (offset + Vector2(g.uv.x, 1.0 - g.uv.y) * size) / logical
		var local := ITEM_CENTER + (point - Vector2(0.5, 0.5)) * ITEM_SIZE
		g.origin = p0 + p_x * local.x + p_y * local.y
		g.start = _time
		_next_grain += 1


func _bone_to_canvas(bone: Object, point: Vector2) -> Vector2:
	var spine_local: Vector2 = bone.call(&"local_to_world", point)
	return to_local(_spine.to_global(spine_local))


func _make_grains() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(get_instance_id())
	var silhouette := _angry_silhouette if _angry and _angry_silhouette != null else _silhouette
	var size := silhouette.get_size()
	for i in 1200:
		if _grains.size() >= 158:
			break
		var uv := Vector2(rng.randf(), rng.randf())
		var pixel := Vector2i(int(uv.x * (size.x - 1)), int(uv.y * (size.y - 1)))
		var c := silhouette.get_pixelv(pixel)
		if c.a < 0.70:
			continue
		var g := Grain.new()
		g.uv = uv
		g.source = c
		var n := 0.65 * _noise(uv * 25.0) + 0.35 * _noise(uv * 62.0 + Vector2(19.0, 11.0))
		g.rank = 0.56 * uv.y + 0.18 * (1.0 - uv.x) + 0.26 * n
		g.haze = _grains.size() % 7 == 0
		g.velocity = Vector2(rng.randf_range(29.0, 102.0), rng.randf_range(-90.0, -32.0))
		g.size = rng.randf_range(6.5, 13.0) if g.haze else rng.randf_range(0.9, 3.4)
		g.age_limit = rng.randf_range(0.64, 1.12)
		g.phase = rng.randf_range(-PI, PI)
		g.spin = rng.randf_range(-9.0, 9.0)
		_grains.append(g)
	_grains.sort_custom(func(a: Grain, b: Grain) -> bool: return a.rank < b.rank)


func _draw() -> void:
	for pass_index in 2:
		for i in _next_grain:
			if i >= _grains.size():
				break
			var g: Grain = _grains[i]
			if g.haze != (pass_index == 0):
				continue
			var age := _time - g.start
			if age < 0.0 or age > g.age_limit:
				continue
			var life := age / g.age_limit
			var fade := (1.0 - smoothstep(0.25, 1.0, life)) * smoothstep(0.0, 0.055, age)
			var swirl := 10.0 * (sin(g.phase + 7.5 * age) - sin(g.phase)) * minf(1.0, age * 3.2)
			var at := g.origin + g.velocity * age + Vector2(31.0 * age * age, swirl + 10.0 * age * age)
			var sz := g.size
			if g.haze:
				sz *= 1.0 + 1.35 * life
				var rect := Rect2(at - Vector2(sz * 1.15, sz), Vector2(sz * 2.3, sz * 2.0))
				draw_texture_rect(_haze, rect, false, Color(0.54, 0.52, 0.49, 0.19 * fade))
			else:
				sz *= 1.0 - 0.38 * life
				var tone := 0.18 + g.source.get_luminance() * 0.53
				var ash := Color(tone, tone * 0.975, tone * 0.93)
				var tint := g.source.lerp(ash, smoothstep(0.0, 0.23, life) * 0.85 + 0.15)
				tint.a = fade * 0.94
				draw_set_transform(at, g.phase + age * g.spin, Vector2(sz, sz))
				draw_colored_polygon(_flake, tint)
				draw_set_transform(Vector2.ZERO)


func _make_haze() -> Texture2D:
	var img := Image.create_empty(32, 32, false, Image.FORMAT_RGBA8)
	for y in 32:
		for x in 32:
			var p := (Vector2(x, y) - Vector2(15.5, 15.5)) / 15.5
			var alpha := pow(maxf(0.0, 1.0 - p.length_squared()), 2.65)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
	return ImageTexture.create_from_image(img)


func _hash(p: Vector2) -> float:
	return fposmod(0.025131 * p.x + 0.10983 * p.y + 0.381966 * p.x * p.y, 1.0)


func _noise(p: Vector2) -> float:
	var i := p.floor()
	var f := p - i
	f = f * f * (Vector2(3.0, 3.0) - 2.0 * f)
	return lerpf(lerpf(_hash(i), _hash(i + Vector2.RIGHT), f.x),
		lerpf(_hash(i + Vector2.DOWN), _hash(i + Vector2.ONE), f.x), f.y)
