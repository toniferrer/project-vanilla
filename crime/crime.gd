class_name Crime
extends Resource

enum Type { THEFT_HOME, THEFT_SHOP, THEFT_INDUSTRY, BANK_ROBBERY, ASSAULT, MURDER, VANDALISM }

var type: Type
var perpetrator_id: int = -1
var victim_id: int = -1
var building_id: int = -1
var loot_amount: int = 0
var success: bool = false
var day: int = 0
var hour: int = 0
var witnessed: bool = false
var alerted: bool = false
