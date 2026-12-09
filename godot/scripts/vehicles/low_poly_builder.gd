## LowPolyBuilder — flat-shaded, vertex-coloured primitives for the vehicle models built in code
## (HmmwvModel, Aavp7a1Model): boxes, extruded side profiles, panels, cylinders and disks, all into
## one SurfaceTool, so a model is one mesh and one draw call. Front faces wind clockwise (Godot);
## every face is turned to face away from a point inside its solid.
## Heights passed as `h` are above `ground` (the model's ground line in the mesh frame); points
## passed as Vector3 are in the mesh frame.

extends RefCounted
class_name LowPolyBuilder

var st := SurfaceTool.new()
var ground: float = 0.0


func _init(ground_y: float = 0.0) -> void:
	ground = ground_y
	st.begin(Mesh.PRIMITIVE_TRIANGLES)


## The finished mesh with one surface in `mat`.
func commit(mat: Material) -> ArrayMesh:
	var mesh := st.commit()
	mesh.surface_set_material(0, mat)
	return mesh

## A triangle facing away from `inside` (a point inside the solid).
func tri(a: Vector3, b: Vector3, c: Vector3, inside: Vector3, col: Color) -> void:
	var n := (c - a).cross(b - a)
	if n.length_squared() < 1e-12:
		return
	if n.dot((a + b + c) / 3.0 - inside) < 0.0:
		var t := b
		b = c
		c = t
		n = -n
	n = n.normalized()
	for p: Vector3 in [a, b, c]:
		st.set_color(col)
		st.set_normal(n)
		st.add_vertex(p)


func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, inside: Vector3, col: Color) -> void:
	tri(a, b, c, inside, col)
	tri(a, c, d, inside, col)


## An axis box: half-width `hx` across X, from ground height h0 to h1, `lz` long along Z.
func box(centre: Vector3, hx: float, h0: float, h1: float, lz: float, col: Color) -> void:
	var y0 := ground + h0
	var y1 := ground + h1
	var c := Vector3(centre.x, (y0 + y1) * 0.5, centre.z)
	box_local(c, Vector3(hx, (y1 - y0) * 0.5, lz * 0.5), col)


## An axis box by centre and half extents, in the mesh frame.
func box_local(c: Vector3, half: Vector3, col: Color) -> void:
	var p: Array[Vector3] = []
	for i in range(8):
		p.append(c + Vector3(half.x * (1 if i & 1 else -1), half.y * (1 if i & 2 else -1), half.z * (1 if i & 4 else -1)))
	for f: Array in [[0, 1, 3, 2], [4, 5, 7, 6], [0, 1, 5, 4], [2, 3, 7, 6], [0, 2, 6, 4], [1, 3, 7, 5]]:
		quad(p[f[0]], p[f[1]], p[f[2]], p[f[3]], c, col)


## A box turned `ang` about Y: `size.x` thick radially, `size.y` long tangentially.
func box_rot(centre: Vector3, size: Vector2, h0: float, h1: float, ang: float, col: Color) -> void:
	var radial := Vector3(cos(ang), 0.0, sin(ang)) * size.x * 0.5
	var tangent := Vector3(-sin(ang), 0.0, cos(ang)) * size.y * 0.5
	var y0 := ground + h0
	var y1 := ground + h1
	var c := Vector3(centre.x, (y0 + y1) * 0.5, centre.z)
	var p: Array[Vector3] = []
	for i in range(8):
		var q := Vector3(centre.x, y1 if i & 2 else y0, centre.z)
		q += radial * (1 if i & 1 else -1) + tangent * (1 if i & 4 else -1)
		p.append(q)
	for f: Array in [[0, 1, 3, 2], [4, 5, 7, 6], [0, 1, 5, 4], [2, 3, 7, 6], [0, 2, 6, 4], [1, 3, 7, 5]]:
		quad(p[f[0]], p[f[1]], p[f[2]], p[f[3]], c, col)


## A side profile (z, ground height) extruded across X to ±half. The profile must be convex.
func prism(prof: Array[Vector2], half: float, col: Color) -> void:
	prism_x(prof, -half, half, col)


