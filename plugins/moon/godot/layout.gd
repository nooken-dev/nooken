extends "res://runtime/seed.gd"
## Leave the middle open for the lander. The habitat door and rover face it.
## All of these pieces can be moved or removed in Builder after the first trip.

static func seed(database, area := "@moon") -> Dictionary:
    var base := new()
    base.db = database
    base.where = area
    base.add("moon_home", "moon_habitat", -4.01, -5.21, .46)
    base.add("moon_garden", "moon_greenhouse", -6.88, -.82, .46)
    base.add("moon_jeep", "moon_rover", 4.22, -1.41, -.88)
    base.add("moon_relay", "moon_dish", 2.14, -4.42, -.94)
    base.add("moon_power_west", "moon_solar", -9.2, -4.98, .41)
    base.add("moon_power_east", "moon_solar", 9.28, -5.6, -.42)
    base.add("moon_colours", "moon_flag", 5.04, 2.1, -.365)
    base.add("moon_supplies", "moon_crate", 8.6, 1.74, -.19)
    base.add("moon_supply_spares", "moon_crate", -4.08, .1, .24, 4)
    for side in [-1, 1]:
        base.add("", "moon_beacon", side * 2.25, 4.19)
        base.add("", "moon_beacon", side * 2.25, 7.54)
    return {"put":base.items}
