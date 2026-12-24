---
name: godot-performance
description: "Performance optimization for Godot 4.x: measuring with the profiler and Perfetto, draw calls, LOD, occlusion, instancing with MultiMesh, pooling, threads, memory, texture streaming (4.8), mobile settings and resolution scaling. Use when a Godot game is slow or stutters, or must run on low-end hardware."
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
    - performance
    - profiling
    - optimization
    - memory
    - mobile
  created: 2026-06-20
---

# Performance Optimization for Godot 4.x

Measure, find the one thing that costs the most, change it, measure again.

## Profiling Workflow

1. **Set a budget**: 16.6 ms per frame for 60 FPS, 11.1 ms for 90 FPS in VR
2. **Turn off V-Sync** while measuring, or everything looks like 16.6 ms
3. **CPU or GPU?** Lower the resolution. Faster means the GPU is the limit; no change means the CPU is
4. **CPU**: Debugger > Profiler for scripts. **GPU**: Debugger > Visual Profiler
5. Confirm on the weakest target device, in a release export. Numbers from the editor are only good for comparing

```gdscript
func measure(work: Callable) -> void:
    var start := Time.get_ticks_usec()
    work.call()
    print("Took %d us" % (Time.get_ticks_usec() - start))
```

### Monitors

```gdscript
func get_performance_stats() -> Dictionary:
    return {
        fps = Performance.get_monitor(Performance.TIME_FPS),
        process_ms = Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
        physics_ms = Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
        draw_calls = Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
        triangles = Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
        video_memory_mb = Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
        streamed_textures_mb = Performance.get_monitor(Performance.RENDER_STREAMING_TEXTURE_MEM_USED) / 1048576.0,  # 4.8+
        nodes = Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
        orphans = Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT),
    }
```

`MEMORY_STATIC` is always 0 in release exports.

### Perfetto on Android (4.7+)

Every stable release offers Android export templates with Perfetto tracing: `Godot_v4.8-stable_android_release.perfetto.apk`, or `..._android_source.perfetto.zip` for Gradle builds. Set one as custom template in the export preset, record with `adb shell perfetto`, and open the trace at https://ui.perfetto.dev. Godot has no command line option for it.

## Scripts

- **Type everything.** Typed GDScript runs faster because the engine skips lookups at runtime
- `set_process(false)` for nodes with nothing to do. A signal or a `Timer` beats checking every frame
- Spread work: update a tenth of the enemies per frame
- `match`, `Dictionary` and `StringName` are fast; building strings every frame is not
- Long calculations go to `WorkerThreadPool`. The scene tree must only be touched from the main thread

```gdscript
func generate_chunk(position_in_world: Vector2i) -> void:
    WorkerThreadPool.add_task(func() -> void:
        var mesh := build_mesh(position_in_world)  # No nodes in here
        add_chunk.call_deferred(mesh))
```

### Loading Without a Hitch

```gdscript
const PATH := "res://levels/level_2.tscn"

func _ready() -> void:
    ResourceLoader.load_threaded_request(PATH)

func _process(_delta: float) -> void:
    var progress := []
    match ResourceLoader.load_threaded_get_status(PATH, progress):
        ResourceLoader.THREAD_LOAD_IN_PROGRESS:
            $ProgressBar.value = progress[0] * 100.0
        ResourceLoader.THREAD_LOAD_LOADED:
            set_process(false)
            get_tree().change_scene_to_packed(ResourceLoader.load_threaded_get(PATH))
        _:
            set_process(false)
            push_error("Could not load " + PATH)
```

`load()` already caches: the second call is cheap for as long as something still uses the resource. No cache of your own is needed, only a variable that keeps it.

### Object Pool

For things that appear many times per second. Measure first: creating a small scene is often fast enough.

```gdscript
class_name ScenePool extends Node

@export var scene: PackedScene
@export var size: int = 32
var _free: Array[Node] = []

func _ready() -> void:
    for i in size:
        _put_away(_create())

func take() -> Node:
    var node: Node = _free.pop_back() if not _free.is_empty() else _create()
    node.process_mode = Node.PROCESS_MODE_INHERIT
    node.show()
    return node

func give_back(node: Node) -> void:
    _put_away.call_deferred(node)  # Safe inside physics callbacks

func _create() -> Node:
    var node := scene.instantiate()
    add_child(node)
    return node

func _put_away(node: Node) -> void:
    node.hide()
    node.process_mode = Node.PROCESS_MODE_DISABLED  # Also takes bodies out of the physics space
    _free.append(node)
```

### Physics Queries (4.8)

`intersect_ray()` builds a dictionary per call. `intersect_ray_into()` fills an object that you keep, which the release notes put at over ten times faster in some cases:

```gdscript
var _query := PhysicsRayQueryParameters3D.new()
var _hit := PhysicsIntersectRayResult3D.new()

func _physics_process(_delta: float) -> void:
    var space := get_world_3d().direct_space_state
    for enemy: Node3D in get_tree().get_nodes_in_group("enemies"):
        _query.from = enemy.global_position
        _query.to = global_position
        if space.intersect_ray_into(_query, _hit) and _hit.collider == self:
            enemy.see_player()
```

Read `_hit` only when the call returned `true`: a miss leaves the old values in it.

## 3D Rendering

### Fewer Things

- **Automatic mesh LOD** is made on import. Tune it with `lod_bias` per object
- **Visibility ranges** swap or hide whole objects by distance, without a script:

