# Photoreal WebGL2 Engine — Architecture & Quality Gates Reference

## 1. Repository Layout (`~/Source/photoreal-webgl-engine`)

- `src/math.js`: Zero-GC `Float32Array` `mat4*`, quaternion math (`quatFromEuler`, `quatMul`, `quatAxisAngle`, `quatFromDirY`, `rotateVecByQuat`), deterministic `mulberry32` PRNG.
- `src/shaders.js`:
  - `SHADOW_VS` / `SHADOW_FS`: `1024x1024` directional sun depth pass.
  - `SKY_FS`: Rayleigh/Mie daylight sky + sunlit cumulus deck.
  - `CITY_VS` / `CITY_FS`: Instanced PBR facades, `rim2D` 2D in-plane fracture chipping, polyhedral concrete/rebar/glass shard shading, active collapse surface dust coating (`uDustZones[4]`), and urban aerial perspective.
  - `BOKEH_FS`: 28-tap golden-angle `f/2.0` optical bokeh cache.
  - `VFX_VS` / `VFX_FS`: Half-resolution depth-softened billboards (`kind=0` soot/smoke, `kind=1` incandescent blackbody fireball, `kind=2` foreshortened Wilson shockwave condensation ring, `kind=3` velocity-aligned continuous contrail ribbon, `kind=4` 3-octave pulverized concrete dust shroud).
  - `COMPOSITE_FS`: ACES Fitted tone mapping + half-res VFX upsample.
- `src/renderer.js`: `PhotorealWebGLRenderer` — owns VAOs (`cityVao` unit cube + `shardVao` 20-facet asymmetric fracture polyhedron + `vfxVao`), procedural `128x128` ridged cauliflower normal/density `puffTex`, FBOs, zero-copy Worker bridge, and `onRenderForeground(gl, cam)`.
- `src/destruction-sim.js`: `DestructionSim` — configurable world/building builder, 3D ray-cell collision, bottom-up `S <= 1` cantilever pruning & peeling `fallingClusters`, rotational-inertia toppling & slab-damped pancake crushing, secondary shard pulverization, landed-only 3D rubble mounds, and gravity-settling concrete dust surge.
- `src/sim-worker-entry.js`: `createSimWorkerHost(createSim)` — zero-copy recycled `Transferable` `ArrayBuffer` worker entry.
- `tools/measure_frame.py`: FFmpeg RGB24 pipe luminance histogram / shadow-highlight color delta & temporal flicker analyzer.
- `tests/self_check.mjs`: Node assertion suite for structural overhang invariants and snapshot packing.

## 2. Buffer Layouts & Material Kinds

### Solid & Shard Instance Buffer (`INST_STRIDE = 14` floats = 56 bytes)
| Offset | Attribute | Meaning |
| :--- | :--- | :--- |
| `0..2` | `aInstPos` (`vec3`) | World center `(x, y, z)` in meters |
| `3..6` | `aInstQuat` (`vec4`) | Orientation quaternion `(qx, qy, qz, qw)` |
| `7..9` | `aInstScale` (`vec3`) | Dimensions `(sx, sy, sz)` in meters |
| `10..13` | `aInstMeta` (`vec4`) | `(kind, seed, damage, ao)` |

- `kind = 0`: Exterior architectural facade module ( concrete / curtain-glass / brick selected via `seed` + interior room parallax + `rim2D` fracture chipping when `damage > 0.42`)
- `kind = 1`: Exposed dark concrete core / `0.30m` horizontal floor-plate cross-section / fractured concrete boulder & rubble mound
- `kind = 2`: Bent rusted rebar / weathered tubular steel / rooftop HVAC
- `kind = 3`: Foreground weathered concrete deck & coping
- `kind = 5`: Ordnance / warhead body + emissive thruster plume (`seed` selects archetype band/plume color)
- `kind = 6`: Shattered architectural window glass splinter (bright sky/sun specular glint while airborne, dusty once settled at street level)

### Half-Res VFX Instance Buffer (`VFX_STRIDE = 8` floats = 32 bytes)
| Offset | Attribute | Meaning |
| :--- | :--- | :--- |
| `0..3` | `aPPosSize` (`vec4`) | `(x, y, z, worldSize)` |
| `4..7` | `aPMeta` (`vec4`) | `(kind, alpha, rotationRad, heatOrMaterialTint)` |

- `kind = 0`: Buoyant dark charcoal soot (`heat ~ 0.08`) to medium smoke (`heat ~ 0.55`)
- `kind = 1`: Incandescent blackbody fireball core (`heat: 1.0 -> 0.08`)
- `kind = 2`: Perspective-tilted Wilson shockwave vapor ring
- `kind = 3`: `2.8x` elongated continuous missile exhaust contrail ribbon (`rotationRad = atan2(vy, vx)`)
- `kind = 4`: 3-octave gravity-settling pulverized concrete/masonry demolition dust (`heat ~ 0.40` cool gypsum/glass tower, `0.56` Portland concrete, `0.80` warm brick/terracotta mortar)

## 3. Command Cheatsheet

```bash
# 1. Structural & snapshot self-check (~0.1s)
node ~/Source/photoreal-webgl-engine/tests/self_check.mjs

# 2. Compare rendered frame vs Golden Reference (RULE 3)
python3 ~/Source/photoreal-webgl-engine/tools/measure_frame.py candidate.png golden_ref.jpg

# 3. Verify static-region temporal stability across sequential frames (RULE 6: MAE <= 0.008)
python3 ~/Source/photoreal-webgl-engine/tools/measure_frame.py --flicker f0.png f1.png f2.png f3.png
```
