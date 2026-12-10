<p align="center">
  <img src="Resources/AppIcon.png" width="128" alt="ezy3D App Icon" />
</p>

<h1 align="center">ezy3D</h1>

<p align="center">
  <strong>Native macOS 3D CAD Studio Built for 3D Printing</strong><br />
  Swift · SwiftUI · Metal · Manifold v4 Watertight Boolean Kernel · Live MCP Server
</p>

<p align="center">
  <img src="https://img.shields.io/badge/version-2.1.1-blue" alt="Version 2.1.1" />
  <img src="https://img.shields.io/badge/platform-macOS%2014%2B%20(Apple%20Silicon)-black?logo=apple" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/Windows-Coming%20Soon-0078D6" alt="Windows Coming Soon" />
  <img src="https://img.shields.io/badge/engine-Metal%20%2B%20Manifold%20v4-orange" alt="Metal + Manifold v4" />
  <img src="https://img.shields.io/badge/MCP-Streamable%20HTTP%202025--03--26-purple" alt="MCP Server" />
</p>

---

<p align="center">
  <img src="docs/screenshots/workspace-starter.jpg" width="900" alt="ezy3D v1.8.2 Native macOS CAD Workspace" />
  <br />
  <em>ezy3D v1.8.2 — Native macOS Metal workspace with starter primitives, multi-bed presets, and live MCP server</em>
</p>

**ezy3D** is a fast, native macOS CAD studio designed from the ground up for makers and 3D printing. Instead of fighting complex industrial menus or broken meshes, every primitive, boolean, thread, gear, hinge, support, and brim in ezy3D runs on a vendored **Manifold v4** C++ geometry kernel — guaranteeing **100% watertight, slicer-ready `.STL` and `.3MF` exports** in a lightweight ~19 MB native app.

---

## Highlights

### Parametric & Direct 3D Modeling
- **Starter Primitives & Hold-`⌃` Live Resize**: Box, Rounded Box, Cylinder, Cone, Sphere, Tube, Torus, Polygon Prism, Wedge, and 3D Text — hold **`⌃ Control`** on any selected shape, hole, or bolt shaft to reveal and drag live 3D resize handles (uniform corner scale, directional edge resize, blind hole depth, or shaft stretch), plus `Space`-click face orientation.
- **Non-Destructive Booleans & Unified Inspector**: Merge and subtract shapes without losing history. Selecting any merged object surfaces **all constituent sub-parts, holes, texts, sweet teeth, honeycombs, gears, threads, shells, and chamfers** directly in a single Properties Inspector — or right-click directly on a part in the 3D viewport to edit any merged sub-part in place.
- **3D Text (Arabic, English & All macOS Fonts), SVG & STL Remixing**: Standalone 3D text or face-mapped Emboss, Engrave, and Cut-Through stamps with a searchable macOS Font Picker supporting all installed system & Font Book fonts (including 27+ Arabic fonts with full RTL shaping and seamless connected cursive letter extrusion); `.SVG` logo/outline 3D extrusion; and `.STL` drag-and-drop import with auto-grounding and full boolean remixing.
- **Shells, Lids, Patterns & Cuts**: One-click Hollow/Shell + matching printable Lid, Linear & Circular Arrays (shapes & holes), Straight-Line Split Cut, Stick & Merge, Align/Distribute, and Mirror.

<p align="center">
  <img src="docs/screenshots/unified-merged-inspector.jpg" width="340" alt="Unified Merged Object Properties Inspector" />
  <br />
  <em>Unified Merged Object Inspector — view and edit every merged solid &amp; cut sub-part directly in one place</em>
</p>

### Mechanical & Functional 3D-Printing Tools
- **Punch Hole & Fit Hole**: Vertical and horizontal multi-object holes (`⌃`-drag live hole resize) plus automatic clearance fitting (`Fit Hole`) so pegs, shafts, and inserts actually fit off the printer.
- **Screwify (Bolts & Locking Nuts)**: Real helical ISO-style external & internal threads with printable clearance and matching locking nuts.
- **Parametric Gears & Sweet Teeth**: Involute Spur, Helical, and Herringbone gears with automatic meshing mate generation, plus **Sweet Teeth** for zip-tie ratchets, linear gear racks, grip serrations, and square detents.
- **Hinges, Interlocking Slides & Honeycomb**: Print-in-place Hinges, interlocking Dovetail/T-Slot Slides, and **Honeycomb** plastic-saver cutouts.
- **Morpho Organic Sculpting**: Non-destructive twist, taper, bulge, bend, wave ripples, and live 3D clay sculpt brushes.
- **Assemblo & Interactive Test-Modelo**: Smart magnetic assembly with alignment pins/magnets (`Assemblo`), exploded views, live interactive pull-tab/gear/hinge/slide animation, and exact 3D collision checking (`Test-Modelo`).


