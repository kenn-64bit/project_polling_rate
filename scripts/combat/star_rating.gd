class_name StarRating
extends RefCounted
## Deterministic 3-star performance rating of a finished duel (pure, unit tested).
##
##   1 star : win the duel.
##   2 stars: win and play solidly: 40+ HP left, OR no backfires with 3+ different spells.
##   3 stars: mastery win: 60+ HP left, no backfires, and one of: 4+ different spells,
##            2+ elemental reactions, or a perfect parry.
## A loss or a draw earns no stars. rate() also returns the three goals with whether
## each was met, so the result card can show why the stars were (not) earned.

const HP_SOLID: float = 40.0
const HP_MASTERY: float = 60.0
const VARIETY_SOLID: int = 3
const VARIETY_MASTERY: int = 4
const REACTIONS_MASTERY: int = 2


## stats: DuelController.stats[side] (casts, perfect_parries, backfires, reactions, variety).
static func rate(won: bool, hp_left: float, stats: Dictionary) -> Dictionary:
	var backfires: int = int(stats.get("backfires", 0))
	var variety: int = int(stats.get("variety", 0))
	var reactions: int = int(stats.get("reactions", 0))
	var parries: int = int(stats.get("perfect_parries", 0))
	var solid: bool = won and (hp_left >= HP_SOLID or (backfires == 0 and variety >= VARIETY_SOLID))
	var flair: bool = variety >= VARIETY_MASTERY or reactions >= REACTIONS_MASTERY or parries >= 1
	var mastery: bool = won and hp_left >= HP_MASTERY and backfires == 0 and flair
	var stars: int = 0
	if won:
		stars = 1
		if solid:
			stars = 2
			if mastery:
				stars = 3
	return {
		"stars": stars,
		"goals":
		[
			{"text": "Win the duel", "met": won},
			{"text": "%d+ HP left, or no backfires with %d+ spells" % [int(HP_SOLID), VARIETY_SOLID], "met": solid},
			{"text": "%d+ HP, no backfires, and %d+ spells, %d reactions or a parry" % [int(HP_MASTERY), VARIETY_MASTERY, REACTIONS_MASTERY], "met": mastery},
		],
	}
