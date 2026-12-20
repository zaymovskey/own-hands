extends CharacterBody2D

## Координатор персонажа: Input, физика, цель.
## Состояние — в PlayerState, анимации — в PlayerAnimation.

@export var walk_speed: float = 80.0
@export var run_speed: float = 160.0
@export var target: Node2D

@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D

# У каждого персонажа свой экземпляр состояния и анимаций.
var state: PlayerState
var animation: PlayerAnimation


# Когда узел готов после добавления в дерево сцены.
func _ready() -> void:
	state = PlayerState.new()
	state.walk_speed = walk_speed
	state.run_speed = run_speed

	animation = PlayerAnimation.new(state, sprite)
	animation.setup()


# Вызывается каждый физический кадр.
func _physics_process(_delta: float) -> void:
	# На случай правки скоростей в инспекторе во время игры.
	state.walk_speed = walk_speed
	state.run_speed = run_speed

	# Сеттер состояния сбрасывает переход/фокус; анимация меняет SpriteFrames.
	if Input.is_action_just_pressed("toggle_combat"):
		state.is_combat_mode = not state.is_combat_mode
		animation.sync_sprite_frames()

	# Переключаем фокус на противнике.
	if Input.is_action_just_pressed("toggle_focus"):
		if state.is_combat_mode and is_instance_valid(target):
			state.is_target_locked = not state.is_target_locked

	# Сбрасываем фокус вне боя или при отсутствии цели.
	if not state.is_combat_mode or not is_instance_valid(target):
		state.is_target_locked = false

	# Получаем ввод с клавиатуры.
	var input: Vector2 = Input.get_vector(
		"move_left", "move_right", "move_up", "move_down"
	)

	# Переводим направление движения в изометрическую проекцию.
	state.movement_vector = Vector2(
		input.x - input.y,
		(input.x + input.y) * 0.5
	)

	state.sprint_pressed = Input.is_action_pressed("sprint")

	# current_speed вычисляется геттером. move_and_slide учитывает delta.
	velocity = state.movement_vector * state.current_speed
	move_and_slide()

	if state.movement_vector != Vector2.ZERO:
		state.movement_direction = state.get_direction_from_vector(state.movement_vector)

	if state.is_target_locked:
		var target_direction: Vector2 = target.global_position - global_position
		state.facing = state.get_direction_from_vector(target_direction)

	elif state.movement_vector != Vector2.ZERO:
		state.facing = state.movement_direction

	# Пока идёт смена стойки, не перебиваем её обычной анимацией.
	if state.is_stance_transitioning:
		# Если начали идти во время перехода на месте, меняем его
		# на переход при ходьбе, сохраняя прогресс анимации.
		if state.is_walking and state.walk_transition_start_phase == -1:
			animation.switch_idle_transition_to_walk()
		# Если остановились во время перехода продолжаем его в idle переходе.
		elif not state.is_walking and state.walk_transition_start_phase != -1:
			state.walk_transition_start_phase = -1

		# Обновляем направление анимации перехода с сохранением прогресса.
		animation.update_transition_direction()
		return

	animation.play_current_and_resume_walk_frame()

	# Смена стойки выполняется после обновления движения и анимации:
	# sprite.frame теперь относится к актуальной анимации.
	if state.is_combat_mode:
		if Input.is_action_just_pressed("stance_right"):
			animation.change_stance("right")
		elif Input.is_action_just_pressed("stance_left"):
			animation.change_stance("left")
		elif Input.is_action_just_pressed("stance_top"):
			animation.change_stance("top")
