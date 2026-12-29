class_name Settings
## Choices and best times, saved between launches.

const PATH := "user://settings.cfg"

static var _file := _load()


static func _load() -> ConfigFile:
	var file := ConfigFile.new()
	# A missing file is a first launch, which starts from the defaults.
	file.load(PATH)
	return file


static func read(key: String, default: Variant) -> Variant:
	return _file.get_value("game", key, default)


static func write(key: String, value: Variant) -> void:
	_file.set_value("game", key, value)
	_file.save(PATH)
