extends Node2D

# --- Escena de planta / mapa ---
var PlantaScene := preload("res://scenes/planta.tscn")
@onready var layer: TileMapLayer = $Layer0

# --- Configuración de plantado ---
@export var separacion_min_tiles := 1
@export var padding_x := 4
@export var padding_y := 8
@export var borde_min_tiles := 1

# --- Parcelas (en coords de tile) ---
@export var parcelas: Array[Rect2i] = []     # ej: (x=5,y=3,w=10,h=6)
@export var parcelas_iniciales := 1
var parcelas_desbloqueadas: int = 0

# --- Economía ---
@export var oro: int = 100
@export var costo_parcela_base: int = 50
@export var costo_parcela_incremento: int = 25

# --- Inventario (def con soporte Texture2D directa / atlas / icon) ---
@export var items_def: Dictionary = {
	"semilla_a": {
		"nombre":"Semilla A",
		"atlas":"res://ui/atlas/seed_bags.png",
		"region": Rect2i(0, 0, 64, 64),
		"icon":"res://ui/icons/seed_a.png"
	},
	"semilla_b": {
		"nombre":"Semilla B",
		"atlas":"res://ui/atlas/seed_bags.png",
		"region": Rect2i(64, 0, 64, 64),
		"icon":"res://ui/icons/seed_b.png"
	},
	"fertilizante": {
		"nombre":"Fertilizante",
		"icon":"res://ui/icons/fertilizer.png"
	}
}
var inventario: Dictionary = { "semilla_a": 0, "semilla_b": 0, "fertilizante": 0 }
var item_seleccionado: String = "semilla_a"

# --- Texturas directas por Inspector (prioridad más alta) ---
@export var tex_semilla_a: Texture2D
@export var tex_semilla_b: Texture2D
@export var tex_fertilizante: Texture2D
@export var tex_plot: Texture2D   # icono del botón “Parcela +1”

# Overrides de texturas en runtime (key -> Texture2D)
var overrides_tex: Dictionary = {}

# --- Fondo de la tienda (opcional con textura 9-slice) ---
@export var shop_bg_texture: Texture2D
@export var shop_bg_patch_left:  int = 16
@export var shop_bg_patch_top:   int = 16
@export var shop_bg_patch_right: int = 16
@export var shop_bg_patch_bottom:int = 16

# --- Apariencia y layout de la tienda ---
@export var shop_card_padding := 4
@export var shop_icon_size := 48
@export var shop_name_font_size := 14
@export var shop_price_font_size := 12
@export var shop_card_min_size := Vector2(100, 100) # ✅ evita colapso/solapado en GridContainer

# --- Tamaño/posicionamiento del modal de la tienda ---
@export var shop_min_size := Vector2(1100, 720)   # tamaño mínimo del modal
@export var shop_max_screen_ratio := 1        # no ocupar más del 90% del viewport
@export var shop_columns := 3                    # columnas en la grilla

# --- HUD de oro (icono a la izquierda) ---
@export var gold_icon: Texture2D
@export var gold_icon_size: int = 24

# --- Estado de ocupación ---
var ocupadas: Dictionary = {}  # { Vector2i: true }

# --- UI (según tu jerarquía) ---
@onready var ui_layer: CanvasLayer           = $UI

# Tienda
@onready var shop_root: Control              = $UI/ShopWindow
@onready var panel_container: PanelContainer = $UI/ShopWindow/PanelContainer
@onready var shop_grid: GridContainer        = $UI/ShopWindow/PanelContainer/VBoxContainer/GridContainer
var shop_close_btn: BaseButton = null
@onready var shop_button: BaseButton         = $Shop as BaseButton   # puede ser Button o TextureButton

# Dimmer (opcional)
@onready var dimmer: ColorRect               = $UI.get_node_or_null("Dimmer") as ColorRect

# Inventario
@onready var bag_btn: BaseButton             = $UI/BagButton as BaseButton
@onready var inv_root: Control               = $UI/InventoryPanel
@onready var inv_grid: GridContainer         = $UI/InventoryPanel/PanelContainer/VBoxContainer/ItemsGrid

