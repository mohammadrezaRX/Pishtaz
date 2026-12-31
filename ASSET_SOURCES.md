# Pishtaz asset sources

The Godot prototype reuses selected environment textures and models under permissive CC0 licensing. It does not import the former WorldEngine C++ renderer.

## City environment

- Modular Urban Apartments Facade (Poly Haven): reusable wall, door, base and cornice pieces for 20 residential shells and two shopfronts. Residential windows alternate between paired single-frame and double-frame wall/glass modules.
- Modular Factory Facade (Poly Haven): the industrial shell and loading-bay pieces.
- Pachira Aquatica 01 (Poly Haven): the single tree source asset. Its four embedded plant variants are normalized into individual tree meshes; exactly one variant is placed at each of 26 tree locations with scale variation. This avoids instancing the full four-plant display group at every location.
- Shrub 03 and Weed Plant 02 (Poly Haven): 18 small shrub clusters and 45 scaled grass strips, placed through shared MultiMesh batches.
- Ground 109, Ground 106, Grass 003 and Rock 058 (ambientCG): layered ground PBR textures used by the terrain shader.
- Concrete 034 (ambientCG): albedo, normal and roughness maps for the shared roof batch.
- Rock Moss Set 01 and Boulder 01 (Poly Haven): four perimeter rock props with convex collision proxies.

All listed environment assets are CC0 1.0 Universal. Detailed source pages and the import list are in `ASSET_SOURCES_WORLD.md`; the existing texture license list remains in `Assets/Imported/LICENSES.txt`.

## Rendering strategy

The first layout contains 23 buildings: 20 residential homes, two shopfronts and one industrial building. Repeated facade modules share MultiMesh batches across the town; all roofs share one colorized, PBR-textured MultiMesh batch. Buildings are exterior-only shells: windows are opaque and reflective, doors are visual facade pieces, and four collision walls plus a roof collider prevent entry into the unmodelled interiors.

Two cross streets join the residential rows to the main avenue. Road surfaces, collision segments, curbs, concrete shoulders and longitudinal markings all stop at the junction openings, so there are no raised shoulder slabs or continuous lane markings crossing the intersections. Desktop Forward+ uses screen-space reflections for glazing, while mobile uses the environment reflection path.

Tree variants, shrubs and weeds are grouped by source mesh. Mobile tree shadows are disabled, and only compact trunk collision capsules are retained. The town sits on a broad level footprint with soft perimeter hills and distant rock props.

The heavy Jacaranda and unused Quiver tree files, along with unused chain-link, fire-escape and moss models, are not included in the active project tree. The older Git history still retains prior LFS objects; removing historical objects would require a separate history rewrite and LFS cleanup. This is a first-pass layout. Visual seams, gameplay collisions, renderer performance, and Android package size still require a build and device validation.
