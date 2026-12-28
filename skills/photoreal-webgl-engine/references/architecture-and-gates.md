# Photoreal WebGL2 Engine — Architecture & Quality Gates Reference (v0.2)

## 1. Repository Layout (`~/Source/photoreal-webgl-engine`)

- `src/math.js`: Zero-GC `Float32Array` `mat4*`, quaternion math (`quatFromEuler`, `quatMul`, `quatAxisAngle`, `quatFromDirY`, `rotateVecByQuat`), deterministic `mulberry32` PRNG.
- `src/shaders.js`:
  - `SHADOW_VS` / `SHADOW_FS`: `1024x1024` raking directional sun depth pass.
  - `SKY_FS`: Rayleigh/Mie daylight sky + sunlit cumulus deck.
  - `CITY_VS` / `CITY_FS`: `flat` metadata, `uvec2 aCell` hidden-face culling & 8-corner smooth fracture field, integer window bays with `0.10–0.42m` recessed parallax + sun-cast frame shadows + procedural neighbor reflections, 5-plane procedural shard carving (`uShard`), collapse dust coating, and low-altitude ground haze.
  - `BOKEH_FS`: 28-tap golden-angle `f/2.0` optical bokeh cache.
  - `VFX_VS` / `VFX_FS`: Half-resolution depth-softened billboards (`kind=0` self-shadowed soot/smoke, `kind=1` Wien `900–3050 K` blackbody fireball cooling to soot, `kind=2` Wilson shockwave condensation ring, `kind=3` lumpy world-space rocket contrail, `kind=4` self-shadowed 3-octave pulverized concrete dust shroud, `kind=5` root-anchored radial blast ejecta spike).
  - `GLOW_FS`: Half-res HDR highlight extraction (`6` hardware mip levels) for B-spline bloom.
  - `COMPOSITE_FS`: ACES Fitted tone mapping + HDR bloom + subtle radial chromatic aberration + static anti-banding dither.
- `src/renderer.js`: `PhotorealWebGLRenderer` — owns offscreen MSAA FBO (`msFbo`), `glowFbo` bloom mip chain, `cityVao`, `shardVao`, `vfxVao`, `puffTex`, camera `rollRad` support, zero-copy Worker bridge, `drainAudioEvents()` (`flash`, `shockwave`, `airburst`, `collapse`, `crush`), and `onRenderForeground(gl, cam)`.
- `src/destruction-sim.js`: `DestructionSim` — decoupled `fxRng` vs `rng`, dirty-cached `_cellBits` + `bit 29` solid `_detachedBits`, bottom-up `S <= 1` cantilever pruning, rotational-inertia toppling & pancake crushing, 45% torn-off windowed facade wall panels, power-law fracture shards, 128-bucket O(N) smoke self-shadowing, and `340 m/s` delayed blast shockwave spring-damper camera kick + iris adaptation.
- `src/sim-worker-entry.js`: `createSimWorkerHost(createSim)` — zero-copy recycled `Transferable` `ArrayBuffer` worker entry.
- `tools/measure_frame.py`: FFmpeg RGB24 pipe luminance histogram / shadow-highlight color delta & temporal flicker analyzer.
- `tests/self_check.mjs`: Node assertion suite for structural overhang invariants and snapshot packing.

## 2. Buffer Layouts & Material Kinds

### Solid & Shard Instance Buffer (`INST_STRIDE = 16` words = 64 bytes)
| Offset | Attribute | Meaning |
| :--- | :--- | :--- |
| `0..2` | `aInstPos` (`vec3`) | World center `(x, y, z)` in meters |
| `3..6` | `aInstQuat` (`vec4`) | Orientation quaternion `(qx, qy, qz, qw)` |
| `7..9` | `aInstScale` (`vec3`) | Dimensions `(sx, sy, sz)` in meters |
| `10..13` | `aInstMeta` (`vec4`) | `(kind, seed, damage, ao)` |
| `14..15` | `aCell` (`uvec2`, `Uint32` view) | `x`: `bits 0..5` exterior facade mask, `bits 6..11` hidden neighbor face mask, `bits 12..19` floor, `bits 20..24` ix, `bits 25..28` iz, `bit 29` cell of a falling piece (its break faces show hollow storeys, and corners with nibble 15 are pulled out of line). `y`: 8×4-bit corner fracture field. For `kind = 1` slabs both words instead hold up to four blast holes, 16 bits each (`holeBits`). |

- `kind = 0`: Exterior architectural facade module or torn-off `0.34m` windowed facade wall panel (`d.panel = true`).
- `kind = 1`: Exposed dark concrete core / `0.30m` horizontal floor-plate cross-section / 5-plane carved concrete boulder & rubble mound.
- `kind = 2`: Bent rusted rebar / weathered tubular steel / rooftop HVAC.
- `kind = 3`: Foreground weathered concrete deck & coping.
- `kind = 5`: Ordnance / warhead body + emissive thruster plume.
- `kind = 6`: Shattered architectural window glass splinter.
- `kind = 7`: Dug-up ground, one grid displaced by `meta.groundMap` (`[height, soil cover]` per texel). Only for stages with `groundPatch: { originX, originZ, width, depth, cellSize }`; street hits call `digCrater(x, z, radius, depth)`. One extra draw call per world pass once `craterCount > 0`.

### Half-Res VFX Instance Buffer (`VFX_STRIDE = 8` floats = 32 bytes)
| Offset | Attribute | Meaning |
| :--- | :--- | :--- |
| `0..3` | `aPPosSize` (`vec4`) | `(x, y, z, worldSize)` |
| `4..7` | `aPMeta` (`vec4`) | `(encodedKindAndSunTransmittance, alpha, rotationRad, heatOrMaterialTint)` |

- `0.00..0.45`: Buoyant dark soot/smoke (`sunT = kind / 0.45`)
- `1.00`: Wien blackbody fireball (`900–3050 K`) cooling continuously into sunlit dark combustion soot
- `2.00`: Perspective-tilted Wilson shockwave vapor ring
- `3.00`: World-space lumpy rocket exhaust contrail ribbon
- `4.00..4.98`: 3-octave gravity-settling pulverized concrete/masonry dust (`sunT = (kind - 4.0) / 0.98`)
- `5.00`: Root-anchored radial blast ejecta dust spike

## 3. Command Cheatsheet

```bash
# 1. Structural & snapshot self-check (~0.1s)
node ~/Source/photoreal-webgl-engine/tests/self_check.mjs

# 2. Compare rendered frame vs Golden Reference (RULE 3)
python3 ~/Source/photoreal-webgl-engine/tools/measure_frame.py candidate.png golden_ref.jpg

# 3. Verify static-region temporal stability across sequential frames (RULE 6: MAE <= 0.008)
python3 ~/Source/photoreal-webgl-engine/tools/measure_frame.py --flicker f0.png f1.png f2.png f3.png
```
