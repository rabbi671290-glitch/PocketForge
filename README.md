# PocketForge

A native iPhone/iPad 3D creation studio — a small, honest, working take on the
"Blender on my phone" idea. Built with **SwiftUI + Metal**, 100% on-device, no
Python, no cloud, no account.

> **PocketForge is not Blender and does not try to be a 1:1 port.** Blender is
> ~30 years of work, millions of lines of C/C++/Python, and relies on desktop
> GPU APIs and a JIT-compiled Python runtime that iOS simply does not allow.
> PocketForge is a focused subset: the modelling → sculpt → shade → animate →
> export loop, built from scratch as a clean foundation you can extend.

---

## What works today

| Area | Included |
| --- | --- |
| **Viewport** | Metal renderer: GGX PBR shading, soft fill light + procedural sky ambient, ACES tonemapping, screen-space grid, warm gradient backdrop, 4× MSAA, selected-object rim highlight, optional wireframe overlay |
| **Objects / transforms** | Move / rotate / scale with numeric sliders; duplicate, delete, frame-selected, undo / redo (40-step snapshot history) |
| **Primitives** | Cube, UV sphere, cylinder, cone, torus, plane, icosphere — generated procedurally with correct outward winding and clean normals |
| **Sculpt mode** | 6 brushes (Draw, Grab, Inflate, Smooth, Flatten, Pinch) with radius/strength and adjustable falloff; one-finger strokes raycast onto the mesh |
| **Modifiers** | Non-destructive, stackable, editable, applyable: Mirror, Array, Subdivision (tri-split + relax), Smooth, Solidify (welded, watertight), Displace (procedural noise) |
| **Materials** | 12 presets (Clay, Porcelain, Gold, Copper, Chrome, Jade, Cobalt Glaze, Coral, Obsidian, Matte Black, Ember, Mint) + custom base color, metallic, roughness, emission |
| **Animation** | Keyframes on transform with linear interpolation, timeline scrubbing, playback, key diamonds, adjustable scene duration |
| **Import / Export** | Export **OBJ** (evaluated at current time), **USDZ** (via ModelIO), and **JSON project**; import `.obj` and PocketForge `.json` through the system file picker; share via iOS share sheet |
| **Outliner** | Rename scene, per-object visibility, selection, swipe-to-delete, stats, exposure control, file menu |
| **Camera** | Orbit, pan, pinch-zoom, frame selected, reset view |

### What is *not* included (yet)

- **No Cycles-class path tracer.** The viewport is a real-time rasterizer in
  the spirit of EEVEE/Workbench, not offline GI. There is no ray-traced
  bounce lighting, caustics, subsurface scattering, volumetrics, or denoiser.
- **No Python.** iOS has no `libpython` / JIT policy that would allow Blender's
  scripting API. Automation would have to be JavaScript/Shortcuts or a small
  in-app node/macro system.
- **No sculpt multires / dynamic topology / remesh / cloth / fluid / smoke /
  hair / particles / physics.**
- **No Grease Pencil, VSE, motion tracking, camera tracking, compositor,
  geometry nodes, UV unwrapping, texture painting, baking, or rigging.**
- **No edge/face modelling tools** (extrude, loop cut, knife, bevel). Geometry
  is edited through primitives, sculpt brushes, modifiers and import.
- **No Cycles devices.** CUDA / OptiX / HIP / oneAPI do not run on iOS; Apple
  GPUs are Metal only. A future offline renderer would be a Metal compute
  path tracer (see roadmap).
- **No on-device audio or video encoding** in this build; animation exports are
  static meshes at the sampled timestamp (USDZ/OBJ), not a rendered movie.
- **No App Store icon / asset catalog** yet — add `Assets.xcassets` with an
  `AppIcon` before archiving.

---

## Requirements

- **Xcode 16 or newer** (the project uses `objectVersion = 77` with
  `PBXFileSystemSynchronizedRootGroup`, so new `.swift` files added inside
  `PocketForge/` are picked up automatically).
- iOS 17.0+ device or simulator.
- macOS with Metal support for the simulator.

## Build & run

1. Open `PocketForge.xcodeproj` in Xcode 16+.
2. Select the **PocketForge** scheme and an iPhone/iPad simulator (or device).
3. For a physical device: open **Signing & Capabilities**, pick your Team, and
   change the bundle identifier from `com.pocketforge.app` to something unique.
4. Press **⌘R**.

### XcodeGen fallback

If your Xcode has trouble with the synchronized-group project file, rebuild
the project from the checked-in spec:

```bash
brew install xcodegen   # once
cd PocketForge
rm -rf PocketForge.xcodeproj
xcodegen generate
open PocketForge.xcodeproj
```

`project.yml` contains the same settings (iOS 17, Swift 5, generated Info.plist,
iPhone + iPad, portrait + landscape).

---

## Controls

| Gesture | Object mode | Sculpt mode |
| --- | --- | --- |
| One-finger drag | Orbit camera | Paint with active brush (settings stay fixed where the stroke starts) |
| Two-finger drag | Pan camera target | Pan camera |
| Pinch | Zoom | Zoom |
| Tap | Select object under finger | — |

