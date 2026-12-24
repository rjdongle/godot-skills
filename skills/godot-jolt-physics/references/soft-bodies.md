---
name: soft-bodies
description: Values, meshes, cloth and cost for SoftBody3D under Jolt.
---

# Soft Bodies

## Starting values

| Object | Mesh | `pressure_coefficient` | `linear_stiffness` | `simulation_precision` |
|--------|------|------|------|------|
| Cushion, soft ball | Closed, 200 to 400 points | 20 | 0.5 | 10 |
| Firm ball | Same | 100 | 0.95 | 10 |
| Sagging sack | Same | 1 to 5 | 0.05 to 0.5 | 10 |
| Cloth, flag, cape | Plane, points 3 to 4 cm apart | 0 | 0.9 | 10 |

Measured on a ball 0.6 m wide, 1 kg, precision 5, resting on the floor. The height shows how far it sags:

| Pressure | 0 | 5 | 20 | 100 |
|----------|---|---|----|-----|
| Height | 0.37 m | 0.52 m | 0.56 m | 0.66 m |

- **Pressure depends on volume.** The force is the coefficient divided by the volume, so a small object needs a much smaller value for the same firmness.
- **Stiffness is stretch only.** There is no bending stiffness in Godot. For cloth that must hold a shape, pin more points or use bones.
- **Precision also changes stiffness.** More iterations make the body firmer. Below 5 it may collapse.
- `shrinking_factor` pulls cloth tight between pins. 0.1 shortens every edge by 10%.

## Prepare the mesh

Only surface 0 is used. It needs an index array. Points at the same position are welded, so UV seams do not tear. Scale is lost, so bake it:

```gdscript
func bake_scale(source: Mesh, factor: Vector3) -> ArrayMesh:
    var tool := SurfaceTool.new()
    tool.append_from(source, 0, Transform3D(Basis.from_scale(factor)))
    tool.index()
    return tool.commit()
```

For imported models, turn off LOD generation on the mesh. LODs merge flat areas that later need to bend.

Do not simulate a detailed mesh directly. Use a few hundred evenly spaced points: long thin triangles leave gaps that colliders slip through.

## Cloth

```gdscript
func make_cloth(size: Vector2, spacing := 0.04) -> SoftBody3D:
    var plane := PlaneMesh.new()
    plane.size = size
    plane.subdivide_width = int(size.x / spacing) - 1
    plane.subdivide_depth = int(size.y / spacing) - 1
    var material := StandardMaterial3D.new()
    material.cull_mode = BaseMaterial3D.CULL_DISABLED # Seen from both sides.
    plane.material = material
    var cloth := SoftBody3D.new()
    cloth.mesh = plane
    cloth.linear_stiffness = 0.9
    cloth.simulation_precision = 10
    cloth.total_mass = 0.3
    return cloth
```

Pin the first row to hang it. Turn the cloth with `rotation_degrees.x = -90` so that this edge is on top. A plane has `subdivide_width + 2` points per row, and row 0 is its -Z edge. Count them first, because `add_child()` replaces the plane with an `ArrayMesh`:

```gdscript
func hang(cloth: SoftBody3D) -> void:
    var columns: int = (cloth.mesh as PlaneMesh).subdivide_width + 2
    add_child(cloth)
    for i in columns: # At once, while no point is moving yet.
        cloth.set_point_pinned(i, true)
```

## Push it

Use `apply_central_force()` every physics tick, or `apply_central_impulse()` once. The versions with a point index act on one point only and tear at it, so spread them over several.

Wind comes from an `Area3D` with `wind_source_path` and `wind_force_magnitude`.

## Smooth motion

Physics interpolation does not apply to soft bodies. At high frame rates they show steps. Raise the physics ticks per second.

## Cost

Per tick, headless, 4 CPU cores, precision 10. Yours will differ:

| | 1 body | 10 bodies |
|---|---|---|
| 24 × 12 sphere (350 vertices) | 0.5 ms | 0.8 ms |
| 48 × 24 sphere (1274 vertices) | 0.9 ms | 2.2 ms |

Raising precision from 10 to 40 on ten small bodies went from 0.8 to 2.3 ms. Set `process_mode = PROCESS_MODE_DISABLED` on bodies far away: they leave the simulation.
