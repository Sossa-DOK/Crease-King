extends RefCounted
## National sides for the World Cup mode. Countries are real; EVERY PLAYER NAME
## IS INVENTED for this game and is not meant to depict any real cricketer.
## Same player format as teams.gd: [name, bat, bowl, style, keeper?, LH (bats left-handed)?,
## LA (bowls left-arm)?].

const LH := true
const LA := true

const NATIONS := [
	{
		"name": "Australia", "short": "AUS",
		"color": Color(0.84, 0.62, 0.06), "trim": Color(0.05, 0.42, 0.20),
		"players": [
			["Callum Ridgeway", 80, 5, ""], ["Jarrah Whitlock", 75, 5, "", false, LH], ["Hamish Treloar", 84, 10, ""],
			["Brody Kettering", 77, 20, "", false, LH], ["Flynn Mortlake", 70, 62, "leg_spin"], ["Darcy Pelham", 66, 5, "", true],
			["Riley Coburn", 60, 66, "medium"], ["Angus Tarrant", 36, 82, "pace", false, LH, LA], ["Kieran Sumner", 30, 78, "pace"],
			["Declan Ferrier", 22, 75, "off_spin"], ["Seb Lindqvist", 14, 80, "pace"],
		],
	},
	{
		"name": "England", "short": "ENG",
		"color": Color(0.10, 0.16, 0.42), "trim": Color(0.88, 0.16, 0.20),
		"players": [
			["Oliver Pettigrew", 77, 5, "", false, LH], ["Hugo Ashdown", 74, 5, ""], ["Rupert Kingsley", 82, 10, ""],
			["Archie Wrenfield", 76, 25, ""], ["Toby Marchbank", 69, 60, "medium", false, LH, LA], ["Ned Halloway", 64, 5, "", true],
			["Jasper Crowther", 57, 64, "off_spin"], ["Barnaby Thwaite", 34, 79, "pace"], ["Elliot Granger", 28, 76, "pace", false, LH, LA],
			["Rory Penhallow", 20, 73, "leg_spin"], ["Miles Dunstable", 12, 78, "pace"],
		],
	},
	{
		"name": "India", "short": "IND",
		"color": Color(0.12, 0.36, 0.82), "trim": Color(0.98, 0.55, 0.12),
		"players": [
			["Aarav Deshmane", 81, 5, ""], ["Kunal Raghavan", 76, 5, "", false, LH], ["Siddhant Mehrotra", 86, 10, ""],
			["Nikhil Bhatnagar", 78, 15, ""], ["Pranav Kesarkar", 70, 60, "off_spin", false, LH, LA], ["Ishaan Talwalkar", 66, 5, "", true],
			["Devansh Purohit", 58, 70, "leg_spin"], ["Harshvardhan Gokhale", 36, 81, "pace"], ["Tejas Rangnekar", 28, 77, "pace", false, false, LA],
			["Manav Sundaresan", 22, 76, "off_spin", false, LH], ["Omkar Vaidyanathan", 14, 79, "pace"],
		],
	},
	{
		"name": "New Zealand", "short": "NZL",
		"color": Color(0.08, 0.08, 0.09), "trim": Color(0.82, 0.84, 0.86),
		"players": [
			["Finn Atherley", 75, 5, ""], ["Liam Tremaine", 71, 5, "", false, LH], ["Blake Wharerau", 80, 10, ""],
			["Archer Kemplay", 73, 20, "", false, LH], ["Tama Rewiti", 67, 60, "medium"], ["Sam Ellingham", 62, 5, "", true],
			["Logan Fairbrother", 55, 65, "off_spin", false, LH, LA], ["Mason Tilbury", 34, 78, "pace"], ["Reuben Haldane", 26, 76, "pace"],
			["Nico Strachan", 20, 71, "leg_spin"], ["Jed Paraone", 14, 77, "pace", false, LH, LA],
		],
	},
	{
		"name": "Pakistan", "short": "PAK",
		"color": Color(0.04, 0.42, 0.16), "trim": Color(0.95, 0.95, 0.95),
		"players": [
			["Hamza Tirmizi", 76, 5, "", false, LH], ["Daniyal Abbasi", 71, 5, ""], ["Zohaib Durrani", 82, 10, ""],
			["Faizan Lodhi", 74, 15, "", false, LH], ["Rehan Kazmi", 64, 64, "leg_spin"], ["Talha Siddiqui", 60, 5, "", true],
			["Waleed Chaudhry", 56, 64, "off_spin"], ["Mubashir Niazi", 32, 82, "pace", false, LH, LA], ["Arsalan Bukhari", 26, 78, "pace"],
			["Saqib Jatoi", 20, 75, "pace"], ["Ehtisham Warraich", 12, 77, "pace", false, false, LA],
		],
	},
	{
		"name": "South Africa", "short": "RSA",
		"color": Color(0.00, 0.52, 0.36), "trim": Color(0.98, 0.80, 0.18),
		"players": [
			["Pieter Lombard", 77, 5, ""], ["Sipho Mabaso", 72, 5, "", false, LH], ["Ruan Oosthuys", 81, 10, ""],
			["Thabo Mkhize", 74, 20, ""], ["Wouter Steenkamp", 66, 58, "medium", false, LH, LA], ["Kobus Venter", 62, 5, "", true],
			["Tshepo Radebe", 54, 63, "leg_spin"], ["Lungelo Dube", 32, 80, "pace"], ["Gerhard Swanepoel", 26, 77, "pace"],
			["Ayanda Khumalo", 20, 70, "off_spin", false, LH, LA], ["Hennie Buys", 12, 79, "pace"],
		],
	},
	{
		"name": "Sri Lanka", "short": "SRL",
		"color": Color(0.10, 0.22, 0.58), "trim": Color(0.98, 0.78, 0.15),
		"players": [
			["Kasun Wijeratne", 72, 5, ""], ["Ravindu Gamlath", 68, 5, "", false, LH], ["Chamath Rodrigo", 76, 10, ""],
			["Sachith Ekanayake", 70, 20, "", false, LH], ["Malith Dissawa", 62, 62, "off_spin", false, false, LA], ["Janith Abeykoon", 60, 5, "", true, LH],
			["Pasindu Hettige", 52, 68, "leg_spin"], ["Dhanuka Weerakkody", 30, 74, "pace"],
			["Kavindu Senarath", 24, 71, "medium"], ["Tharindu Wanigasekara", 18, 75, "off_spin"],
			["Nimesh Kodituwakku", 12, 73, "pace", false, LH, LA],
		],
	},
	{
		"name": "West Indies", "short": "WIN",
		"color": Color(0.48, 0.08, 0.16), "trim": Color(0.98, 0.76, 0.20),
		"players": [
			["Tyrell Gaskin", 74, 5, "", false, LH], ["Jerome Lashley", 69, 5, ""], ["Akeem Chandler", 79, 10, ""],
			["Keon Bascombe", 73, 20, "", false, LH], ["Kwasi Alleyne", 67, 58, "medium"], ["Rashawn Forde", 60, 5, "", true],
			["Jamal Prescod", 58, 60, "leg_spin", false, LH, LA], ["Delroy Carrington", 32, 78, "pace"], ["Shaquille Ifill", 26, 77, "pace"],
			["Jaden Skeete", 20, 69, "off_spin"], ["Ricardo Pilgrim", 14, 76, "pace", false, false, LA],
		],
	},
	{
		"name": "Bangladesh", "short": "BAN",
		"color": Color(0.00, 0.40, 0.28), "trim": Color(0.86, 0.12, 0.18),
		"players": [
			["Rafiul Majumder", 70, 5, ""], ["Ariful Talukder", 66, 5, "", false, LH], ["Imtiaz Bhuiyan", 74, 10, "", false, LH],
			["Fahim Mridha", 68, 20, ""], ["Rakibul Sheikh", 60, 62, "off_spin", false, LH, LA], ["Ashfaq Karim", 58, 5, "", true],
			["Jamil Ahsan", 50, 66, "off_spin"], ["Sharif Mollah", 28, 72, "pace"], ["Mahfuz Dewan", 24, 70, "medium"],
			["Sohel Akand", 18, 73, "leg_spin", false, LH], ["Tamjid Rabbani", 12, 71, "pace", false, false, LA],
		],
	},
	{
		"name": "Afghanistan", "short": "AFG",
		"color": Color(0.06, 0.30, 0.70), "trim": Color(0.88, 0.14, 0.16),
		"players": [
			["Habib Wardak", 70, 5, "", false, LH], ["Farid Hotak", 65, 5, ""], ["Jawad Sultani", 72, 10, ""],
			["Sohrab Popal", 66, 20, "", false, LH], ["Omid Barakzai", 58, 68, "leg_spin"], ["Zabih Safi", 56, 5, "", true, LH],
			["Wahid Andar", 50, 72, "off_spin"], ["Bilal Rasuli", 26, 78, "leg_spin"], ["Nasir Niazai", 22, 73, "pace", false, LH, LA],
			["Sadiq Ghaznawi", 18, 71, "pace"], ["Yama Haidari", 12, 72, "pace"],
		],
	},
]


