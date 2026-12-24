extends Node2D

## 水平翻转。只改 scale.x 的正负号，保留当前缩放大小 —— 原来写死 ±0.3，
## 一旦有人在场景里调整模型大小，翻转时就会被悄悄拉回 0.3。
@export var flip_h: bool = false:
	get:
		return flip_h
	set(flip):
		flip_h = flip
		var magnitude := Vector2(absf(scale.x), absf(scale.y))
		if magnitude.x == 0.0:
			magnitude.x = 0.3
		if magnitude.y == 0.0:
			magnitude.y = 0.3
		set_scale(Vector2(-magnitude.x if flip else magnitude.x, magnitude.y))
