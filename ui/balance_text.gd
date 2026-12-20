extends RefCounted

const Currency := preload("res://world/economy/currency.gd")


static func format_balance(control: Control, amount: int, group_thousands := false, show_plus := false) -> String:
	var prefix := "+" if show_plus and amount > 0 else ""
	return color_balance(control, prefix + Currency.format_amount(amount, group_thousands), amount)


static func color_balance(control: Control, text: String, amount: float) -> String:
	return text if amount == 0 else "[color=#%s]%s[/color]" % [balance_color(control, amount).to_html(false), text]


static func balance_color(control: Control, amount: float) -> Color:
	var color_name := &"positive_balance" if amount > 0 else &"negative_balance"
	return control.get_theme_color(color_name, &"BalanceText")
