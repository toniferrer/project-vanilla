extends PanelContainer

const BalanceText := preload("res://ui/balance_text.gd")
const CityLaws := preload("res://laws/city_laws.gd")
const WAGE_BALANCE_IDS := [
	CityLaws.POLICE_WAGE,
	CityLaws.PRISON_WAGES_BALANCE,
	CityLaws.FUNERAL_WAGE,
]
const INFORMATIONAL_BALANCE_IDS := [
	CityLaws.MINOR_RENT_EXEMPTION,
	CityLaws.SOCIAL_RENT_EXEMPTION,
	CityLaws.UNEMPLOYED_RENT_EXEMPTION,
	CityLaws.RETIRED_RENT_EXEMPTION,
]

var _balance_laws: CityLaws
var _law_balance_rows: Dictionary = {}


static func net_cash_total(transport: int, rent: int, law_balances: Dictionary) -> int:
	var total := transport + rent
	for id in law_balances:
		# Los alquileres ya están en `rent` y las exenciones no movieron caja.
		if id in CityLaws.RENT_LAWS or id in INFORMATIONAL_BALANCE_IDS:
			continue
		total += int(law_balances[id])
	return total


func bind_laws(laws: CityLaws) -> void:
	_balance_laws = laws
	var table: GridContainer = %RentToday.get_parent()
	for id in CityLaws.BALANCE_LABELS:
		var title: Label = %RentLabel.duplicate()
		var today: RichTextLabel = %RentToday.duplicate()
		var yesterday: RichTextLabel = %RentYesterday.duplicate()
		for cell: Control in [title, today, yesterday]:
			cell.unique_name_in_owner = false
			table.add_child(cell)
			cell.hide()
		title.text = CityLaws.BALANCE_LABELS[id]
		if id in INFORMATIONAL_BALANCE_IDS:
			title.mouse_filter = Control.MOUSE_FILTER_PASS
			title.tooltip_text = "Importe que la ciudad dejó de cobrar. Ya está descontado del alquiler de vivienda."
		_law_balance_rows[id] = [title, today, yesterday]


func update_daily_balances(transport: int, rent: int, transport_yesterday: int, rent_yesterday: int,
		laws_today: Dictionary, laws_yesterday: Dictionary) -> void:
	var total_today := net_cash_total(transport, rent, laws_today)
	var total_yesterday := net_cash_total(transport_yesterday, rent_yesterday, laws_yesterday)
	%TotalToday.text = "[b]%s[/b]" % BalanceText.format_balance(self, total_today, true, true)
	%TotalYesterday.text = "[b]%s[/b]" % BalanceText.format_balance(self, total_yesterday, true, true)
	%TransportToday.text = BalanceText.format_balance(self, transport, true, true)
	%TransportYesterday.text = BalanceText.format_balance(self, transport_yesterday, true, true)
	var has_transport_balance := transport != 0 or transport_yesterday != 0
	for cell: Control in [%Transport, %TransportToday, %TransportYesterday]:
		cell.visible = has_transport_balance
	for id in _law_balance_rows:
		var cells: Array = _law_balance_rows[id]
		var today := int(laws_today.get(id, 0))
		var yesterday := int(laws_yesterday.get(id, 0))
		var active: bool
		if id in WAGE_BALANCE_IDS:
			active = today != 0 or yesterday != 0
		else:
			active = id == CityLaws.GOVERNOR_HOUSE_BALANCE or _balance_laws.active_value(id) != null
		for cell: Control in cells:
			cell.visible = active
		if not active:
			continue
		cells[1].text = BalanceText.format_balance(self, today, true, true)
		cells[2].text = BalanceText.format_balance(self, yesterday, true, true)
		if id in CityLaws.RENT_LAWS:
			rent -= today
			rent_yesterday -= yesterday
	var remaining_rent := rent != 0 or rent_yesterday != 0
	%RentLabel.visible = remaining_rent
	%RentToday.visible = remaining_rent
	%RentYesterday.visible = remaining_rent
	%RentToday.text = BalanceText.format_balance(self, rent, true, true)
	%RentYesterday.text = BalanceText.format_balance(self, rent_yesterday, true, true)