# Oro HUD
@onready var gold_label: Label               = $UI.get_node_or_null("GoldLabel") as Label
@onready var gold_hud: HBoxContainer         = $UI.get_node_or_null("GoldHUD") as HBoxContainer
@onready var gold_icon_node: TextureRect     = null

# -------------------------------------------------------------------

func _ready() -> void:
	if ui_layer:
		ui_layer.process_mode = Node.PROCESS_MODE_ALWAYS

	# Aplica texturas directas del inspector como overrides
	if tex_semilla_a: set_item_texture("semilla_a", tex_semilla_a)
	if tex_semilla_b: set_item_texture("semilla_b", tex_semilla_b)
	if tex_fertilizante: set_item_texture("fertilizante", tex_fertilizante)

	parcelas_desbloqueadas = clamp(parcelas_iniciales, 0, parcelas.size())

	# Tienda (panel embebido)
	if shop_root:
		shop_root.visible = false
		_wire_shop_close()
		_setup_shop_window()
		get_viewport().size_changed.connect(_on_viewport_resized)
	if shop_button:
		shop_button.pressed.connect(_on_shop_pressed)

	# Dimmer
	if dimmer:
		dimmer.visible = false
		dimmer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		dimmer.set_anchors_preset(Control.PRESET_FULL_RECT, true)
		dimmer.color = Color(0, 0, 0, 0.4)

	# Inventario (panel embebido)
	if inv_root:
		inv_root.visible = false
		inv_root.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT, true)
		inv_root.position = Vector2.ZERO
	if bag_btn:
		bag_btn.pressed.connect(_toggle_inventory)

	# UI
	_estilizar_tienda()
	_estilizar_inventario()
	_poblar_items_tienda()   # usa textura directa si hay

	_setup_gold_hud()
	_refresh_inventory_ui()  # usa textura directa si hay
	_actualizar_oro_ui()

# -------------------------------------------------------------------
# TIENDA (centro + tamaño)

func _setup_shop_window() -> void:
	if shop_root == null:
		return

	var vp_size := get_viewport().get_visible_rect().size
	var max_size := vp_size * shop_max_screen_ratio
	var target := Vector2(
		clamp(shop_min_size.x, 1100.0, max_size.x),
		clamp(shop_min_size.y, 720.0, max_size.y)
	)

	# Anclar al centro y posicionar
	shop_root.anchor_left = 0.5
	shop_root.anchor_right = 0.5
	shop_root.anchor_top = 0.5
	shop_root.anchor_bottom = 0.5
	shop_root.pivot_offset = target * 0.5
	shop_root.position = vp_size * 0.5
	shop_root.custom_minimum_size = target * 2
	shop_root.size = target

	# Asegurar que el contenido expanda dentro del panel
	if panel_container:
		panel_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel_container.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var vbox := shop_root.get_node_or_null("PanelContainer/VBoxContainer") as VBoxContainer
	if vbox:
		vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL

	# Si existe un ScrollContainer, usar su Grid como shop_grid y ajustar scroll
	var scroll := shop_root.get_node_or_null("PanelContainer/VBoxContainer/ScrollContainer") as ScrollContainer
	if scroll:
		scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.size_flags_vertical   = Control.SIZE_EXPAND_FILL
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		var g := scroll.get_node_or_null("GridContainer") as GridContainer
		if g:
			shop_grid = g

func _on_viewport_resized() -> void:
	_setup_shop_window()

func _on_shop_pressed() -> void:
	_setup_shop_window()
	if dimmer: dimmer.show()
	if shop_root: shop_root.show()

func _close_shop() -> void:
	if shop_root: shop_root.hide()
	if dimmer: dimmer.hide()

