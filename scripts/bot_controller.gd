extends CharacterBody3D

const SPEED = 3.5
const CHASE_SPEED = 5.0
const ATTACK_RANGE = 20.0
const ATTACK_DAMAGE = 15
const FIRE_RATE = 1.2
const DETECTION_RANGE = 60.0
const MEMORY_DURATION = 6.0
const CONTAMINATION_TIME = 10.0
const GATE_REACH_DIST = 2.5
const STARTUP_BLIND_TIME = 2.0

const MAP_MIN = Vector3(-40, 0, -40)
const MAP_MAX = Vector3(40, 0, 40)

enum State { CHASE, SEARCH, ATTACK, NAVIGATE_TO_GATE, CONTAMINATE }
var state = State.NAVIGATE_TO_GATE

var hp = 100
var max_hp = 100
var player = null
var shoot_timer = 0.0
var is_dead = false
var last_position = Vector3.ZERO
var stuck_timer = 0.0
var nudge_timer = 0.0
var nudge_velocity = Vector3.ZERO
var last_known_player_pos = Vector3.ZERO
var search_timer = 0.0
var spawn_position = Vector3.ZERO
var contamination_progress = 0.0
var on_gate = false
var site_gate = null
var startup_timer = 0.0
var round_over = false
var game_manager = null

var gravity = ProjectSettings.get_setting("physics/3d/default_gravity")

# ==========================================
# READY
# ==========================================
func _ready():
	floor_snap_length = 0.5
	floor_max_angle = deg_to_rad(60)
	floor_block_on_wall = false
	motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
	spawn_position = global_position
	last_position = global_position
	await get_tree().physics_frame
	await get_tree().create_timer(0.5).timeout
	_find_player()
	_find_site_gate()
	game_manager = get_node_or_null("/root/GameManager")

# ==========================================
# FIND NODES
# ==========================================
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
		print("Bot: no site gate found!")

# ==========================================
# HELPERS
# ==========================================
func _random_map_position() -> Vector3:
	var space_state = get_world_3d().direct_space_state
	for i in range(20):
		var x = randf_range(MAP_MIN.x, MAP_MAX.x)
		var z = randf_range(MAP_MIN.z, MAP_MAX.z)
		var ray = PhysicsRayQueryParameters3D.create(Vector3(x, 50, z), Vector3(x, -50, z))
		ray.exclude = [self]
		var hit = space_state.intersect_ray(ray)
		if hit:
			return hit.position + Vector3(0, 1.0, 0)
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
	if startup_timer < STARTUP_BLIND_TIME:
		return false
	if player == null:
		return false
	var dist = global_position.distance_to(player.global_position)
	if dist > DETECTION_RANGE:
		return false
	var space_state = get_world_3d().direct_space_state
	var from = global_position + Vector3(0, 1.0, 0)
	var to = player.global_position + Vector3(0, 1.0, 0)
	var query = PhysicsRayQueryParameters3D.create(from, to)
	query.exclude = [self]
	var result = space_state.intersect_ray(query)
	if not result:
		return true
	return _is_player_collider(result.collider)

# ==========================================
# MAIN LOOP
# ==========================================
func _physics_process(delta):
	if is_dead or round_over:
		return

	startup_timer += delta

	if not is_on_floor():
		velocity.y -= gravity * delta
	else:
		velocity.y = max(velocity.y, 0)

	if player == null:
		_find_player()
		move_and_slide()
		return

	# --- Proximity gate check (fallback if Area3D signals not connected) ---
	if site_gate != null:
		var gate_dist = global_position.distance_to(site_gate.global_position)
		on_gate = gate_dist < GATE_REACH_DIST

	# --- Vision & state transitions ---
	var can_see = _can_see_player()

	if can_see:
		last_known_player_pos = player.global_position
		search_timer = 0.0
		var dist = global_position.distance_to(player.global_position)
		state = State.ATTACK if dist <= ATTACK_RANGE else State.CHASE
	else:
		match state:
			State.ATTACK, State.CHASE:
				state = State.SEARCH if last_known_player_pos != Vector3.ZERO else State.NAVIGATE_TO_GATE
			State.SEARCH:
				search_timer += delta
				if search_timer >= MEMORY_DURATION:
					state = State.NAVIGATE_TO_GATE
					last_known_player_pos = Vector3.ZERO
			State.NAVIGATE_TO_GATE:
				if on_gate:
					state = State.CONTAMINATE
			State.CONTAMINATE:
				if not on_gate:
					state = State.NAVIGATE_TO_GATE

	# --- Stuck detection ---
	stuck_timer += delta
	if stuck_timer >= 1.0:
		if global_position.distance_to(last_position) < 0.15 and state == State.NAVIGATE_TO_GATE:
			var angle = randf_range(0, TAU)
			nudge_velocity = Vector3(cos(angle), 0, sin(angle)) * SPEED
			nudge_timer = 0.5
		last_position = global_position
		stuck_timer = 0.0

	# --- Execute state ---
	if nudge_timer > 0.0:
		nudge_timer -= delta
		velocity.x = nudge_velocity.x
		velocity.z = nudge_velocity.z
	else:
		match state:
			State.CHASE:
				_do_chase()
			State.SEARCH:
				_do_search()
			State.ATTACK:
				_do_attack(delta)
			State.NAVIGATE_TO_GATE:
				_do_navigate_to_gate()
			State.CONTAMINATE:
				_do_contaminate(delta)

	move_and_slide()

