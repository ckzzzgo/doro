extends GDCubismEffectCustom

@export var model:GDCubismUserModel
@export var motion_x_name:String = "ParamAngleX"
@export var motion_y_name:String = "ParamAngleY"
@export var motion_max_speed:int = 2000
@export var acceleration: float = 8.0  # 加速度系数
@export var deceleration: float = 12.0 # 减速度系数
@export var drag_thresh:int = 20
@export var settle_threshold:float = 0.01

var left_mouse_pressed:bool = false
var mouse_press_position:Vector2i = Vector2i.ZERO
var is_dragging:bool = false
var _last_mouse_position:Vector2i = Vector2i.ZERO
var _last_mouse_time_ms:int = 0

var param_x = null
var param_y = null
var current_velocity = Vector2.ZERO  # 使用Vector2存储当前速度
var target_velocity = Vector2.ZERO   # 目标速度

func _ready() -> void:
	# GDCubismEffectCustom 的三个信号必须显式连接，否则下面的回调一个都不会被调用，
	# 整个拖动惯性效果形同不存在（而 _input 仍在每帧计算速度做无用功）。
	# 本节点是模型的子节点，_ready 先于模型自身的 _ready，来得及在模型初始化前接上。
	cubism_init.connect(_on_cubism_init)
	cubism_process.connect(_on_cubism_process)
	cubism_term.connect(_on_cubism_term)

func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				left_mouse_pressed = true
				# 拖拽时窗口跟着鼠标走，event.position（窗口内坐标）几乎不变，
				# 必须用系统全局鼠标坐标才能算出真实的拖动距离和速度。
				mouse_press_position = DisplayServer.mouse_get_position()
				_last_mouse_position = mouse_press_position
				_last_mouse_time_ms = Time.get_ticks_msec()
				is_dragging = false
			else:
				left_mouse_pressed = false
				is_dragging = false
				target_velocity = Vector2.ZERO  # 松开时重置目标速度
	elif event is InputEventMouseMotion and left_mouse_pressed:
		var current_mouse_position := DisplayServer.mouse_get_position()
		var distance := Vector2(current_mouse_position - mouse_press_position).length()
		var now := Time.get_ticks_msec()
		if distance > drag_thresh:
			is_dragging = true
			var dt := maxf((now - _last_mouse_time_ms) / 1000.0, 0.001)
			var velocity := Vector2(current_mouse_position - _last_mouse_position) / dt
			target_velocity = normalize_velocity(velocity, motion_max_speed)
		else:
			target_velocity = Vector2.ZERO
		_last_mouse_position = current_mouse_position
		_last_mouse_time_ms = now

## 把像素/秒的鼠标速度归一化到 [-1, 1]。
static func normalize_velocity(velocity: Vector2, max_speed: int) -> Vector2:
	if max_speed <= 0:
		return Vector2.ZERO
	return Vector2(
		clampf(velocity.x, -max_speed, max_speed) / max_speed,
		clampf(velocity.y, -max_speed, max_speed) / max_speed
	)

func _on_cubism_init(model: GDCubismUserModel):
	for param in model.get_parameters():
		if param.id == motion_x_name:
			param_x = param
		elif param.id == motion_y_name:
			param_y = param

func _on_cubism_process(model: GDCubismUserModel, delta: float):
	if param_x == null or param_y == null:
		return

	if is_dragging:
		# 使用加速度逼近目标速度
		current_velocity = current_velocity.lerp(target_velocity, acceleration * delta)
	else:
		# 没有拖动时使用减速度逐渐停止
		current_velocity = current_velocity.lerp(Vector2.ZERO, deceleration * delta)
		if current_velocity.length_squared() < settle_threshold * settle_threshold:
			current_velocity = Vector2.ZERO
	
	# 应用参数变化
	if current_velocity != Vector2.ZERO:
		if not model.flip_h:
			param_x.value = -current_velocity.x * param_x.maximum_value
		else:
			param_x.value = current_velocity.x * param_x.maximum_value
		param_y.value = current_velocity.y * param_y.maximum_value

func _on_cubism_term(_model: GDCubismUserModel):
	param_x = null
	param_y = null
