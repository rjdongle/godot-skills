---
name: godot-state-management
description: "State management patterns for Godot 4.x: enum-based state, finite state machines (FSM), hierarchical FSM, and behavior trees for AI. Use when implementing character states, game flow, menu systems, or AI decision-making in Godot."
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
    - state-machine
    - fsm
    - behavior-tree
    - ai
  created: 2026-06-21
---

# State Management in Godot

Patterns for managing game and entity states cleanly.

| Problem | Use |
|---------|-----|
| A few states, little code each | Enum and `match` |
| Many states with their own code and data | State machine with one node per state |
| States that share behavior ("on ground" contains idle and run) | Hierarchical state machine |
| Only animations differ | `AnimationTree`, see `godot-animation` |
| AI with priorities and fallbacks | Behavior tree |

## Enum-Based State

```gdscript
class_name PlatformPlayer extends CharacterBody2D

enum State { IDLE, RUN, AIR }

const SPEED := 200.0
const JUMP := -400.0

var state := State.IDLE

func _physics_process(delta: float) -> void:
    var direction := Input.get_axis("move_left", "move_right")
    velocity.x = direction * SPEED
    velocity += get_gravity() * delta

    match state:
        State.IDLE, State.RUN:
            if Input.is_action_just_pressed("jump"):
                velocity.y = JUMP
            state = State.RUN if direction else State.IDLE
            if not is_on_floor() or velocity.y < 0.0:
                state = State.AIR
        State.AIR:
            if is_on_floor():
                state = State.IDLE

    move_and_slide()
```

Several booleans such as `is_jumping` and `is_attacking` allow combinations that make no sense. One enum does not.

## Finite State Machine (Nodes)

Each state is a child node with its own script:

```
Enemy (CharacterBody2D)
└── StateMachine
    ├── Idle
    ├── Patrol
    └── Chase
```

```gdscript
# state.gd
@abstract class_name State extends Node  # @abstract: 4.5+

## Ask the machine for another state.
signal finished(next: StringName, data: Dictionary)

func enter(_data: Dictionary) -> void:
    pass

func exit() -> void:
    pass

func physics_update(_delta: float) -> void:
    pass

func handle_input(_event: InputEvent) -> void:
    pass
```

```gdscript
# state_machine.gd
class_name StateMachine extends Node

signal state_changed(from: StringName, to: StringName)

@export var initial_state: State
var current: State

func _ready() -> void:
    for child in get_children():
        if child is State:
            child.finished.connect(_on_state_finished.bind(child))
    await owner.ready  # States use nodes of the character
    current = initial_state
    current.enter({})

func change_to(next: StringName, data: Dictionary = {}) -> void:
    var state := get_node_or_null(NodePath(next)) as State
    if state == null:
        push_error("No state named %s" % next)
        return
    var previous := current
    previous.exit()
    current = state
    current.enter(data)
    state_changed.emit(previous.name, current.name)

func _physics_process(delta: float) -> void:
    if current:
        current.physics_update(delta)

func _unhandled_input(event: InputEvent) -> void:
    if current:
        current.handle_input(event)

func _on_state_finished(next: StringName, data: Dictionary, from: State) -> void:
    if from == current:  # Ignore states that are no longer active
        change_to(next, data)
```

```gdscript
# enemy_idle.gd
extends State

@export var duration: float = 2.0
var _time_left: float

func enter(_data: Dictionary) -> void:
    _time_left = duration

func physics_update(delta: float) -> void:
    _time_left -= delta
    if _time_left <= 0.0:
        finished.emit(&"Patrol", {})
```

Keep state in `enter()`, not in the declaration: the node lives on, and so does the value from last time.

## Hierarchical State Machine

A state that runs a machine of its own. What the parent decides holds for all its children:

```gdscript
# combat_state.gd, with a child node "Moves" (StateMachine) that contains Melee and Ranged
extends State

@export var body: CharacterBody2D
@export var target: Node2D
@export var melee_range: float = 60.0
@onready var moves: StateMachine = $Moves

func _ready() -> void:
    moves.process_mode = Node.PROCESS_MODE_DISABLED

func enter(_data: Dictionary) -> void:
    moves.process_mode = Node.PROCESS_MODE_INHERIT

func exit() -> void:
    moves.process_mode = Node.PROCESS_MODE_DISABLED

func physics_update(_delta: float) -> void:
    if not is_instance_valid(target):
        finished.emit(&"Patrol", {})
        return
    var close := body.global_position.distance_to(target.global_position) < melee_range
    var wanted := &"Melee" if close else &"Ranged"
    if moves.current and moves.current.name != wanted:
        moves.change_to(wanted)
```

