extends PanelContainer

signal close_requested

const BalanceText := preload("res://ui/balance_text.gd")
const Currency := preload("res://world/economy/currency.gd")
const CLASSES := ["workers", "industrial", "commercial", "marginal"]
const TITLES := ["Trabajadores", "Industriales", "Comerciantes", "Marginales"]
const COLORS := [Color("#6F8F4E"), Color("#C85A17"), Color("#E5A93C"), Color("#9A9685")]
const OUTLINE := Color("#1C1F1A")

var _counts := PackedInt32Array()
var _percentages: Array[Label] = []
var _totals: Array[RichTextLabel] = []
var _averages: Array[RichTextLabel] = []


func _ready() -> void:
	%Close.pressed.connect(close_requested.emit)
	%Chart.draw.connect(_draw_chart)
	%Chart.resized.connect(%Chart.queue_redraw)
	for caption in ["Clase social", "Población", "Riqueza total", "Riqueza media"]:
		var heading := Label.new()
		heading.text = caption
		heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		%Table.add_child(heading)
	for index in CLASSES.size():
		var legend := HBoxContainer.new()
		%Table.add_child(legend)
		var swatch := ColorRect.new()
		swatch.color = COLORS[index]
		swatch.custom_minimum_size = Vector2(12, 12)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		legend.add_child(swatch)
		var title := Label.new()
		title.text = TITLES[index]
		legend.add_child(title)
		var percentage := Label.new()
		%Table.add_child(percentage)
		_percentages.append(percentage)
		_totals.append(_add_balance())
		_averages.append(_add_balance())
	get_viewport().size_changed.connect(_fit_panel)


func open(stats: Dictionary) -> void:
	refresh(stats)
	show()
	_fit_panel()
	%Close.grab_focus()


func refresh(stats: Dictionary) -> void:
	var population := 0
	var counts := PackedInt32Array()
	for key in CLASSES:
		var count: int = stats[key].count
		counts.append(count)
		population += count
	if counts != _counts:
		_counts = counts
		%Chart.queue_redraw()
	%Empty.visible = population == 0
	for index in CLASSES.size():
		var count := _counts[index]
		var wealth: float = stats[CLASSES[index]].wealth
		var share := 100.0 * count / population if population > 0 else 0.0
		_percentages[index].text = Currency.format_whole(count) + " · " + ("%.1f %%" % share).replace(".", ",")
		_totals[index].text = BalanceText.format_balance(self, roundi(wealth), true)
		_averages[index].text = BalanceText.format_balance(self, roundi(wealth / count) if count > 0 else 0, true)


func _add_balance() -> RichTextLabel:
	var label := RichTextLabel.new()
	label.bbcode_enabled = true
	label.fit_content = true
	label.scroll_active = false
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.theme_type_variation = &"BalanceText"
	%Table.add_child(label)
	return label


func _draw_chart() -> void:
	var chart: Control = %Chart
	var center := chart.size / 2.0
	var radius := minf(center.x, center.y) - 4.0
	if radius <= 0.0:
		return
	chart.draw_circle(center, radius + 3.0, OUTLINE)
	var population := 0
	for count in _counts:
		population += count
	if population == 0:
		return
	var angle := -PI / 2.0
	for index in CLASSES.size():
		var count := _counts[index]
		if count == 0:
			continue
		if count == population:
			chart.draw_circle(center, radius, COLORS[index])
			break
		var sweep := TAU * count / population
		var steps := maxi(2, ceili(sweep * 20.0))
		var points := PackedVector2Array([center])
		for step in range(steps + 1):
			points.append(center + Vector2.from_angle(angle + sweep * float(step) / steps) * radius)
		chart.draw_colored_polygon(points, COLORS[index])
		angle += sweep


func _fit_panel() -> void:
	var viewport_size := get_viewport_rect().size
	var target_width := minf(620.0, viewport_size.x - 32.0)
	var content_height: float = %Body.get_combined_minimum_size().y
	var available_height := maxf(0.0, viewport_size.y - %Header.size.y - 100.0)
	%Scroll.custom_minimum_size.y = minf(content_height, available_height)
	size = Vector2(target_width, get_combined_minimum_size().y)
	position = (viewport_size - size) / 2.0
