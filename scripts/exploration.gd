class_name Exploration
extends RefCounted

## Pure rules for Universal Cartographics exploration: system discovery scans ("honks") and
## close-range planetary probe mapping.

const LS_PER_AU := 499.0

const STAR_BASE_PAYOUT := {
	"O": 420,
	"B": 360,
	"A": 280,
	"F": 240,
	"G": 220,
	"K": 180,
	"M": 140,
}


## Compute bodies discovered and base credit payout for a system discovery scan.
static func system_scan_value(system_def: Dictionary, is_frontier: bool, scan_ls: int) -> Dictionary:
	if scan_ls <= 0 or system_def.is_empty():
		return {"bodies": 0, "value": 0, "habitable": 0}
	var star: Dictionary = system_def.get("star", {})
	var spect := String(star.get("spect", "G")).substr(0, 1).to_upper()
	var total := int(STAR_BASE_PAYOUT.get(spect, 160))
	var bodies: Array = system_def.get("bodies", [])
	var count := 0
	var habitable := 0
	for b_raw in bodies:
		if not (b_raw is Dictionary):
			continue
		var b: Dictionary = b_raw
		var au := float(b.get("orbit_au", 0.5))
		var dist_ls := au * LS_PER_AU
		if scan_ls < 1000 and dist_ls > float(scan_ls) and au > 1.2:
			continue
		count += 1
		if bool(b.get("star", false)):
			total += 120
		elif bool(b.get("habitable", false)):
			total += 320
			habitable += 1
		elif bool(b.get("rings", false)):
			total += 180
		elif String(b.get("kind", "")) == "gas":
			total += 110
		elif String(b.get("kind", "")) in ["comet", "dwarf"]:
			total += 90
		else:
			total += 70
	if is_frontier:
		total = roundi(float(total) * 2.0)
	return {"bodies": count, "value": total, "habitable": habitable}


## Compute payout for mapping a single body with a surface survey probe.
static func body_probe_value(body_def: Dictionary, is_frontier: bool) -> int:
	var base := 180
	if bool(body_def.get("habitable", false)):
		base = 550
	elif bool(body_def.get("rings", false)):
		base = 320
	elif String(body_def.get("kind", "")) == "gas":
		base = 220
	elif String(body_def.get("kind", "")) in ["comet", "dwarf"]:
		base = 260
	elif bool(body_def.get("star", false)):
		base = 150
	return roundi(float(base) * (1.75 if is_frontier else 1.0))


## Total credits pending in `unsold_cartographics`.
static func total_unsold_value(unsold: Dictionary) -> int:
	var sum := 0
	for k in unsold.keys():
		var rec: Variant = unsold[k]
		if rec is Dictionary:
			sum += int((rec as Dictionary).get("value", 0))
	return sum