func _wire_shop_close() -> void:
	if shop_root == null:
		return
	var candidates := [
		"PanelContainer/VBoxContainer/ButtonCerra",
		"PanelContainer/VBoxContainer/ButtonCerrar"
	]
	for p in candidates:
		var n := shop_root.get_node_or_null(p)
		if n and n is BaseButton:
			shop_close_btn = n
			(shop_close_btn as BaseButton).pressed.connect(_close_shop)
			return
	shop_close_btn = _find_close_button_by_name(shop_root)
	if shop_close_btn:
		shop_close_btn.pressed.connect(_close_shop)
	else:
		push_error("No encontré botón Cerrar en ShopWindow.")

func _find_close_button_by_name(root: Node) -> BaseButton:
	var keys := ["cerr", "close", "x"]
	for child in root.get_children():
		if child is BaseButton:
			var nb := child.name.to_lower()
			for k in keys:
				if nb.find(k) != -1:
					return child
		var nested := _find_close_button_by_name(child)
		if nested:
			return nested
	return null

# -------------------------------------------------------------------
# INVENTARIO

func _toggle_inventory() -> void:
	if inv_root == null:
		return
	inv_root.visible = !inv_root.visible
	if inv_root.visible:
		_refresh_inventory_ui()

func _refresh_inventory_ui() -> void:
	if inv_grid == null:
		return
	for c in inv_grid.get_children():
		c.queue_free()

	inv_grid.columns = 4
	var orden := ["semilla_a", "semilla_b", "fertilizante"]
	for key in orden:
		if not items_def.has(key):
			continue
		var def: Dictionary = items_def.get(key, {})
		var nombre: String = String(def.get("nombre",""))
		var count: int = int(inventario.get(key, 0))

		var b := Button.new()
		b.toggle_mode = true
		b.text = "%s (%d)" % [nombre, count]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(160, 64)

		var icon_tex: Texture2D = _get_item_texture(key, def)
		if icon_tex:
			b.icon = icon_tex
			b.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.expand_icon = false

		if key == item_seleccionado:
			b.button_pressed = true

		var k_local: String = key
		b.pressed.connect(func():
			item_seleccionado = k_local
			for other in inv_grid.get_children():
				if other is Button and other != b:
					(other as Button).button_pressed = false
		)
		inv_grid.add_child(b)

# -------------------------------------------------------------------
# INPUT / PLANTADO

func _unhandled_input(event: InputEvent) -> void:
	if (shop_root and shop_root.visible) or (inv_root and inv_root.visible):
		return

	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var cell := world_to_cell(get_global_mouse_position())

		if !esta_en_parcela_desbloqueada(cell):
			print("Fuera de parcelas desbloqueadas"); return
		if !es_plantable(cell):
			print("¡No se puede plantar aquí!"); return
		if !es_celda_interna(cell, borde_min_tiles):
			print("Muy al borde del terreno"); return
		if !celda_libre_con_separacion(cell):
			print("Muy cerca de otra planta"); return

		if item_seleccionado.begins_with("semilla"):
			if int(inventario.get(item_seleccionado, 0)) <= 0:
				var d: Dictionary = items_def.get(item_seleccionado, {})
				print("No tenés ", String(d.get("nombre", item_seleccionado)))
				return

		plantar_en(cell)

		if item_seleccionado.begins_with("semilla"):
			inventario[item_seleccionado] = int(inventario.get(item_seleccionado, 0)) - 1
			_refresh_inventory_ui()

# ----------------- Validaciones -----------------

func es_plantable(cell: Vector2i) -> bool:
	var td := layer.get_cell_tile_data(cell)
	return td != null and bool(td.get_custom_data("plantable"))

func es_celda_interna(cell: Vector2i, margen: int) -> bool:
	if margen <= 0:
		return true
	for dx in range(-margen, margen + 1):
		for dy in range(-margen, margen + 1):
			var c := Vector2i(cell.x + dx, cell.y + dy)
			if !es_plantable(c):
				return false
	return true