### Slicer-Ready Print Prep & Multi-Bed Workspace
- **Print Prep (Selective Brim & Braced Breakaway Supports)**: Apply exact-footprint Brims, Mouse Ears, and rock-solid cross-braced Breakaway / Tree Supports *per selected object* — exported directly into `.STL` and `.3MF`.
- **Smart Supports**: Automatically analyzes all 6 print orientations, skips short printable bridges and vertical screw threads, and minimizes support pins.
- **Multi-Bed Side-by-Side Workspace (1–6 Beds)**: Persistent printer bed presets (Creality K2 Pro, K2 Plus, K1, Bambu, Prusa, plus custom beds) with multi-plate side-by-side layout, Auto-Pack, and one-click per-bed `.3MF` export.
- **Transparent Underside Glass Bed**: Orbit underneath the build plate to inspect bottom faces, grooves, holes, and supports through a semi-transparent blueprint glass bed while keeping a crisp studio plate from above.
- **Inspection Tools**: Live Overhang Heatmap, Measure Caliper, and non-destructive X-Ray Cross-Section slicer.

<p align="center">
  <img src="docs/screenshots/print-prep-panel.jpg" width="300" alt="Print Prep Panel with Smart Supports, Selective Brims, and Breakaway Supports" />
  <br />
  <em>Print Prep — Smart Supports, per-object Brim / Mouse Ears, braced Tree &amp; Pillar Supports, and direct .3MF / .STL export</em>
</p>

### Fast macOS UX
- **Apple-Inspired Two-Tier Toolbars**: Clean top category bar paired with a contextual left sub-tool strip so the viewport stays uncluttered.
- **Double-Tap `⌘ ⌘` Quick Tool Ring**: Double-tap Command anywhere to summon a frosted-glass radial tool launcher right around your cursor (or centered on screen when your pointer is outside the viewport).

<p align="center">
  <img src="docs/screenshots/quick-tool-ring.jpg" width="680" alt="Double-Tap Command Quick Tool Ring over a Cup Holder with Braced Supports and Brim" />
  <br />
  <em>Double-tap ⌘ ⌘ Quick Tool Ring over a watertight Desk Clamp Cup Holder with braced breakaway supports, outer brim, and M18 threads</em>
</p>

### Sketch Me — 2D Free Sketch & 2.5D (Beta) Multi-Sketch Studio
- **Choose Your Mode (`2D Free Sketch` vs `2.5D Beta`)**: Click **Sketch Me** (`⇧⌘K`) to pick between fast pen-on-paper **2D Free Sketch** (draw every side freely, drop size notes or let AI decide dimensions) and full **2.5D (Beta)** parametric CAD — and switch modes anytime from the top bar without losing your drawings.
- **2D Free Sketch with Semantic Color System & Partial Brush Eraser**: Sketch across `Top`, `Front`, `Right`, `Left`, `Back`, and `Bottom` + `All Sides` 2×3 storyboard using color-coded CAD roles (**Blue = Solid**, **Red = Hole**, **Orange = Screw Hole**, **Yellow = Screw/Gear**, **Green = Hinge**, **Purple = Connect**, **White = Sketch**), draggable size/feature notes, optional reference photos, and a true **circular partial brush eraser** (`S/M/L`) that clips only the part you touch without deleting the whole drawing.
- **2.5D (Beta) Direct `3D Angled` Drawing, Multiple Sketches & Full Deletion**: Draw directly onto any face (`Top/Front/Right/Left/Back/Bottom`) right inside the live **`3D Angled`** view with exact ray-plane projection, manage/duplicate/clear/delete sketches everywhere (`⌘Z` / `⇧⌘Z` undoable), and connect sketches with smart CAD arrows (`Screw → Screw Hole`, `Gear ↔ Gear`, `Hinge`, `Slide`).
- **Reference Photos, 1:1 Scale Calibration & Multimodal AI / MCP Output**: Import, drag-and-drop, paste (`⌘V`), or click **`Trace 3D`** to sketch over photos or your live 3D model; build locally via the offline 2.5D engine, send annotated multi-side PNG sheets + Color Legend + JSON straight to **ezy3D AI**, or expose everything live via MCP `get_sketch`.

### AI CAD Copilot & Built-In Live MCP Server
- **BYOK AI Assistant (Multimodal Vision)**: Connect your own API key (stored locally with `0600` permissions) to create and modify live parametric models with natural language or Sketch Me visual blueprints.
- **Built-In Live MCP Server (Live 3D Screenshots & Sketches)**: ezy3D runs a local Streamable HTTP Model Context Protocol server (`http://127.0.0.1:41932/mcp`, spec `2025-03-26`) exposing **24 live CAD tools** — including offscreen 4× MSAA Metal `screenshot` rendering and multimodal `get_sketch` blueprint inspection — so AI agents can see your 3D models and 2.5D sketches, create shapes, cut holes, generate gears, assemble parts, optimize supports, run collision tests, and export `.3MF`/`.STL` files directly in your open window.

<p align="center">
  <img src="docs/screenshots/ai-connect.jpg" width="380" alt="ezy3D AI — Connect Gemini, OpenAI, Claude, or Local LLM + MCP Server" />
  &nbsp;&nbsp;
  <img src="docs/screenshots/ai-assistant.jpg" width="380" alt="ezy3D AI Assistant — Live CAD Prompts and MCP Indicator" />
  <br />
  <em>BYOK AI Assistant (Gemini, OpenAI, Claude, or Local Ollama/LM Studio) paired with the live built-in MCP server</em>
