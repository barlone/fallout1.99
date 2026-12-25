class_name World
extends Node3D
## Turns a parsed location into meshes, lights and wind-driven parts.

const GROUND := preload("res://shaders/ground.gdshader")
const STRUCTURE := preload("res://shaders/structure.gdshader")
const TALL := preload("res://shaders/tall_prop.gdshader")
const TALL_PROPS := ["awning", "windmill", "rib", "keel"]
const GROUND_PIECE := 8.0
const GROUND_LAYER := 2 # lamps skip this layer, their light on it is baked
const WALL_COLORS := {
	"adobe": Color(0.79, 0.70, 0.62, 1.0),
	"copper": Color(0.47, 0.61, 0.58, 0.6),
	"canvas": Color(0.62, 0.47, 0.41, 0.3),
}

var map := AshMap.new()
var size: Vector2
var prop_material := StandardMaterial3D.new()
var figure_material := ShaderMaterial.new() # people and creatures
var lamps: Array[OmniLight3D] = []
var grain: ImageTexture
var ground: Array[Node3D] = []

var _structure: ShaderMaterial
var _tall := ShaderMaterial.new()
var _roofs: Array[Dictionary] = []
var _wheels: Array[Node3D] = []

func load_map(path: String) -> String:
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		return "cannot read " + path
	var error := map.parse(text)
	if error:
		return path + ", " + error
	size = map.info()["size"]
	grain = _grain()
	_build_ground()
	_structure = ShaderMaterial.new()
	_structure.shader = STRUCTURE
	_structure.set_shader_parameter("grain", grain)
	_build_walls()
	_build_roofs()
	prop_material.vertex_color_use_as_albedo = true
	prop_material.vertex_color_is_srgb = true
	prop_material.roughness = 0.85
	figure_material.shader = preload("res://shaders/figure.gdshader")
	figure_material.set_shader_parameter("grain", grain)
	_build_props()
	_scatter()
	_build_lights()
	return ""

func _grain() -> ImageTexture:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.012
	noise.fractal_octaves = 4
	var first := noise.get_seamless_image(512, 512).get_data()
	noise.seed = 77
	var second := noise.get_seamless_image(512, 512).get_data()
	var both := PackedByteArray()
	both.resize(first.size() * 2)
	for i in first.size():
		both[i * 2] = first[i]
		both[i * 2 + 1] = second[i]
	var image := Image.create_from_data(512, 512, false, Image.FORMAT_RG8, both)
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)

func _build_ground() -> void:
	var weights := map.ground_weights(8)
	var wide: int = weights["width"]
	var high: int = weights["height"]
	var image := Image.create_from_data(wide, high, false, Image.FORMAT_RGBA8, weights["pixels"])
	var small := map.ground_weights(1) # tells quickly what a piece of ground holds
	image.generate_mipmaps()
	var cracks := Image.create_from_data(1024, 1024, false, Image.FORMAT_RGB8, AshMap.crack_relief(1024, 18, 2026))
	cracks.generate_mipmaps()
	# Lamp light and contact shadows travel in one texture.
	var light := Image.create_from_data(wide, high, false, Image.FORMAT_RGB8, map.lamp_light(8, false))
	light.convert(Image.FORMAT_RGBA8)
	var pixels := light.get_data()
	var contact := map.ground_contact(8)
	for i in contact.size():
		pixels[i * 4 + 3] = contact[i]
	light = Image.create_from_data(wide, high, false, Image.FORMAT_RGBA8, pixels)
	var inside := Image.create_from_data(wide, high, false, Image.FORMAT_RGB8, map.lamp_light(8, true))
	var values := {
		"weights": ImageTexture.create_from_image(image),
		"lamps_outside": ImageTexture.create_from_image(light),
		"lamps_inside": ImageTexture.create_from_image(inside),
		"map_size": Vector2(wide, high) / 8.0,
		"grain": grain,
		"cracks": ImageTexture.create_from_image(cracks),
	}
	var materials := {} # by the list of defines
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * GROUND_PIECE
	plane.subdivide_width = int(GROUND_PIECE) - 1
	plane.subdivide_depth = int(GROUND_PIECE) - 1
	var margin := int(ceilf(48.0 / GROUND_PIECE))
	var pieces := Vector2i((size / GROUND_PIECE).ceil())
	for z in range(-margin, pieces.y + margin):
		for x in range(-margin, pieces.x + margin):
			var defines := _ground_defines(small, Rect2(Vector2(x, z) * GROUND_PIECE, Vector2.ONE * GROUND_PIECE))
			if not materials.has(defines):
				var shader := Shader.new()
				shader.code = GROUND.code.replace("shader_type spatial;", "shader_type spatial;" + defines)
				var material := ShaderMaterial.new()
				material.shader = shader
				for key: String in values:
					material.set_shader_parameter(key, values[key])
				materials[defines] = material
			var node := MeshInstance3D.new()
			node.mesh = plane
			node.material_override = materials[defines]
			node.position = Vector3(x + 0.5, 0, z + 0.5) * GROUND_PIECE
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.layers = GROUND_LAYER
			node.sorting_offset = -100.0 # drawn last: nothing is spent on ground hidden by houses
			add_child(node)
			ground.append(node)

