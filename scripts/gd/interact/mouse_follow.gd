extends Node

@export var enable: bool = true
@export var model:GDCubismUserModel
@export var anim_controller: AnimationController
@export_range(0, 1, 0.1) var smooth_factor: float = 0.5

var _current_pos:Vector2 = Vector2.ZERO

func _process(delta: float) -> void:
	if enable and not $"../../..".docking:
		_current_pos = _smooth(_current_pos, _mouse2vec(), smooth_factor, delta)
		anim_controller.target_point(_current_pos)
	else:
		_current_pos = _smooth(_current_pos, Vector2.ZERO, smooth_factor, delta)
		anim_controller.target_point(_current_pos)
		
func _mouse2vec():
	var mouse_pos = DisplayServer.mouse_get_position()
	var window_size = get_tree().root.size
	var window_cpos = get_tree().root.position + window_size / 2
	var x_dis = mouse_pos.x - window_cpos.x
	var y_dis = mouse_pos.y - window_cpos.y
	var x_vec = clampf(x_dis / (window_size.x / 2.), -1, 1)
	var y_vec = clampf(y_dis / (window_size.y / 2.), -1, 1)
	if not model.flip_h:
		return Vector2(x_vec, -y_vec)
	else:
		return Vector2(-x_vec, -y_vec)

## 按 delta 做指数平滑：原来的写法每帧固定乘 factor，帧率越高跟得越快。
## 这里以 30 FPS（项目默认帧率上限）下的手感为基准换算成按秒的衰减速率，
## 30 / 60 / 144 Hz 下的时间常数一致。
func _smooth(current_pos: Vector2, target_pos: Vector2, factor: float, delta: float) -> Vector2:
	var f := clampf(factor, 0.0, 1.0)
	if f <= 0.0:
		return current_pos
	if f >= 1.0:
		return target_pos
	var rate := -log(1.0 - f) * 30.0
	return current_pos.lerp(target_pos, 1.0 - exp(-rate * delta))
