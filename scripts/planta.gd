extends Area2D

signal harvested(cell: Vector2i)

@export var tiempo_de_crecimiento := 10.0
@export var sprites_de_crecimiento: Array[Texture2D] = []    # [semilla, planta, frutos]
@export var label_offset_y := 6.0
@export var label_bg_color := Color(0, 0, 0, 0.65)
@export var label_text_color := Color(1, 1, 1, 1)
@export var label_padding := Vector2(8, 4)

var estado_actual := 0
var cell: Vector2i = Vector2i.ZERO
var tiempo_restante := 0.0

@onready var sprite: Sprite2D = $Sprite2D
@onready var timer: Timer = $Timer
@onready var label: Label = $Label

func set_cell(c: Vector2i) -> void:
	cell = c

func _ready() -> void:
	if sprites_de_crecimiento.size() < 3:
		push_error("Faltan sprites [semilla, planta, frutos].")
		return

	estado_actual = 0
	sprite.centered = true
	sprite.texture = sprites_de_crecimiento[0]

	# label como cartelito
	_setup_label()

	tiempo_restante = tiempo_de_crecimiento
	_update_label_and_place()

	timer.wait_time = 1.0
	timer.one_shot = false
	timer.timeout.connect(_on_tick)
	timer.start()

	input_event.connect(_on_input_event) # clic derecho para cosechar (opcional)

func _setup_label() -> void:
	label.visible = true
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.modulate = label_text_color
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.z_index = 100

	# fondo redondeado del label (sin ColorRect aparte)
	var bg := StyleBoxFlat.new()
	bg.bg_color = label_bg_color
	bg.corner_radius_top_left = 6
	bg.corner_radius_top_right = 6
	bg.corner_radius_bottom_left = 6
	bg.corner_radius_bottom_right = 6
	bg.content_margin_left = label_padding.x
	bg.content_margin_right = label_padding.x
	bg.content_margin_top = label_padding.y
	bg.content_margin_bottom = label_padding.y
	label.add_theme_stylebox_override("normal", bg)

func _on_tick() -> void:
	tiempo_restante = max(tiempo_restante - 1.0, 0.0)

	# avanzar etapas
	var mitad := tiempo_de_crecimiento * 0.5
	if estado_actual == 0 and tiempo_restante <= tiempo_de_crecimiento - mitad:
		estado_actual = 1
		sprite.texture = sprites_de_crecimiento[1]
	elif estado_actual == 1 and tiempo_restante <= 0.0:
		estado_actual = 2
		sprite.texture = sprites_de_crecimiento[2]

	_update_label_and_place()

	if tiempo_restante <= 0.0:
		timer.stop()
		label.visible = false   # ocultar cartel al terminar

func _update_label_and_place() -> void:
	# mm:ss
	var m: int = int(tiempo_restante) / 60
	var s: int = int(tiempo_restante) % 60
	label.text = "%02d:%02d" % [m, s]

	# tamaño del label
	label.size = label.get_minimum_size()

	# alto del sprite tipado explícito
	var sprite_h: float
	if sprite.texture != null:
		sprite_h = float(sprite.texture.get_height()) * absf(sprite.scale.y)
	else:
		sprite_h = 16.0

	# posicionar el cartel arriba
	var y: float = -(sprite_h * 0.5) - label.size.y - label_offset_y
	label.position = Vector2(-label.size.x * 0.5, y)


func _on_input_event(_vp, event, _shape_idx) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		emit_signal("harvested", cell)
		queue_free()
