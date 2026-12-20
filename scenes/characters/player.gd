extends CharacterBody2D

# export для изменения скорости в инспекторе в Godot
@export var walk_speed: float = 80.0
@export var run_speed: float = 160.0

# @onready для получения ссылки на узел в коде
@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D

# Набор спрайтов назначенный в Godot узлу $AnimatedSprite2D
const NORMAL_FRAMES: SpriteFrames = preload(
    "res://assets/characters/hero/locomotion/locomotion.tres"
)

const COMBAT_FRAMES: SpriteFrames = preload(
    "res://assets/characters/hero/sword_combat/sword_combat.tres"
)
	

enum Stance {
	RIGHT,
	LEFT,
	TOP
}

const STANCE_NAMES = {
	Stance.RIGHT: "Right",
	Stance.LEFT: "Left",
	Stance.TOP: "Top"
}

var current_stance: Stance = Stance.RIGHT
var previous_stance: Stance = current_stance

enum Direction {
	EAST,
	SOUTHEAST,
	SOUTH,
	SOUTHWEST,
	WEST,
	NORTHWEST,
	NORTH,
	NORTHEAST
}

const DIRECTION_NAMES = {
	Direction.EAST: "East",
	Direction.SOUTHEAST: "Southeast",
	Direction.SOUTH: "South",
	Direction.SOUTHWEST: "Southwest",
	Direction.WEST: "West",
	Direction.NORTHWEST: "Northwest",
	Direction.NORTH: "North",
	Direction.NORTHEAST: "Northeast"
}

var facing: Direction = Direction.SOUTH

var is_running: bool = false
var is_walking: bool = false

var is_combat_mode: bool = false

var is_target_locked: bool = false

@export var target: Node2D

var movement_direction: Direction = Direction.SOUTH

var is_stance_transitioning: bool = false

var default_stance: Stance = Stance.RIGHT
var target_stance: Stance = default_stance


# Когда вызывается: Когда узел готов после добавления в дерево сцены
func _ready() -> void:
	print(NORMAL_FRAMES.resource_path)
	print(NORMAL_FRAMES.get_animation_names())
	print(COMBAT_FRAMES.resource_path)
	print(COMBAT_FRAMES.get_animation_names())

	sprite.animation_finished.connect(_on_animation_finished)

func _on_animation_finished() -> void:
	if is_stance_transitioning:
		current_stance = target_stance
		is_stance_transitioning = false


# Когда вызывается: Каждый кадр
# func _process(delta: float) -> void:
#     print("Player is processing", delta)

# Когда вызывается: С фиксированной частотой, по умолчанию 60 раз в секунду
func _physics_process(_delta: float) -> void:
	if Input.is_action_just_pressed("toggle_combat"):
		is_combat_mode = not is_combat_mode

		if is_combat_mode:
			sprite.sprite_frames = COMBAT_FRAMES
		else:
			sprite.sprite_frames = NORMAL_FRAMES
			is_stance_transitioning = false

	# Переключаем фокус на противнике
	if Input.is_action_just_pressed("toggle_focus"):
		if is_combat_mode and is_instance_valid(target):
			is_target_locked = not is_target_locked

	if is_combat_mode:
		if Input.is_action_just_pressed("stance_right"):
			change_stance(Stance.RIGHT)
		elif Input.is_action_just_pressed("stance_left"):
			change_stance(Stance.LEFT)
		elif Input.is_action_just_pressed("stance_top"):
			change_stance(Stance.TOP)
	

	# Сбрасываем фокус при выходе из боевого режима
	if not is_combat_mode or not is_instance_valid(target):
		is_target_locked = false
	
	# Получаем вектор направления движения из клавиатуры (0, -1) - вверх, (0, 1) - вниз, (1, 0) - вправо, (-1, 0) - влево
	# W + D (0.707, -0.707)
	var input: Vector2 = Input.get_vector(
		"move_left", "move_right", "move_up", "move_down"
	)

	var direction := Vector2(
		input.x - input.y,
		(input.x + input.y) * 0.5
	)

	# Проверяем Shift один раз за физический кадр
	is_running = Input.is_action_pressed("sprint") && direction != Vector2.ZERO
	is_walking = direction != Vector2.ZERO && !is_running

	var current_speed: float = run_speed if is_running else walk_speed

	# velocity уже является встроенным свойством CharacterBody2D, move_and_slide использует его для движения
	velocity = direction * current_speed

	# Умножать speed на delta не нужно, так как move_and_slide сам умножает скорость на delta
	move_and_slide()

	if direction != Vector2.ZERO:
		movement_direction = get_direction_from_vector(direction)

	if is_target_locked:
		var target_direction = target.global_position - global_position
		facing = get_direction_from_vector(target_direction)

	elif direction != Vector2.ZERO:
		facing = movement_direction

	var animation_prefix: String = get_animation_prefix()

	if !is_stance_transitioning:
		sprite.play(animation_prefix + DIRECTION_NAMES[facing])
	

func get_animation_prefix() -> String:
	if is_combat_mode:
		# if is_walking or is_running:
		# 	return get_sword_movement_prefix()
		return "sword_idle_" + STANCE_NAMES[current_stance].to_lower() + "_"

	if is_walking:
		return "walk_"

	if is_running:
		return "run_"

	return "idle_"


func get_direction_from_vector(direction: Vector2) -> Direction:
	if direction == Vector2.ZERO:
		return facing

	var x: float = absf(direction.x)
	var y: float = absf(direction.y) * 2.0

	# Преимущественно горизонтальное направление
	if y < x * 0.5:
		return Direction.EAST if direction.x > 0 else Direction.WEST

	# Преимущественно вертикальное направление
	if x < y * 0.5:
		return Direction.SOUTH if direction.y > 0 else Direction.NORTH

	# Диагональные направления
	if direction.x > 0 and direction.y > 0:
		return Direction.SOUTHEAST

	if direction.x > 0 and direction.y < 0:
		return Direction.NORTHEAST

	if direction.x < 0 and direction.y > 0:
		return Direction.SOUTHWEST

	return Direction.NORTHWEST

func get_sword_movement_prefix() -> String:
	var relative_direction: int = movement_direction - facing

	# Если число отрицательное, переходим на другую сторону круга
	if relative_direction < 0:
		relative_direction += 8

	match relative_direction:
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

func change_stance(new_stance: Stance) -> void:
	if is_stance_transitioning:
		return
	
	if current_stance == new_stance:
		return
	
	target_stance = new_stance
	var transition_animation_name: String = "sword_" + STANCE_NAMES[current_stance].to_lower() + "_to_" + STANCE_NAMES[new_stance].to_lower()
	is_stance_transitioning = true
	sprite.play(transition_animation_name + "_" + DIRECTION_NAMES[facing])