## A side profile (z, ground height) extruded across X from x0 to x1. The profile must be convex.
func prism_x(prof: Array[Vector2], x0: float, x1: float, col: Color) -> void:
	var centre2 := Vector2.ZERO
	for q in prof:
		centre2 += q
	centre2 /= prof.size()
	var inside := Vector3((x0 + x1) * 0.5, ground + centre2.y, centre2.x)
	var left: Array[Vector3] = []
	var right: Array[Vector3] = []
	for q in prof:
		left.append(Vector3(x0, ground + q.y, q.x))
		right.append(Vector3(x1, ground + q.y, q.x))
	for i in range(1, prof.size() - 1):
		tri(left[0], left[i], left[i + 1], inside, col)
		tri(right[0], right[i], right[i + 1], inside, col)
	for i in range(prof.size()):
		var j := (i + 1) % prof.size()
		quad(left[i], left[j], right[j], right[i], inside, col)


## A flat panel on a side face at x (facing `side`): z0..z1, ground heights h0..h1.
func panel(x: float, side: float, z0: float, z1: float, h0: float, h1: float, col: Color) -> void:
	var xo := x + side * 0.006
	var inside := Vector3(x - side, ground + h0, z0)
	quad(Vector3(xo, ground + h0, z0), Vector3(xo, ground + h0, z1), Vector3(xo, ground + h1, z1), Vector3(xo, ground + h1, z0), inside, col)


## A pane on the raked face from profile point a to b (z, h), from t0 to t1 along it, x0..x1,
## `lift` m proud of the face (more for a pane on top of another).
func slanted_pane(a: Vector2, b: Vector2, t0: float, t1: float, x0: float, x1: float, col: Color, lift: float = 0.008) -> void:
	var d := (b - a).normalized()
	var out := Vector2(-d.y, d.x)  # (z, h): forward and up from the raked face
	if out.x > 0.0:
		out = -out
	var p0 := a.lerp(b, t0) + out * lift
	var p1 := a.lerp(b, t1) + out * lift
	var inside := Vector3((x0 + x1) * 0.5, ground + a.y - out.y, a.x - out.x)
	quad(Vector3(x0, ground + p0.y, p0.x), Vector3(x1, ground + p0.y, p0.x),
		Vector3(x1, ground + p1.y, p1.x), Vector3(x0, ground + p1.y, p1.x), inside, col)


## An upright cylinder at (x, z) from ground height h0 to h1.
func cylinder_y(centre: Vector3, r: float, h0: float, h1: float, seg: int, col: Color) -> void:
	var y0 := ground + h0
	var y1 := ground + h1
	var axis_mid := Vector3(centre.x, (y0 + y1) * 0.5, centre.z)
	for i in range(seg):
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		var p0 := Vector3(centre.x + cos(a0) * r, 0.0, centre.z + sin(a0) * r)
		var p1 := Vector3(centre.x + cos(a1) * r, 0.0, centre.z + sin(a1) * r)
		quad(Vector3(p0.x, y0, p0.z), Vector3(p1.x, y0, p1.z), Vector3(p1.x, y1, p1.z), Vector3(p0.x, y1, p0.z), axis_mid, col)
		tri(Vector3(centre.x, y1, centre.z), Vector3(p0.x, y1, p0.z), Vector3(p1.x, y1, p1.z), axis_mid, col)


## A cylinder along Z: from `front` (mesh frame) `length` m backwards (+Z).
func cylinder_z(front: Vector3, r: float, length: float, seg: int, col: Color) -> void:
	var mid := front + Vector3(0.0, 0.0, length * 0.5)
	for i in range(seg):
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		var o0 := Vector3(cos(a0) * r, sin(a0) * r, 0.0)
		var o1 := Vector3(cos(a1) * r, sin(a1) * r, 0.0)
		var back := Vector3(0.0, 0.0, length)
		quad(front + o0, front + o1, front + o1 + back, front + o0 + back, mid, col)
		tri(front, front + o0, front + o1, mid, col)


