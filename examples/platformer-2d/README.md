# Platformer 2D Example

A minimal side-scrolling platformer demonstrating Godot 4.x skills patterns.

## Skills Demonstrated

| Skill | Pattern | File |
|-------|---------|------|
| [project-setup](../../skills/godot-project-setup/SKILL.md) | Project structure, input maps, collision layers | `project.godot` |
| [gdscript-patterns](../../skills/godot-gdscript-patterns/SKILL.md) | Typed signals, class_name, @export, constants | All scripts |
| [physics](../../skills/godot-physics/SKILL.md) | CharacterBody2D gravity and jumping, Area2D hurtboxes, physics interpolation | `scripts/player.gd`, `scripts/enemy.gd` |
| [input](../../skills/godot-input/SKILL.md) | Jump buffering, coyote time, VirtualJoystick (4.7+) | `scripts/player.gd`, `scenes/main.tscn` |
| [ui](../../skills/godot-ui/SKILL.md) | Signal-driven HUD, fading messages with a tween | `scripts/hud.gd` |

## How to Run

1. Open this folder in Godot 4.8
2. Press **F5** (Run) or click the play button
3. Use **A/D**, the arrow keys or a gamepad to move, **W**, **Space** or **up** to jump
4. Land on the red enemy to defeat it. Touching it from the side costs a life
5. Avoid the dark red hazard. After the game over, press **R**

## Project Structure

```
platformer-2d/
├── project.godot           # Settings, input map, layer names
├── scenes/
│   └── main.tscn           # Player with camera, platforms, enemy, hazard, HUD
└── scripts/
    ├── player.gd           # Gravity, jump buffering, coyote time, respawn
    ├── enemy.gd            # Patrol and stomp detection
    ├── hazard.gd           # Area2D that hurts
    └── hud.gd              # Score, lives, messages, restart
```

## Key Patterns

### Jump Buffering + Coyote Time (input)

Both are timers in seconds, so they do not depend on the physics rate:

```gdscript
_coyote = COYOTE_SECONDS if is_on_floor() else _coyote - delta
_jump_buffer = JUMP_BUFFER_SECONDS if Input.is_action_just_pressed("jump") else _jump_buffer - delta
if _jump_buffer > 0.0 and _coyote > 0.0:
    velocity.y = JUMP_VELOCITY
```

### Stomp Detection (physics)

Player and enemy do not collide. The enemy's `Hurtbox` area decides: a player who falls and is above defeats the enemy, any other touch hurts the player.

### Respawn With Interpolation (physics)

After a teleport, `reset_physics_interpolation()` keeps the player from being drawn halfway, and `Camera2D.reset_smoothing()` makes the camera jump along.

## Notes

- No external assets: all visuals are ColorRects
- The camera uses the built-in `position_smoothing_enabled`, no script
- `VirtualJoystick` (Godot 4.7+) appears on touchscreens and presses the same actions
