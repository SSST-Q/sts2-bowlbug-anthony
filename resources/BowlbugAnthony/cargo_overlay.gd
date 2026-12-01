extends Node2D
## Draw Anthony at the stock items slot without changing the rig or atlas that
## Bloody Spire and Flower Spire use for their per-body effects.

const NORMAL: Texture2D = preload("res://BowlbugAnthony/art/anthony_normal.ctex")
const ANGRY: Texture2D = preload("res://BowlbugAnthony/art/anthony_angry.ctex")
const HEAD_NORMAL: Texture2D = preload("res://BowlbugAnthony/art/head_mask_normal.ctex")
const HEAD_ANGRY: Texture2D = preload("res://BowlbugAnthony/art/head_mask_angry.ctex")
const CARGO_SHADER: Shader = preload("res://BowlbugAnthony/ash_dissolve.gdshader")
const BLOODY_ITEMS := "BloodySpire_Fluid_items"
const HIDE_STONE: Shader = preload("res://BowlbugAnthony/hide_stock_cargo.gdshader")
const FIT := "res://BowlbugAnthony/art/anthony_silhouette.json"
const ITEM_SLOT := "items"
const STOCK_ATTACHMENT := "rock/items"
const ITEM_CENTER := Vector2(-26.730831, 80.160645)
const ITEM_SIZE := Vector2(329.0, 286.0)

var _spine: Node2D
var _layer: Node2D
var _cargo: Sprite2D
var _mesh_nodes: Array[CanvasItem] = []
var _hidden_mesh: CanvasItem
var _mask_slot: Node2D
var _mask_material: ShaderMaterial
var _origin: Vector2
var _units_per_pixel: Vector2
var _angry := false
var _cargo_material: ShaderMaterial
var _head_layer: Node2D
var _head: Sprite2D
var _head_material: ShaderMaterial
var _protect_head := false


func _ready() -> void:
	_spine = get_parent().get_node_or_null("Visuals") as Node2D
	if _spine == null or not _spine.has_signal(&"world_transforms_changed"):
		return
	var fit: Variant = JSON.parse_string(FileAccess.get_file_as_string(FIT))
	if not fit is Dictionary:
		push_warning("Bowlbug Anthony: missing cargo fit.")
		return
	var logical := Vector2(float(fit.get("original_width", 0)), float(fit.get("original_height", 0)))
	if logical.x <= 0.0 or logical.y <= 0.0 or NORMAL.get_size() != ANGRY.get_size():
		push_warning("Bowlbug Anthony: invalid cargo fit or texture size.")
		return
	_units_per_pixel = ITEM_SIZE / logical
	var offset := Vector2(float(fit.get("offset_x", 0)), float(fit.get("offset_y", 0)))
	_origin = ITEM_CENTER - ITEM_SIZE * 0.5 + (offset + Vector2(0.0, NORMAL.get_height())) * _units_per_pixel
	_layer = _add_item_slot(&"AnthonyItemLayer")
	if _layer == null:
		push_warning("Bowlbug Anthony: native SpineSlotNode unavailable.")
		return
	_cargo_material = ShaderMaterial.new()
	_cargo_material.shader = CARGO_SHADER
	_cargo = _make_sprite(_layer, &"AnthonyCargo", _cargo_material)
	_head_layer = _add_item_slot(&"AnthonyHeadLayer")
	if _head_layer != null:
		_head_material = ShaderMaterial.new()
		_head_material.shader = CARGO_SHADER
		_head_material.set_shader_parameter(&"head_pass", true)
		_head = _make_sprite(_head_layer, &"AnthonyHead", _head_material)
	_update_expression()
	_read_mesh_nodes()
	_spine.connect(&"world_transforms_changed", _update_pose)
	_update_pose(_spine)


func _make_sprite(parent: Node2D, node_name: StringName, material: ShaderMaterial) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.name = node_name
	sprite.centered = false
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	sprite.material = material
	sprite.hide()
	parent.add_child(sprite)
	return sprite


func set_angry(angry: bool) -> void:
	_angry = angry
	_update_expression()


func _update_expression() -> void:
	if _cargo != null:
		_cargo.texture = ANGRY if _angry else NORMAL
		_cargo_material.set_shader_parameter(&"head_mask", HEAD_ANGRY if _angry else HEAD_NORMAL)
	if _head != null:
		_head.texture = _cargo.texture
		_head_material.set_shader_parameter(&"head_mask", HEAD_ANGRY if _angry else HEAD_NORMAL)


func set_dissolve_progress(progress: float) -> void:
	if _cargo_material != null:
		_cargo_material.set_shader_parameter(&"progress", progress)
	if _head_material != null:
		_head_material.set_shader_parameter(&"progress", progress)


func _add_item_slot(node_name: StringName) -> Node2D:
	if not ClassDB.can_instantiate(&"SpineSlotNode"):
		return null
	var layer := ClassDB.instantiate(&"SpineSlotNode") as Node2D
	if layer != null:
		layer.name = node_name
		layer.set(&"slot_name", ITEM_SLOT)
		_spine.add_child(layer)
	return layer


