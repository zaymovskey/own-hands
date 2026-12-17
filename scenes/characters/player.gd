extends CharacterBody2D

# export для изменения скорости в инспекторе в Godot
@export var walk_speed: float = 80.0
@export var run_speed: float = 160.0

# @onready для получения ссылки на узел в коде
@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D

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

var is_combat_mode: bool = false

var is_running: bool = false
var is_walking: bool = false

# Когда вызывается: Когда узел готов после добавления в дерево сцены
func _ready() -> void:
	print(sprite.sprite_frames.resource_path)
	print(sprite.sprite_frames.get_animation_names())


# Когда вызывается: Каждый кадр
# func _process(delta: float) -> void:
#     print("Player is processing", delta)

# Когда вызывается: С фиксированной частотой, по умолчанию 60 раз в секунду
func _physics_process(_delta: float) -> void:
	if Input.is_action_just_pressed("toggle_combat"):
		is_combat_mode = not is_combat_mode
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

	# Определяем анимацию и обновляем направление только при движении

	var animation_prefix: String = get_animation_prefix()

	if direction != Vector2.ZERO:
		facing = get_direction_from_vector(direction)

	sprite.play(animation_prefix + DIRECTION_NAMES[facing])
	

func get_animation_prefix() -> String:
	if is_combat_mode:
		if is_walking or is_running:
			return "sword_walk_forward_"

		return "sword_idle_"

	if is_walking:
		return "walk_"

	if is_running:
		return "run_"

	return "idle_"


func get_direction_from_vector(direction: Vector2) -> Direction:
	# Диагональные направления
	if direction.x > 0 and direction.y > 0:
		return Direction.SOUTHEAST
 
	if direction.x > 0 and direction.y < 0:
		return Direction.NORTHEAST

	if direction.x < 0 and direction.y > 0:
		return Direction.SOUTHWEST

	if direction.x < 0 and direction.y < 0:
		return Direction.NORTHWEST

	# Прямые направления
	if direction.x > 0:
		return Direction.EAST

	if direction.x < 0:
		return Direction.WEST

	if direction.y > 0:
		return Direction.SOUTH

	if direction.y < 0:
		return Direction.NORTH

	return facing