```gdscript
func set_up_lod(detailed: GeometryInstance3D, simple: GeometryInstance3D) -> void:
    detailed.visibility_range_end = 30.0
    detailed.visibility_range_end_margin = 2.0
    simple.visibility_range_begin = 30.0
    simple.visibility_range_end = 150.0
```

- **Occlusion culling** for indoor and city levels: turn on `rendering/occlusion_culling/use_occlusion_culling`, add an `OccluderInstance3D` and bake it

### MultiMesh

One draw call for thousands of copies:

```gdscript
func plant_trees(tree_mesh: Mesh, count: int) -> void:
    var multimesh := MultiMesh.new()
    multimesh.transform_format = MultiMesh.TRANSFORM_3D  # Before instance_count
    multimesh.mesh = tree_mesh
    multimesh.instance_count = count
    for i in count:
        var at := Vector3(randf_range(-100, 100), 0, randf_range(-100, 100))
        multimesh.set_instance_transform(i, Transform3D(Basis.IDENTITY, at))
    $MultiMeshInstance3D.multimesh = multimesh
```

It is culled as a whole, so make one per area of the map.

### Light

- Every light with shadows draws the scene again. Give shadows to few lights, and set `shadow_enabled = false` on the rest
- Bake static light with `LightmapGI`. Since 4.8 it can approximate highlights (`specular_intensity`)
- `AreaLight3D` (4.7+) is expensive. In Forward+, one of them in view costs GPU time on *all* objects
- Contact shadows (4.8, Forward+ only) let foliage and debris have shadows with **Cast Shadow** off

### Texture Streaming (4.8, experimental)

Keeps only the needed mipmaps in video memory. For large 3D scenes that run out of VRAM; everything else gains nothing.

1. Turn on `rendering/textures/streaming/enabled` and restart
2. Select large 3D textures, set **Import > Importer** to **Texture2D Streamed**, reimport
3. Tune with the **Textures** button in the 3D viewport

```gdscript
func set_texture_quality(low: bool) -> void:
    TextureStreaming.min_lod_override = 1 if low else 0  # 1 is half resolution
    TextureStreaming.memory_budget_mb_override = 256 if low else 1024
```

Forward+ and Mobile only. Never for 2D or UI textures: they send no feedback and stay blurry.

### Resolution

```gdscript
func set_render_scale(scale: float) -> void:
    get_viewport().scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2  # Forward+ only
    get_viewport().scaling_3d_scale = scale  # 0.67 is a good start. The UI stays sharp
```

`SCALING_3D_MODE_NEAREST` (4.7+) gives 3D a pixelated look.

### Stutter the First Time Something Appears

That is pipeline compilation. Godot prepares most pipelines while loading, if the mesh is in the scene at that time. Watch the **Pipeline Compilations** monitors: `DRAW` should stay at 0 during play.

## 2D Rendering

- Sprites with the same texture and material batch together: use atlases
- `TileMapLayer` draws in chunks, use it for large maps
- Transparent sprites on top of each other cost fill rate, above all on phones
- Pixel art: `display/window/stretch/mode = "viewport"`, `scale_mode = "integer"`, and **Default Texture Filter** on Nearest

## Mobile

- **Mobile** renderer, or **Compatibility** for old devices
- Turn on `rendering/textures/vram_compression/import_etc2_astc`. Since 4.8, `Image.compress()` takes a profile instead of an ASTC format, and ASTC 6x6 is available
- Few real-time shadows and a smaller shadow atlas. SSR, SSAO and volumetric fog do not exist in the Mobile renderer
- Test for 15 minutes: phones slow down when they get hot
- `OS.low_processor_usage_mode = true` in menu-only apps saves battery

## Checklist Before Release

- [ ] Profiled on the weakest target device, in a release export
- [ ] Largest cost of script, physics and GPU known and accepted
- [ ] No growing node or orphan count over 10 minutes
- [ ] Textures VRAM-compressed, sizes fit their use
- [ ] No pipeline compilations during play
- [ ] Levels load in the background

## Version Notes

- **4.8**: removing many children is far faster: 6 times at 1,000, over 200 times at 16,000 nodes according to the release notes
- **4.8**: `AnimationPlayer.clear_cache_on_stop = false` makes animations cheaper that start and stop often
- **4.8**: severe slowdown with 8,000 Hz mice on Windows fixed

## MCP Bridge Tools (Optional — Live Editor Integration)

When the MCP bridge is running, these tools can help find slow spots:

- **`scene_run`** / **`scene_stop`** — Run a scene to measure it
- **`debugger_output`** — Read numbers that your script prints
- **`project_settings_read`** — Check renderer, shadow and texture settings

> **Note:** MCP tools require the Godot editor to be running with the MCP plugin enabled. Skills work independently without the bridge.

## References

- [General optimization tips](https://docs.godotengine.org/en/stable/tutorials/performance/general_optimization.html)
- [Optimizing 3D performance](https://docs.godotengine.org/en/stable/tutorials/performance/optimizing_3d_performance.html)
- [Texture streaming](https://docs.godotengine.org/en/stable/tutorials/rendering/texture_streaming.html)
- [Reducing stutter from pipeline compilations](https://docs.godotengine.org/en/stable/tutorials/performance/pipeline_compilations.html)
- [Perfetto](https://docs.godotengine.org/en/stable/engine_details/development/profiling/perfetto.html)
