class_name PlayerAnimation
extends RefCounted

## Управление анимациями одного персонажа.
## Читает состояние из PlayerState и пишет только в AnimatedSprite2D.

const NORMAL_FRAMES: SpriteFrames = preload(
	"res://assets/characters/hero/locomotion/locomotion.tres"
)

const COMBAT_FRAMES: SpriteFrames = preload(
	"res://assets/characters/hero/sword_combat/sword_combat.tres"
)

var state: PlayerState
var sprite: AnimatedSprite2D


func _init(p_state: PlayerState, p_sprite: AnimatedSprite2D) -> void:
	state = p_state
	sprite = p_sprite


# Начальная настройка после появления sprite в дереве сцены.
func setup() -> void:
	sprite.sprite_frames = NORMAL_FRAMES
	sprite.animation_finished.connect(on_animation_finished)


# Подстраиваем набор кадров под текущий боевой режим в состоянии.
func sync_sprite_frames() -> void:
	if state.is_combat_mode:
		sprite.sprite_frames = COMBAT_FRAMES
	else:
		sprite.sprite_frames = NORMAL_FRAMES

var stance_transition_name: String:
	get:
		if state.walk_transition_start_phase != -1:
			return get_walk_transition_name(
				state.walk_transition_start_phase
			)

		return (
			"sword_"
			+ state.current_stance
			+"_to_"
			+ state.target_stance
			+"_"
			+ state.facing_name
		)

func update_transition_direction() -> void:
	var new_animation_name: String = stance_transition_name

	# Если анимация не изменилась, продолжаем её воспроизводить.
	if sprite.animation == new_animation_name:
		return

	# Запоминаем прогресс текущего перехода.
	var frame: int = sprite.frame
	var progress: float = sprite.frame_progress

	# Запускаем переход в новом направлении.
	sprite.play(new_animation_name, PlayerState.STANCE_TRANSITION_SPEED)

	# Продолжаем с того же кадра.
	sprite.set_frame_and_progress(frame, progress)


# Префикс боевой ходьбы зависит от относительного направления.
var sword_movement_prefix: String:
	get:
		match state.relative_direction:
			0:
				return "sword_walk_forward_"
			1:
				return "sword_walk_forward_right_"
			2:
				return "sword_walk_right_"
			3:
				return "sword_walk_back_right_"
			4:
				return "sword_walk_back_"
			5:
				return "sword_walk_back_left_"
			6:
				return "sword_walk_left_"
			7:
				return "sword_walk_forward_left_"

		return "sword_walk_forward_"


# Имя обычной анимации без учёта направления взгляда.
var animation_prefix: String:
	get:
		if state.is_combat_mode:
			if state.is_walking:
				return sword_movement_prefix + state.current_stance + "_"

			return "sword_idle_" + state.current_stance + "_"

		if state.is_walking:
			return "walk_"

		if state.is_running:
			return "run_"

		return "idle_"


# Полное имя обычной анимации. Например: sword_walk_forward_left_South.
var animation_name: String:
	get:
		return animation_prefix + state.facing_name


# Собираем имя перехода при ходьбе.
# Например: sword_walk_forward_tr_right_to_left_p05_South.
func get_walk_transition_name(phase_index: int) -> String:
	var phase_name: String = "p%02d" % phase_index

	return (
		sword_movement_prefix
		+"tr_"
		+ state.current_stance
		+"_to_"
		+ state.target_stance
		+"_"
		+ phase_name
		+"_"
		+ state.facing_name
	)


# Вызывается после окончания незацикленной анимации.
func on_animation_finished() -> void:
	if not state.is_stance_transitioning:
		return

	state.current_stance = state.target_stance
	state.is_stance_transitioning = false


# Обычное воспроизведение и однократное восстановление фазы ходьбы.
func play_current_and_resume_walk_frame() -> void:
	# Имя анимации автоматически вычисляется геттером.
	sprite.play(animation_name)

	# После walk_tr продолжаем ходьбу с рассчитанного кадра.
	# При остановке не переносим кадр ходьбы в idle.
	if state.walk_transition_start_phase != -1:
		if state.is_combat_mode and state.is_walking:
			sprite.frame = state.pending_walk_resume_frame

		# Очищаем начальную фазу, чтобы не восстанавливать кадр повторно.
		state.walk_transition_start_phase = -1


# Начинаем переход в новую стойку.
func change_stance(new_stance: String) -> void:
	if state.is_stance_transitioning:
		return

	if state.current_stance == new_stance:
		return

	# Сеттер проверит допустимость новой стойки.
	state.target_stance = new_stance

	if state.is_walking:
		# Запоминаем фазу текущей ходьбы до запуска перехода.
		# Именно из неё геттер позже вычислит кадр возобновления ходьбы.
		state.walk_transition_start_phase = sprite.frame

		var walk_transition_name: String = get_walk_transition_name(
			state.walk_transition_start_phase
		)

		state.is_stance_transitioning = true
		sprite.play(walk_transition_name, PlayerState.STANCE_TRANSITION_SPEED)
		return

	# Переход на месте: восстанавливать фазу ходьбы не нужно.
	state.walk_transition_start_phase = -1

	var spot_transition_name: String = (
		"sword_"
		+ state.current_stance
		+"_to_"
		+ state.target_stance
		+"_"
		+ state.facing_name
	)

	state.is_stance_transitioning = true
	sprite.play(spot_transition_name, PlayerState.STANCE_TRANSITION_SPEED)


# Начали движение, пока проигрывается переход между стойками на месте.
func switch_idle_transition_to_walk() -> void:
	# Сохраняем текущий кадр перехода и прогресс внутри этого кадра.
	var transition_frame: int = sprite.frame
	var transition_progress: float = sprite.frame_progress

	# Поскольку до этого персонаж стоял, начинаем ходьбу с фазы p00.
	# Это также определяет будущий кадр возобновления ходьбы: 0 + 4 = 4.
	state.walk_transition_start_phase = 0

	var transition_name: String = get_walk_transition_name(state.walk_transition_start_phase)

	# Меняем разновидность перехода, но не начинаем его с начала.
	sprite.play(transition_name, PlayerState.STANCE_TRANSITION_SPEED)
	sprite.set_frame_and_progress(transition_frame, transition_progress)