func celda_libre_con_separacion(cell: Vector2i) -> bool:
	for dx in range(-separacion_min_tiles, separacion_min_tiles + 1):
		for dy in range(-separacion_min_tiles, separacion_min_tiles + 1):
			var c := Vector2i(cell.x + dx, cell.y + dy)
			if ocupadas.has(c):
				return false
	return true

# --- Parcelas ---

func esta_en_parcela_desbloqueada(cell: Vector2i) -> bool:
	if parcelas.size() == 0:
		return true
	for i in range(parcelas_desbloqueadas):
		if _cell_in_rect(cell, parcelas[i]):
			return true
	return false

func _cell_in_rect(c: Vector2i, r: Rect2i) -> bool:
	return c.x >= r.position.x and c.y >= r.position.y and c.x < r.position.x + r.size.x and c.y < r.position.y + r.size.y

# ----------------- Helpers de grid -----------------

func world_to_cell(world_pos: Vector2) -> Vector2i:
	var local := layer.to_local(world_pos)
	return layer.local_to_map(local)

func cell_center_local(cell: Vector2i) -> Vector2:
	var corner: Vector2 = layer.map_to_local(cell)
	var tile_size: Vector2 = layer.tile_set.tile_size
	var area := Rect2(
		corner + Vector2(padding_x, padding_y),
		tile_size - Vector2(padding_x * 2, padding_y * 2)
	)
	return area.position + area.size / 2.0

# ----------------- Plantar -----------------

func plantar_en(cell: Vector2i) -> void:
	var planta := PlantaScene.instantiate()
	ocupadas[cell] = true

	var pos_local := cell_center_local(cell)
	layer.add_child(planta)
	planta.position = pos_local

	if planta.has_method("set_cell"):
		planta.set_cell(cell)
	if planta.has_signal("harvested"):
		planta.harvested.connect(_on_planta_harvested)

func _on_planta_harvested(cell: Vector2i) -> void:
	ocupadas.erase(cell)

# ----------------- Economía / Compras -----------------

func costo_siguiente_parcela() -> int:
	return costo_parcela_base + (costo_parcela_incremento * parcelas_desbloqueadas)

func puede_comprar_parcela() -> bool:
	return parcelas_desbloqueadas < parcelas.size()

func comprar_parcela() -> void:
	if !puede_comprar_parcela():
		print("No hay más parcelas para desbloquear.")
		return
	var costo: int = costo_siguiente_parcela()
	if oro < costo:
		print("Oro insuficiente (necesitás ", costo, ").")
		return
	oro -= costo
	parcelas_desbloqueadas = clamp(parcelas_desbloqueadas + 1, 0, parcelas.size())
	_actualizar_oro_ui()
	_poblar_items_tienda()
	print("Parcela desbloqueada. Ahora tenés ", parcelas_desbloqueadas, "/", parcelas.size())

func comprar_item(clave: String, precio: int) -> void:
	if oro < precio:
		print("Oro insuficiente (necesitás ", precio, ").")
		return
	oro -= precio
	inventario[clave] = int(inventario.get(clave, 0)) + 1
	_actualizar_oro_ui()
	_refresh_inventory_ui()
	var d: Dictionary = items_def.get(clave, {})
	print("Compraste 1x ", String(d.get("nombre", clave)))

func _actualizar_oro_ui() -> void:
	if gold_label:
		gold_label.text = str(oro, " oro")

# ----------------- Estilos + Poblado de UI -----------------