**Sculpt workflow:** select an object, switch the top-bar picker from
`Object` to `Sculpt`, pick a brush in the bottom strip. **Grab** drags vertices
along the drag direction; the other brushes hit the surface under your finger.
Exit back to `Object` to add a modifier to the sculpted base mesh.

**Material workflow:** select object → **Inspect** → **Material** → tap a preset
or tune color / metallic / roughness / emission. Sliders write straight to the
scene and the viewport updates live.

**Modifier workflow:** **Inspect** → **Modifiers** → *Add Modifier*. Each card
can be tuned, removed, or baked into the mesh with *Apply All Modifiers*.

**Animation workflow:** scrub the timeline, move / rotate / scale the object,
then tap the ◆ button on the timeline (or *Insert Key* in the Animate tab).
Scrub elsewhere, change the transform again, insert another key. Press ▶ to
preview. Export/OBJ/USDZ samples the evaluated transform at the current time.

**Undo / redo** lives in the top bar. Slider drags push one undo step when the
drag begins.

---

## Project layout

```
PocketForge/
├── PocketForge.xcodeproj/        # Xcode project (objectVersion 77, shared scheme)
├── project.yml                   # XcodeGen fallback spec
├── README.md
└── PocketForge/
    ├── PocketForgeApp.swift      # @main entry point
    ├── Core/
    │   ├── Math.swift            # Float typealiases, SIMD helpers, matrices, Ray, rayTriangle
    │   ├── Mesh.swift            # Vertex (48-byte stride), Mesh, normals, bounds, raycast(bvh-free)
    │   ├── Primitives.swift      # PrimitiveKind + procedural builders
    │   ├── Modifiers.swift       # MeshModifier + MeshOps (mirror/array/subdiv/smooth/solidify/displace)
    │   ├── SceneModel.swift      # Surface, ObjectTransform, KeyframeTrack, SceneObject, SceneGraph, OrbitCamera
    │   ├── Sculpt.swift          # SculptBrush + SculptEngine
    │   ├── Export.swift          # FileIO: OBJ, USDZ (ModelIO), JSON project
    │   └── EditorState.swift     # Single ObservableObject: scene, selection, undo, playback, import/export
    ├── Render/
    │   ├── ShaderTypes.swift     # Swift uniform structs mirroring Metal layouts
    │   ├── Shaders.metal         # Vertex/fragment shaders: PBR, lines, background
    │   └── Renderer.swift        # MTKViewDelegate, pipelines, GPU mesh cache, draw loop
    └── UI/
        ├── ViewportView.swift    # MTKView wrapper + gesture coordinator
        ├── ContentView.swift     # Root layout, top/bottom bars, sheets, file importer
        ├── Components.swift      # Theme, panel style, sliders, cards, share sheet
        ├── TimelineView.swift    # Play/pause, scrubber, key diamonds
        ├── SculptBar.swift       # Brush strip + radius/strength
        ├── InspectorView.swift   # Transform / Material / Modifiers / Animate tabs
        └── OutlinerView.swift    # Scene stats, object list, file actions
```

### Architecture notes

- **Value-type scene.** `Mesh`, `SceneObject` and `SceneGraph` are `Codable`
  structs, so undo/redo is just a snapshot stack and JSON projects are
  essentially a serialized scene.
- **One state object.** `EditorState` is the only `ObservableObject` the UI and
  renderer share. The viewport redraws at 60 fps and reads `state.scene`
  directly on the main thread.
- **Renderer cache.** Each object's evaluated mesh is uploaded to Metal once
  and cached by `(id, revision, modifiers, vertexCount)`; edits invalidate
  only the affected object.
- **Modifier pipeline.** `SceneObject.evaluatedMesh()` folds the modifier stack
  over the base mesh every time it is needed (inspector, export, render cache
  rebuild). The renderer caches the result; sculpting always edits the base
  mesh.
- **Shaders.** `Shaders.metal` is compiled by Xcode's Metal compiler and loaded
  from the default library. `ShaderTypes.swift` layouts must stay in sync with
  the `struct` definitions in the `.metal` file (float3 fields are padded to
  16 bytes on both sides as `SIMD3<Float>` / `packed_float3` is avoided).

---

## Roadmap ideas

1. **Metal compute path tracer** — offline render to PNG at 1–4 spp with
   temporal accumulation; this is the realistic "Cycles-lite" for iPhone.
2. **Animation export** — render frames through the path tracer and encode
   with AVFoundation (`AVAssetWriter`).
3. **USDZ import** and richer USD export with materials.
4. **Edge/face modelling** — extrude, bevel, loop cut, with a half-edge mesh.
5. **Catmull–Clark subdivision** and quad-based remeshing instead of triangle
   splitting.
6. **Texture painting / UV unwrap / normal maps.**
7. **Procedural shading nodes** (small graph editor in SwiftUI).
8. **Rigging + keyframe curves** with easing and a graph editor.
9. **Simple physics** (rigid bodies) and particle/instancing system.
10. **Video sequencer-lite** — trim/concat clips, title cards, audio track.

---

## Legal note

"Blender" is a registered trademark of the Blender Foundation. PocketForge is
an independent project, is not affiliated with or endorsed by the Blender
Foundation, and does not reuse Blender's GPL source code. Do not ship builds
under the Blender name or logo.
