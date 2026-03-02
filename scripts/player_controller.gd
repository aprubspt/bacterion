extends CharacterBody3D

# --- Team Configuration ---
# Change this to "immune" for the immune cell player
var team = "virus"

# --- Stats (set automatically based on team) ---
var max_health: int
var health: int
var speed: float
var sprint_speed: float
var fire_rate: float
var fire_cooldown: float = 0.0

const JUMP_VELOCITY = 4.5
const MOUSE_SENSITIVITY = 0.002

@onready var camera = $Camera3D
@onready var health_label = get_node_or_null("../CanvasLayer/HealthLabel")

var gravity = ProjectSettings.get_setting("physics/3d/default_gravity")
var is_dead = false

func _ready():
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	floor_snap_length = 0.5
	floor_max_angle = deg_to_rad(50)
	_apply_team_stats()
	_update_health_label()

func _apply_team_stats():
	if team == "virus":
		max_health = 150
		health = 150
		speed = 5.0
		sprint_speed = 8.0
		fire_rate = 0.8
	else: # immune
		max_health = 100
		health = 100
		speed = 6.0
		sprint_speed = 9.5
		fire_rate = 0.3

func take_damage(amount: int):
	if is_dead:
		return
	health -= amount
	health = max(health, 0)
	_update_health_label()
	if health <= 0:
		_die()

func _die():
	is_dead = true
	velocity = Vector3.ZERO
	if health_label:
		health_label.text = "HP: 0\nYOU DIED\nRestarting..."
		health_label.modulate = Color(1, 0, 0)
	var timer = get_tree().create_timer(3.0)
	timer.timeout.connect(_respawn)

func _respawn():
	is_dead = false
	health = max_health
	_update_health_label()
	if health_label:
		health_label.modulate = Color(1, 1, 1)
	global_transform.origin = Vector3(0, 2, 0)

func _update_health_label():
	if health_label:
		health_label.text = "HP: %d / %d" % [health, max_health]

func _unhandled_input(event):
	if is_dead:
		return
	if event is InputEventMouseMotion:
		rotate_y(-event.relative.x * MOUSE_SENSITIVITY)
		camera.rotate_x(-event.relative.y * MOUSE_SENSITIVITY)
		camera.rotation.x = clamp(camera.rotation.x, -PI/2, PI/2)
	if event.is_action_pressed("ui_cancel"):
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			if fire_cooldown <= 0.0:
				_shoot()
				fire_cooldown = fire_rate

func _shoot():
	var space_state = get_world_3d().direct_space_state
	var origin = camera.global_transform.origin
	var direction = -camera.global_transform.basis.z
	var end = origin + direction * 100.0

	var query = PhysicsRayQueryParameters3D.create(origin, end)
	query.exclude = [self]
	var result = space_state.intersect_ray(query)

	if result:
		if result.collider.has_method("take_damage"):
			result.collider.take_damage(25)
			# Skip hit marker on bots - they handle their own feedback
			if not result.collider.is_in_group("bots"):
				_spawn_hit_marker(result.position, result.normal)
		else:
			# Hit environment - always show marker
			_spawn_hit_marker(result.position, result.normal)

func _spawn_hit_marker(pos: Vector3, normal: Vector3):
	var hit = MeshInstance3D.new()
	var mesh = BoxMesh.new()
	mesh.size = Vector3(0.15, 0.15, 0.02)
	hit.mesh = mesh
	var mat = StandardMaterial3D.new()
	if team == "virus":
		mat.albedo_color = Color(1.0, 0.2, 0.2) # red
	else:
		mat.albedo_color = Color(0.2, 0.8, 1.0) # blue
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hit.material_override = mat
	get_tree().root.add_child(hit)
	hit.global_transform.origin = pos
	hit.global_transform = hit.global_transform.looking_at(pos + normal, Vector3.UP)
	var timer = get_tree().create_timer(2.0)
	timer.timeout.connect(hit.queue_free)

func _physics_process(delta):
	if is_dead:
		return

	if fire_cooldown > 0.0:
		fire_cooldown -= delta

	if not is_on_floor():
		velocity.y -= gravity * delta
	else:
		velocity.y = max(velocity.y, 0)

	if Input.is_action_just_pressed("ui_accept") and is_on_floor():
		velocity.y = JUMP_VELOCITY

	var current_speed = sprint_speed if Input.is_action_pressed("sprint") else speed

	var input_dir = Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	var direction = (transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()

	if direction:
		velocity.x = direction.x * current_speed
		velocity.z = direction.z * current_speed
	else:
		velocity.x = move_toward(velocity.x, 0, current_speed)
		velocity.z = move_toward(velocity.z, 0, current_speed)

	move_and_slide()
