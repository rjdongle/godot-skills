---
name: godot-i18n
description: "Localization patterns for Godot 4.x: TranslationServer, CSV and PO (gettext) translation formats, runtime language switching, RTL text support, font fallback chains, and pluralization. Use when implementing internationalization in Godot games."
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
    - i18n
    - localization
    - translation
    - rtl
  created: 2026-06-21
---

# Localization in Godot

Patterns for internationalizing Godot games.

## TranslationServer Basics

Godot translates from CSV or gettext `.po` files:

```gdscript
func _ready():
    # Controls translate their text by themselves, and again when the language changes
    $Label.text = "GREETING"
    # tr() is needed when the text is put together in code
    $ScoreLabel.text = tr("SCORE").format([1200])

# tr() calls TranslationServer.translate() internally
# Without a translation, the key itself is returned
# auto_translate_mode turns automatic translation off, for example for player names
```

### Creating Translation Files

A CSV file has one column per language. Save it as UTF-8 without a byte order mark:

```csv
keys,en,es
GREETING,"Hello, Player!","¡Hola, Jugador!"
START_GAME,Start Game,Comenzar Juego
SCORE,Score: {0},Puntuación: {0}
```

Godot imports it into one `.translation` file per language, for example `texts.es.translation`.

For larger projects and professional translators, use gettext. **Project Settings > Localization > Template Generation** collects the strings from scenes and scripts into a `.pot` template, and each translated `.po` file is used directly:

```
msgid "Hello, Player!"
msgstr "¡Hola, Jugador!"
```

### Registering Translations

Add the `.translation` or `.po` files in **Project Settings > Localization > Translations**. Files that are not listed there are not used. Images and sounds that differ per language go under **Remaps**.

The game starts in the language of the system, or in **Internationalization > Locale > Fallback** if that one is missing. Set **Locale > Test** to try another language.

## Runtime Language Switching

```gdscript
class_name LanguageManager extends Node

signal language_changed(locale: String)

var available_locales: Array[String] = ["en", "es", "fr", "ja"]
var current_locale: String = "en"

func set_language(locale: String) -> void:
    if not available_locales.has(locale):
        push_error("LanguageManager: Unsupported locale '%s'" % locale)
        return
    TranslationServer.set_locale(locale)
    current_locale = locale
    language_changed.emit(locale)

# Save/restore preference
func _ready() -> void:
    var saved = ConfigFile.new()
    if saved.load("user://settings.cfg") == OK:
        var locale = saved.get_value("general", "language", "en")
        set_language(locale)

func save_preference() -> void:
    var config = ConfigFile.new()
    config.load("user://settings.cfg")
    config.set_value("general", "language", current_locale)
    config.save("user://settings.cfg")
```

Text that code put together must be built again when the language changes. Every node is told:

```gdscript
var score := 0

func _notification(what: int) -> void:
    if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
        $ScoreLabel.text = tr("SCORE").format([score])
```

### First Start

The engine picks the language by itself. To choose among the languages that you offer, look at the whole list the player has set in their system (4.8+), not only at the first:

```gdscript
func pick_language(available: PackedStringArray) -> String:
    for locale in OS.get_preferred_locales():  # Before 4.8: [OS.get_locale()]
        var best := ""
        var best_score := 0  # 10 is an exact match, 0 another language
        for candidate in available:
            var score := TranslationServer.compare_locales(locale, candidate)
            if score > best_score:
                best = candidate
                best_score = score
        if best:
            return best
    return "en"
```

### Language Selector UI

```gdscript
# language_selector.gd — attached to an OptionButton
# LanguageManager is an autoload here. Then its script must not have a class_name of the same name
extends OptionButton

func _ready():
    auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
    for locale in LanguageManager.available_locales:
        add_item(TranslationServer.get_locale_name(locale))
    select(LanguageManager.available_locales.find(LanguageManager.current_locale))
    item_selected.connect(_on_item_selected)

func _on_item_selected(index: int):
    LanguageManager.set_language(LanguageManager.available_locales[index])
```

`get_locale_name()` gives English names. Write "Español" and "日本語" yourself, so that players recognize their own language.

## Pluralization

`tr_n()` picks the plural form that the language needs, including languages with three or more:

