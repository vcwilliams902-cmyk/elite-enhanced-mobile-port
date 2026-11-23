class_name Vec3D
extends RefCounted

## A position in 64-bit numbers. Godot's Vector3 is 32-bit, which steps about 2 km at Neptune's distance.
## Subtract two of these to get an ordinary Vector3 that is exact enough to draw or steer by.

var x: float
var y: float
var z: float


func _init(px: float = 0.0, py: float = 0.0, pz: float = 0.0) -> void:
	x = px
	y = py
	z = pz


func add(v: Vector3) -> void:
	x += v.x
	y += v.y
	z += v.z


func plus(v: Vector3) -> Vec3D:
	return Vec3D.new(x + v.x, y + v.y, z + v.z)


## From `o` to this point.
func minus(o: Vec3D) -> Vector3:
	return Vector3(x - o.x, y - o.y, z - o.z)


func length() -> float:
	return sqrt(x * x + y * y + z * z)
