extends CharacterBody3D

const SPEED = 3.5
const CHASE_SPEED = 5.0
const ATTACK_RANGE = 20.0
const ATTACK_DAMAGE = 15
const FIRE_RATE = 1.2
const DETECTION_RANGE = 60.0
const ROAM_RADIUS = 20.0
const MEMORY_DURATION = 8.0
const CONTAMINATION_TIME = 5.0

const MAP_MIN = Vector3(-40, 0, -40)
const MAP_MAX = Vector3(40, 0, 40)

enum State { ROAM, CHASE, SEARCH, ATTACK, NAVIGATE_TO_GATE, CONTAMINATE }
var state = State.NAVIGATE_TO_GATE

var hp = 100
var max_hp = 100
var player = null
var shoot_timer = 0.0
var roam_timer = 0.0
var roam_target = Vector3.ZERO
var is_dead = false
var last_position = Vector3.ZERO
var stuck_timer = 0.0
var last_known_player_pos = Vector3.ZERO
var search_timer = 0.0
var spawn_position = Vector3.ZERO
var contamination_progress = 0.0
var on_gate = false
var site_gate = null

var gravity = ProjectSettings.get_setting("physics/3d/default_gravity")

@onready var nav_agent = $NavigationAgent3D

func _ready():
	floor_snap_length = 0.5
	floor_max_angle = deg_to_rad(60)
	floor_block_on_wall = false
	motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
	nav_agent.path_desired_distance = 0.5
	nav_agent.target_desired_distance = 1.0
	spawn_position = global_position
	await get_tree().physics_frame
	await get_tree().create_timer(0.5).timeout
	_find_player()
	_find_site_gate()
	_pick_roam_target()

func _find_player():
	var players = get_tree().get_nodes_in_group("players")
	if players.size() > 0:
		player = players[0]
		print("Bot: found player -> ", player.name)
	else:
		print("Bot: no player in group!")

func _find_site_gate():
	var gates = get_tree().get_nodes_in_group("site_gate")
	if gates.size() > 0:
		site_gate = gates[0]
		print("Bot: found site gate -> ", site_gate.name)
	else:
		print("Bot: no site gate! Add Site_Gate node to group 'site_gate'")

func _pick_roam_target():
	roam_target = global_position + Vector3(
		randf_range(-ROAM_RADIUS, ROAM_RADIUS),
		0,
		randf_range(-ROAM_RADIUS, ROAM_RADIUS)
	)
	roam_timer = randf_range(3.0, 6.0)

func _random_map_position() -> Vector3:
	var space_state = get_world_3d().direct_space_state
	var shape = SphereShape3D.new()
	shape.radius = 0.6
	var params = PhysicsShapeQueryParameters3D.new()
	params.shape = shape
	params.exclude = [self]

	for i in range(20):
		var x = randf_range(MAP_MIN.x, MAP_MAX.x)
		var z = randf_range(MAP_MIN.z, MAP_MAX.z)
		var ray = PhysicsRayQueryParameters3D.create(
			Vector3(x, 50, z),
			Vector3(x, -50, z)
		)
		ray.exclude = [self]
		var hit = space_state.intersect_ray(ray)
		if not hit:
			continue
		var candidate = hit.position + Vector3(0, 1.0, 0)
		params.transform = Transform3D(Basis.IDENTITY, candidate)
		var collisions = space_state.intersect_shape(params)
		if collisions.size() == 0:
			return candidate

	print("Bot: no clear spawn found, using original spawn")
	return spawn_position

func _is_player_collider(collider) -> bool:
	if collider == null:
		return false
	var node = collider
	while node != null:
		if node == player:
			return true
		node = node.get_parent()
	return false

func _can_see_player() -> bool:
	if player == null:
		return false
	var space_state = get_world_3d().direct_space_state
	var from = global_position + Vector3(0, 1.0, 0)
	var to = player.global_position + Vector3(0, 1.0, 0)
	var query = PhysicsRayQueryParameters3D.create(from, to)
	query.exclude = [self]
	var result = space_state.intersect_ray(query)
	if not result:
		return true
	if _is_player_collider(result.collider):
		return true
	return false

func _physics_process(delta):
	if is_dead:
		return

	if not is_on_floor():
		velocity.y -= gravity * delta
	else:
		velocity.y = max(velocity.y, 0)

	if player == null:
		_find_player()
		move_and_slide()
		return

	var dist = global_position.distance_to(player.global_position)
	var can_see = _can_see_player()

	if can_see:
		last_known_player_pos = player.global_position
		search_timer = 0.0

	# Player spotted — always takes priority over gate logic
	if can_see and dist <= ATTACK_RANGE:
		state = State.ATTACK
	elif can_see and dist <= DETECTION_RANGE:
		state = State.CHASE
	elif not can_see and state == State.ATTACK or state == State.CHASE:
		# Lost sight — go back to gate
		if last_known_player_pos != Vector3.ZERO and search_timer < MEMORY_DURATION:
			state = State.SEARCH
		else:
			state = State.NAVIGATE_TO_GATE

	match state:
		State.ROAM:
			_do_roam(delta)
		State.CHASE:
			_do_chase()
		State.SEARCH:
			search_timer += delta
			_do_search()
		State.ATTACK:
			_do_attack(delta)
		State.NAVIGATE_TO_GATE:
			_do_navigate_to_gate(delta)
		State.CONTAMINATE:
			_do_contaminate(delta)
			# Still watch for player while capturing
			if can_see and dist <= ATTACK_RANGE:
				contamination_progress = 0.0
				state = State.ATTACK

	move_and_slide()

