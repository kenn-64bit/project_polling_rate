class_name SpellRegistry
extends RefCounted
## Lookup table for the 5 spells: one standalone spell per rune.
##
## Paths are listed explicitly (not found with a DirAccess scan), because exported
## builds remap resource files and a folder scan is not reliable there.

const SPELL_PATHS: Array[String] = [
	"res://resources/spells/fire.tres",
	"res://resources/spells/water.tres",
	"res://resources/spells/lightning.tres",
	"res://resources/spells/earth.tres",
	"res://resources/spells/aegis.tres",
]

static var _by_id: Dictionary = {} # StringName -> SpellData
static var _by_rune: Dictionary = {} # StringName -> SpellData
static var _ordered: Array[SpellData] = []


static func _ensure_loaded() -> void:
	if not _ordered.is_empty():
		return
	for path: String in SPELL_PATHS:
		var spell := load(path) as SpellData
		if spell == null:
			push_error("SpellRegistry: cannot load %s" % path)
			continue
		_ordered.append(spell)
		_by_id[spell.id] = spell
		_by_rune[spell.rune] = spell


static func get_spell(id: StringName) -> SpellData:
	_ensure_loaded()
	return _by_id.get(id, null)


## The spell a recognized rune casts, or null for an unknown rune.
static func for_rune(rune: StringName) -> SpellData:
	_ensure_loaded()
	return _by_rune.get(rune, null)


## All spells, in rune order (Fire, Water, Lightning, Earth, Aegis).
static func all() -> Array[SpellData]:
	_ensure_loaded()
	return _ordered.duplicate()