</p>

---

## Installation

### macOS — Download `.DMG` (Recommended)
1. Download **`ezy3D-2.1.1-macOS-arm64.dmg`** from the [Releases](../../releases) page.
2. Open the `.dmg` and drag **ezy3D.app** into **Applications**.
3. If macOS Gatekeeper warns on first launch (unsigned indie build), right-click **ezy3D.app → Open**, or run:
   ```bash
   xattr -dr com.apple.quarantine /Applications/ezy3D.app
   ```

### Windows (Coming Soon)
> A **Windows version of ezy3D is on the way soon!** Star or watch this repository to get notified when the Windows release drops.

### Build from Source

**Requirements:** macOS 14.0+ (Sonoma or newer), Apple Silicon (`arm64`), Xcode 16+ (Swift 6).

```bash
# 1. Clone the repository
git clone https://github.com/LoopGh0st/ezy3D.git
cd ezy3D

# 2. Run the full test suite (68 watertight CAD & feature tests)
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test

# 3. Build standalone macOS app bundle (build/ezy3D.app)
./scripts/build-app.sh

# 4. Build compressed installer DMG (build/ezy3D-2.1.1-macOS-arm64.dmg)
./scripts/build-dmg.sh
```

---

## Connecting via MCP

Enable the built-in MCP server inside ezy3D, then add this to your MCP client configuration:

```json
{
  "mcpServers": {
    "ezy3d": {
      "url": "http://127.0.0.1:41932/mcp"
    }
  }
}
```

Verify the server is running:
```bash
curl http://127.0.0.1:41932/health
```

**Exposed MCP Tools (24):** `get_scene`, `screenshot`, `get_sketch`, `apply_cad_actions`, `add_shape`, `modify_part`, `add_hole`, `hollow_and_lid`, `add_gear`, `morpho_shape`, `add_sweet_teeth`, `check_printability`, `assemblo`, `print_prep`, `smart_supports`, `test_modelo`, `export_model`, `save_project`, `open_project`, `import_file`, `set_camera`, `undo`, `redo`, `clear_scene`.

---

## Keyboard Shortcuts

| Shortcut | Action |
| :--- | :--- |
| **Hold `⌃ Control` + Drag** | Show & drag live 3D resize handles on any selected shape, hole, or bolt shaft |
| **`⌘ ⌘`** (Double-Tap Command) | Open / close Radial Quick Tool Ring |
| **`⇧⌘K`** | Open / close **Sketch Me** (2.5D Beta & Photo Studio) |
| **`⌘Z`** / **`⇧⌘Z`** | Undo / Redo (works inside both 3D Studio & Sketch Me) |
| **Right-Click** (on object) | Edit object or individual merged sub-parts in place |
| **Right-Drag** / **Scroll** | Orbit camera / Zoom |
| **`Space`** | Click any face to orient that face flat onto the print bed |
| **`H`** | Punch Hole tool (vertical & horizontal multi-object holes) |
| **`T`** / **`Y`** / **`K`** | 3D Text / Honeycomb / Sweet Teeth |
| **`R`** / **`M`** / **`G`** / **`S`** / **`C`** | Rotate / Stick & Merge / Hinge / Slide / Split Cut |
| **`W`** / **`A`** / **`V`** / **`P`** | Morpho Sculpt / Assemblo / Test-Modelo / Print Prep |
| **`D`** / **`X`** / **`F`** | Measure Caliper / X-Ray Cross-Section / Frame Selection |
| **`⌘Z`** / **`⇧⌘Z`** | Undo / Redo |
| **`⇧⌘E`** / **`⌥⌘E`** | Export `.STL` / Export `.3MF` |

---

## Architecture

| Module | Purpose |
| :--- | :--- |
| [`Sources/CManifold`](Sources/CManifold) | Vendored Manifold v4 C++ watertight boolean & mesh kernel + C bridge |
| [`Sources/Ezy3DCore`](Sources/Ezy3DCore) | Scene graph, non-destructive CSG evaluator, gears, threads, hinges, slides, Assemblo, Test-Modelo, Print Prep, Smart Supports, STL/3MF/SVG I/O, AI CAD engine, MCP protocol router |
| [`Sources/Ezy3DApp`](Sources/Ezy3DApp) | Native SwiftUI macOS interface, Metal 3D viewport renderer, toolbars, Quick Tool Ring, unified Inspector, BYOK AI service, Streamable HTTP MCP server |
| [`Tests/Ezy3DCoreTests`](Tests/Ezy3DCoreTests) | 63 automated tests verifying watertightness, clearances, collision math, Arabic/macOS 3D text, print prep, exporters, and MCP routing |

---

## License

Built by **Usama Yousef**. Manifold geometry kernel is included under its Apache 2.0 license (`Sources/CManifold/vendor/LICENSE`).
