---
name: godot-audio
description: "Audio patterns for Godot 4.x: AudioStreamPlayer hierarchy, bus mixing, spatial audio (2D/3D), randomization, dynamic music, and AudioListener positioning. Use when implementing sound effects, music systems, or audio mixing in Godot games."
license: MIT
compatibility:
  - godot-4.0
  - godot-4.1
  - godot-4.2
  - godot-4.3
  - godot-4.4
  - godot-4.5
  - godot-4.6
  - godot-4.7
  - godot-4.8
metadata:
  author: vl4dt
  version: 0.1.0
  tags:
    - godot
    - audio
    - sound
    - music
    - spatial-audio
    - bus-mixing
  created: 2026-06-21
---

# Audio in Godot

Patterns for game audio implementation.

## AudioStreamPlayer Hierarchy

Three nodes play sound: `AudioStreamPlayer` (no position: music, UI), `AudioStreamPlayer2D` and `AudioStreamPlayer3D` (volume and panning follow the position):

```gdscript
# 2D audio — attached near the sound source
# AudioStreamPlayer2D (pans and fades relative to the center of the screen, or to an AudioListener2D)
var sfx_player = AudioStreamPlayer2D.new()
sfx_player.stream = preload("res://sounds/footstep.ogg")
add_child(sfx_player)
sfx_player.play()

# 3D audio — auto-attenuates and pans based on distance to AudioListener3D
var sfx_player_3d = AudioStreamPlayer3D.new()
sfx_player_3d.stream = preload("res://sounds/explosion.ogg")
sfx_player_3d.unit_size = 10.0  # Default. Larger carries further
add_child(sfx_player_3d)
sfx_player_3d.play()
```

### AudioListener Placement

Without a listener node, the current `Camera3D` is the "ears" in 3D, and the center of the screen in 2D. Add a listener only to hear from somewhere else, such as the character in a third-person game. It does nothing until it is made current.

```gdscript
func listen_from(character: Node3D) -> void:
    var listener := AudioListener3D.new()
    character.add_child(listener)
    listener.make_current()  # AudioListener2D has the same method
```

## Bus Mixing

Route audio through buses for independent volume/effects control. Create the buses in the **Audio** panel at the bottom of the editor; they are saved in `res://default_bus_layout.tres`.

```gdscript
func set_volume(bus_name: StringName, linear: float) -> void:
    var bus := AudioServer.get_bus_index(bus_name)
    if bus == -1:
        push_error("No audio bus named %s" % bus_name)
        return
    # Volume sliders are linear (0 to 1), buses use decibels
    AudioServer.set_bus_volume_linear(bus, linear)  # 4.4+, before that: set_bus_volume_db(bus, linear_to_db(linear))
    AudioServer.set_bus_mute(bus, linear <= 0.0)

func _ready() -> void:
    set_volume("Music", 0.7)
    set_volume("SFX", 1.0)
```

### Per-Player Bus Assignment

```gdscript
# Always by name. An unknown name falls back to Master without an error
$AudioStreamPlayer.bus = &"SFX"
```

## Spatial Audio (3D)

`AudioStreamPlayer3D` automatically handles distance attenuation and stereo panning:

```gdscript
class_name EnemyExplosion extends Node3D

var explosion_player: AudioStreamPlayer3D

func _ready() -> void:
    explosion_player = AudioStreamPlayer3D.new()
    explosion_player.stream = preload("res://sounds/explosion.ogg")
    explosion_player.unit_size = 10.0
    explosion_player.max_distance = 50.0
    explosion_player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
    add_child(explosion_player)

func explode() -> void:
    explosion_player.play()
    # Visual effects here...
```

### Spatial Audio Models

| Model | Use Case |
|-------|----------|
| `ATTENUATION_DISABLED` | Panning, but the same volume at any distance |
| `ATTENUATION_INVERSE_DISTANCE` | Default — realistic falloff |
| `ATTENUATION_INVERSE_SQUARE_DISTANCE` | Fades faster, for small sounds |
| `ATTENUATION_LOGARITHMIC` | Fades with the logarithm of the distance |

## Menu Sounds (Godot 4.8+)

Sounds are part of the theme now, so buttons and sliders need no player nodes and no connected signals. Set them in the theme editor or in code:

```gdscript
func add_menu_sounds(menu_theme: Theme) -> void:
    menu_theme.set_sound("hover_sound", "BaseButton", preload("res://sounds/hover.wav"))
    menu_theme.set_sound("pressed_sound", "BaseButton", preload("res://sounds/click.wav"))
```

They play on the bus in **Project Settings > Audio > Buses > GUI Theme Bus** (`audio/buses/gui_theme_bus`), which is Master by default. Give them a bus of their own, so that players can turn them down. See `godot-ui` for all sound names.

## Sound Effect Randomization

Avoid the "machine gun" effect by varying pitch, volume and clip. The built-in `AudioStreamRandomizer` does all three, in the editor or in code:

```gdscript
func make_footsteps(clips: Array[AudioStream]) -> AudioStreamRandomizer:
    var steps := AudioStreamRandomizer.new()
    for clip in clips:
        steps.add_stream(-1, clip)
    steps.random_pitch = 1.1
    steps.random_volume_offset_db = 2.0
    return steps
```

One player can also play several sounds at once: set its `max_polyphony`. Write your own pool when you need control over which sound is cut off:

