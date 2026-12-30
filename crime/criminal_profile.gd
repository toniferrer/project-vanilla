class_name CriminalProfile
extends Resource

enum State { NONE, POTENTIAL, ACTIVE, FLEEING, ARRESTED, IN_PRISON, REHABILITATED }
const LIFE_SENTENCE := -1

var criminal_index: float = 0.0
var skill: float = 0.0
var state: State = State.NONE
var current_crime: Crime
var have_committed_crimes: bool = false
var crimes_committed: int = 0
var times_arrested: int = 0
var days_in_prison_remaining: int = 0
var target_building_id: int = -1
var target_inhabitant_id: int = -1
var last_evaluation_day: int = -1
var days_unemployed: int = 0


func save_state() -> Dictionary:
	return {
		"criminal_index": criminal_index, "skill": skill, "state": state,
		"have_committed_crimes": have_committed_crimes, "crimes_committed": crimes_committed,
		"times_arrested": times_arrested, "days_in_prison_remaining": days_in_prison_remaining,
		"last_evaluation_day": last_evaluation_day, "days_unemployed": days_unemployed,
	}


func restore_state(saved: Dictionary) -> void:
	criminal_index = float(saved.criminal_index)
	skill = float(saved.skill)
	state = int(saved.state) as State
	have_committed_crimes = saved.have_committed_crimes
	crimes_committed = int(saved.crimes_committed)
	times_arrested = int(saved.times_arrested)
	days_in_prison_remaining = int(saved.days_in_prison_remaining)
	last_evaluation_day = int(saved.last_evaluation_day)
	days_unemployed = int(saved.days_unemployed)
