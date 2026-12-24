---
name: godot-shaders-vfx
description: "Visual effects for Godot 4.x: the Godot shading language, canvas_item, spatial, particle and sky shaders, GPU particles, trails, decals, screen effects and compositor effects. Use when implementing custom rendering effects, particles, or visual polish in Godot."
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
    - shaders
    - vfx
    - particles
    - post-processing
    - gsl
  created: 2026-06-21
---

# Shaders and Visual Effects in Godot

Patterns for custom rendering, particles, trails and post-processing.

## Shader Types

| `shader_type` | Used by | For |
|------|-----------|----------|
| `canvas_item` | Sprite2D, Control, TileMapLayer | 2D effects, UI, full-screen effects |
| `spatial` | MeshInstance3D | 3D materials |
| `particles` | GPUParticles2D/3D | Custom particle movement |
| `sky` | Sky | Procedural skies |
| `fog` | FogVolume | Shaped volumetric fog |

Common Godot 3 leftovers: `hint_color` is now `source_color`, `hint_black` is `hint_default_black`, and `SCREEN_TEXTURE` and `DEPTH_TEXTURE` are uniforms with a hint.

## Canvas Item Shader (2D)

```glsl
shader_type canvas_item;

uniform float pixel_size : hint_range(1.0, 32.0) = 4.0;

void fragment() {
    // Snap to a grid, measured in pixels of the texture
    vec2 grid = TEXTURE_PIXEL_SIZE * pixel_size;
    COLOR = texture(TEXTURE, (floor(UV / grid) + 0.5) * grid) * COLOR;
}
```

```glsl
// Hit flash. Each sprite flashes on its own, although all share one material
shader_type canvas_item;

uniform vec4 flash_color : source_color = vec4(1.0);
instance uniform float flash_amount : hint_range(0.0, 1.0) = 0.0;

void fragment() {
    COLOR.rgb = mix(COLOR.rgb, flash_color.rgb, flash_amount);
}
```

### Applying Shaders in Code

```gdscript
func flash(sprite: Sprite2D) -> void:
    # An instance uniform belongs to the node, so other sprites with this material do not change
    sprite.set_instance_shader_parameter("flash_amount", 1.0)
    var tween := create_tween()
    tween.tween_method(func(value: float): sprite.set_instance_shader_parameter("flash_amount", value), 1.0, 0.0, 0.2)

func pixelate(sprite: Sprite2D) -> void:
    var material := ShaderMaterial.new()
    material.shader = preload("res://shaders/pixelate.gdshader")
    material.set_shader_parameter("pixel_size", 8.0)
    sprite.material = material
```

Instance uniforms work in 3D since 4.0 and in 2D since 4.4.

## Spatial Shader (3D)

```glsl
// Water: waves in the vertex stage, soft edges where it meets the ground
shader_type spatial;

uniform float wave_speed = 1.0;
uniform float wave_height : hint_range(0.0, 0.5) = 0.1;
uniform vec4 water_color : source_color = vec4(0.0, 0.5, 0.8, 0.7);
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;

float wave(vec2 p) {
    return (sin(p.x + TIME * wave_speed) + sin(p.y * 0.8 + TIME * wave_speed * 1.3) * 0.5) * wave_height;
}

void vertex() {
    vec2 p = VERTEX.xz;
    VERTEX.y += wave(p);
    // The normal comes from the slope of the waves
    float dx = wave(p + vec2(0.1, 0.0)) - wave(p - vec2(0.1, 0.0));
    float dz = wave(p + vec2(0.0, 0.1)) - wave(p - vec2(0.0, 0.1));
    NORMAL = normalize(vec3(-dx, 0.2, -dz));
}

void fragment() {
    // Distance to what is behind the water
    float depth = texture(depth_texture, SCREEN_UV).r;
    vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
    float thickness = VERTEX.z - behind.z / behind.w;

    float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
    ALBEDO = mix(water_color.rgb, vec3(1.0), fresnel * 0.5);
    ALPHA = water_color.a * clamp(thickness * 2.0, 0.0, 1.0);
    ROUGHNESS = 0.1;
}
```