```gdscript
class_name SFXPool extends Node

@export var sounds: Array[AudioStream] = []
var _players: Array[AudioStreamPlayer] = []
@export var pool_size: int = 8

func _ready() -> void:
    for i in range(pool_size):
        var player = AudioStreamPlayer.new()
        player.bus = "SFX"
        add_child(player)
        _players.append(player)

func play_random() -> void:
    if sounds.is_empty():
        return

    # Find first available player
    for player in _players:
        if not player.playing:
            player.stream = sounds[randi() % sounds.size()]
            # Randomize pitch slightly (0.9 to 1.1)
            player.pitch_scale = randf_range(0.9, 1.1)
            player.play()
            return

    # All busy — steal the first one
    _players[0].stream = sounds[randi() % sounds.size()]
    _players[0].pitch_scale = randf_range(0.9, 1.1)
    _players[0].play()
```

## Dynamic Music System

For layers and transitions that stay on the beat, use the built-in streams: `AudioStreamInteractive` (switch between clips), `AudioStreamSynchronized` (layers that play together) and `AudioStreamPlaylist`. All are available since 4.3.

For a plain crossfade between tracks:

```gdscript
class_name MusicManager extends Node

const FADE_DURATION := 1.5
const SILENT_DB := -60.0

var _current: AudioStreamPlayer
var _next: AudioStreamPlayer
var _tween: Tween

func _ready() -> void:
    _current = _make_player()
    _next = _make_player()

func _make_player() -> AudioStreamPlayer:
    var player := AudioStreamPlayer.new()
    player.bus = &"Music"
    add_child(player)
    return player

func play(track: AudioStream) -> void:
    if _current.stream == track and _current.playing:
        return
    if _tween:
        _tween.kill()  # A new track during a fade: continue from the current volumes

    var old := _current
    _current = _next
    _next = old
    _current.stream = track
    _current.volume_db = SILENT_DB
    _current.play()

    _tween = create_tween().set_parallel()
    _tween.tween_property(_current, "volume_db", 0.0, FADE_DURATION).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
    _tween.tween_property(old, "volume_db", SILENT_DB, FADE_DURATION).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
    _tween.chain().tween_callback(old.stop)

func stop() -> void:
    if _tween:
        _tween.kill()
    _tween = create_tween()
    _tween.tween_property(_current, "volume_db", SILENT_DB, FADE_DURATION)
    _tween.tween_callback(_current.stop)
```

Whether a track loops is set on the file: select it, open the **Import** dock, turn on **Loop** and reimport.

## Accessibility Patterns

### Subtitle Sync

```gdscript
# subtitle_cue.gd — a resource, so that cues can be edited in the inspector
class_name SubtitleCue extends Resource

@export var time: float = 0.0
@export_multiline var text: String = ""
```

```gdscript
# dialogue_audio.gd
class_name DialogueAudio extends AudioStreamPlayer

signal subtitle_shown(text: String)
signal subtitle_hidden()

@export var subtitles: Array[SubtitleCue] = []  # Sorted by time
var _next_cue: int = 0

func _ready() -> void:
    finished.connect(subtitle_hidden.emit)

# Not named play(): scripts cannot override engine methods that are not virtual
func start_dialogue() -> void:
    _next_cue = 0
    play()

func _process(_delta: float) -> void:
    if not playing:
        return
    while _next_cue < subtitles.size() and get_playback_position() >= subtitles[_next_cue].time:
        subtitle_shown.emit(subtitles[_next_cue].text)
        _next_cue += 1
```

### Audio Cues for Visually Impaired Players

```gdscript
# Emit directional audio cues for important events
func play_directional_cue(direction: Vector3, sound: AudioStream) -> void:
    var player = AudioStreamPlayer3D.new()
    player.stream = sound
    add_child(player)
    # Position relative to the ears. Only valid once the player is in the tree
    player.global_position = get_viewport().get_camera_3d().global_position + direction.normalized() * 2.0
    player.play()

    # Auto-cleanup after sound ends
    player.finished.connect(player.queue_free)
```

## Version Notes

- **4.7**: the default `area_mask` of the positional players changed from layer 1 to none. If areas with **Audio Bus Override** stop working after an upgrade, set the mask again.
- **4.7**: `AudioEffectSpectrumAnalyzer.tap_back_pos` was removed.
- **4.8**: GUI sounds in themes (above).
- **Formats**: WAV for short effects, Ogg Vorbis for music. MP3 also works.

## MCP Bridge Tools (Optional — Live Editor Integration)

When the MCP bridge is running (Phase 2), these tools can inspect and modify your project live:

- **`script_read`** / **`script_edit`** — Read and modify audio scripts
- **`project_settings_read`** — Check configured audio buses and settings

> **Note:** MCP tools require the Godot editor to be running with the MCP plugin enabled. Skills work independently without the bridge.

## References

- [Audio buses](https://docs.godotengine.org/en/stable/tutorials/audio/audio_buses.html)
- [Audio streams](https://docs.godotengine.org/en/stable/tutorials/audio/audio_streams.html)
- [Audio effects](https://docs.godotengine.org/en/stable/tutorials/audio/audio_effects.html)
- [Syncing the gameplay with music](https://docs.godotengine.org/en/stable/tutorials/audio/sync_with_audio.html)