func _estilizar_tienda() -> void:
	if panel_container == null:
		return

	var theme := Theme.new()

	# Fuente (opcional)
	var font_path := "res://ui/fonts/Quicksand-Regular.ttf"
	if ResourceLoader.exists(font_path):
		var ff := load(font_path)
		if ff:
			theme.set_default_font(ff)

	# Botones base
	var btn_normal := StyleBoxFlat.new()
	btn_normal.bg_color = Color8(43, 51, 66, 255)
	btn_normal.corner_radius_top_left = 10
	btn_normal.corner_radius_top_right = 10
	btn_normal.corner_radius_bottom_left = 10
	btn_normal.corner_radius_bottom_right = 10

	var btn_hover := btn_normal.duplicate()
	btn_hover.bg_color = Color8(54, 65, 86, 255)

	var btn_pressed := btn_normal.duplicate()
	btn_pressed.bg_color = Color8(32, 38, 52, 255)

	theme.set_stylebox("normal", "Button", btn_normal)
	theme.set_stylebox("hover", "Button", btn_hover)
	theme.set_stylebox("pressed", "Button", btn_pressed)
	theme.set_color("font_color", "Button", Color8(255, 255, 255, 255))
	theme.set_font_size("font_size", "Button", 18)

	# Labels
	theme.set_color("font_color", "Label", Color8(30, 32, 36, 255))
	theme.set_font_size("font_size", "Label", 18)

	panel_container.theme = theme

	# Fondo del panel: tu textura si está, sino flat
	var panel_style: StyleBox
	if shop_bg_texture != null:
		var sbt := StyleBoxTexture.new()
		sbt.texture = shop_bg_texture
		sbt.texture_margin_left   = shop_bg_patch_left
		sbt.texture_margin_top    = shop_bg_patch_top
		sbt.texture_margin_right  = shop_bg_patch_right
		sbt.texture_margin_bottom = shop_bg_patch_bottom
		sbt.content_margin_left = 16
		sbt.content_margin_right = 16
		sbt.content_margin_top = 16
		sbt.content_margin_bottom = 16
		panel_style = sbt
	else:
		var flat := StyleBoxFlat.new()
		flat.bg_color = Color8(245, 247, 250, 255)
		flat.corner_radius_top_left = 14
		flat.corner_radius_top_right = 14
		flat.corner_radius_bottom_left = 14
		flat.corner_radius_bottom_right = 14
		flat.content_margin_left = 16
		flat.content_margin_right = 16
		flat.content_margin_top = 16
		flat.content_margin_bottom = 16
		panel_style = flat

	panel_container.add_theme_stylebox_override("panel", panel_style)

func _estilizar_inventario() -> void:
	if inv_root == null:
		return
	var pc := inv_root.get_node_or_null("PanelContainer") as PanelContainer
	if pc:
		var pstyle := StyleBoxFlat.new()
		pstyle.bg_color = Color8(22, 26, 34, 230)
		pstyle.corner_radius_top_left = 10
		pstyle.corner_radius_top_right = 10
		pstyle.corner_radius_bottom_left = 10
		pstyle.corner_radius_bottom_right = 10
		pstyle.content_margin_left = 10
		pstyle.content_margin_right = 10
		pstyle.content_margin_top = 8
		pstyle.content_margin_bottom = 8
		pc.add_theme_stylebox_override("panel", pstyle)

# --------- Helpers de texturas ---------

func _rect2_from_any(v: Variant) -> Rect2:
	if v is Rect2:
		return v
	if v is Rect2i:
		return Rect2(v.position, v.size)
	if v is Array and v.size() == 4:
		return Rect2(float(v[0]), float(v[1]), float(v[2]), float(v[3]))
	return Rect2(0, 0, 0, 0)

func _def_to_texture(def: Dictionary) -> Texture2D:
	# 1) Texture2D directa en el diccionario
	if def.has("tex") and def["tex"] is Texture2D:
		return def["tex"]
	# 2) Atlas + región
	if def.has("atlas") and def.has("region"):
		var atlas_path: String = String(def.get("atlas", ""))
		if ResourceLoader.exists(atlas_path):
			var atlas_tex := load(atlas_path) as Texture2D
			if atlas_tex:
				var at := AtlasTexture.new()
				at.atlas = atlas_tex
				at.region = _rect2_from_any(def.get("region"))
				at.filter_clip = true
				return at
	# 3) Icono suelto
	var icon_path: String = String(def.get("icon", ""))
	if icon_path != "" and ResourceLoader.exists(icon_path):
		return load(icon_path)
	return null