func _ground_defines(small: Dictionary, piece: Rect2) -> String:
	if not piece.intersects(Rect2(Vector2.ZERO, size).grow(1.0)):
		return ""
	var found := [false, false, false, false]
	var wide: int = small["width"]
	var pixels: PackedByteArray = small["pixels"]
	# Edges wander by up to 0.8 m, and one sample per metre may miss a narrow strip.
	for y in range(maxi(int(piece.position.y) - 2, 0), mini(int(piece.end.y) + 3, small["height"])):
		for x in range(maxi(int(piece.position.x) - 2, 0), mini(int(piece.end.x) + 3, wide)):
			for k in 4:
				found[k] = found[k] or pixels[(y * wide + x) * 4 + k] > 0
	var out := "\n#define ON_MAP"
	if found[0]:
		out += "\n#define HAS_CLAY"
	if found[1] or found[2]:
		out += "\n#define HAS_FLOOR"
	if found[3]:
		out += "\n#define HAS_BRINE"
	return out

## The visible mesh can be cut open; a plain twin keeps the shadow whole.
func _add_structure(mesh: ArrayMesh, material: ShaderMaterial) -> void:
	var visible_part := MeshInstance3D.new()
	visible_part.mesh = mesh
	visible_part.material_override = material
	visible_part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(visible_part)
	var shadow := MeshInstance3D.new()
	shadow.mesh = mesh
	shadow.material_override = prop_material
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	add_child(shadow)

func _build_walls() -> void:
	# One mesh per building-sized chunk keeps per-object light lists short.
	var chunks := {}
	for wall: Dictionary in map.wall_boxes():
		var a: Vector2 = wall["a"]
		var b: Vector2 = wall["b"]
		var middle := (a + b) / 2.0
		var key := Vector2i((middle / 12.0).floor())
		if not chunks.has(key):
			chunks[key] = Shapes.new()
		var height: float = wall["y1"] - wall["y0"]
		var color: Color = WALL_COLORS.get(wall["style"], WALL_COLORS["adobe"])
		(chunks[key] as Shapes).box(
			Vector3(a.distance_to(b), height, wall["thickness"]),
			Vector3(middle.x, wall["y0"] + height / 2.0, middle.y), color,
			Vector3(0, rad_to_deg(-(b - a).angle()), 0))
	for chunk: Shapes in chunks.values():
		_add_structure(chunk.done(), _structure)

func _build_roofs() -> void:
	for roof: Dictionary in map.roofs():
		var rect: Rect2 = roof["rect"]
		var middle := rect.get_center()
		var color: Color = WALL_COLORS.get(roof["style"], WALL_COLORS["canvas"])
		var shape := Shapes.new().box(Vector3(rect.size.x + 0.7, 0.14, rect.size.y + 0.7), Vector3(middle.x, roof["y"] + 0.07, middle.y), color)
		for i in 3:
			shape.box(Vector3(rect.size.x + 0.8, 0.12, 0.16), Vector3(middle.x, roof["y"] + 0.2, rect.position.y + rect.size.y * (i + 0.5) / 3.0), color.darkened(0.3))
		var material := _structure.duplicate() as ShaderMaterial
		_add_structure(shape.done(), material)
		_roofs.append({ "rect": rect.grow(0.2), "material": material, "fade": 0.0 })

func _build_props() -> void:
	_tall.shader = TALL
	var kinds := {}
	for prop: Dictionary in map.props():
		var at: Vector2 = prop["at"]
		var basis := Basis(Vector3.UP, deg_to_rad(prop["yaw"])).scaled(Vector3.ONE * float(prop["scale"]))
		var place := Transform3D(basis, Vector3(at.x, 0, at.y))
		if not kinds.has(prop["kind"]):
			kinds[prop["kind"]] = [] as Array[Transform3D]
		kinds[prop["kind"]].append(place)
		if prop["kind"] == "windmill":
			var wheel := MeshInstance3D.new()
			wheel.mesh = Shapes.sail_wheel()
			wheel.material_override = _tall
			wheel.transform = place * Transform3D(Basis.IDENTITY, Vector3(0, 6.1, 0.6))
			add_child(wheel)
			_wheels.append(wheel)
	for kind: String in kinds:
		var many := MultiMesh.new()
		many.transform_format = MultiMesh.TRANSFORM_3D
		many.mesh = Shapes.prop(kind)
		many.instance_count = kinds[kind].size()
		for i in many.instance_count:
			many.set_instance_transform(i, kinds[kind][i])
		var node := MultiMeshInstance3D.new()
		node.multimesh = many
		node.material_override = prop_material
		add_child(node)
		if kind in TALL_PROPS:
			# As with walls: the visible part opens up, a plain twin keeps the shadow whole.
			var shadow := node.duplicate() as MultiMeshInstance3D
			shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			add_child(shadow)
			node.material_override = _tall
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

