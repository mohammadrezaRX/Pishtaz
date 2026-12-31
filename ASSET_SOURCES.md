# Pishtaz asset sources

The Godot prototype reuses selected environment textures and models under permissive CC0 licensing. It does not import the former WorldEngine C++ renderer.

## City environment

- Modular Urban Apartments Facade (Poly Haven): reusable wall, window, door, base and cornice pieces for residential buildings and shopfronts.
- Modular Factory Facade (Poly Haven): larger industrial shell and loading-bay pieces.
- Pachira Aquatica 01 (Poly Haven): the single runtime tree species in this first town layout. Instances share imported mesh resources and are grouped into MultiMesh batches with deterministic scale and rotation variation. The larger Jacaranda tree is not instantiated.
- Shrub 03 and Weed Plant 02 (Poly Haven): low vegetation and ground cover, also placed through shared MultiMesh batches.
- Ground 109, Ground 106, Grass 003 and Rock 058 (ambientCG): layered ground PBR textures used by the terrain shader.
- Rock Moss Set 01 and Boulder 01 (Poly Haven): small perimeter rock props with convex collision proxies.

All listed environment assets are CC0 1.0 Universal. Detailed source pages and the full import list are in `ASSET_SOURCES_WORLD.md`; the existing texture license list remains in `Assets/Imported/LICENSES.txt`.

## Rendering strategy

Building modules of the same type are merged into shared MultiMesh batches across the town. Roof slabs are another shared batch with per-instance colors. The buildings are exterior-only shells: windows are made opaque and reflective, roofs are closed, and four collision walls plus a roof collision prevent entering the unmodelled interiors. Desktop Forward+ uses screen-space reflections; mobile keeps the cheaper sky-based reflection path.

Vegetation models are instanced by source mesh, not duplicated scene trees. Tree shadows are disabled for mobile-friendly rendering, and only compact trunk collision capsules are retained. The central town sits on a broad level footprint; surrounding noise and macro-hills provide a distant skyline.

The heavy Jacaranda and unused Quiver tree files have been removed from this branch; the selected Pachira model is the only imported runtime tree. The older Git history still retains prior LFS objects; removing those historical objects would require a separate history rewrite and LFS cleanup. These are first-pass layout and asset choices. Actual renderer performance, visual seams, collision, and Android package size still require a separate build and device validation.
