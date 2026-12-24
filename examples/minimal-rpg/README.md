# Minimal RPG Example

A minimal top-down RPG demonstrating core Godot 4.x skills patterns.

## Skills Demonstrated

| Skill | Pattern | File |
|-------|---------|------|
| [project-setup](../../skills/godot-project-setup/SKILL.md) | Project structure, input maps, collision layers | `project.godot` |
| [gdscript-patterns](../../skills/godot-gdscript-patterns/SKILL.md) | Typed signals, class_name, @export, @onready, typed dictionaries | All scripts |
| [state-management](../../skills/godot-state-management/SKILL.md) | Enum-based state, pausing the tree | `scripts/game_controller.gd`, `scripts/npc.gd` |
| [physics](../../skills/godot-physics/SKILL.md) | CharacterBody2D movement, collision layers/masks, Area2D triggers | `scripts/player.gd`, `scripts/collectible.gd` |
| [input](../../skills/godot-input/SKILL.md) | One set of actions for keyboard, gamepad and VirtualJoystick | `project.godot`, `scenes/main.tscn` |
| [ui](../../skills/godot-ui/SKILL.md) | PanelContainer, VBoxContainer, signal-driven UI updates | `scripts/hud.gd` |

## How to Run

1. Open this folder in Godot 4.8
2. Press **F5** (Run) or click the play button
3. Use **WASD**, the arrow keys or a gamepad to move the blue square
4. Walk into the small squares to pick them up, and watch the counter in the top left
5. Press **E** next to the green merchant to talk, **P** to pause

## Project Structure

```
minimal-rpg/
├── project.godot           # Settings, input map, layer names
├── scenes/
│   └── main.tscn           # Player, merchant, items, walls, HUD
└── scripts/
    ├── game_controller.gd  # Pause state
    ├── player.gd           # Movement, collecting, interacting
    ├── collectible.gd      # Area2D pickup items
    ├── npc.gd              # Patrol and dialogue
    └── hud.gd              # Inventory, dialogue and pause display
```

## Key Patterns

### Signals Up, Calls Down (gdscript-patterns)

The item calls `collect()` on the player that touched it, the player emits `item_collected`, and the HUD listens. The player knows nothing about the HUD.

### Collision Layers (physics)

| Object | Layer | Mask |
|--------|-------|------|
| Player | 1 player | npc, wall |
| Merchant | 2 npc | wall |
| Items | 3 collectible | player |
| Walls | 4 wall | none |

### Pausing (state-management)

The root runs with `PROCESS_MODE_ALWAYS`, so that it still sees the pause key. Its children are set to `PROCESS_MODE_PAUSABLE`.

## Notes

- No external assets: all visuals are ColorRects
- `VirtualJoystick` (Godot 4.7+) appears on touchscreens. It presses the same actions, so no script knows about it
- Designed to be extended: add more items, NPCs, or scenes