func _read_mesh_nodes() -> void:
	_mesh_nodes.clear()
	for child in _spine.get_children(true):
		if child.get_class() == &"SpineMesh2D":
			_mesh_nodes.append(child as CanvasItem)


func _update_pose(_sprite: Object) -> void:
	var skeleton := _spine.call(&"get_skeleton") as Object
	if skeleton == null:
		_clear_pose()
		return
	var slot := skeleton.call(&"find_slot", ITEM_SLOT) as Object
	if slot == null:
		_clear_pose()
		return
	var attachment := slot.call(&"get_attachment") as Object
	var bone := slot.call(&"get_bone") as Object
	var stock := attachment != null and String(attachment.call(&"get_attachment_name")) == STOCK_ATTACHMENT
	if not stock or bone == null or not bool(bone.call(&"is_active")):
		_clear_pose()
		return

	_order_cargo_layers()
	if not _hide_stock_mesh(skeleton, slot):
		_clear_pose()
		return
	var p: Vector2 = bone.call(&"local_to_world", _origin)
	var x: Vector2 = bone.call(&"local_to_world", _origin + Vector2(_units_per_pixel.x, 0.0))
	var y: Vector2 = bone.call(&"local_to_world", _origin - Vector2(0.0, _units_per_pixel.y))
	# SpineSlotNode's convenience transform drops shear. Keep the full item-bone
	# affine by sampling bone points and compensating for the parent slot transform.
	var pose := _spine.global_transform * Transform2D(x - p, y - p, p)
	_cargo.global_transform = pose
	var slot_tint: Color = slot.call(&"get_color")
	var rig_tint: Color = skeleton.call(&"get_color")
	_cargo.self_modulate = slot_tint * rig_tint
	_cargo.show()
	if _head != null:
		_head.visible = _protect_head
		if _protect_head:
			_head.global_transform = pose
			_head.self_modulate = _cargo.self_modulate


func _order_cargo_layers() -> void:
	var first_peer: Node
	var last_peer: Node
	var bloody_marks := false
	for child in _spine.get_children():
		if child == _layer or child == _head_layer or child == _mask_slot:
			continue
		if child.get_class() != &"SpineSlotNode" or String(child.get(&"slot_name")) != ITEM_SLOT:
			continue
		if first_peer == null:
			first_peer = child
		last_peer = child
		if child.name == BLOODY_ITEMS:
			bloody_marks = true
	# Spine inserts followers in reverse order. After the native sort the cargo
	# is below the marks, and only the masked head is above them at the same depth.
	if last_peer != null and _layer.get_index() < last_peer.get_index():
		_spine.move_child(_layer, last_peer.get_index())
	if first_peer != null and _head_layer != null and _head_layer.get_index() > first_peer.get_index():
		_spine.move_child(_head_layer, first_peer.get_index())
	var protect := bloody_marks and _head != null
	if protect != _protect_head:
		_protect_head = protect
		_cargo_material.set_shader_parameter(&"split_head", protect)


func _hide_stock_mesh(skeleton: Object, slot: Object) -> bool:
	var order: Array = skeleton.call(&"get_draw_order")
	if _mesh_nodes.size() != order.size() or (_mesh_nodes.size() > 0 and not is_instance_valid(_mesh_nodes[0])):
		_read_mesh_nodes()
	if _mesh_nodes.size() == order.size():
		var data := slot.call(&"get_data") as Object
		var stock_index := int(data.call(&"get_index"))
		for i in order.size():
			var draw_data := (order[i] as Object).call(&"get_data") as Object
			if int(draw_data.call(&"get_index")) == stock_index:
				var mesh := _mesh_nodes[i]
				if not is_instance_valid(mesh):
					break
				if mesh != _hidden_mesh:
					_restore_mesh()
					_hidden_mesh = mesh
					_hidden_mesh.hide()
				if _mask_slot != null:
					_mask_slot.call(&"set_normal_material", null)
				return true

	# Fallback for a runtime that keeps the internal render mesh private. Only
	# the native items mesh receives this material; third-party mark nodes stay visible.
	_restore_mesh()
	if _mask_slot == null:
		_mask_slot = _add_item_slot(&"AnthonyStoneMask")
		if _mask_slot == null:
			return false
		_mask_material = ShaderMaterial.new()
		_mask_material.shader = HIDE_STONE
	_mask_slot.call(&"set_normal_material", _mask_material)
	_spine.move_child(_mask_slot, 0)
	return true


func _clear_pose() -> void:
	_cargo.hide()
	if _head != null:
		_head.hide()
	_restore_mesh()
	if _mask_slot != null:
		_mask_slot.call(&"set_normal_material", null)


func _restore_mesh() -> void:
	if is_instance_valid(_hidden_mesh):
		_hidden_mesh.show()
	_hidden_mesh = null
