class_name PowerPips
extends RefCounted

## Elite Dangerous-style 6-pip Power Distributor across SYS (shields), ENG (thrust/boost),
## and WEP (weapon cooling/capacitor).

const MAX_TOTAL := 6
const MAX_PER := 4
const STOCK_RATE := 1.2

var sys: int = 2
var eng: int = 2
var wep: int = 2


func reset() -> void:
	sys = 2
	eng = 2
	wep = 2


## Add 1 pip to `channel` ("sys" | "eng" | "wep") up to MAX_PER by taking 1 from the highest other channel.
func allocate(channel: String) -> bool:
	var ch := channel.to_lower()
	match ch:
		"sys":
			if sys >= MAX_PER:
				return false
			if eng >= wep and eng > 0:
				eng -= 1
			elif wep > 0:
				wep -= 1
			else:
				return false
			sys += 1
			return true
		"eng":
			if eng >= MAX_PER:
				return false
			if sys >= wep and sys > 0:
				sys -= 1
			elif wep > 0:
				wep -= 1
			else:
				return false
			eng += 1
			return true
		"wep":
			if wep >= MAX_PER:
				return false
			if sys >= eng and sys > 0:
				sys -= 1
			elif eng > 0:
				eng -= 1
			else:
				return false
			wep += 1
			return true
	return false


## Damage multiplier against active shields (4 SYS pips = 36% damage reduction).
func shield_damage_mult() -> float:
	return lerpf(1.0, 0.64, float(sys) / float(MAX_PER))


## Shield regeneration rate multiplier from SYS pips and power distributor SYS rate.
func shield_regen_mult(sys_rate: float = STOCK_RATE) -> float:
	return (0.35 + 0.325 * float(sys)) * clampf(sys_rate / STOCK_RATE, 0.6, 2.2)


## Impulse top-speed and acceleration multiplier from ENG pips.
func speed_mult() -> float:
	return 0.84 + 0.095 * float(eng)


## Boost capacitor recharge multiplier from ENG pips and distributor ENG rate.
func boost_recharge_mult(eng_rate: float = STOCK_RATE) -> float:
	return (0.45 + 0.32 * float(eng)) * clampf(eng_rate / STOCK_RATE, 0.5, 2.5)


## Weapon cooling rate multiplier from WEP pips, distributor WEP rate, and power plant heat efficiency.
func wep_cool_mult(wep_rate: float = 1.6, heat_eff: float = 1.0) -> float:
	return (0.55 + 0.275 * float(wep)) * clampf(wep_rate / 1.6, 0.6, 2.4) / clampf(heat_eff, 0.4, 1.1)


func format_bar(v: int) -> String:
	var s := ""
	for i in MAX_PER:
		s += "■" if i < v else "□"
	return s


func summary() -> String:
	return "SYS %s  ENG %s  WEP %s" % [format_bar(sys), format_bar(eng), format_bar(wep)]
