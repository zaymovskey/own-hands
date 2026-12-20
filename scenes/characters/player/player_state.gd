class_name PlayerState
extends RefCounted

## Состояние одного персонажа: стойки, бой, движение, направления.
## Не работает с узлами Godot, Input и AnimatedSprite2D.

# Названия стоек совпадают с названиями в анимациях.
const STANCES = ["right", "left", "top"]
const DEFAULT_STANCE: String = "right"

# Полный цикл боевой ходьбы и длительность смены стойки в фазах ходьбы.
const WALK_FRAME_COUNT: int = 16
const WALK_TRANSITION_PHASES: int = 4

# Скорость смены стойки в фазах ходьбы.
const STANCE_TRANSITION_SPEED: float = 0.25

# Направления нумеруются по часовой стрелке.
# Это позволяет вычислять относительное направление движения.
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


# --- Скорости (значения задаёт player из @export) ---

var walk_speed: float = 80.0
var run_speed: float = 160.0


# --- Стойки ---

# Текущая стойка. Меняется только после завершения перехода.
var current_stance: String = DEFAULT_STANCE:
	set(value):
		assert(value in STANCES, "Неизвестная стойка: " + value)
		current_stance = value

# Стойка, в которую персонаж переходит.
var target_stance: String = DEFAULT_STANCE:
	set(value):
		assert(value in STANCES, "Неизвестная целевая стойка: " + value)
		target_stance = value

var is_stance_transitioning: bool = false


# --- Фазы ходьбы ---

# Фаза ходьбы, на которой начался переход между стойками.
# Например, 5 означает, что запущен переход p05.
# -1 означает, что перехода при ходьбе нет.
var walk_transition_start_phase: int = -1:
	set(value):
		assert(
			value == -1 or (value >= 0 and value < WALK_FRAME_COUNT),
			"Недопустимая фаза ходьбы: %d" % value
		)
		walk_transition_start_phase = value

# Геттер вычисляет кадр, с которого продолжим ходьбу после перехода.
# Например: 5 + 4 = 9.
# Если вышли за последний кадр, возвращаемся к началу цикла:
# 14 + 4 = 18, а 18 - 16 = 2.
# Само значение walk_transition_start_phase при этом не меняется.
var pending_walk_resume_frame: int:
	get:
		if walk_transition_start_phase == -1:
			return -1

		var resume_frame: int = walk_transition_start_phase + WALK_TRANSITION_PHASES

		if resume_frame >= WALK_FRAME_COUNT:
			resume_frame -= WALK_FRAME_COUNT

		return resume_frame


# --- Боевой режим ---

# Только состояние. Переключение SpriteFrames делает PlayerAnimation.
var is_combat_mode: bool = false:
	set(value):
		is_combat_mode = value

		if not is_combat_mode:
			is_stance_transitioning = false
			walk_transition_start_phase = -1
			# При выходе из боя отменяем незавершённую смену стойки.
			target_stance = current_stance
			is_target_locked = false

var is_target_locked: bool = false


# --- Движение ---

# Вектор движения в изометрической проекции и состояние Shift.
# Обновляются один раз за физический кадр из player.
var movement_vector: Vector2 = Vector2.ZERO
var sprint_pressed: bool = false

# Геттеры вычисляют состояние движения из текущего ввода.
# Бег разрешён только вне боевого режима.
var is_running: bool:
	get:
		return sprint_pressed and movement_vector != Vector2.ZERO and not is_combat_mode

var is_walking: bool:
	get:
		return movement_vector != Vector2.ZERO and not is_running

# Текущая скорость автоматически зависит от состояния бега.
var current_speed: float:
	get:
		if is_running:
			return run_speed

		return walk_speed


# --- Направления ---

var facing: Direction = Direction.SOUTH
var movement_direction: Direction = Direction.SOUTH

# Название направления взгляда для сборки имени анимации.
var facing_name: String:
	get:
		return DIRECTION_NAMES[facing]

# Движение относительно направления взгляда:
# 0 — вперёд, 2 — вправо, 4 — назад, 6 — влево.
# При отрицательном значении возвращаемся на другую сторону круга.
var relative_direction: int:
	get:
		var result: int = movement_direction - facing

		if result < 0:
			result += 8

		return result


# Определяем одно из восьми направлений по вектору.
func get_direction_from_vector(direction: Vector2) -> Direction:
	if direction == Vector2.ZERO:
		return facing

	var x: float = absf(direction.x)
	var y: float = absf(direction.y) * 2.0

	# Преимущественно горизонтальное направление.
	if y < x * 0.5:
		return Direction.EAST if direction.x > 0 else Direction.WEST

	# Преимущественно вертикальное направление.
	if x < y * 0.5:
		return Direction.SOUTH if direction.y > 0 else Direction.NORTH

	# Диагональные направления.
	if direction.x > 0 and direction.y > 0:
		return Direction.SOUTHEAST

	if direction.x > 0 and direction.y < 0:
		return Direction.NORTHEAST

	if direction.x < 0 and direction.y > 0:
		return Direction.SOUTHWEST

	return Direction.NORTHWEST
