#!/bin/bash
# new-godot-project.sh — Scaffold a new Godot 4.8 project
# Usage: ./scripts/new-godot-project.sh <ProjectName> <OutputDirectory> [forward_plus|mobile|gl_compatibility]
# The settings are the ones that the Project Manager of Godot 4.8 gives a new project.

set -euo pipefail

if [ $# -lt 2 ]; then
    echo "Usage: $0 <ProjectName> <OutputDirectory> [forward_plus|mobile|gl_compatibility]"
    echo "Example: $0 MyGame /path/to/output"
    exit 1
fi

PROJECT_NAME="$1"
PROJECT_PATH="$2/$1"
RENDERER="${3:-forward_plus}"
case "$RENDERER" in
    forward_plus) FEATURE="Forward Plus" ;;
    mobile) FEATURE="Mobile" ;;
    gl_compatibility) FEATURE="GL Compatibility" ;;
    *) echo "Unknown renderer: $RENDERER"; exit 1 ;;
esac
case "$PROJECT_NAME" in
    *[\"\\/]*) echo "The name must not contain quotes or slashes."; exit 1 ;;
esac
if [ -e "$PROJECT_PATH/project.godot" ]; then
    echo "There is already a project in $PROJECT_PATH"
    exit 1
fi

echo "Creating Godot 4.8 project: $PROJECT_NAME"

# Git does not keep empty folders, so each gets a .gitkeep file.
for dir in scenes/entities scenes/levels scenes/ui \
    scripts/core scripts/entities scripts/levels scripts/ui \
    resources assets/audio assets/fonts assets/models assets/textures; do
    mkdir -p "$PROJECT_PATH/$dir"
    touch "$PROJECT_PATH/$dir/.gitkeep"
done

cat > "$PROJECT_PATH/.gitignore" <<'EOF'
# Godot. Commit *.import and *.uid files: they hold settings and IDs.
.godot/
/android/
*.translation

# C# build output
.mono/
bin/
obj/

# Exported games
/builds/

# System and editors
.DS_Store
Thumbs.db
.idea/
.vscode/
EOF

printf '* text=auto eol=lf\n' > "$PROJECT_PATH/.gitattributes"
printf 'root = true\n\n[*]\ncharset = utf-8\n' > "$PROJECT_PATH/.editorconfig"

cat > "$PROJECT_PATH/scenes/main.tscn" <<'EOF'
[gd_scene format=3]

[node name="Main" type="Node"]
EOF

cat > "$PROJECT_PATH/project.godot" <<EOF
; Engine configuration file.
; It's best edited using the editor UI and not directly,
; but it can also be edited manually if you know the format.

config_version=5

[application]

config/name="$PROJECT_NAME"
run/main_scene="res://scenes/main.tscn"
config/features=PackedStringArray("4.8", "$FEATURE")

[display]

window/size/viewport_width=1280
window/size/viewport_height=720
window/stretch/mode="canvas_items"
window/stretch/aspect="expand"

[gui]

common/auto_focus_strategy=1

[input_devices]

joypads/ignore_joypad_on_unfocused_application=true

[physics]

3d/physics_engine="Jolt Physics"
common/physics_interpolation=true

[rendering]

renderer/rendering_method="$RENDERER"
lights_and_shadows/multi_bounce_occlusion/enabled=true
EOF

if [ "$RENDERER" = "gl_compatibility" ]; then
    sed -i.bak 's#^renderer/rendering_method=.*#&\nrenderer/rendering_method.mobile="gl_compatibility"#' "$PROJECT_PATH/project.godot"
    rm "$PROJECT_PATH/project.godot.bak"
fi

echo "Project created in $PROJECT_PATH"
echo "Open it in the Godot 4.8 editor, or check it: godot --headless --path \"$PROJECT_PATH\" --import"