## Going Back: a Stack of States

For menus and pausing, where "back" returns to whatever was before:

```gdscript
class_name ScreenStack extends CanvasLayer

var _screens: Array[Control] = []

func open(screen: Control) -> void:
    if not _screens.is_empty():
        _screens.back().hide()
    _screens.push_back(screen)
    screen.show()

func back() -> void:
    if _screens.size() <= 1:
        return
    _screens.pop_back().hide()
    _screens.back().show()
```

## Behavior Trees (AI)

Every node answers SUCCESS, FAILURE or RUNNING. A sequence stops at the first child that does not succeed, a selector at the first that does not fail.

```gdscript
# bt_node.gd
@abstract class_name BTNode extends Node

enum Status { SUCCESS, FAILURE, RUNNING }

@abstract func tick(blackboard: Dictionary, delta: float) -> Status
```

```gdscript
# bt_sequence.gd: "do all of this"
class_name BTSequence extends BTNode

func tick(blackboard: Dictionary, delta: float) -> Status:
    for child: BTNode in get_children():
        var status := child.tick(blackboard, delta)
        if status != Status.SUCCESS:
            return status
    return Status.SUCCESS
```

```gdscript
# bt_selector.gd: "do the first of these that works"
class_name BTSelector extends BTNode

func tick(blackboard: Dictionary, delta: float) -> Status:
    for child: BTNode in get_children():
        var status := child.tick(blackboard, delta)
        if status != Status.FAILURE:
            return status  # RUNNING counts too, or the next child would start as well
    return Status.FAILURE
```

```gdscript
# bt_can_see_target.gd: a condition
extends BTNode

func tick(blackboard: Dictionary, _delta: float) -> Status:
    return Status.SUCCESS if is_instance_valid(blackboard.get("target")) else Status.FAILURE
```

```gdscript
# bt_wait.gd: an action that takes time
extends BTNode

@export var seconds: float = 1.0
var _elapsed: float = 0.0

func tick(_blackboard: Dictionary, delta: float) -> Status:
    _elapsed += delta
    if _elapsed < seconds:
        return Status.RUNNING
    _elapsed = 0.0  # Ready for the next time
    return Status.SUCCESS
```

```gdscript
# behavior_tree.gd, with one child: the root of the tree
extends Node

@export var body: Node
var blackboard: Dictionary = {}

func _physics_process(delta: float) -> void:
    blackboard.body = body
    (get_child(0) as BTNode).tick(blackboard, delta)
```

For large trees with an editor and a debugger, look at the LimboAI add-on.

## Working with Animations

Let the state machine decide and the `AnimationTree` follow: call `playback.travel(name)` in `enter()`. Do not let both decide.

To leave a state when its animation ends, connect a signal instead of guessing the time. Since 4.8, nodes inside an `AnimationTree` report through observers:

```gdscript
# In the AnimationTree inspector: Parameters > Attack > Observer > New AnimationNodeObserverOneShot
func watch_attack(tree: AnimationTree) -> void:
    var observer := tree["parameters/Attack/observer"] as AnimationNodeObserverOneShot
    if observer:
        observer.finished.connect(finished.emit.bind(&"Idle", {}))
```

## MCP Bridge Tools (Optional — Live Editor Integration)

When the MCP bridge is running, these tools can help test state machines:

- **`scene_tree`** — Inspect scene hierarchy to audit state machine structure
- **`script_read`** / **`script_edit`** — Read and modify state machine scripts

> **Note:** MCP tools require the Godot editor to be running with the MCP plugin enabled. Skills work independently without the bridge.

## References

- [Using AnimationTree](https://docs.godotengine.org/en/stable/tutorials/animation/animation_tree.html)
- [Pausing games and process mode](https://docs.godotengine.org/en/stable/tutorials/scripting/pausing_games.html)
- [Abstract classes in GDScript](https://docs.godotengine.org/en/stable/tutorials/scripting/gdscript/gdscript_basics.html)
