class_name UIStyle
extends RefCounted
## Shared touch-friendly HUD styling (no external UI dependencies).

static func label(text: String, size: int = 20, color: Color = Color(0.92, 0.95, 0.88)) -> Label:
	var result := Label.new()
	result.text = text
	result.add_theme_font_size_override("font_size", size)
	result.add_theme_color_override("font_color", color)
	result.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	result.add_theme_constant_override("outline_size", 3)
	return result

static func button(text: String, minimum: Vector2 = Vector2(84, 60)) -> Button:
	var result := Button.new()
	result.text = text
	result.custom_minimum_size = minimum
	result.focus_mode = Control.FOCUS_NONE
	result.add_theme_font_size_override("font_size", 18)
	result.add_theme_color_override("font_color", Color(0.94, 0.96, 0.89))
	result.add_theme_color_override("font_hover_color", Color.WHITE)
	result.add_theme_color_override("font_pressed_color", Color(0.9, 1.0, 0.6))
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.08, 0.12, 0.09, 0.82)
	normal.border_color = Color(0.55, 0.67, 0.39, 0.85)
	normal.set_border_width_all(2)
	normal.set_corner_radius_all(10)
	normal.content_margin_left = 12
	normal.content_margin_right = 12
	normal.content_margin_top = 8
	normal.content_margin_bottom = 8
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.16, 0.23, 0.14, 0.92)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(0.33, 0.44, 0.2, 0.95)
	result.add_theme_stylebox_override("normal", normal)
	result.add_theme_stylebox_override("hover", hover)
	result.add_theme_stylebox_override("pressed", pressed)
	return result

static func panel() -> PanelContainer:
	var panel_container := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.035, 0.05, 0.04, 0.88)
	style.border_color = Color(0.43, 0.54, 0.3, 0.75)
	style.set_border_width_all(1)
	style.set_corner_radius_all(12)
	style.content_margin_left = 16
	style.content_margin_right = 16
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	panel_container.add_theme_stylebox_override("panel", style)
	return panel_container

static func progress_bar(color: Color = Color(0.54, 0.75, 0.32)) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.min_value = 0
	bar.max_value = 100
	bar.value = 100
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(210, 18)
	var background := StyleBoxFlat.new()
	background.bg_color = Color(0.03, 0.04, 0.03, 0.85)
	background.set_corner_radius_all(5)
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	fill.set_corner_radius_all(5)
	bar.add_theme_stylebox_override("background", background)
	bar.add_theme_stylebox_override("fill", fill)
	return bar

static func safe_margin() -> float:
	if DisplayServer.get_name() == "headless":
		return 16.0
	return 22.0