func _do_roam(delta):
	roam_timer -= delta
	stuck_timer += delta
	if stuck_timer >= 1.0:
		if global_position.distance_to(last_position) < 0.3:
			_pick_roam_target()
		last_position = global_position
		stuck_timer = 0.0
	if roam_timer <= 0:
		_pick_roam_target()
		return
	var dist_to_target = global_position.distance_to(roam_target)
	if dist_to_target < 1.5:
		_pick_roam_target()
		return
	var dir = (roam_target - global_position).normalized()
	dir.y = 0
	velocity.x = dir.x * SPEED
	velocity.z = dir.z * SPEED

func _do_chase():
	var dir = (player.global_position - global_position).normalized()
	dir.y = 0
	velocity.x = dir.x * CHASE_SPEED
	velocity.z = dir.z * CHASE_SPEED
	_face_player()

func _do_search():
	var dist_to_last = global_position.distance_to(last_known_player_pos)
	if dist_to_last < 2.0:
		velocity.x = move_toward(velocity.x, 0, CHASE_SPEED)
		velocity.z = move_toward(velocity.z, 0, CHASE_SPEED)
		# Done searching — head back to gate
		if search_timer >= MEMORY_DURATION:
			state = State.NAVIGATE_TO_GATE
	else:
		var dir = (last_known_player_pos - global_position).normalized()
		dir.y = 0
		velocity.x = dir.x * CHASE_SPEED
		velocity.z = dir.z * CHASE_SPEED

func _do_attack(delta):
	velocity.x = move_toward(velocity.x, 0, CHASE_SPEED)
	velocity.z = move_toward(velocity.z, 0, CHASE_SPEED)
	_face_player()
	shoot_timer += delta
	if shoot_timer >= FIRE_RATE:
		_shoot_at_player()
		shoot_timer = 0.0

func _do_navigate_to_gate(delta):
	if site_gate == null:
		_do_roam(delta)
		return
	nav_agent.target_position = site_gate.global_position
	if nav_agent.is_navigation_finished():
		if on_gate:
			state = State.CONTAMINATE
		return
	var next = nav_agent.get_next_path_position()
	var dir = (next - global_position).normalized()
	dir.y = 0
	velocity.x = dir.x * SPEED
	velocity.z = dir.z * SPEED

func _do_contaminate(delta):
	# Stand still and capture
	velocity.x = move_toward(velocity.x, 0, SPEED)
	velocity.z = move_toward(velocity.z, 0, SPEED)
	contamination_progress += delta
	print("Contaminating: %.1f / %.1f" % [contamination_progress, CONTAMINATION_TIME])
	if contamination_progress >= CONTAMINATION_TIME:
		print("SITE GATE CONTAMINATED! Virus wins!")
		# TODO: trigger your round-end logic here
		contamination_progress = 0.0

func _face_player():
	if player == null:
		return
	var look_target = Vector3(player.global_position.x, global_position.y, player.global_position.z)
	look_at(look_target, Vector3.UP)

func _shoot_at_player():
	if player == null or is_dead:
		return
	var dist = global_position.distance_to(player.global_position)
	if dist > ATTACK_RANGE:
		return
	var space_state = get_world_3d().direct_space_state
	var from = global_position + Vector3(0, 1.0, 0)
	var to = player.global_position + Vector3(0, 1.0, 0)
	var query = PhysicsRayQueryParameters3D.create(from, to)
	query.exclude = [self]
	var result = space_state.intersect_ray(query)
	if result:
		if _is_player_collider(result.collider):
			player.take_damage(ATTACK_DAMAGE)
			print("DAMAGE DEALT: ", ATTACK_DAMAGE)
		else:
			print("SHOOT BLOCKED by: ", result.collider.name)
	else:
		player.take_damage(ATTACK_DAMAGE)
		print("DAMAGE DEALT (clear shot): ", ATTACK_DAMAGE)

func take_damage(amount):
	if is_dead:
		return
	hp -= amount
	hp = max(hp, 0)
	print("Bot HP: ", hp)
	if hp <= 0:
		_die()

func _die():
	is_dead = true
	visible = false
	contamination_progress = 0.0
	print("Bot died - respawning in 3s")
	await get_tree().create_timer(3.0).timeout
	global_position = _random_map_position()
	hp = max_hp
	is_dead = false
	visible = true
	state = State.NAVIGATE_TO_GATE
	last_known_player_pos = Vector3.ZERO
	search_timer = 0.0
	shoot_timer = 0.0
	stuck_timer = 0.0
	print("Bot respawned at: ", global_position)

# Call these from an Area3D on the Site_Gate node
func _on_gate_body_entered(body):
	if body == self:
		on_gate = true
		if state == State.NAVIGATE_TO_GATE:
			state = State.CONTAMINATE

func _on_gate_body_exited(body):
	if body == self:
		on_gate = false
		contamination_progress = 0.0
		if state == State.CONTAMINATE:
			state = State.NAVIGATE_TO_GATE