This is for Forward+ and Mobile. In Compatibility, the depth line needs `depth * 2.0 - 1.0`.

Depth runs from 1 (near) to 0 (far) since 4.3.

## Full-Screen Effects

A `ColorRect` with **Full Rect** anchors in a `CanvasLayer`, **Mouse > Filter** on Ignore, and this material:

```glsl
// Vignette and chromatic aberration
shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear;
uniform float vignette : hint_range(0.0, 1.0) = 0.5;
uniform float aberration : hint_range(0.0, 0.01) = 0.003;

void fragment() {
    vec2 from_center = SCREEN_UV - 0.5;
    vec2 shift = from_center * aberration * 2.0;
    vec3 color;
    color.r = texture(screen_texture, SCREEN_UV + shift).r;
    color.g = texture(screen_texture, SCREEN_UV).g;
    color.b = texture(screen_texture, SCREEN_UV - shift).b;
    COLOR = vec4(color * (1.0 - dot(from_center, from_center) * 2.0 * vignette), 1.0);
}
```

For compute shaders in the 3D pipeline, use a `CompositorEffect` (Forward+ and Mobile). Since 4.8, one that reads depth after the transparent pass must set `access_resolved_depth = true`.

## Environment

```gdscript
func set_up_environment(world: WorldEnvironment) -> void:
    var env := world.environment

    env.tonemap_mode = Environment.TONE_MAPPER_AGX  # Also right for HDR screens, unlike ACES and Filmic

    env.glow_enabled = true
    env.glow_intensity = 0.8
    env.glow_bloom = 0.1           # Above 0, everything glows a little
    env.glow_hdr_threshold = 1.0   # Only what is brighter than this

    env.fog_enabled = true
    env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
    env.fog_light_color = Color(0.6, 0.7, 0.8)
    env.fog_density = 0.02

    env.ssao_enabled = true        # Forward+ and Compatibility
    env.ssao_radius = 1.0
```

Glow in 2D needs `rendering/viewport/hdr_2d` and a `WorldEnvironment` with background mode Canvas.

## Particles

```gdscript
func explode(at: Vector2) -> void:
    var particles := GPUParticles2D.new()
    particles.texture = preload("res://assets/particle.png")
    particles.amount = 50
    particles.lifetime = 1.5
    particles.one_shot = true
    particles.explosiveness = 1.0  # All at once

    var motion := ParticleProcessMaterial.new()
    motion.direction = Vector3.UP
    motion.spread = 180.0
    motion.initial_velocity_min = 50.0
    motion.initial_velocity_max = 150.0
    motion.gravity = Vector3(0, 200, 0)  # In 2D, down is positive
    var fade := GradientTexture1D.new()
    fade.gradient = Gradient.new()
    fade.gradient.set_color(0, Color.ORANGE)
    fade.gradient.set_color(1, Color(1, 1, 0, 0))
    motion.color_ramp = fade
    particles.process_material = motion

    add_child(particles)
    particles.global_position = at
    particles.finished.connect(particles.queue_free)  # Only for one_shot
    particles.emitting = true
```

- In 3D, particles also need a mesh in `draw_pass_1`. For colors, its material needs **Vertex Color > Use as Albedo**
- `CPUParticles2D/3D` for few particles or weak GPUs
- Particles vanish at the screen edge when `visibility_rect` (2D) or `visibility_aabb` (3D) is too small
- 4.8: `particle_flag_preserve_color` keeps the color given to `emit_particle()`, and `BaseMaterial3D.particles_anim_enabled` turns on flipbook animation

## Trails (4.8)

`Trail3D` draws a ribbon behind anything that moves: sword swings, tire tracks, projectiles. All renderers. Add it as a child of the moving node.

