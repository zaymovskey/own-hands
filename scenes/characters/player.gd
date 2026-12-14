extends CharacterBody2D

# export для изменения скорости в инспекторе в Godot
@export var speed: float = 80.0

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

const DIRECTION_NAMES: Dictionary[Direction, String] = {
	Direction.EAST: "Northeast",
	Direction.SOUTHEAST: "East",
	Direction.SOUTH: "Southeast",
	Direction.SOUTHWEST: "South2",
	Direction.WEST: "Southwest",
	Direction.NORTHWEST: "West",
	Direction.NORTH: "Northwest",
	Direction.NORTHEAST: "North"
}

var facing: Direction = Direction.SOUTH

# Когда вызывается: Когда узел готов после добавления в дерево сцены
func _ready() -> void:
	print(sprite)
	print(get_children())

# Когда вызывается: Каждый кадр
# func _process(delta: float) -> void:
#     print("Player is processing", delta)

# Когда вызывается:	С фиксированной частотой, по умолчанию 60 раз в секунду
func _physics_process(_delta: float) -> void:
	# Получаем вектор направления движения из клавиатуры (0, -1) - вверх, (0, 1) - вниз, (1, 0) - вправо, (-1, 0) - влево
	# W + D (0.707, -0.707)
	var input: Vector2 = Input.get_vector(
		"move_left", "move_right", "move_up", "move_down"
	)

	var direction := Vector2(
		input.x - input.y,
		(input.x + input.y) * 0.5
	)

	# velocity уже является встроенным свойством CharacterBody2D, move_and_slide использует его для движения
	velocity = direction * speed

	# Умножать speed на delta не нужно, так как move_and_slide сам умножает скорость на delta
	move_and_slide()

	if direction != Vector2.ZERO:
		print(direction)
		facing = get_direction_from_vector(direction)
		sprite.play("walk_" + DIRECTION_NAMES[facing])
	else:
		sprite.play("idle_" + DIRECTION_NAMES[facing])


func get_direction_from_vector(direction: Vector2) -> Direction:
	var angle: float = direction.angle()
	var index: int = posmod(roundi(angle / (PI / 4.0)), 8)

	return index as Direction