# Devuelve textura priorizando:
# override runtime -> "tex" directa -> atlas+región -> icon -> fallback (si se pasa)
func _get_item_texture(key: String, def: Dictionary = {}, fallback: Dictionary = {}) -> Texture2D:
	if overrides_tex.has(key) and overrides_tex[key] is Texture2D:
		return overrides_tex[key]
	if def.has("tex") and def["tex"] is Texture2D:
		return def["tex"]
	var tex := _def_to_texture(def)
	if tex:
		return tex
	if fallback.size() > 0:
		return _def_to_texture(fallback)
	return null

# API pública para setear textura directa de un item (por código)
func set_item_texture(item_key: String, tex: Texture2D) -> void:
	if tex == null:
		overrides_tex.erase(item_key)
	else:
		overrides_tex[item_key] = tex
	# refrescar UI si está visible
	_refresh_inventory_ui()
	_poblar_items_tienda()

# --------- Cards para la tienda (blancas, padding 15, compactas) ---------
func _create_shop_card(name_text: String, price: int, icon_tex: Texture2D, on_press: Callable) -> Button:
	var btn := Button.new()
	btn.text = ""
	btn.focus_mode = Control.FOCUS_NONE

	# ancho/alto mínimo para evitar colapsos y permitir una línea
	btn.custom_minimum_size = shop_card_min_size  # ej: Vector2(200, 180)

	# no expandir más de lo necesario (el Grid maneja layout)
	btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	btn.size_flags_vertical   = Control.SIZE_SHRINK_CENTER
	btn.clip_contents = true

	# estilo card blanca semitransparente
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color8(255, 255, 255, 210)
	normal.corner_radius_top_left = 12
	normal.corner_radius_top_right = 12
	normal.corner_radius_bottom_left = 12
	normal.corner_radius_bottom_right = 12
	normal.set_border_width_all(1)
	normal.border_color = Color8(0, 0, 0, 28)

	var hover := normal.duplicate()
	hover.bg_color = Color8(255, 255, 255, 230)
	hover.border_color = Color8(0, 0, 0, 40)

	var pressed := normal.duplicate()
	pressed.bg_color = Color8(255, 255, 255, 255)
	pressed.border_color = Color8(0, 0, 0, 60)

	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)

	# padding
	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", shop_card_padding)
	pad.add_theme_constant_override("margin_right", shop_card_padding)
	pad.add_theme_constant_override("margin_top", shop_card_padding)
	pad.add_theme_constant_override("margin_bottom", shop_card_padding)
	# 👇 que use el ancho de la card
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad.size_flags_vertical   = Control.SIZE_SHRINK_CENTER
	btn.add_child(pad)

	# contenido
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 6)
	# 👇 que use el ancho disponible
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.size_flags_vertical   = Control.SIZE_SHRINK_CENTER
	pad.add_child(v)

	# Ícono centrado
	var icon := TextureRect.new()
	icon.ignore_texture_size = true
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(shop_icon_size, shop_icon_size)
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER  # centrado
	icon.size_flags_vertical   = Control.SIZE_SHRINK_CENTER
	icon.texture = icon_tex
	v.add_child(icon)

	# Nombre (UNA sola línea, centrado y usando ancho)
	var name_lbl := Label.new()
	name_lbl.text = name_text
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF  # 👈 sin wrap
	# name_lbl.clip_text = true  # opcional, recorta si no entra
	name_lbl.add_theme_font_size_override("font_size", shop_name_font_size)
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.size_flags_vertical   = Control.SIZE_SHRINK_CENTER
	v.add_child(name_lbl)

	# Precio (igual: una línea, centrado y usando ancho)
	var price_lbl := Label.new()
	price_lbl.text = "$" + str(price)
	price_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	price_lbl.add_theme_font_size_override("font_size", shop_price_font_size)
	price_lbl.add_theme_color_override("font_color", Color8(128, 96, 16, 255))
	price_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	price_lbl.size_flags_vertical   = Control.SIZE_SHRINK_CENTER
	v.add_child(price_lbl)

	btn.pressed.connect(on_press)
	return btn

