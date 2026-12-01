class_name Crime
extends RefCounted

## Pure customs scan, contraband detection, and fine calculation rules.


## Returns {item: qty} for any cargo aboard that is illegal in `system`.
static func contraband_in_hold(system: String, cargo: Dictionary) -> Dictionary:
	var out := {}
	for item in cargo.keys():
		var qty := int(cargo[item])
		if qty > 0 and Economy.is_illegal(system, String(item)):
			out[String(item)] = qty
	return out


## Total tonnes of contraband aboard under `system`'s law.
static func total_contraband_tons(system: String, cargo: Dictionary) -> int:
	var sum := 0
	var found := contraband_in_hold(system, cargo)
	for qty in found.values():
		sum += int(qty)
	return sum


## Customs patrol scan chance, duration, and range derived from SystemLore.
static func scan_params(system: String) -> Dictionary:
	var risk := String(SystemLore.government_info(system).get("scan_risk", "NONE"))
	match risk:
		"HIGH":
			return {"chance": 0.85, "duration_s": 4.0, "range_m": 12000.0}
		"MEDIUM":
			return {"chance": 0.55, "duration_s": 5.0, "range_m": 10000.0}
		"LOW":
			return {"chance": 0.25, "duration_s": 6.0, "range_m": 8000.0}
	return {"chance": 0.0, "duration_s": 0.0, "range_m": 0.0}


## Fine assessed when caught carrying `contraband` into `system` on `day`.
static func compute_fine(system: String, contraband: Dictionary, day: int) -> int:
	if contraband.is_empty():
		return 0
	var total := 150
	for item in contraband.keys():
		var qty := int(contraband[item])
		total += qty * roundi(float(Economy.mid_price(system, String(item), day)) * 1.5)
	return total
