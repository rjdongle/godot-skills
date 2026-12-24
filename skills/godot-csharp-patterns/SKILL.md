---
name: godot-csharp-patterns
description: "C# patterns for Godot 4.x: .NET 10 setup for 4.8, exports, signals and events, async, generated bindings, performance and interop with GDScript and GDExtension. Use when writing or upgrading C# code in Godot."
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
    - csharp
    - dotnet
    - performance
  created: 2026-06-20
---

# C# Patterns for Godot 4.x

Best practices for Godot's C# support. It needs the .NET edition of the editor and the .NET SDK.

| Godot | .NET SDK | C# | IDE on Windows |
|-------|----------|----|----------------|
| 4.8 | **10** | 14 | Visual Studio 2026, Rider, VS Code |
| 4.4 to 4.7 | 8 | 12 | Visual Studio 2022, Rider, VS Code |

C# projects export to Windows, Linux and macOS, and to Android and iOS with experimental support. **Not to the web.**

The project file for 4.8:

```xml
<Project Sdk="Godot.NET.Sdk/4.8.0">
  <PropertyGroup>
    <TargetFramework>net10.0</TargetFramework>
    <EnableDynamicLoading>true</EnableDynamicLoading>
    <Nullable>enable</Nullable>
  </PropertyGroup>
</Project>
```

Build without the editor: `dotnet build`, or `godot --headless --path . --build-solutions --quit`.

## Rules Godot Depends On

- Every class that extends a Godot type is `partial`: source generators add the other half.
- The class name equals the file name, or Godot does not find the script.
- Structs such as `Position` are copied. `Position.X = 5` does not compile; write `Position = Position with { X = 5 }`.
- API names are `PascalCase`: `move_and_slide()` is `MoveAndSlide()`.

## Export Attributes

```csharp
using Godot;

public partial class Player : CharacterBody2D
{
    public enum MovementMode { Walk, Run, Sprint }

    [Export] public float Speed { get; set; } = 200f;

    [Export(PropertyHint.Range, "0,100,0.5")]
    public float JumpForce { get; set; } = 40f;

    [Export(PropertyHint.File, "*.png,*.svg")]
    public string IconPath { get; set; } = "";

    [Export] public PackedScene? BulletScene { get; set; }
    [Export] public MovementMode MoveMode { get; set; }

    [ExportGroup("Combat")]
    [Export] public int AttackDamage { get; set; } = 10;
    [Export] public float AttackCooldown { get; set; } = 0.5f;

    // Nodes can be exported directly. Assign them in the inspector
    [ExportGroup("Nodes")]
    [Export] public Sprite2D? Sprite { get; set; }
}
```

New exports appear in the inspector only after a build.

### Global Classes

```csharp
using Godot;

// Shows up in the Create Node and Create Resource dialogs. One class per file
[GlobalClass]
public partial class PlayerData : Resource
{
    [Export] public string DisplayName { get; set; } = "";
    [Export] public int Level { get; set; } = 1;
}
```

### Hiding Members from Godot (4.8)

Godot generates bindings for the members of your scripts. `[IgnoreMember]` leaves one out, for helpers that only C# uses:

```csharp
using Godot;

public partial class Scoreboard : Node
{
    [IgnoreMember] public int InternalCounter { get; set; }
}
```

## Signals

### Declaring and Emitting

```csharp
using Godot;

public partial class Enemy : CharacterBody2D
{
    [Signal] public delegate void HealthChangedEventHandler(int newHealth);
    [Signal] public delegate void DefeatedEventHandler();

    private int _health = 100;

    public void TakeDamage(int amount)
    {
        _health -= amount;
        EmitSignal(SignalName.HealthChanged, _health);

        if (_health <= 0)
        {
            EmitSignal(SignalName.Defeated);
            QueueFree();
        }
    }
}
```

### Subscribing

```csharp
using Godot;

public partial class HealthLabel : Label
{
    [Export] public Enemy? Target { get; set; }

    public override void _Ready()
    {
        if (Target != null)
            Target.HealthChanged += OnHealthChanged;
    }

    // Godot disconnects its own signals when the receiver is freed, but not custom C# signals
    // and not lambdas that capture variables. Without this: ObjectDisposedException
    public override void _ExitTree()
    {
        if (IsInstanceValid(Target))
            Target!.HealthChanged -= OnHealthChanged;
    }

    private void OnHealthChanged(int newHealth) => Text = $"{newHealth} HP";
}
```

### Awaiting

```csharp
using Godot;
using System.Threading.Tasks;

public partial class Door : Node2D
{
    public async Task Open()
    {
        Tween tween = CreateTween();
        tween.TweenProperty(this, "position:y", -100.0f, 0.5);
        await ToSignal(tween, Tween.SignalName.Finished);

        await ToSignal(GetTree().CreateTimer(1.0), SceneTreeTimer.SignalName.Timeout);
        if (!IsInstanceValid(this)) return; // The scene may have changed meanwhile
        GD.Print("Open");
    }
}
```