## Small things that make the ground less empty: pebbles, shells, dry weed, crystal shards.
func _scatter() -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 4242
	var weights := map.ground_weights(1)
	var pixels: PackedByteArray = weights["pixels"]
	for kind: Array in [["pebbles", 190], ["shell", 90], ["weed", 130], ["shard", 80]]:
		var pieces := {} # by 20 m squares, so that distant ones are culled
		for i in int(kind[1]):
			var at := Vector2(random.randf_range(0.5, size.x - 0.5), random.randf_range(0.5, size.y - 0.5))
			var pixel := (int(at.y + 0.5) * int(weights["width"]) + int(at.x + 0.5)) * 4
			var on_floor := pixels[pixel + 1] + pixels[pixel + 2] + pixels[pixel + 3] > 0
			if on_floor or (pixels[pixel] > 0 and random.randf() < 0.7) or map.is_blocked(at) or map.roofs().any(func(roof: Dictionary) -> bool: return (roof["rect"] as Rect2).grow(0.4).has_point(at)):
				continue
			var turn := Basis(Vector3.UP, random.randf() * TAU).scaled(Vector3.ONE * random.randf_range(0.6, 1.35))
			var key := Vector2i((at / 20.0).floor())
			if not pieces.has(key):
				pieces[key] = [] as Array[Transform3D]
			pieces[key].append(Transform3D(turn, Vector3(at.x, 0, at.y)))
		var mesh := Shapes.prop(kind[0])
		for places: Array[Transform3D] in pieces.values():
			var many := MultiMesh.new()
			many.transform_format = MultiMesh.TRANSFORM_3D
			many.mesh = mesh
			many.instance_count = places.size()
			for i in places.size():
				many.set_instance_transform(i, places[i])
			var node := MultiMeshInstance3D.new()
			node.multimesh = many
			node.material_override = prop_material
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(node)

func _build_lights() -> void:
	for light: Dictionary in map.lights():
		var lamp := OmniLight3D.new()
		lamp.position = light["at"]
		lamp.omni_range = light["range"]
		lamp.light_color = light["color"]
		lamp.set_meta("energy", light["energy"])
		var spot := Vector2(lamp.position.x, lamp.position.z)
		lamp.set_meta("indoor", map.roofs().any(func(roof: Dictionary) -> bool: return (roof["rect"] as Rect2).has_point(spot)))
		lamp.light_cull_mask = 1
		add_child(lamp)
		lamps.append(lamp)

## Point of the ground (y = 0) under a screen point.
static func ground_under(camera: Camera3D, screen: Vector2) -> Vector2:
	var from := camera.project_ray_origin(screen)
	var direction := camera.project_ray_normal(screen)
	var hit := from - direction * (from.y / direction.y)
	return Vector2(hit.x, hit.z)

func update_view(hero: Vector3, to_camera: Vector3, delta: float) -> void:
	for wheel in _wheels:
		wheel.rotate_object_local(Vector3.BACK, delta * 0.9)
	_apply_view(_structure, hero, to_camera)
	_apply_view(_tall, hero, to_camera)
	for roof in _roofs:
		var inside: bool = (roof["rect"] as Rect2).has_point(Vector2(hero.x, hero.z))
		roof["fade"] = move_toward(roof["fade"], 1.0 if inside else 0.0, delta * 4.0)
		roof["material"].set_shader_parameter("fade", roof["fade"])
		_apply_view(roof["material"], hero, to_camera)

## Index of the roofed room at a point, or -1.
func room_at(at: Vector2, margin := 0.0) -> int:
	for i in _roofs.size():
		if (_roofs[i]["rect"] as Rect2).grow(margin).has_point(at):
			return i
	return -1

func room(index: int) -> Rect2:
	return _roofs[index]["rect"]

## 0 in the open, 1 inside; follows the roof that lifts over the hero.
func under_roof() -> float:
	return _roofs.reduce(func(most: float, roof: Dictionary) -> float: return maxf(most, roof["fade"]), 0.0)

func _apply_view(material: ShaderMaterial, hero: Vector3, to_camera: Vector3) -> void:
	material.set_shader_parameter("hero", hero + Vector3(0, 0.9, 0))
	material.set_shader_parameter("to_camera", to_camera)
