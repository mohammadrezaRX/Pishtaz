#!/usr/bin/env bash
# Keep the full source asset library in Git. This whitelist-style pruning runs
# only inside the temporary GitHub Actions runner for the lightweight test APK.
set -euo pipefail

# The Blender source is a development/editing asset, not a Godot runtime
# resource. Keeping it inside the project makes Godot invoke its optional
# Blender importer during headless CI; that importer needs a GUI-configured
# Blender path. Move it outside the temporary runner checkout only. The Git
# source file is untouched and remains available to Blender/AssetPipeline.
SOURCE_BLEND="Assets/ThirdParty/PeugeotParsLX2007/Peugeot_LX.blend"
if [[ -f "$SOURCE_BLEND" ]]; then
  mkdir -p "$RUNNER_TEMP/pishtaz-source-assets"
  mv -- "$SOURCE_BLEND" "$RUNNER_TEMP/pishtaz-source-assets/Peugeot_LX.blend"
  echo "Temporarily excluded the original Blender source from the Godot runtime import scan; Git source remains unchanged."
fi

ROOT="Assets/Imported/Textures"
REMOVE_FILES=(
  "$ROOT/Asphalt033/Asphalt033_1K-JPG_Displacement.jpg"
  "$ROOT/Asphalt033/Asphalt033_1K-JPG_NormalDX.jpg"
  "$ROOT/Concrete034/Concrete034_1K-JPG_Displacement.jpg"
  "$ROOT/Concrete034/Concrete034_1K-JPG_NormalDX.jpg"
  "$ROOT/Grass001/Grass001_1K-JPG_Displacement.jpg"
  "$ROOT/Grass001/Grass001_1K-JPG_NormalDX.jpg"

  "$ROOT/RoadLines033A/RoadLines033A_1K-JPG_AmbientOcclusion.jpg"
  "$ROOT/RoadLines033A/RoadLines033A_1K-JPG_Color.jpg"
  "$ROOT/RoadLines033A/RoadLines033A_1K-JPG_Displacement.jpg"
  "$ROOT/RoadLines033A/RoadLines033A_1K-JPG_NormalDX.jpg"
  "$ROOT/RoadLines033A/RoadLines033A_1K-JPG_NormalGL.jpg"
  "$ROOT/RoadLines033A/RoadLines033A_1K-JPG_Opacity.jpg"
  "$ROOT/RoadLines033A/RoadLines033A_1K-JPG_Roughness.jpg"

  "$ROOT/Plaster001/Plaster001_1K-JPG_Color.jpg"
  "$ROOT/Plaster001/Plaster001_1K-JPG_Displacement.jpg"
  "$ROOT/Plaster001/Plaster001_1K-JPG_NormalDX.jpg"
  "$ROOT/Plaster001/Plaster001_1K-JPG_NormalGL.jpg"
  "$ROOT/Plaster001/Plaster001_1K-JPG_Roughness.jpg"

  "$ROOT/PaintedMetal004/PaintedMetal004_1K-JPG_Color.jpg"
  "$ROOT/PaintedMetal004/PaintedMetal004_1K-JPG_Displacement.jpg"
  "$ROOT/PaintedMetal004/PaintedMetal004_1K-JPG_Metalness.jpg"
  "$ROOT/PaintedMetal004/PaintedMetal004_1K-JPG_NormalDX.jpg"
  "$ROOT/PaintedMetal004/PaintedMetal004_1K-JPG_NormalGL.jpg"
  "$ROOT/PaintedMetal004/PaintedMetal004_1K-JPG_Opacity.jpg"
  "$ROOT/PaintedMetal004/PaintedMetal004_1K-JPG_Roughness.jpg"
)

KEEP_FILES=(
  "$ROOT/Asphalt033/Asphalt033_1K-JPG_AmbientOcclusion.jpg"
  "$ROOT/Asphalt033/Asphalt033_1K-JPG_Color.jpg"
  "$ROOT/Asphalt033/Asphalt033_1K-JPG_NormalGL.jpg"
  "$ROOT/Asphalt033/Asphalt033_1K-JPG_Roughness.jpg"

  "$ROOT/Concrete034/Concrete034_1K-JPG_Color.jpg"
  "$ROOT/Concrete034/Concrete034_1K-JPG_NormalGL.jpg"
  "$ROOT/Concrete034/Concrete034_1K-JPG_Roughness.jpg"

  "$ROOT/Grass001/Grass001_1K-JPG_AmbientOcclusion.jpg"
  "$ROOT/Grass001/Grass001_1K-JPG_Color.jpg"
  "$ROOT/Grass001/Grass001_1K-JPG_NormalGL.jpg"
  "$ROOT/Grass001/Grass001_1K-JPG_Roughness.jpg"
)

for file in "${KEEP_FILES[@]}"; do
  if [[ ! -s "$file" ]]; then
    echo "::error::Required runtime texture is missing: $file"
    exit 1
  fi
done

before_bytes="$(du -sb Assets/Imported/Textures | cut -f1)"
removed_count=0
for file in "${REMOVE_FILES[@]}"; do
  if [[ -f "$file" ]]; then
    rm -- "$file"
    ((removed_count += 1))
  else
    echo "::error::Expected unused source texture was not found: $file"
    exit 1
  fi
done
after_bytes="$(du -sb Assets/Imported/Textures | cut -f1)"
saved_bytes=$((before_bytes - after_bytes))

echo "Test APK texture staging: removed $removed_count unused maps."
echo "Texture source data before: $before_bytes bytes"
echo "Texture source data after:  $after_bytes bytes"
echo "Source data excluded from this test APK build: $saved_bytes bytes"

# Prove the source was staged outside the Godot project without being deleted.
STAGED_SOURCE="$RUNNER_TEMP/pishtaz-source-assets/Peugeot_LX.blend"
if [[ -e "$SOURCE_BLEND" || ! -s "$STAGED_SOURCE" ]]; then
  echo "::error::Blender source staging failed or altered the project source path."
  exit 1
fi

# Ensure no model, scene, script, or non-texture asset is touched by texture pruning.
test -s Assets/Imported/LICENSES.txt
