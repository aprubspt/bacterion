extends Node

# ==========================================
# SIGNALS
# ==========================================
signal round_reset
signal contamination_updated(progress: float, total: float)
signal match_over(winner: String)

# ==========================================
# MATCH SETTINGS
# ==========================================
const ROUNDS_TO_WIN_MATCH = 4  # First to 4 round wins takes the match

# ==========================================
# STATE
# ==========================================
var virus_score: int = 0
var immune_score: int = 0
var round_number: int = 1
var game_over: bool = false

# ==========================================
# READY
# ==========================================
func _ready():
	print("[GameManager] Initialized")
	print("[GameManager] Round %d — FIGHT!" % round_number)

# ==========================================
# CONTAMINATION PROGRESS
# Used by the bot to drive the HUD counter
# ==========================================
func set_contamination_progress(current: float, total: float) -> void:
	emit_signal("contamination_updated", current, total)

# ==========================================
# ROUND WIN CALLS
# Called by bot script or player script
# NOTE: do NOT put reload_current_scene here.
# The bot script handles its own reload.
# ==========================================
func virus_wins_round() -> void:
	if game_over:
		return
	virus_score += 1
	print("[GameManager] === VIRUS WINS ROUND %d ==" % round_number)
	_print_score()
	_check_match_over()

func immune_wins_round() -> void:
	if game_over:
		return
	immune_score += 1
	print("[GameManager] === IMMUNE WINS ROUND %d ===" % round_number)
	_print_score()
	_check_match_over()

# ==========================================
# SCORE DISPLAY
# ==========================================
func _print_score() -> void:
	print("[GameManager] Score — Virus: %d | Immune: %d (Round %d)" % [virus_score, immune_score, round_number])

# ==========================================
# MATCH OVER CHECK
# ==========================================
func _check_match_over() -> void:
	if virus_score >= ROUNDS_TO_WIN_MATCH:
		print("[GameManager] =============================")
		print("[GameManager]  VIRUS WINS THE MATCH!")
		print("[GameManager]  Final: Virus %d - Immune %d" % [virus_score, immune_score])
		print("[GameManager] =============================")
		game_over = true
		emit_signal("match_over", "Virus")
		_full_reset_after_delay(3.0)

	elif immune_score >= ROUNDS_TO_WIN_MATCH:
		print("[GameManager] =============================")
		print("[GameManager]  IMMUNE SYSTEM WINS THE MATCH!")
		print("[GameManager]  Final: Virus %d - Immune %d" % [virus_score, immune_score])
		print("[GameManager] =============================")
		game_over = true
		emit_signal("match_over", "Immune")
		_full_reset_after_delay(3.0)

	else:
		# Match still ongoing — increment round counter and signal
		round_number += 1
		print("[GameManager] Round %d starting..." % round_number)
		emit_signal("round_reset")
		# Note: actual scene reload is handled by the bot script

# ==========================================
# FULL MATCH RESET
# Only called when the entire match is over
# ==========================================
func _full_reset_after_delay(delay: float) -> void:
	await get_tree().create_timer(delay).timeout
	print("[GameManager] Resetting full match...")
	virus_score = 0
	immune_score = 0
	round_number = 1
	game_over = false
	get_tree().reload_current_scene()

# ==========================================
# GETTERS (for HUD or other scripts)
# ==========================================
func get_virus_score() -> int:
	return virus_score

func get_immune_score() -> int:
	return immune_score

func get_round_number() -> int:
	return round_number

func get_score_string() -> String:
	return "Round %d  |  Virus: %d  —  Immune: %d" % [round_number, virus_score, immune_score]