## Fresh team dictionary (same shape as Teams.get_team) for nation i.
## Adds "nation": i so World Cup code can map scorecards back to fixtures.
static func get_team(i: int) -> Dictionary:
	var src: Dictionary = NATIONS[i]
	var players: Array = []
	for p in src["players"]:
		players.append({
			"name": p[0], "bat": p[1], "bowl": p[2], "style": p[3],
			"keeper": p.size() > 4 and p[4], "left": p.size() > 5 and p[5],
			"left_arm": p.size() > 6 and p[6],
		})
	return {
		"index": i, "nation": i, "name": src["name"], "short": src["short"],
		"color": src["color"], "trim": src["trim"], "players": players,
	}


static func count() -> int:
	return NATIONS.size()


static func name_of(i: int) -> String:
	return NATIONS[i]["name"] if i >= 0 and i < NATIONS.size() else "TBD"


static func short_of(i: int) -> String:
	return NATIONS[i]["short"] if i >= 0 and i < NATIONS.size() else "TBD"


## Rough team strength 0-100 (average of top-6 batting and top-5 bowling).
static func strength(i: int) -> int:
	var bats: Array = []
	var bowls: Array = []
	for p in NATIONS[i]["players"]:
		bats.append(int(p[1]))
		if p[3] != "":
			bowls.append(int(p[2]))
	bats.sort()
	bats.reverse()
	bowls.sort()
	bowls.reverse()
	var s := 0.0
	for k in 6:
		s += bats[k]
	for k in mini(5, bowls.size()):
		s += bowls[k]
	return int(round(s / 11.0))