```gdscript
# tr_n(singular, plural, count)
func show_item_count(count: int):
    $Label.text = tr_n("You have %d item.", "You have %d items.", count) % count
```

The rules come from the `.po` file:

```
"Plural-Forms: nplurals=2; plural=(n != 1);\n"

msgid "You have %d item."
msgid_plural "You have %d items."
msgstr[0] "Tienes %d objeto."
msgstr[1] "Tienes %d objetos."
```

A `SpinBox` can do this by itself since 4.8:

```gdscript
$SpinBox.format = "%s day"
$SpinBox.plural_format = "%s days"
$SpinBox.format_auto_translate_mode = Node.AUTO_TRANSLATE_MODE_ALWAYS
```

## RTL Text Support

For Arabic, Hebrew, and other right-to-left languages, the text direction is found automatically, and containers and anchors are mirrored when the language is right-to-left. This needs nothing but controls that do not fight it.

```gdscript
# Only to override what is detected
$Label.text_direction = Control.TEXT_DIRECTION_RTL
$Label.horizontal_alignment = HORIZONTAL_ALIGNMENT_FILL

# Things that must never flip, such as a media player bar
$PlayerBar.layout_direction = Control.LAYOUT_DIRECTION_LTR

# Mixed content in a RichTextLabel with BBCode enabled
$RichTextLabel.text = "[p direction=rtl]مرحبا Godot[/p][p direction=ltr]Hello[/p]"
```

What you place yourself, you mirror yourself:

```gdscript
func place_arrow(arrow: TextureRect) -> void:
    arrow.flip_h = is_layout_rtl()
```

## Font Fallback Chains

Handle characters not available in the primary font. In the editor: select the font file, **Import > Fallbacks**, add the other fonts and reimport. Then every control that uses the font has them.

In code:

```gdscript
func use_font_with_fallback(label: Label, latin: Font, cjk: Font) -> void:
    var font := FontVariation.new()
    font.base_font = latin
    font.fallbacks = [cjk]
    label.add_theme_font_override("font", font)
```

`FontFile.allow_system_fallback` (on by default) also searches the fonts of the player's system. It is not available on the web, so ship the fonts you need there.

The name of the game itself can be translated too. Since 4.8, **Internationalization > Locale > Translation Add Project Title to Translation Template** puts it into the `.pot` file.

## Translation Best Practices

### Use Contexts

```gdscript
# The second argument tells apart words that look the same in English
tr("Attack", "verb on a button")
tr("Attack", "name of a stat")
# In .po files this is msgctxt
```

### Avoid String Concatenation for Translatable Text

```gdscript
# Bad — translators can't reorder
var bad = tr("You found ") + item_name + tr(" in the cave!")

# Good — translators control word order
var good = tr("You found {item} in {location}!").format({"item": item_name, "location": location_name})
```

`{name}` placeholders need `format()`. The `%` operator only understands `%s` and `%d`.

### Leave Room

German and Russian texts are often a third longer. Use containers and `autowrap_mode` instead of fixed sizes, and try **Project Settings > Internationalization > Pseudolocalization**: it makes every translated text longer and accented, so missing `tr()` calls and cut-off labels stand out.

Where the size is fixed, a `Label` or `RichTextLabel` can shrink its text since 4.8:

```gdscript
$Title.resize_font_to_fit = true
$Title.minimum_font_size = 14
$Title.maximum_font_size = 32
```

## MCP Bridge Tools (Optional — Live Editor Integration)

When the MCP bridge is running (Phase 2), these tools can inspect and modify your project live:

- **`project_settings_read`** — Check configured locales and translation file paths
- **`script_read`** / **`script_edit`** — Read and modify localization scripts

> **Note:** MCP tools require the Godot editor to be running with the MCP plugin enabled. Skills work independently without the bridge.

## References

- [Internationalizing games](https://docs.godotengine.org/en/stable/tutorials/i18n/internationalizing_games.html)
- [Localization using spreadsheets](https://docs.godotengine.org/en/stable/tutorials/i18n/localization_using_spreadsheets.html)
- [Localization using gettext](https://docs.godotengine.org/en/stable/tutorials/i18n/localization_using_gettext.html)
- [Using fonts](https://docs.godotengine.org/en/stable/tutorials/ui/gui_using_fonts.html)