# ==========================================
# STATE BEHAVIOURS
# ==========================================
func _do_chase():
	var dir = (player.global_position - global_position).normalized()
	dir.y = 0
	velocity.x = dir.x * CHASE_SPEED
	velocity.z = dir.z * CHASE_SPEED
	_face_player()

func _do_search():
	var dir = (last_known_player_pos - global_position).normalized()
	dir.y = 0
	velocity.x = dir.x * SPEED
	velocity.z = dir.z * SPEED

func _do_attack(delta):
	velocity.x = move_toward(velocity.x, 0, CHASE_SPEED)
	velocity.z = move_toward(velocity.z, 0, CHASE_SPEED)
	_face_player()
	shoot_timer += delta
	if shoot_timer >= FIRE_RATE:
		_shoot_at_player()
		shoot_timer = 0.0

func _do_navigate_to_gate():
	if site_gate == null:
		return
	var to_gate = site_gate.global_position - global_position
	to_gate.y = 0
	if to_gate.length() < GATE_REACH_DIST:
		velocity.x = move_toward(velocity.x, 0, SPEED)
		velocity.z = move_toward(velocity.z, 0, SPEED)
		return
	var dir = to_gate.normalized()
	velocity.x = dir.x * SPEED
	velocity.z = dir.z * SPEED

func _do_contaminate(delta):
	# Bot stands still while contaminating
	velocity.x = move_toward(velocity.x, 0, SPEED)
	velocity.z = move_toward(velocity.z, 0, SPEED)

	contamination_progress += delta

	# Live countdown print
	var seconds_left = int(CONTAMINATION_TIME - contamination_progress) + 1
	print("Contaminating... %d" % seconds_left)

	# Update GameManager HUD if available
	if game_manager != null:
		game_manager.set_contamination_progress(contamination_progress, CONTAMINATION_TIME)

	# Trigger win
	if contamination_progress >= CONTAMINATION_TIME and not round_over:
		round_over = true
		print("SITE GATE CONTAMINATED! Virus wins the round!")
		_trigger_virus_win()

func _trigger_virus_win():
	velocity = Vector3.ZERO

	# Notify GameManager of score (fire and forget - no await here)
	if game_manager != null:
		game_manager.virus_wins_round()

	# The bot ALWAYS handles the reload directly so it cannot silently fail
	await get_tree().create_timer(2.0).timeout
	get_tree().reload_current_scene()

# ==========================================
# UTILITY
# ==========================================
func _face_player():
	if player == null:
		return
	var look_target = Vector3(player.global_position.x, global_position.y, player.global_position.z)
	look_at(look_target, Vector3.UP)

func _shoot_at_player():
	if player == null or is_dead:
		return
	if global_position.distance_to(player.global_position) > ATTACK_RANGE:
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
		else:
			print("SHOOT BLOCKED by: ", result.collider.name)
	else:
		player.take_damage(ATTACK_DAMAGE)

# ==========================================
# DAMAGE & DEATH
# ==========================================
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
	on_gate = false
	print("Bot died - respawning in 3s")
	if game_manager != null:
		game_manager.set_contamination_progress(0.0, CONTAMINATION_TIME)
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
	nudge_timer = 0.0
	startup_timer = 0.0
	print("Bot respawned at: ", global_position)

# ==========================================
# AREA3D GATE SIGNALS (connect in editor)
# ==========================================
func _on_gate_body_entered(body):
	if body == self:
		on_gate = true
		if state == State.NAVIGATE_TO_GATE:
			state = State.CONTAMINATE

func _on_gate_body_exited(body):
	if body == self:
		on_gate = false
		# Only reset if we haven't won yet — prevents jitter cancelling a win
		if not round_over:
			contamination_progress = 0.0
			if game_manager != null:
				game_manager.set_contamination_progress(0.0, CONTAMINATION_TIME)
			if state == State.CONTAMINATE:
				state = State.NAVIGATE_TO_GATE