## A tube along Y around the origin, radius r, from y0 to y1 (open ends).
func ring_y(r: float, y0: float, y1: float, seg: int, col: Color, outward: bool) -> void:
	for i in range(seg):
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		var p0 := Vector3(cos(a0) * r, 0.0, sin(a0) * r)
		var p1 := Vector3(cos(a1) * r, 0.0, sin(a1) * r)
		var inside := Vector3(0.0, (y0 + y1) * 0.5, 0.0) if outward else (p0 + p1)
		quad(Vector3(p0.x, y0, p0.z), Vector3(p1.x, y0, p1.z), Vector3(p1.x, y1, p1.z), Vector3(p0.x, y1, p0.z), inside, col)


## A disk at height y facing `facing` (+1 up, -1 down).
func disk_y(y: float, r: float, seg: int, col: Color, facing: float) -> void:
	var inside := Vector3(0.0, y - facing, 0.0)
	for i in range(seg):
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		tri(Vector3(0.0, y, 0.0), Vector3(cos(a0) * r, y, sin(a0) * r), Vector3(cos(a1) * r, y, sin(a1) * r), inside, col)


## A ring between radii r0 and r1 at height y, facing `facing` (+1 up, -1 down).
func annulus_y(y: float, r0: float, r1: float, seg: int, col: Color, facing: float) -> void:
	var inside := Vector3(0.0, y - facing, 0.0)
	var up := Vector3(0.0, y, 0.0)
	for i in range(seg):
		var c0 := Vector3(cos(TAU * i / seg), 0.0, sin(TAU * i / seg))
		var c1 := Vector3(cos(TAU * (i + 1) / seg), 0.0, sin(TAU * (i + 1) / seg))
		quad(up + c0 * r0, up + c1 * r0, up + c1 * r1, up + c0 * r1, inside, col)


## A flat panel across X on the front (z < 0) or back face at z: x0..x1, ground heights h0..h1.
func face(z: float, x0: float, x1: float, h0: float, h1: float, col: Color) -> void:
	var inside := Vector3((x0 + x1) * 0.5, ground + h0, z + (1.0 if z < 0.0 else -1.0))
	quad(Vector3(x0, ground + h0, z), Vector3(x1, ground + h0, z), Vector3(x1, ground + h1, z), Vector3(x0, ground + h1, z), inside, col)


## A strip lying on the sloped hood from (z0, h0) to (z1, h1): x0..x1 across, t0..t1 along it.
func hood_strip(z0: float, h0: float, z1: float, h1: float, x0: float, x1: float, t0: float, t1: float, col: Color) -> void:
	var p := Vector2(z0, h0).lerp(Vector2(z1, h1), t0)
	var q := Vector2(z0, h0).lerp(Vector2(z1, h1), t1)
	var lift := 0.006
	var inside := Vector3((x0 + x1) * 0.5, ground + p.y - 1.0, p.x)
	quad(Vector3(x0, ground + p.y + lift, p.x), Vector3(x1, ground + p.y + lift, p.x),
		Vector3(x1, ground + q.y + lift, q.x), Vector3(x0, ground + q.y + lift, q.x), inside, col)


## A ring between radii r0 and r1 in the plane x (a side face) around (z, ground height h),
## facing `facing` (+1 toward +X, -1 toward -X). r0 0 makes a disk.
func annulus_x(x: float, z: float, h: float, r0: float, r1: float, seg: int, col: Color, facing: float) -> void:
	var c := Vector3(x, ground + h, z)
	var inside := c - Vector3(facing, 0.0, 0.0)
	for i in range(seg):
		var o0 := Vector3(0.0, sin(TAU * i / seg), cos(TAU * i / seg))
		var o1 := Vector3(0.0, sin(TAU * (i + 1) / seg), cos(TAU * (i + 1) / seg))
		if r0 <= 0.0:
			tri(c, c + o0 * r1, c + o1 * r1, inside, col)
		else:
			quad(c + o0 * r0, c + o1 * r0, c + o1 * r1, c + o0 * r1, inside, col)


## A flat panel facing up at ground height h: x0..x1, z0..z1.
func top_panel(x0: float, x1: float, z0: float, z1: float, h: float, col: Color) -> void:
	var y := ground + h
	var inside := Vector3((x0 + x1) * 0.5, y - 1.0, (z0 + z1) * 0.5)
	quad(Vector3(x0, y, z0), Vector3(x1, y, z0), Vector3(x1, y, z1), Vector3(x0, y, z1), inside, col)
