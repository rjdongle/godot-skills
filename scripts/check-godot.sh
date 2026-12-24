#!/bin/bash
# check-godot.sh — Compile every GDScript sample and run every example in a real Godot
# Usage: ./scripts/check-godot.sh [--update] [path/to/godot]
#   The path can also come from $GODOT. --update rewrites the list of known failures.
# Not covered: C# and shader samples, and whether a sample does what its text says.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="4.8"
KNOWN="scripts/godot-check/known-failures.txt"
NAMES="scripts/godot-check/project-names.txt"

UPDATE=0
if [ "${1:-}" = "--update" ]; then UPDATE=1; shift; fi
GODOT="${1:-${GODOT:-godot}}"
GODOT="$(command -v "$GODOT")" || { echo "Godot not found. Pass its path or set \$GODOT."; exit 2; }
GODOT="$(cd "$(dirname "$GODOT")" && pwd)/$(basename "$GODOT")"
FOUND="$("$GODOT" --headless --version 2>/dev/null | tail -1)"
case "$FOUND" in
    "$VERSION".*) ;;
    *) echo "This check needs Godot $VERSION, found: $FOUND"; exit 2 ;;
esac

ROOT="$PWD"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK:?}"' EXIT
: > "$WORK/failures"

echo "Godot $FOUND"
echo ""
echo "[1] GDScript samples and script files"
mkdir "$WORK/project"
printf 'config_version=5\n[application]\nconfig/name="check"\n[debug]\ngdscript/warnings/enable=false\n' > "$WORK/project/project.godot"
cp -r skills "$WORK/project/skills"
(cd "$WORK" && "$GODOT" --headless --dump-extension-api > /dev/null 2>&1)
"$GODOT" --headless --path "$WORK/project" --import > /dev/null 2>&1 || true
"$GODOT" --headless --path "$WORK/project" --script "$ROOT/scripts/godot-check/check_samples.gd" -- \
    "$ROOT/skills" "$WORK/extension_api.json" "$ROOT/$NAMES" > "$WORK/samples.log" 2>&1 || true
if ! grep -q '^CHECKED' "$WORK/samples.log"; then
    echo "The checker itself failed:"; tail -20 "$WORK/samples.log"; exit 2
fi
grep '^CHECKED' "$WORK/samples.log" | cut -f2
sed -n 's/^FAIL\t//p' "$WORK/samples.log" | sed 's/^/skills\//' >> "$WORK/failures"

echo ""
echo "[2] Example projects"
for dir in examples/*/; do
    name="$(basename "$dir")"
    [ -f "$dir/project.godot" ] || continue
    cp -r "$dir" "$WORK/$name"
    rm -f "${WORK:?}/${name:?}/.gdignore"
    # Global classes are registered by the import, so only the run after it counts.
    "$GODOT" --headless --path "$WORK/$name" --import > /dev/null 2>&1 || true
    code=0
    "$GODOT" --headless --path "$WORK/$name" --fixed-fps 60 --quit-after 120 > "$WORK/run.log" 2>&1 || code=$?
    sed -E 's/\x1b\[[0-9;]*m//g' "$WORK/run.log" | { grep -E '^(SCRIPT )?ERROR:' || true; } |
        sed -E "s#$WORK/##g; s#^(SCRIPT )?ERROR: ##" | sort -u | sed "s#^#examples/$name	#" > "$WORK/run.failures"
    if [ "$code" -ne 0 ] && [ ! -s "$WORK/run.failures" ]; then
        printf 'examples/%s\texits with code %s\n' "$name" "$code" > "$WORK/run.failures"
    fi
    if [ -s "$WORK/run.failures" ]; then echo "  ✗ $name"; else echo "  ✓ $name"; fi
    cat "$WORK/run.failures" >> "$WORK/failures"
done

export LC_ALL=C
sort -u "$WORK/failures" -o "$WORK/failures"
if [ "$UPDATE" -eq 1 ]; then
    {
        echo "# Problems that check-godot.sh already found and nobody has fixed yet."
        echo "# They do not fail the check. Everything new does. Fix one, then run check-godot.sh --update."
        cat "$WORK/failures"
    } > "$KNOWN"
    echo ""; echo "$(wc -l < "$WORK/failures") known failures written to $KNOWN"
    exit 0
fi
{ grep -v '^#' "$KNOWN" || true; } | sort -u > "$WORK/known"
comm -23 "$WORK/failures" "$WORK/known" > "$WORK/new"
comm -13 "$WORK/failures" "$WORK/known" > "$WORK/gone"

echo ""
echo "=========================================="
if [ -s "$WORK/gone" ]; then
    echo "Fixed, so remove them with --update:"; sed 's/^/  ✓ /' "$WORK/gone"
fi
if [ -s "$WORK/new" ]; then
    echo "New problems:"; sed 's/^/  ✗ /' "$WORK/new"
    echo "GODOT CHECK FAILED: $(wc -l < "$WORK/new") new, $(comm -12 "$WORK/failures" "$WORK/known" | wc -l) known"
    exit 1
fi
echo "GODOT CHECK PASSED: 0 new, $(wc -l < "$WORK/failures") known"
echo "=========================================="