## Performance

Calls between C# and the engine cost more than calls inside C#. Garbage causes hitches. Hence:

```csharp
using Godot;

public partial class ScoreLabel : Label
{
    // Every string passed as StringName or NodePath allocates. Keep them
    private static readonly StringName Jump = "jump";

    private int _score = -1;

    // Update the text when the value changes, not every frame
    public void SetScore(int score)
    {
        if (score == _score) return;
        _score = score;
        Text = $"Score: {score}";
    }

    public override void _Process(double delta)
    {
        if (Input.IsActionJustPressed(Jump))
            GD.Print("Jump");
    }
}
```

- Read `Position` once into a local variable instead of several times
- Use `List<T>` and `Dictionary<K, V>` inside C#. `Godot.Collections` only where the engine or GDScript needs it
- No LINQ in `_Process()`
- Prefer structs for small, short-lived data. Godot has `Vector2I` already

### Raycasts Without Garbage (4.8)

`IntersectRay()` returns a new dictionary each time. `IntersectRayInto()` fills an object that you keep:

```csharp
using Godot;

public partial class GroundProbe : Node3D
{
    private readonly PhysicsRayQueryParameters3D _query = new();
    private readonly PhysicsIntersectRayResult3D _hit = new();

    public override void _PhysicsProcess(double delta)
    {
        _query.From = GlobalPosition;
        _query.To = GlobalPosition + Vector3.Down * 2f;
        if (GetWorld3D().DirectSpaceState.IntersectRayInto(_query, _hit))
            GD.Print(_hit.Position);
    }
}
```

### Object Pool

```csharp
using Godot;
using System.Collections.Generic;

public partial class BulletPool : Node
{
    [Export] public PackedScene BulletScene { get; set; } = null!;
    private readonly Stack<Node2D> _free = new();

    public Node2D Take()
    {
        if (!_free.TryPop(out Node2D? bullet))
        {
            bullet = BulletScene.Instantiate<Node2D>();
            AddChild(bullet);
        }
        bullet.Visible = true;
        bullet.ProcessMode = ProcessModeEnum.Inherit;
        return bullet;
    }

    // Do not free it: the pool gives it out again
    public void Return(Node2D bullet)
    {
        bullet.Visible = false;
        bullet.SetDeferred(Node.PropertyName.ProcessMode, (int)ProcessModeEnum.Disabled);
        _free.Push(bullet);
    }
}
```

## Working with GDScript

```csharp
using Godot;

public partial class Bridge : Node
{
    public override void _Ready()
    {
        // An autoload is a node under the root. Engine.GetSingleton() does not find it
        Node gameData = GetNode("/root/GameData");
        int highScore = gameData.Get("high_score").AsInt32();
        gameData.Call("add_score", 10);
        gameData.Connect("score_changed", Callable.From((int score) => GD.Print(score)));
        GD.Print(highScore);
    }
}
```

GDScript uses a C# class by its C# names: `$Enemy.TakeDamage(5)`, `$Enemy.HealthChanged.connect(...)`. No `.gdextension` file is involved: GDExtension is for C++, Rust and other native code.

## Upgrading to 4.8

1. Install the .NET 10 SDK, and Visual Studio 2026 if you use Visual Studio
2. Set `Godot.NET.Sdk/4.8.0` and `net10.0`
3. Rebuild everything, native and NuGet add-ons included: some 4.8 changes break compiled assemblies, such as `AnimationNodeBlendSpace2D.Triangles` (removed) and `DisplayServer.OrientationChanged` (now an enum)
4. In CI, install SDK 10

## MCP Bridge Tools (Optional — Live Editor Integration)

When the MCP bridge is running, these tools can help with C# work:

- **`script_read`** — Read C# script files for review
- **`script_edit`** — Update C# scripts directly
- **`scene_tree`** — Inspect scene hierarchy to verify node composition
- **`class_db_info`** — Query Godot class info for C# interop patterns

> **Note:** MCP tools require the Godot editor to be running with the MCP plugin enabled. Skills work independently without the bridge.

## References

- [C# basics](https://docs.godotengine.org/en/stable/tutorials/scripting/c_sharp/c_sharp_basics.html)
- [C# signals](https://docs.godotengine.org/en/stable/tutorials/scripting/c_sharp/c_sharp_signals.html)
- [C# exported properties](https://docs.godotengine.org/en/stable/tutorials/scripting/c_sharp/c_sharp_exports.html)
- [Differences to GDScript](https://docs.godotengine.org/en/stable/tutorials/scripting/c_sharp/c_sharp_differences.html)
