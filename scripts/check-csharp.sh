#!/bin/bash
# check-csharp.sh — Compile every C# sample against the Godot 4.8 packages from NuGet
# Usage: ./scripts/check-csharp.sh      Needs the .NET 10 SDK and a connection to nuget.org.
# A sample is a complete file, and all samples of the repository end up in one project,
# so two classes must not have the same name.
set -euo pipefail
cd "$(dirname "$0")/.."

GODOT_SDK="4.8.0"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK:?}"' EXIT

cat > "$WORK/Samples.csproj" <<EOF
<Project Sdk="Godot.NET.Sdk/$GODOT_SDK">
  <PropertyGroup>
    <TargetFramework>net10.0</TargetFramework>
    <EnableDynamicLoading>true</EnableDynamicLoading>
    <Nullable>enable</Nullable>
  </PropertyGroup>
</Project>
EOF

# Godot wants the file named after its class. The first line points back to the skill.
count=0
while IFS= read -r file; do
    awk -v out="$WORK/sample" -v name="$file" '
        /^```csharp/ { inside = 1; n++; path = out "_" n ".tmp"; print "// " name > path; next }
        /^```/ { inside = 0 }
        inside { print > path }' "$file"
    for tmp in "$WORK"/sample_*.tmp; do
        [ -f "$tmp" ] || continue
        class="$(sed -nE 's/.*partial class ([A-Za-z0-9_]+).*/\1/p' "$tmp" | head -1)"
        target="$WORK/${class:-NoClass}.cs"
        if [ -e "$target" ]; then echo "Two samples define $class: $file"; exit 1; fi
        mv "$tmp" "$target"
        count=$((count + 1))
    done
done < <(grep -rl '^```csharp' skills --include='*.md' | sort)

echo "$count C# samples, Godot.NET.Sdk/$GODOT_SDK, .NET $(dotnet --version)"
if dotnet build "$WORK/Samples.csproj" --nologo -warnaserror > "$WORK/build.log" 2>&1; then
    echo "C# CHECK PASSED"
else
    sed "s#$WORK/##g" "$WORK/build.log" | grep -E "(error|warning) " | sort -u
    echo "C# CHECK FAILED"
    exit 1
fi