```gdscript
func add_sword_trail(blade_tip: Node3D) -> Trail3D:
    var trail := Trail3D.new()
    trail.limit_mode = Trail3D.LIMIT_MODE_LIFETIME
    trail.lifetime = 0.25
    trail.width = 0.4
    trail.mesh_alignment = Trail3D.MESH_ALIGNMENT_LOCAL  # Billboard for smoke and magic
    trail.emitting = false
    var fade := Gradient.new()
    fade.set_color(0, Color.WHITE)
    fade.set_color(1, Color(1, 1, 1, 0))
    trail.color_gradient = fade
    blade_tip.add_child(trail)
    return trail

func swing(trail: Trail3D) -> void:
    trail.emitting = true  # Starts a new trail
    await get_tree().create_timer(0.3).timeout
    trail.emitting = false  # The rest fades out
```

- A trail limited by length stays visible while the node stands still; one limited by lifetime fades
- `pin_uv = true` keeps a texture in place on the ground, for tracks
- Your own shader must multiply `ALBEDO` and `ALPHA` by `COLOR`, and colors above 1 need a brightness uniform
- For a trail behind every particle, use the trails of `GPUParticles3D`. In 2D, add points to a `Line2D`

## Grounding Objects (4.8)

**Contact shadows** add fine shadows where things touch, for directional lights in Forward+. Turn on `rendering/lights_and_shadows/contact_shadow/enabled`, then per light:

```gdscript
func set_up_sun(sun: DirectionalLight3D) -> void:
    sun.shadow_enabled = true
    sun.shadow_contact_shadows_allow = true  # Default. Turn off per light
    sun.shadow_contact_shadows_blur = 0.5
```

Decals now work in the Compatibility renderer too.

## Drawing Textures at Runtime (4.7+)

`DrawableTexture2D` for paint, footprints or fog of war:

```gdscript
var canvas := DrawableTexture2D.new()

func _ready() -> void:
    canvas.setup(512, 512, DrawableTexture2D.DRAWABLE_FORMAT_RGBA8, Color.TRANSPARENT)

func stamp(brush: Texture2D, at: Vector2i) -> void:
    canvas.blit_rect(Rect2i(at - Vector2i(16, 16), Vector2i(32, 32)), brush)
```

## Shader Performance

- Work in `vertex()` runs per vertex, in `fragment()` per pixel. Move what changes slowly, and pass it on with a `varying`
- Compute what is the same for all pixels in GDScript and pass it as a uniform
- Share one material between nodes and use instance uniforms for the differences
- `discard` and transparency turn off optimizations. Use them only where needed
- `hint_screen_texture` copies the whole screen. Avoid many separate nodes with it

## Version Notes

- **4.8**: constants convert from `bool` to `float`, `int` and `uint` by themselves. Write `float(condition)` when the shader must also run on older versions
- **4.8**: parts of a visual shader can become a reusable `VisualShaderGroup`: select nodes, right-click, **Make Node Group**
- **4.8**: `SCREEN_UV` in sky shaders was wrong in Compatibility and is fixed. Remove workarounds

## MCP Bridge Tools (Optional — Live Editor Integration)

When the MCP bridge is running, these tools can help build and preview effects:

- **`file_read`** / **`file_write`** — Read and modify `.gdshader` files
- **`scene_tree`** — Inspect particle node hierarchy and parameters

> **Note:** MCP tools require the Godot editor to be running with the MCP plugin enabled. Skills work independently without the bridge.

## References

- [Shading language](https://docs.godotengine.org/en/stable/tutorials/shaders/shader_reference/shading_language.html)
- [Screen-reading shaders](https://docs.godotengine.org/en/stable/tutorials/shaders/screen-reading_shaders.html)
- [Using Trail3D](https://docs.godotengine.org/en/stable/tutorials/3d/using_trail_3d.html)
- [Lights and shadows](https://docs.godotengine.org/en/stable/tutorials/3d/lights_and_shadows.html)
- [Custom post-processing](https://docs.godotengine.org/en/stable/tutorials/shaders/custom_postprocessing.html)
