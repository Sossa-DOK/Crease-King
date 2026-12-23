extends RefCounted
## Fictional teams and players. Every name here is invented for this game.
## Player fields: name, bat (0-100), bowl (0-100), style, keeper, LH (bats left-handed), LA (bowls left-arm).
## style: "pace", "medium", "off_spin", "leg_spin" or "" (does not bowl).

const LH := true   # sixth player field: bats left-handed
const LA := true   # seventh player field: bowls left-arm

const TEAMS := [
	{
		"name": "Harrowmere", "short": "HAR",
		"color": Color(0.12, 0.27, 0.62), "trim": Color(0.95, 0.80, 0.20),
		"players": [
			["Tobin Varga", 78, 5, ""], ["Ellis Rathmore", 74, 10, "", false, LH], ["Corin Faulds", 82, 20, "medium"],
			["Jory Pellam", 71, 35, "off_spin"], ["Bram Okonde", 68, 40, "medium", false, LH], ["Wes Thandry", 64, 5, "", true],
			["Niall Corrabee", 50, 62, "leg_spin"], ["Dev Marchetti", 38, 74, "pace", false, LH, LA], ["Hollis Brand", 30, 77, "pace"],
			["Ozzie Fenwright", 22, 72, "pace"], ["Lark Dunmoy", 15, 70, "off_spin", false, LH, LA],
		],
	},
	{
		"name": "Kestrel Bay", "short": "KES",
		"color": Color(0.70, 0.12, 0.14), "trim": Color(0.96, 0.96, 0.96),
		"players": [
			["Rafe Ostergaard", 76, 5, "", false, LH], ["Mika Lenhart", 72, 15, ""], ["Sully Prendle", 80, 10, ""],
			["Arlo Quennell", 73, 45, "medium"], ["Fen Ashworth", 66, 52, "off_spin", false, LH], ["Teo Brannock", 60, 5, "", true],
			["Callum Viretti", 55, 60, "medium"], ["Ivo Stannard", 35, 78, "pace"], ["Gus Holloway", 28, 70, "leg_spin", false, LH, LA],
			["Rex Pindar", 20, 80, "pace"], ["Moss Callander", 12, 73, "pace", false, false, LA],
		],
	},
	{
		"name": "Solano Coast", "short": "SOL",
		"color": Color(0.95, 0.55, 0.10), "trim": Color(0.10, 0.20, 0.35),
		"players": [
			["Inigo Barrabas", 75, 5, ""], ["Kit Merriwether", 70, 10, "", false, LH], ["Danno Valcourt", 77, 25, "medium"],
			["Pim Escobedo", 79, 15, "", false, LH], ["Luis Arrandale", 62, 58, "leg_spin"], ["Ned Calloway", 58, 5, "", true],
			["Remy Sotheran", 52, 66, "medium", false, LH, LA], ["Jago Freel", 34, 75, "pace"], ["Abel Montrose", 30, 72, "off_spin"],
			["Hugo Varnell", 18, 77, "pace"], ["Zac Dellamere", 14, 74, "pace", false, LH, LA],
		],
	},
	{
		"name": "Ironvale", "short": "IRV",
		"color": Color(0.30, 0.32, 0.36), "trim": Color(0.85, 0.30, 0.25),
		"players": [
			["Garrick Thole", 73, 5, "", false, LH], ["Bertil Munro", 71, 10, ""], ["Stellan Pryce", 78, 30, "medium"],
			["Oskar Whitlam", 70, 20, "", false, LH], ["Dunstan Ferro", 64, 60, "medium"], ["Piet Garland", 61, 5, "", true],
			["Ham Ruddock", 48, 70, "pace"], ["Cyril Oakshott", 40, 64, "off_spin", false, false, LA], ["Vaughn Kettle", 26, 79, "pace", false, LH, LA],
			["Lyle Brackwater", 20, 74, "pace"], ["Sven Tallis", 16, 71, "leg_spin"],
		],
	},
	{
		"name": "Mooranga", "short": "MOO",
		"color": Color(0.10, 0.55, 0.30), "trim": Color(0.98, 0.85, 0.25),
		"players": [
			["Kobi Waratah", 77, 5, ""], ["Jed Cassowary", 69, 15, "", false, LH], ["Tully Brennock", 81, 15, "", false, LH],
			["Mac Yandell", 72, 48, "medium"], ["Reuben Talgarth", 65, 55, "leg_spin"], ["Cody Bindoon", 59, 5, "", true, LH],
			["Flynn Murrell", 51, 64, "medium"], ["Ash Pickersgill", 37, 76, "pace", false, LH, LA], ["Benno Yarrow", 29, 71, "off_spin", false, false, LA],
			["Darcy Lutwyche", 21, 78, "pace"], ["Rory Quambie", 13, 75, "pace"],
		],
	},
	{
		"name": "Duskridge Union", "short": "DRU",
		"color": Color(0.45, 0.18, 0.55), "trim": Color(0.75, 0.85, 0.95),
		"players": [
			["Anton Duprez", 74, 5, "", false, LH], ["Thabo Renner", 73, 10, ""], ["Kobus Lindqvist", 79, 25, "medium"],
			["Pieter Mabena-Lowe", 68, 30, ""], ["Werner Achterberg", 66, 60, "medium", false, LH], ["Lwazi Vosloo", 62, 5, "", true],
			["Jannie Kruithof", 50, 68, "pace"], ["Sipho Dalmayne", 41, 63, "off_spin", false, false, LA], ["Ruan Coetsee-Hart", 27, 80, "pace"],
			["Gerrit Oldenburg", 19, 74, "pace", false, LH, LA], ["Mandla Strydom-Ross", 15, 70, "leg_spin"],
		],
	},
	{
		"name": "Tasman Isles", "short": "TAS",
		"color": Color(0.05, 0.08, 0.12), "trim": Color(0.85, 0.85, 0.88),
		"players": [
			["Hemi Ruatoki", 75, 5, ""], ["Finn Albury", 70, 10, "", false, LH], ["Arapeta Whitcombe", 80, 20, "off_spin"],
			["Tama Herewini-Shaw", 71, 35, "medium", false, LH], ["Ollie Brakenridge", 67, 50, "medium"], ["Josh Tapsell", 60, 5, "", true],
			["Mitch Kereama", 54, 60, "leg_spin", false, LH], ["Wiremu Bollard", 33, 77, "pace"], ["Seb Parraway", 27, 79, "pace"],
			["Rangi Henwood", 22, 73, "off_spin", false, LH, LA], ["Corbin Wagstaffe", 15, 76, "pace", false, false, LA],
		],
	},
	{
		"name": "Saltmarsh", "short": "SAL",
		"color": Color(0.25, 0.60, 0.80), "trim": Color(0.10, 0.15, 0.30),
		"players": [
			["Alastair Crumm", 72, 5, ""], ["Barnaby Kitto", 74, 10, "", false, LH], ["Joss Penhallow", 77, 15, ""],
			["Rupert Trevassa", 70, 40, "off_spin", false, LH], ["Ollie Polglaze", 63, 58, "medium"], ["Saul Tregear", 60, 5, "", true],
			["Digby Nancarrow", 49, 66, "medium"], ["Tristan Bolitho", 36, 74, "pace", false, LH, LA], ["Wilf Carnsew", 28, 69, "leg_spin", false, false, LA],
			["Perran Jago", 22, 76, "pace"], ["Morwen Treloar", 14, 73, "pace"],
		],
	},
]


## Returns a fresh dictionary for team index i (safe to modify).
static func get_team(i: int) -> Dictionary:
	var src: Dictionary = TEAMS[i]
	var players: Array = []
	for p in src["players"]:
		players.append({
			"name": p[0], "bat": p[1], "bowl": p[2], "style": p[3],
			"keeper": p.size() > 4 and p[4], "left": p.size() > 5 and p[5],
			"left_arm": p.size() > 6 and p[6],
		})
	return {
		"index": i, "name": src["name"], "short": src["short"],
		"color": src["color"], "trim": src["trim"], "players": players,
	}


static func count() -> int:
	return TEAMS.size()


## Short surname for compact HUD text ("T. Varga").
static func short_name(full: String) -> String:
	var parts := full.split(" ")
	if parts.size() < 2:
		return full
	return "%s. %s" % [parts[0].substr(0, 1), " ".join(parts.slice(1))]
