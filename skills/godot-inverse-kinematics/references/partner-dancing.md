---
name: partner-dancing
description: Closed dance hold and underarm turns for two characters with Godot IK.
---

# Partner Dancing

Read [character-contact.md](character-contact.md) first for the rules all contacts share. Copy `../assets/dance_hold_3d.gd`, `../assets/character_contact_3d.gd`, `../assets/ik_limb_3d.gd` and `../assets/body_surface_3d.gd`. Humanoid bone names, both models facing +Z.

```gdscript
var dance: DanceHold3D

func start_dance(leader: Skeleton3D, follower: Skeleton3D, follower_root: Node3D) -> void:
    dance = DanceHold3D.new()
    add_child(dance)
    dance.setup(leader, follower, follower_root) # Reads both meshes. Do it before the music.
    dance.begin(0.6)

func on_phrase_end() -> void:
    if dance.can_turn(): # False when the leader is too short to reach over. turn() then does nothing.
        await dance.turn()
```

What it sets up:

- **Three contacts.** Leader's left palm to follower's right palm, leader's right hand on the follower's shoulder blade, follower's left hand on the leader's upper arm.
- **One mover.** The follower's character node rides on the leader, facing them, at a distance measured from both bodies. Move only the leader: root motion, a path, or player input.
- **The turn.** The two holds on the body let go, the joined hands rise above the follower's head, the follower spins, and the hold closes again. The palms lie flat on each other while they pivot, so they stay together through the whole turn.

Tune `gap`, `sidestep`, `frame_width` and `turn_room` before `setup()`.

## The feet are animation

IK joins the upper bodies. Steps come from clips:

- Author the pair together, or mirror the leader's step so that the follower steps back on the right foot when the leader steps forward on the left.
- Start both clips on the same frame and set the same `speed_scale`. For music, seek both from `AudioStreamPlayer.get_playback_position()` once per bar, not every frame.
- Use in-place clips for the follower. Its root motion would fight the ride.
- Keep elbow and hand tracks rough. IK overrides the arms anyway.

## Other figures

- **Open hold (both hands):** `add_meet()` for left-to-right and right-to-left hands, with a frame halfway between the partners.
- **Promenade:** turn the ride: `part.place` can be changed at any time, and `DanceHold3D` shows how.
- **Dip:** `add_posture()` on both spines and tilt the follower's `place` around the feet. Hold the back with `add_skin_touch()`.
