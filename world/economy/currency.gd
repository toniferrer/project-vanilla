extends RefCounted

const UNIT := 100


static func format_exchange_rate(euros_per_crown: float) -> String:
	var precision := "%.6f" if euros_per_crown >= 0.00001 else "%.12f"
	var parts := (precision % euros_per_crown).split(".")
	return "1 ç = %s,%s €" % [parts[0], parts[1].rstrip("0").rpad(2, "0")]


static func format_amount(amount: int, group_thousands := false) -> String:
	var units := absi(amount) / UNIT
	var whole := format_whole(units) if group_thousands else str(units)
	var fraction := absi(amount) % UNIT
	if fraction > 0:
		whole += ",%02d" % fraction
	return ("%s%s ç" % ["-" if amount < 0 else "", whole])


static func format_whole(amount: int) -> String:
	var digits := str(absi(amount))
	for index in range(digits.length() - 3, 0, -3):
		digits = digits.insert(index, ".")
	return "-" + digits if amount < 0 else digits