# Poblar tienda (cards compactas; grid expansible; columnas)
func _poblar_items_tienda() -> void:
	if shop_grid == null:
		return

	for c in shop_grid.get_children():
		c.queue_free()

	shop_grid.columns = shop_columns
	shop_grid.add_theme_constant_override("h_separation", 12)
	shop_grid.add_theme_constant_override("v_separation", 12)
	# el grid expande para ocupar el panel, pero las cards no
	shop_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	shop_grid.size_flags_vertical   = Control.SIZE_EXPAND_FILL

	var items: Array = [
		{"nombre":"Semilla A", "tipo":"item", "clave":"semilla_a", "precio":5},
		{"nombre":"Semilla B", "tipo":"item", "clave":"semilla_b", "precio":8}
	]

	if puede_comprar_parcela():
		var costo: int = costo_siguiente_parcela()
		items.append({"nombre":"Parcela +1", "tipo":"parcela", "precio":costo, "icon":"res://ui/icons/plot.png"})

	for it in items:
		var nombre: String   = String(it.get("nombre",""))
		var tipo_val: String = String(it.get("tipo","item"))
		var clave: String    = String(it.get("clave",""))
		var precio: int      = int(it.get("precio", 0))

		var icon_tex: Texture2D = null
		if tipo_val == "parcela":
			icon_tex = tex_plot if tex_plot != null else _def_to_texture(it)
		else:
			var def: Dictionary = items_def.get(clave, {})
			icon_tex = _get_item_texture(clave, def, it)

		var card := _create_shop_card(
			nombre, precio, icon_tex,
			func():
				if tipo_val == "parcela":
					comprar_parcela()
				else:
					if clave == "" or precio <= 0:
						print("Item inválido."); return
					comprar_item(clave, precio)
		)

		shop_grid.add_child(card)

	# ✅ forzar re-layout del GridContainer para evitar superposición
	shop_grid.queue_sort()

# ----------------- HUD de ORO (icono a la izquierda) -----------------

func _setup_gold_hud() -> void:
	if gold_hud == null:
		gold_hud = HBoxContainer.new()
		gold_hud.name = "GoldHUD"
		gold_hud.add_theme_constant_override("separation", 6)
		$UI.add_child(gold_hud)
		gold_hud.set_anchors_preset(Control.PRESET_TOP_LEFT, true)
		gold_hud.position = Vector2(10, 10)
		gold_hud.z_index = 50

	# mover label existente dentro del HUD
	if gold_label != null and gold_label.get_parent() != gold_hud:
		if is_instance_valid(gold_label.get_parent()):
			gold_label.get_parent().remove_child(gold_label)
		gold_hud.add_child(gold_label)

	# crear/actualizar icono
	gold_icon_node = gold_hud.get_node_or_null("GoldIcon") as TextureRect
	if gold_icon_node == null:
		gold_icon_node = TextureRect.new()
		gold_icon_node.name = "GoldIcon"
		gold_hud.add_child(gold_icon_node)
		gold_hud.move_child(gold_icon_node, 0) # primero el icono

	gold_icon_node.visible = true
	gold_icon_node.ignore_texture_size = true
	gold_icon_node.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	gold_icon_node.custom_minimum_size = Vector2(gold_icon_size, gold_icon_size)
	gold_icon_node.size = Vector2(gold_icon_size, gold_icon_size)
	gold_icon_node.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	gold_icon_node.size_flags_vertical   = Control.SIZE_SHRINK_CENTER
	gold_icon_node.mouse_filter = Control.MOUSE_FILTER_IGNORE

	if gold_icon != null:
		gold_icon_node.texture = gold_icon
	else:
		# Placeholder dorado si no asignaste textura
		var img := Image.create(2, 2, false, Image.FORMAT_RGBA8)
		img.fill(Color(1.0, 0.84, 0.0, 1.0))
		var placeholder := ImageTexture.create_from_image(img)
		gold_icon_node.texture = placeholder
	_actualizar_oro_ui()
