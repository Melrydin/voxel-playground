@tool
class_name SeasonState
extends RefCounted
## The year as one float: 0 spring, 1 summer, 2 autumn, 3 winter, wrapping at 4.

const YEAR := 4.0
const SNOW_START := 2.75
const SNOW_PEAK := 3.1
const SNOW_END := 3.75
const LEAFLESS_START := 2.8
const LEAFLESS_END := 3.6


## (row_a, row_b, blend) of the palette texture.
static func rows(season: float) -> Vector3:
	var wrapped := fposmod(season, YEAR)
	var row_a := floorf(wrapped)
	return Vector3(row_a, fposmod(row_a + 1.0, YEAR), wrapped - row_a)


static func snow_cover(season: float) -> float:
	var wrapped := fposmod(season, YEAR)
	if wrapped <= SNOW_START or wrapped >= SNOW_END:
		return 0.0
	if wrapped < SNOW_PEAK:
		return (wrapped - SNOW_START) / (SNOW_PEAK - SNOW_START)
	return (SNOW_END - wrapped) / (SNOW_END - SNOW_PEAK)


static func is_leafless(season: float) -> bool:
	var wrapped := fposmod(season, YEAR)
	return wrapped >= LEAFLESS_START and wrapped < LEAFLESS_END
