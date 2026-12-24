---
name: godot-dialog-systems
description: "Dialogue system patterns for Godot 4.x: resource-based dialogue trees, branching narratives, typewriter text effects, voice sync, and portrait management. Use when building NPC conversations, quest dialogue, or narrative systems in Godot."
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
    - dialogue
    - narrative
    - branching
    - typewriter
  created: 2026-06-21
---

# Dialogue Systems in Godot

Patterns for conversations and branching stories.

## Dialogue Data as Resources

Each class goes into its own file, because a file has one `class_name`:

```gdscript
# dialogue_choice.gd
class_name DialogueChoice extends Resource

@export var text: String = ""
@export var target_line_id: StringName
@export var requires_flag: StringName  # Empty: always offered
```

```gdscript
# dialogue_line.gd
class_name DialogueLine extends Resource

@export var id: StringName
@export var speaker: String = ""
@export_multiline var text: String = ""
@export var portrait: Texture2D
@export var voice: AudioStream
@export var next_line_id: StringName  # Empty: the conversation ends
@export var choices: Array[DialogueChoice] = []
```

```gdscript
# dialogue_script.gd: one conversation, saved as a .tres file
class_name DialogueScript extends Resource

@export var start_line_id: StringName
@export var lines: Array[DialogueLine] = []

func get_line(id: StringName) -> DialogueLine:
    for line in lines:
        if line.id == id:
            return line
    return null
```

For long stories, write in a text format instead and use an add-on such as Dialogue Manager or Dialogic. Check that it supports your Godot version.

## Dialogue Manager

It knows the rules, not the screen. Add it as an autoload named `Dialogue`, so the script has no `class_name`:

```gdscript
extends Node

signal line_started(line: DialogueLine)
signal choices_offered(choices: Array[DialogueChoice])
signal ended()

var flags: Dictionary[StringName, bool] = {}  # Belongs in the save file

var _script: DialogueScript
var _line: DialogueLine
var _choices: Array[DialogueChoice] = []

func is_playing() -> bool:
    return _script != null

func play(script: DialogueScript) -> void:
    _script = script
    _show(script.start_line_id)

## Called by the UI when the player presses "next".
func advance() -> void:
    if _line and _choices.is_empty():
        _show(_line.next_line_id)

## Called by the UI with an entry of the offered choices.
func choose(choice: DialogueChoice) -> void:
    if choice in _choices:
        _show(choice.target_line_id)

func stop() -> void:
    _script = null
    _line = null
    _choices = []
    ended.emit()

func _show(id: StringName) -> void:
    if id.is_empty():
        stop()
        return
    _line = _script.get_line(id)
    if _line == null:
        push_error("Dialogue line not found: %s" % id)
        stop()
        return
    # Only choices that the player may take. Without any, next_line_id continues
    _choices = _line.choices.filter(_is_available)
    line_started.emit(_line)
    if not _choices.is_empty():
        choices_offered.emit(_choices)

func _is_available(choice: DialogueChoice) -> bool:
    return choice.requires_flag.is_empty() or flags.get(choice.requires_flag, false)
```

## Typewriter Text Effect

Animate `visible_ratio`. Never cut the text itself: BBCode tags would break, and words would jump to the next line while they are being typed.

```gdscript
class_name DialogueText extends RichTextLabel

signal typing_finished()

@export var characters_per_second: float = 40.0
var _tween: Tween

func _ready() -> void:
    bbcode_enabled = true
    # Shape the whole text first, so that ligatures and right-to-left text type correctly
    visible_characters_behavior = TextServer.VC_CHARS_AFTER_SHAPING

func type(new_text: String) -> void:
    text = new_text
    visible_ratio = 0.0
    if _tween:
        _tween.kill()
    _tween = create_tween()
    _tween.tween_property(self, "visible_ratio", 1.0, get_total_character_count() / characters_per_second)
    _tween.tween_callback(typing_finished.emit)

func is_typing() -> bool:
    return visible_ratio < 1.0

func skip() -> void:
    if _tween:
        _tween.kill()
    visible_ratio = 1.0
    typing_finished.emit()
```

## Dialogue Box

One button does both: the first press completes the text, the second continues.

```gdscript
extends PanelContainer

@onready var speaker: Label = %Speaker
@onready var body: DialogueText = %Body
@onready var portrait: TextureRect = %Portrait
@onready var choice_list: VBoxContainer = %Choices
@onready var voice: AudioStreamPlayer = %Voice

func _ready() -> void:
    hide()
    Dialogue.line_started.connect(_on_line_started)
    Dialogue.choices_offered.connect(_on_choices_offered)
    Dialogue.ended.connect(hide)

func _on_line_started(line: DialogueLine) -> void:
    show()
    for button in choice_list.get_children():
        button.queue_free()
    speaker.text = line.speaker
    portrait.texture = line.portrait
    voice.stream = line.voice
    if line.voice:
        voice.play()
    body.type(tr(line.text))

func _on_choices_offered(choices: Array[DialogueChoice]) -> void:
    if body.is_typing():
        await body.typing_finished
    for choice in choices:
        var button := Button.new()
        button.text = choice.text
        button.pressed.connect(Dialogue.choose.bind(choice))
        choice_list.add_child(button)
    choice_list.get_child(-1).grab_focus()  # For keyboard and gamepad

func _unhandled_input(event: InputEvent) -> void:
    if not visible or not event.is_action_pressed("ui_accept"):
        return
    get_viewport().set_input_as_handled()
    if body.is_typing():
        body.skip()
    else:
        Dialogue.advance()
```

To stop the game during a conversation, set `get_tree().paused = true` and give the dialogue box `process_mode = PROCESS_MODE_WHEN_PAUSED`.

## Text Formatting

`RichTextLabel` has animated tags built in: `[wave]`, `[shake]`, `[tornado]`, `[pulse]`, `[rainbow]`, `[fade]`. Write your own by extending `RichTextEffect`.

```gdscript
func demo() -> void:
    body.text = "[b]Guard:[/b] [shake rate=20 level=6]Halt![/shake] Who is [color=gold]%s[/color]?" % player_name
```

Text that players or the network provide can contain tags too. Insert it with `add_text()`, or replace `[` with `[lb]`.

## 4.8 Features for Dialogue

- **`resize_font_to_fit`** on `Label` and `RichTextLabel`: long translations shrink to fit the box, between `minimum_font_size` and `maximum_font_size`. `visible_ratio` still works, because the size depends on the whole text.
- **`resource_access_flags`** on `RichTextLabel`: limits where BBCode may load images and fonts from. Restrict it for text that comes from players or mods.
- **Theme sounds**: choice buttons play `hover_sound` and `pressed_sound` from the theme, without code. See `godot-ui`.

## MCP Bridge Tools (Optional — Live Editor Integration)

When the MCP bridge is running, these tools can help build and try dialogues:

- **`script_read`** / **`script_edit`** — Read and modify dialogue scripts
- **`scene_tree`** — Inspect dialogue UI node hierarchy

> **Note:** MCP tools require the Godot editor to be running with the MCP plugin enabled. Skills work independently without the bridge.

## References

- [BBCode in RichTextLabel](https://docs.godotengine.org/en/stable/tutorials/ui/bbcode_in_richtextlabel.html)
- [RichTextLabel](https://docs.godotengine.org/en/stable/classes/class_richtextlabel.html)
- [Resources](https://docs.godotengine.org/en/stable/tutorials/scripting/resources.html)
