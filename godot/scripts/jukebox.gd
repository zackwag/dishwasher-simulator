class_name Jukebox
extends Node
## Music and sound effects.

const SONGS := {
	"buy-something": "Buy Something!",
	"mustard": "Which Brand Of Mustard Shall I Buy",
	"catchy-swing": "Catchy Swing",
	"bossa-nova": "Bossa Nova",
	"ragtime": "Ragtime! Jazz",
	"funked-up": "Funked Up",
}

## Where both sliders start.
const VOLUME := 0.5
## Evens out the loudest recordings.
const TRIMS := {"meow": 0.55, "plate-break": 0.65, "gasp": 0.75, "glass-break": 0.85, "scratch": 0.85}

var song: String
var is_playing: bool
var _music := AudioStreamPlayer.new()
var _water := AudioStreamPlayer.new()
## Seconds of stunned silence left.
var _hush := 0.0
## Silent until the next round, whatever the settings say.
var is_radio_dead := false:
	set(is_dead):
		if is_dead == is_radio_dead:
			return
		is_radio_dead = is_dead
		_hush = 0
		if is_dead:
			_scratch()
		else:
			_music.stream_paused = not is_playing


func _ready() -> void:
	update_volume()
	add_child(_music)
	_water.stream = _looping("spray")
	add_child(_water)
	is_playing = Settings.read("music", true)
	var saved: String = Settings.read("song", "buy-something")
	select(saved if saved in SONGS else "buy-something")


func _process(dt: float) -> void:
	if _hush > 0 and not is_radio_dead:
		_hush -= dt
		if _hush <= 0:
			_music.stream_paused = not is_playing


## Kept under the effects.
func update_volume() -> void:
	_music.volume_linear = Settings.read("music volume", VOLUME) * 0.7


func select(next: String) -> void:
	song = next
	Settings.write("song", song)
	_music.stream = _looping(song)
	_music.play()
	_music.stream_paused = not is_playing or _hush > 0


func skip(steps: int) -> void:
	var songs := SONGS.keys()
	select(songs[posmod(songs.find(song) + steps, songs.size())])


func toggle_playing() -> void:
	is_playing = not is_playing
	Settings.write("music", is_playing)
	_hush = 0
	if is_playing:
		_music.stream_paused = false
	else:
		_scratch()


func set_water(volume: float) -> void:
	if volume > 0:
		_water.volume_linear = volume * Settings.read("effects volume", VOLUME)
	if _water.playing != (volume > 0):
		_water.playing = volume > 0


func play(sound: String, volume := 1.0) -> void:
	if sound.ends_with("-break") or sound == "zap":
		_scratch()
		_hush = 2.5
	if sound == "gasp":
		# The crowd needs a beat to notice.
		await get_tree().create_timer(0.35).timeout
	var player := AudioStreamPlayer.new()
	player.stream = load("res://audio/%s.ogg" % sound)
	player.volume_linear = volume * Settings.read("effects volume", VOLUME) * TRIMS.get(sound, 1.0)
	player.finished.connect(player.queue_free)
	add_child(player)
	player.play()


func _scratch() -> void:
	if not _music.stream_paused:
		_music.stream_paused = true
		play("scratch")


func _looping(track: String) -> AudioStream:
	var stream: AudioStreamOggVorbis = load("res://audio/%s.ogg" % track)
	stream.loop = true
	return stream
