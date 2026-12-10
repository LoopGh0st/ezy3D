import Foundation
import simd

// MARK: - AI CAD Plan Response & Action Models

public struct AICADResponse: Sendable {
    public var message: String
    public var actions: [AICADAction]

    public init(message: String, actions: [AICADAction]) {
        self.message = message
        self.actions = actions
    }
}

public struct AICADAction: Sendable {
    public var type: String
    public var params: [String: JSONValue]

    public init(type: String, params: [String: JSONValue]) {
        self.type = type
        self.params = params
    }

    public func string(_ keys: String...) -> String? {
        for k in keys {
            if let v = params[k]?.stringValue { return v }
        }
        return nil
    }

    public func double(_ keys: String...) -> Double? {
        for k in keys {
            if let v = params[k]?.doubleValue { return v }
        }
        return nil
    }

    public func int(_ keys: String...) -> Int? {
        for k in keys {
            if let v = params[k]?.intValue { return v }
        }
        return nil
    }

    public func bool(_ keys: String...) -> Bool? {
        for k in keys {
            if let v = params[k]?.boolValue { return v }
        }
        return nil
    }

    public func vec3(_ keys: String...) -> SIMD3<Double>? {
        for k in keys {
            if let v = params[k]?.vec3Value { return v }
        }
        return nil
    }

    public func stringArray(_ keys: String...) -> [String]? {
        for k in keys {
            if case .array(let arr) = params[k] {
                let strs = arr.compactMap(\.stringValue)
                if !strs.isEmpty { return strs }
            }
        }
        return nil
    }
}

public enum JSONValue: Codable, Equatable, Sendable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case array([JSONValue])
    case object([String: JSONValue])
    case null

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let b = try? container.decode(Bool.self) {
            self = .bool(b)
        } else if let d = try? container.decode(Double.self) {
            self = .number(d)
        } else if let s = try? container.decode(String.self) {
            self = .string(s)
        } else if let a = try? container.decode([JSONValue].self) {
            self = .array(a)
        } else if let o = try? container.decode([String: JSONValue].self) {
            self = .object(o)
        } else {
            self = .null
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let s): try container.encode(s)
        case .number(let d): try container.encode(d)
        case .bool(let b):   try container.encode(b)
        case .array(let a):  try container.encode(a)
        case .object(let o): try container.encode(o)
        case .null:          try container.encodeNil()
        }
    }

    public var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }

    public var doubleValue: Double? {
        switch self {
        case .number(let d): return d
        case .string(let s): return Double(s.trimmingCharacters(in: .whitespaces))
        default: return nil
        }
    }

    public var intValue: Int? {
        if let d = doubleValue { return Int(d.rounded()) }
        return nil
    }

    public var boolValue: Bool? {
        switch self {
        case .bool(let b): return b
        case .string(let s):
            let l = s.lowercased()
            if l == "true" || l == "yes" || l == "1" { return true }
            if l == "false" || l == "no" || l == "0" { return false }
            return nil
        case .number(let d):
            return d != 0
        default:
            return nil
        }
    }

    public var vec3Value: SIMD3<Double>? {
        switch self {
        case .array(let arr) where arr.count >= 3:
            guard let x = arr[0].doubleValue, let y = arr[1].doubleValue, let z = arr[2].doubleValue else { return nil }
            return SIMD3<Double>(x, y, z)
        case .object(let obj):
            guard let x = obj["x"]?.doubleValue, let y = obj["y"]?.doubleValue, let z = obj["z"]?.doubleValue else { return nil }
            return SIMD3<Double>(x, y, z)
        default:
            return nil
        }
    }
}

public enum AICADParseError: Error, LocalizedError {
    case invalidJSON(String)

    public var errorDescription: String? {
        switch self {
        case .invalidJSON(let detail):
            return "Could not parse AI CAD response: \(detail)"
        }
    }
}

// MARK: - Resilient Response Parser

public enum AICADResponseParser {
    /// Extracts and decodes `{ "message": "...", "actions": [ ... ] }` from raw LLM text,
    /// handling markdown code fences and surrounding prose safely.
    public static func parse(rawText: String) throws -> AICADResponse {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw AICADParseError.invalidJSON("Empty response from AI model.")
        }

        let candidateJSON = extractJSONObject(from: trimmed) ?? trimmed
        guard let data = candidateJSON.data(using: .utf8),
              let root = try? JSONDecoder().decode(JSONValue.self, from: data),
              case .object(let dict) = root else {
            // If the model replied with plain conversational text (no JSON), treat as message-only response
            if !trimmed.contains("{") {
                return AICADResponse(message: trimmed, actions: [])
            }
            throw AICADParseError.invalidJSON("Response did not contain a valid JSON object.")
        }

        let message = dict["message"]?.stringValue
            ?? dict["summary"]?.stringValue
            ?? dict["reply"]?.stringValue
            ?? "Applied CAD changes."

        var actions: [AICADAction] = []
        if case .array(let rawActions) = dict["actions"] ?? dict["operations"] ?? dict["commands"] {
            for item in rawActions {
                guard case .object(let obj) = item,
                      let typeStr = (obj["type"] ?? obj["action"] ?? obj["op"])?.stringValue else {
                    continue
                }
                actions.append(AICADAction(type: typeStr.lowercased(), params: obj))
            }
        }
        return AICADResponse(message: message, actions: actions)
    }

    private static func extractJSONObject(from text: String) -> String? {
        // Strip markdown ```json ... ``` fence if present
        var s = text
        if let startFence = s.range(of: "```") {
            let afterFence = s[startFence.upperBound...]
            if let newline = afterFence.firstIndex(of: "\n") {
                let body = afterFence[afterFence.index(after: newline)...]
                if let endFence = body.range(of: "```") {
                    s = String(body[..<endFence.lowerBound])
                }
            }
        }

        // Find first balanced top-level `{ ... }`
        guard let firstBrace = s.firstIndex(of: "{") else { return nil }
        var depth = 0
        var inString = false
        var escaped = false
        var idx = firstBrace
        while idx < s.endIndex {
            let ch = s[idx]
            if escaped {
                escaped = false
            } else if ch == "\\" && inString {
                escaped = true
            } else if ch == "\"" {
                inString.toggle()
            } else if !inString {
                if ch == "{" { depth += 1 }
                else if ch == "}" {
                    depth -= 1
                    if depth == 0 {
                        return String(s[firstBrace...idx])
                    }
                }
            }
            idx = s.index(after: idx)
        }
        return nil
    }
}

// MARK: - Live Scene Context Serializer & System Prompt

public enum AICADPromptBuilder {
    public static let systemPrompt: String = """
    You are the built-in AI 3D CAD Engineer inside **ezy3D**, a native macOS CAD studio for 3D printing.
    Everything is in **millimeters (mm)**, Z-up coordinate system:
    - Print bed lies on `Z = 0`, centered at `(0, 0, 0)`.
    - `+X` = Right, `-X` = Left, `+Y` = Back, `-Y` = Front, `+Z` = Top/Up, `-Z` = Bottom/Down.
    - When placing new objects on the bed, set `position: [x, y, height/2]` (or omit `z` / omit `position` and ezy3D will ground it flat on `Z = 0` automatically!).
    - Always favor 3D-printable geometry: wall thickness >= 1.6–2.4 mm, clearances 0.20–0.35 mm, 45° edge chamfers, support-free orientation.

    ALWAYS respond with a SINGLE valid JSON object (no extra commentary outside JSON):
    {
      "message": "Concise 1-2 sentence summary of what you built or changed.",
      "actions": [
        { "type": "...", ... }
      ]
    }
    If the user only asks a question (no model changes requested), return `"actions": []` with your helpful answer in `"message"`.

    ### Supported `actions` Schema:
    1. `add_primitive`:
       `{ "type": "add_primitive", "kind": "box|roundedBox|cylinder|sphere|cone|hexPrism|tube|wedge", "name": "Case", "color": "studioBlue|warmClay|sageGreen|coral|slate|amber|lavender|ivory", "width": 60, "depth": 40, "height": 25, "diameter": 30, "topDiameter": 0, "innerDiameter": 18, "cornerRadius": 4, "position": [0, 0, 12.5], "rotationDeg": [0, 0, 0] }`
       (Notes: `box`/`roundedBox`/`wedge` use `width, depth, height`; `cylinder`/`hexPrism` use `diameter, height`; `cone` uses `diameter, topDiameter, height`; `tube` uses `diameter, innerDiameter, height`; `sphere` uses `diameter`. If `position` is omitted or `[x, y]`, ezy3D automatically grounds the object at `Z = 0`!)

    2. `modify_part`:
       `{ "type": "modify_part", "target": "part name, id, or 'selected'", "name": "...", "color": "...", "width": 50, "depth": 40, "height": 20, "diameter": 30, "topDiameter": 10, "innerDiameter": 16, "cornerRadius": 3, "position": [x, y, z], "moveDelta": [dx, dy, dz], "rotationDeg": [rx, ry, rz], "rotateDelta": [drx, dry, drz], "scaleFactor": 1.25 }`

    3. `delete_part`:
       `{ "type": "delete_part", "target": "name, id, or 'selected'" }`

    4. `duplicate_part`:
       `{ "type": "duplicate_part", "target": "name, id, or 'selected'", "newName": "Copy", "offset": [30, 0, 0] }`

    5. `add_hole`:
       `{ "type": "add_hole", "target": "name, id, or 'selected'", "name": "Mount Hole", "face": "top|bottom|front|back|left|right", "shape": "circle|square|slot|hex", "diameter": 4.2, "secondarySize": 10, "isThrough": true, "depth": 6, "offsetU": 0, "offsetV": 0, "rotationDeg": 0, "counterboreEnabled": false, "counterboreDiameter": 8, "counterboreDepth": 3, "isThreaded": false, "threadPitch": 2.0, "preset": "optional: m2|m3|m4|m5|m6|m8|m10|m12|mag_6x2|mag_6x3|mag_8x3|mag_10x3|hsi_m2|hsi_m3|hsi_m4|hsi_m5|port_usbc|port_microsd|mount_keychain|mount_ziptie", "screwStyle": "clearance|selfTapping|heatSetInsert|printedThread" }`
       (Notes: `offsetU` is right/horizontal along that face in mm from face center, `offsetV` is up/vertical along that face in mm from face center. For `top`/`bottom`: `offsetU` = X, `offsetV` = Y. For `front`/`back`: `offsetU` = X, `offsetV` = Z. For `left`/`right`: `offsetU` = Y, `offsetV` = Z.)

    6. `modify_hole`:
       `{ "type": "modify_hole", "target": "hole name, hole id, or 'selected'", "partTarget": "optional part name", "diameter": 8, "secondarySize": 14, "isThrough": true, "depth": 6, "isThreaded": true, "threadPitch": 2.5, "counterboreEnabled": true, "counterboreDiameter": 12, "counterboreDepth": 3 }`

    7. `delete_hole`:
       `{ "type": "delete_hole", "target": "hole name, hole id, or 'selected'", "partTarget": "optional part name" }`

    8. `set_shell` (Hollow / Enclosure Maker):
       `{ "type": "set_shell", "target": "name, id, or 'selected'", "enabled": true, "wallThicknessMM": 2.4, "floorThicknessMM": 2.4, "openFace": "top|bottom|front|back|left|right|closed" }`

    9. `make_matching_lid` (Spawns a watertight upside-down drop-in lid flat on Z=0 for a shelled part!):
       `{ "type": "make_matching_lid", "target": "name, id, or 'selected'", "lidThicknessMM": 2.4, "lipDepthMM": 3.5, "clearanceMM": 0.25, "color": "optional" }`

    10. `set_bevel` (45° print-ready edge chamfer):
        `{ "type": "set_bevel", "target": "name, id, or 'selected'", "enabled": true, "sizeMM": 1.2, "applyTop": true, "applyBottom": true }`

    11. `set_thread` (Screwify external helical threads):
        `{ "type": "set_thread", "target": "name, id, or 'selected'", "enabled": true, "pitch": 2.5, "depth": 0.9, "region": "full|top|bottom", "leftHanded": false }`

    12. `add_honeycomb` (Honeycomb Plastic-Saver cutout grid):
        `{ "type": "add_honeycomb", "target": "name, id, or 'selected'", "face": "top|bottom|front|back|left|right", "cellSizeMM": 8, "wallThicknessMM": 1.8, "outerBorderMM": 3.5, "isThrough": true, "depthMM": 3, "rotationDeg": 0 }`

    13. `add_text` (Stamp 3D text onto a face of a part):
        `{ "type": "add_text", "target": "name, id, or 'selected'", "text": "HELLO", "face": "top|bottom|front|back|left|right", "mode": "emboss|engrave|cutThrough", "fontStyle": "boldSans|rounded|serif|mono", "fontName": "optional macOS font e.g. Geeza Pro, Damascus, Diwan Thuluth, Avenir Next", "sizeMM": 10, "depthMM": 1.5, "offsetU": 0, "offsetV": 0, "rotationDeg": 0 }`

    14. `add_standalone_text` (Standalone 3D text plaque resting flat on Z=0):
        `{ "type": "add_standalone_text", "text": "ezy3D", "name": "Plaque", "fontStyle": "boldSans|rounded|serif|mono", "fontName": "optional macOS font e.g. Geeza Pro, Baghdad, Snell Roundhand", "sizeMM": 18, "heightMM": 4, "hasBackingPlate": true, "backingThicknessMM": 2, "color": "studioBlue", "position": [0, 0] }`

    15. `pattern_part` (Grid or Circular Ring repeat of a part):
        `{ "type": "pattern_part", "target": "name, id, or 'selected'", "kind": "linear|circular", "countX": 2, "countY": 2, "spacingXMM": 40, "spacingYMM": 40, "count": 6, "radiusMM": 30, "rotateCopies": true }`

    16. `pattern_hole` (Grid or Circular Bolt Circle repeat of a hole):
        `{ "type": "pattern_hole", "target": "hole name, id, or 'selected'", "partTarget": "optional part name", "kind": "linear|circular", "countU": 2, "countV": 2, "spacingUMM": 20, "spacingVMM": 20, "count": 6, "radiusMM": 14 }`

    17. `boolean_op` (Non-destructive Union/Merge or Subtract):
        `{ "type": "boolean_op", "op": "union|subtract", "targets": ["BasePart", "SecondPart"], "newName": "Optional Merged Name" }`
        (For `subtract`, the FIRST target is kept and all subsequent targets are subtracted from it!)

    18. `mirror_part`:
        `{ "type": "mirror_part", "target": "name, id, or 'selected'", "axis": "x|y|z", "makeCopy": true }`

    19. `align_parts`:
        `{ "type": "align_parts", "targets": ["PartA", "PartB"], "axis": "x|y|z", "mode": "min|center|max" }`

    20. `drop_to_bed`:
        `{ "type": "drop_to_bed", "target": "name, id, 'selected', or 'all'" }`

    21. `auto_pack`:
        `{ "type": "auto_pack", "gapMM": 6 }`

    22. `set_print_bed`:
        `{ "type": "set_print_bed", "preset": "a1mini|ender3|prusamk4|bambu256|voron300|voron350" }` OR `{ "type": "set_print_bed", "width": 256, "depth": 256, "height": 256, "name": "Custom Bed" }`

    23. `add_gear` (Precision 3D-printable Involute Gear resting flat on Z=0):
        `{ "type": "add_gear", "name": "Drive Gear", "teeth": 20, "moduleMM": 2.0, "thicknessMM": 8.0, "style": "spur|helical|herringbone", "helixAngleDeg": 22, "backlashMM": 0.15, "pressureAngleDeg": 20, "boreStyle": "none|round|dShaft|hex", "boreDiameterMM": 5.2, "lightenHoles": false, "color": "amber", "position": [0, 0] }`

    24. `make_meshing_gear` (Spawns a perfectly meshed companion gear at exact center-to-center pitch distance & tooth-valley phase):
        `{ "type": "make_meshing_gear", "target": "gear name, id, or 'selected'", "mateTeeth": 12, "radialClearanceMM": 0.15, "color": "studioBlue" }`

    25. `set_morpho` (Morpho organic shape deformation — Twist, Taper, Bulge/Pinch, Bend, Flutes/Ripples/Spiral Waves, or Preset):
        `{ "type": "set_morpho", "target": "name, id, or 'selected'", "enabled": true, "preset": "optional: twistedVase|hourglass|ribbedGrip|curvedArch|spiralShell|rippleForm", "twistDeg": 90, "taperPercent": 20, "bulgePercent": 25, "bendDeg": 0, "waveAmplitudeMM": 1.4, "waveFrequency": 8, "waveMode": "radialFlutes|horizontalRipples|spiral" }`

    26. `add_sweet_teeth` (Sweet Teeth — add Zip-Tie Ratchet, Linear Gear Rack, Grip Serrations, or Square Detent teeth onto any face of a part):
        `{ "type": "add_sweet_teeth", "target": "name, id, or 'selected'", "face": "top|bottom|front|back|left|right", "profile": "ratchet|gearRack|grip|square", "mode": "raised|recessed", "pitchMM": 2.5, "toothHeightMM": 1.4, "lengthMM": 40, "stripWidthMM": 10, "rotationDeg": 0, "flipDirection": false, "offsetU": 0, "offsetV": 0 }`

    27. `add_zip_tie` (Spawn a 1-piece 3D-printable Zip-Tie Strap with Ratchet Sweet Teeth & Locking Head flat on Z=0):
        `{ "type": "add_zip_tie", "name": "Zip-Tie Strap", "lengthMM": 110, "widthMM": 8, "thicknessMM": 1.6, "color": "coral", "position": [0, 0] }`

    28. `add_gear_rack` (Spawn a precision Linear Gear Rack flat on Z=0 that meshes with same-module Involute Gears):
        `{ "type": "add_gear_rack", "name": "Gear Rack", "moduleMM": 2.0, "teethCount": 12, "barDepthMM": 9, "thicknessMM": 8, "color": "studioBlue", "position": [0, 0] }`

    29. `assemblo_mate` (Assemblo Smart Magnetic Snap — automatically mates faces, inserts shafts/bolts into holes or gear bores, meshes gears, or meshes racks & pinions):
        `{ "type": "assemblo_mate", "moving": "part name/id", "target": "part name/id", "mateKind": "auto|faceToFace|coaxialInsert|gearMesh|rackPinion|coaxialStack|alignFlush", "movingFace": "optional: top|bottom|front|back|left|right", "targetFace": "optional", "clearanceMM": 0.2, "flipped": false, "spinDeg": 0, "autoClear": false }`

    30. `assemblo_connector` (Assemblo Physical Snap-Together Connector — adds 3D-printable Twin Alignment Pins + sockets, Center Peg, Anti-Rotation Hex Key, or Twin Magnet Pockets across two touching parts):
        `{ "type": "assemblo_connector", "partA": "name/id", "partB": "name/id", "kind": "alignmentPins|singlePeg|hexKey|magnetPockets", "diameterMM": 4.0, "lengthMM": 5.0, "clearanceMM": 0.25 }`

    31. `assemblo_magic` (1-click auto-assemble all compatible gears, racks, shafts, and bores in the scene):
        `{ "type": "assemblo_magic", "clearanceMM": 0.22 }`

    32. `assemblo_layout` (Save assembled pose or toggle cleanly between Assembled 3D view and flat-on-bed Print Layout):
        `{ "type": "assemblo_layout", "mode": "printBed|assembled|savePose" }`

    33. `set_print_prep` (Print Prep for Creality / Any Slicer — add built-in 3D-printable Outer Brim / Mouse Ears and Auto Breakaway Pillar or Tree Supports baked right into STL/3MF exports):
        `{ "type": "set_print_prep", "brimEnabled": true, "brimTargets": ["optional part names"], "brimStyle": "outerBrim|mouseEars", "brimWidthMM": 8, "brimThicknessMM": 0.24, "peelGapMM": 0.0, "supportsEnabled": true, "supportTargets": ["optional part names"], "supportStyle": "pillars|tree", "placement": "bedOnly|everywhere", "overhangAngleDeg": 50, "density": "light|normal|dense", "zGapMM": 0.20 }`

    34. `smart_supports` (AI Smart Supports — skips self-bridging holes & short ledges, places surgical minimal support pins, optionally re-orients parts onto their best bed face, and sets selective per-part Brim):
        `{ "type": "smart_supports", "applyReorientations": false, "overhangAngleDeg": 50, "maxBridgeSpanMM": 13.5, "supportStyle": "tree|pillars", "brimStyle": "outerBrim|mouseEars", "brimTargets": ["optional"], "customPins": [[x, y, z]] }`

    Keep actions exact, clean, and non-destructive. When creating multi-part enclosures or assemblies, place secondary parts cleanly beside primary parts or finish with `auto_pack` so nothing overlaps on the print bed!
    """

    /// Builds a compact, accurate JSON snapshot of the live 3D scene so the AI knows exact names, dimensions, positions, and holes.
    public static func serializeScene(
        document: DesignDocument,
        evaluatedParts: [EvaluatedPart],
        selectedPartIDs: Set<UUID>,
        selectedHoleID: UUID?,
        printability: PrintabilityReport
    ) -> String {
        func r2(_ v: Double) -> Double { (v * 100.0).rounded() / 100.0 }

        var partsList: [[String: Any]] = []
        for part in document.parts {
            let eval = evaluatedParts.first { $0.partID == part.id }
            var obj: [String: Any] = [
                "id": part.id.uuidString,
                "name": part.name,
                "color": part.color.rawValue,
                "isSelected": selectedPartIDs.contains(part.id),
                "positionMM": [r2(part.transform.position.x), r2(part.transform.position.y), r2(part.transform.position.z)],
                "rotationDeg": [r2(part.transform.rotationDeg.x), r2(part.transform.rotationDeg.y), r2(part.transform.rotationDeg.z)]
            ]

            switch part.content {
            case .primitive(let spec):
                obj["kind"] = spec.kind.rawValue
                obj["primitive"] = [
                    "width": r2(spec.width),
                    "depth": r2(spec.depth),
                    "height": r2(spec.height),
                    "diameter": r2(spec.diameter),
                    "topDiameter": r2(spec.topDiameter),
                    "innerDiameter": r2(spec.innerDiameter),
                    "cornerRadius": r2(spec.cornerRadius)
                ]
            case .boolean(let op, let children):
                obj["kind"] = "boolean_\(op.rawValue)"
                obj["children"] = children.map(\.name)
            case .importedMesh(let mesh):
                obj["kind"] = "importedMesh"
                obj["sourceFile"] = mesh.sourceFileName
            case .slice:
                obj["kind"] = "slice"
            case .mirror(_, let axis):
                obj["kind"] = "mirror_\(axis.label)"
            case .text3D(let t):
                obj["kind"] = "text3D"
                obj["text"] = t.text
                obj["sizeMM"] = r2(t.sizeMM)
                obj["heightMM"] = r2(t.heightMM)
            case .svg3D(let s):
                obj["kind"] = "svg3D"
                obj["sourceFile"] = s.sourceFileName
                obj["targetSizeMM"] = r2(s.targetSizeMM)
                obj["heightMM"] = r2(s.heightMM)
            case .gear(let g):
                obj["kind"] = "gear"
                obj["gear"] = [
                    "teeth": g.teeth,
                    "moduleMM": r2(g.moduleMM),
                    "thicknessMM": r2(g.thicknessMM),
                    "pitchDiameterMM": r2(g.pitchDiameterMM),
                    "outerDiameterMM": r2(g.outerDiameterMM),
                    "style": g.style.rawValue,
                    "helixAngleDeg": r2(g.helixAngleDeg),
                    "backlashMM": r2(g.backlashMM),
                    "boreStyle": g.boreStyle.rawValue,
                    "boreDiameterMM": r2(g.boreDiameterMM),
                    "lightenHoles": g.lightenHoles
                ]
            }

            if let eval = eval, !eval.boundingBox.isEmpty {
                let sz = eval.boundingBox.size
                obj["sizeMM"] = [r2(sz.x), r2(sz.y), r2(sz.z)]
                obj["bboxMinMM"] = [r2(eval.boundingBox.min.x), r2(eval.boundingBox.min.y), r2(eval.boundingBox.min.z)]
                obj["bboxMaxMM"] = [r2(eval.boundingBox.max.x), r2(eval.boundingBox.max.y), r2(eval.boundingBox.max.z)]
            }

            if let sh = part.shell {
                obj["shell"] = [
                    "wallThicknessMM": r2(sh.wallThicknessMM),
                    "floorThicknessMM": r2(sh.floorThicknessMM),
                    "openFace": sh.openFace.rawValue
                ]
            }
            if let bv = part.bevel {
                obj["bevel"] = ["sizeMM": r2(bv.sizeMM), "applyTop": bv.applyTop, "applyBottom": bv.applyBottom]
            }
            if let th = part.thread {
                obj["thread"] = ["pitch": r2(th.pitch), "depth": r2(th.depth), "region": th.region.rawValue]
            }
            if let mo = part.morpho, !mo.isIdentity {
                obj["morpho"] = [
                    "twistDeg": r2(mo.twistDeg),
                    "taperPercent": r2(mo.taperPercent),
                    "bulgePercent": r2(mo.bulgePercent),
                    "bendDeg": r2(mo.bendDeg),
                    "waveAmplitudeMM": r2(mo.waveAmplitudeMM),
                    "waveFrequency": mo.waveFrequency,
                    "waveMode": mo.waveMode.rawValue,
                    "sculptStrokeCount": mo.sculptStrokes.count
                ]
            }
            if !part.holes.isEmpty {
                obj["holes"] = part.holes.map { h -> [String: Any] in
                    [
                        "id": h.id.uuidString,
                        "name": h.name,
                        "isSelected": h.id == selectedHoleID,
                        "shape": h.shape.rawValue,
                        "diameter": r2(h.diameter),
                        "secondarySize": r2(h.secondarySize),
                        "isThrough": h.isThrough,
                        "depth": r2(h.depth),
                        "face": faceName(for: h.surfaceNormal),
                        "isThreaded": h.isThreaded,
                        "threadPitch": r2(h.threadPitch)
                    ]
                }
            }
            if !part.texts.isEmpty {
                obj["texts"] = part.texts.map { ["text": $0.text, "mode": $0.mode.rawValue, "sizeMM": r2($0.sizeMM)] }
            }
            if !part.honeycombs.isEmpty {
                obj["honeycombs"] = part.honeycombs.map { ["cellSizeMM": r2($0.cellSizeMM), "wallThicknessMM": r2($0.wallThicknessMM), "isThrough": $0.isThrough] }
            }
            if !part.sweetTeeth.isEmpty {
                obj["sweetTeeth"] = part.sweetTeeth.map {
                    [
                        "name": $0.name,
                        "profile": $0.profile.rawValue,
                        "mode": $0.mode.rawValue,
                        "pitchMM": r2($0.pitchMM),
                        "toothHeightMM": r2($0.toothHeightMM),
                        "lengthMM": r2($0.lengthMM),
                        "stripWidthMM": r2($0.stripWidthMM),
                        "toothCount": $0.toothCount
                    ]
                }
            }
            partsList.append(obj)
        }

        let bedCenters: [[Double]] = (0..<max(1, document.bedCount)).map { idx in
            let c = document.printBed.plateCenterXY(index: idx)
            return [r2(c.x), r2(c.y)]
        }

        let payload: [String: Any] = [
            "documentName": document.name,
            "printBed": [
                "name": document.printBed.name,
                "width": r2(document.printBed.width),
                "depth": r2(document.printBed.depth),
                "height": r2(document.printBed.height),
                "bedCount": document.bedCount,
                "plateCentersXY": bedCenters
            ],
            "printability": [
                "overhangPercent": r2(printability.overhangPercent),
                "needsSupports": printability.needsSupports,
                "estimatedPLAGrams": r2(printability.estimatedPLAGrams),
                "fitsOnBed": printability.fitsOnBed
            ],
            "partCount": document.parts.count,
            "parts": partsList
        ]

        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]),
              let str = String(data: data, encoding: .utf8) else {
            return "{\"parts\":[]}"
        }
        return str
    }

    private static func faceName(for normal: SIMD3<Double>) -> String {
        if normal.z > 0.7 { return "top" }
        if normal.z < -0.7 { return "bottom" }
        if normal.y < -0.7 { return "front" }
        if normal.y > 0.7 { return "back" }
        if normal.x < -0.7 { return "left" }
        if normal.x > 0.7 { return "right" }
        return "custom"
    }
}

// MARK: - AI CAD Execution Engine

public struct AICADExecutionReport: Sendable {
    public var appliedSummaries: [String]
    public var warnings: [String]
    public var selectedPartIDs: Set<UUID>
    public var selectedHoleID: UUID?
    public var didModifyDocument: Bool
}

public enum AICADExecutor {
    /// Executes an ordered sequence of AI CAD actions non-destructively on `document`,
    /// returning a structured summary report and updated selection.
    public static func execute(
        actions: [AICADAction],
        in document: inout DesignDocument,
        selectedPartIDs initialSelection: Set<UUID>,
        selectedHoleID initialHoleID: UUID?,
        evaluator: GeometryEvaluator = GeometryEvaluator()
    ) -> AICADExecutionReport {
        var summaries: [String] = []
        var warnings: [String] = []
        var currentSelectedParts = initialSelection
        var currentSelectedHole = initialHoleID
        var lastTouchedPartID: UUID? = initialSelection.first
        var lastTouchedHoleID: UUID? = initialHoleID
        var modified = false

        var colorIdx = document.parts.count

        func nextPaletteColor() -> PartColor {
            let all = PartColor.allCases
            let c = all[colorIdx % all.count]
            colorIdx += 1
            return c
        }

        func resolvePartID(_ target: String?) -> UUID? {
            let raw = target?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if raw.isEmpty || raw.lowercased() == "selected" || raw.lowercased() == "current" {
                return currentSelectedParts.first ?? lastTouchedPartID ?? document.parts.last?.id
            }
            if let uuid = UUID(uuidString: raw), document.parts.contains(where: { $0.id == uuid }) {
                return uuid
            }
            // Exact case-insensitive match first
            if let exact = document.parts.first(where: { $0.name.caseInsensitiveCompare(raw) == .orderedSame }) {
                return exact.id
            }
            // Substring fallback
            if let partial = document.parts.first(where: { $0.name.localizedCaseInsensitiveContains(raw) }) {
                return partial.id
            }
            return nil
        }

        func resolveHoleID(target: String?, partTarget: String?) -> UUID? {
            let raw = target?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if raw.isEmpty || raw.lowercased() == "selected" || raw.lowercased() == "current" {
                if let h = currentSelectedHole ?? lastTouchedHoleID,
                   DocumentOperations.findHole(holeID: h, in: document.parts) != nil {
                    return h
                }
                if let pid = resolvePartID(partTarget),
                   let p = document.parts.first(where: { $0.id == pid }),
                   let lastH = p.holes.last {
                    return lastH.id
                }
                return document.parts.last?.holes.last?.id
            }
            if let uuid = UUID(uuidString: raw), DocumentOperations.findHole(holeID: uuid, in: document.parts) != nil {
                return uuid
            }
            let searchParts: [PartNode]
            if let pid = resolvePartID(partTarget), let p = document.parts.first(where: { $0.id == pid }) {
                searchParts = [p]
            } else {
                searchParts = document.parts
            }
            for p in searchParts {
                if let h = p.holes.first(where: { $0.name.caseInsensitiveCompare(raw) == .orderedSame }) {
                    return h.id
                }
            }
            for p in searchParts {
                if let h = p.holes.first(where: { $0.name.localizedCaseInsensitiveContains(raw) }) {
                    return h.id
                }
            }
            return nil
        }

        func parseShapeKind(_ s: String?) -> ShapeKind {
            let norm = (s ?? "box").lowercased().replacingOccurrences(of: "_", with: "").replacingOccurrences(of: "-", with: "").replacingOccurrences(of: " ", with: "")
            switch norm {
            case "roundedbox", "roundbox", "filletbox": return .roundedBox
            case "cylinder", "rod", "disc", "disk":     return .cylinder
            case "sphere", "ball":                      return .sphere
            case "cone", "frustum":                     return .cone
            case "hexprism", "hex", "hexagon":          return .hexPrism
            case "tube", "pipe", "ring", "washer":      return .tube
            case "wedge", "ramp", "slope":              return .wedge
            default:                                    return .box
            }
        }

        func parseColor(_ s: String?) -> PartColor? {
            guard let raw = s else { return nil }
            let norm = raw.lowercased().replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "_", with: "")
            switch norm {
            case "studioblue", "blue", "cyan":          return .studioBlue
            case "warmclay", "clay", "tan", "beige":    return .warmClay
            case "sagegreen", "sage", "green":          return .sageGreen
            case "coral", "terracotta", "red", "orange":return .coral
            case "slate", "gray", "grey", "dark":       return .slate
            case "amber", "yellow", "gold":             return .amber
            case "lavender", "purple", "violet":        return .lavender
            case "ivory", "white", "cream":             return .ivory
            default:                                    return nil
            }
        }

        func parseFaceNormal(_ s: String?) -> SIMD3<Double> {
            let norm = (s ?? "top").lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            switch norm {
            case "bottom", "-z", "down":    return SIMD3(0, 0, -1)
            case "front", "-y":             return SIMD3(0, -1, 0)
            case "back", "+y", "rear":      return SIMD3(0, 1, 0)
            case "left", "-x":              return SIMD3(-1, 0, 0)
            case "right", "+x":             return SIMD3(1, 0, 0)
            default:                        return SIMD3(0, 0, 1)
            }
        }

        func parseShellFace(_ s: String?) -> ShellOpenFace {
            let norm = (s ?? "top").lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            switch norm {
            case "bottom", "-z":        return .bottom
            case "front", "-y":         return .front
            case "back", "+y":          return .back
            case "left", "-x":          return .left
            case "right", "+x":         return .right
            case "closed", "none":      return .closed
            default:                    return .top
            }
        }

        func faceCenterAndBasis(for eval: EvaluatedPart, localNormal: SIMD3<Double>) -> (center: SIMD3<Double>, u: SIMD3<Double>, v: SIMD3<Double>) {
            let lb = eval.hostLocalBoundingBox.isEmpty ? eval.boundingBox : eval.hostLocalBoundingBox
            let c = lb.center
            if localNormal.z > 0.7 {
                return (SIMD3(c.x, c.y, lb.max.z), SIMD3(1, 0, 0), SIMD3(0, 1, 0))
            } else if localNormal.z < -0.7 {
                return (SIMD3(c.x, c.y, lb.min.z), SIMD3(1, 0, 0), SIMD3(0, -1, 0))
            } else if localNormal.y < -0.7 {
                return (SIMD3(c.x, lb.min.y, c.z), SIMD3(1, 0, 0), SIMD3(0, 0, 1))
            } else if localNormal.y > 0.7 {
                return (SIMD3(c.x, lb.max.y, c.z), SIMD3(-1, 0, 0), SIMD3(0, 0, 1))
            } else if localNormal.x < -0.7 {
                return (SIMD3(lb.min.x, c.y, c.z), SIMD3(0, -1, 0), SIMD3(0, 0, 1))
            } else {
                return (SIMD3(lb.max.x, c.y, c.z), SIMD3(0, 1, 0), SIMD3(0, 0, 1))
            }
        }

        for action in actions {
            switch action.type {
            case "add_primitive", "create_primitive", "add_shape":
                let kind = parseShapeKind(action.string("kind", "shape"))
                var spec = PrimitiveSpec.defaultSpec(for: kind)
                if let w = action.double("width", "w") { spec.width = max(1.0, w) }
                if let d = action.double("depth", "d") { spec.depth = max(1.0, d) }
                if let h = action.double("height", "h") { spec.height = max(0.8, h) }
                if let dia = action.double("diameter", "dia") { spec.diameter = max(1.0, dia) }
                if let td = action.double("topDiameter", "top_diameter") { spec.topDiameter = max(0.0, td) }
                if let ind = action.double("innerDiameter", "inner_diameter") { spec.innerDiameter = min(max(0.4, ind), spec.diameter - 0.5) }
                if let cr = action.double("cornerRadius", "corner_radius", "radius") {
                    spec.cornerRadius = min(max(0.0, cr), min(spec.width, spec.depth) * 0.49)
                }

                let nomH = spec.nominalSize.z
                var pos = SIMD3<Double>(0, 0, nomH * 0.5)
                if let p3 = action.vec3("position") {
                    pos = p3
                } else if case .array(let arr) = action.params["position"], arr.count == 2,
                          let px = arr[0].doubleValue, let py = arr[1].doubleValue {
                    pos = SIMD3<Double>(px, py, nomH * 0.5)
                } else {
                    if let px = action.double("x") { pos.x = px }
                    if let py = action.double("y") { pos.y = py }
                    if let pz = action.double("z") { pos.z = pz }
                }

                let rot = action.vec3("rotationDeg", "rotation") ?? .zero
                let name = action.string("name") ?? kind.displayName
                let color = parseColor(action.string("color")) ?? nextPaletteColor()
                let node = PartNode(
                    name: name,
                    color: color,
                    transform: Transform3D(position: pos, rotationDeg: rot),
                    content: .primitive(spec)
                )
                document.parts.append(node)
                lastTouchedPartID = node.id
                currentSelectedParts = [node.id]
                currentSelectedHole = nil
                modified = true
                let sz = spec.nominalSize
                summaries.append(String(format: "Added %@ \"%@\" (%.0f × %.0f × %.0f mm)", kind.displayName, name, sz.x, sz.y, sz.z))

            case "modify_part", "edit_part", "resize_part", "move_part", "rotate_part":
                guard let pid = resolvePartID(action.string("target", "part", "partTarget")) else {
                    warnings.append("Skipped \(action.type): target part not found.")
                    continue
                }
                let evalBefore = evaluator.evaluate(document: document).first { $0.partID == pid }
                let wasOnBed = (evalBefore?.boundingBox.min.z ?? 1.0) <= 0.15
                var changedName = ""

                DocumentOperations.updateNode(id: pid, in: &document.parts) { node in
                    if let newName = action.string("name", "newName") { node.name = newName }
                    if let c = parseColor(action.string("color")) { node.color = c }

                    if case .primitive(var spec) = node.content {
                        let oldH = spec.nominalSize.z
                        if let w = action.double("width") { spec.width = max(1.0, w) }
                        if let d = action.double("depth") { spec.depth = max(1.0, d) }
                        if let h = action.double("height") { spec.height = max(0.8, h) }
                        if let dia = action.double("diameter") { spec.diameter = max(1.0, dia) }
                        if let td = action.double("topDiameter", "top_diameter") { spec.topDiameter = max(0.0, td) }
                        if let ind = action.double("innerDiameter", "inner_diameter") {
                            spec.innerDiameter = min(max(0.4, ind), spec.diameter - 0.5)
                        }
                        if let cr = action.double("cornerRadius", "corner_radius") {
                            spec.cornerRadius = min(max(0.0, cr), min(spec.width, spec.depth) * 0.49)
                        }
                        if let sf = action.double("scaleFactor", "scale") {
                            let f = max(0.1, min(10.0, sf))
                            spec.width *= f; spec.depth *= f; spec.height *= f
                            spec.diameter *= f; spec.topDiameter *= f; spec.innerDiameter *= f
                            spec.cornerRadius = min(spec.cornerRadius * f, min(spec.width, spec.depth) * 0.49)
                        }
                        node.content = .primitive(spec)
                        let newH = spec.nominalSize.z
                        if wasOnBed && abs(newH - oldH) > 1e-4 && action.vec3("position") == nil {
                            node.transform.position.z += (newH - oldH) * 0.5
                        }
                    } else if let sf = action.double("scaleFactor", "scale") {
                        let f = max(0.1, min(10.0, sf))
                        node.transform.scale *= f
                    }

                    if let pos = action.vec3("position") { node.transform.position = pos }
                    if let delta = action.vec3("moveDelta", "delta", "offset") { node.transform.position += delta }
                    if let rot = action.vec3("rotationDeg", "rotation") { node.transform.rotationDeg = rot }
                    if let dRot = action.vec3("rotateDelta") { node.transform.rotationDeg += dRot }
                    changedName = node.name
                }
                lastTouchedPartID = pid
                currentSelectedParts = [pid]
                modified = true
                summaries.append("Updated \"\(changedName)\"")

            case "delete_part", "remove_part":
                guard let pid = resolvePartID(action.string("target", "part")) else {
                    warnings.append("Skipped delete_part: target not found.")
                    continue
                }
                let name = document.parts.first(where: { $0.id == pid })?.name ?? "Part"
                DocumentOperations.removeNode(id: pid, in: &document.parts)
                currentSelectedParts.remove(pid)
                if lastTouchedPartID == pid { lastTouchedPartID = document.parts.last?.id }
                modified = true
                summaries.append("Deleted \"\(name)\"")

            case "duplicate_part":
                guard let pid = resolvePartID(action.string("target", "part")) else {
                    warnings.append("Skipped duplicate_part: target not found.")
                    continue
                }
                if let clone = DocumentOperations.duplicatePart(id: pid, in: &document.parts) {
                    DocumentOperations.updateNode(id: clone.id, in: &document.parts) { node in
                        if let nm = action.string("newName", "name") { node.name = nm }
                        if let off = action.vec3("offset") {
                            // Undo default +16,+16 duplicate offset and apply exact requested offset
                            node.transform.position += (off - SIMD3(16, 16, 0))
                        }
                    }
                    lastTouchedPartID = clone.id
                    currentSelectedParts = [clone.id]
                    modified = true
                    summaries.append("Duplicated \"\(action.string("newName", "name") ?? clone.name)\"")
                }

            case "add_hole", "punch_hole":
                guard let pid = resolvePartID(action.string("target", "part", "partTarget")) else {
                    warnings.append("Skipped add_hole: target part not found.")
                    continue
                }
                let evals = evaluator.evaluate(document: document)
                guard let eval = evals.first(where: { $0.partID == pid }) else { continue }

                let faceN = parseFaceNormal(action.string("face"))
                let basis = faceCenterAndBasis(for: eval, localNormal: faceN)
                let offU = action.double("offsetU", "offset_u", "u") ?? 0.0
                let offV = action.double("offsetV", "offset_v", "v") ?? 0.0
                let localPt = basis.center + basis.u * offU + basis.v * offV

                var hole = HoleSpec(
                    name: action.string("name") ?? "Hole",
                    shape: .circle,
                    diameter: max(0.5, action.double("diameter", "size", "width") ?? 6.0),
                    secondarySize: max(0.5, action.double("secondarySize", "length", "secondary_size") ?? 12.0),
                    isThrough: action.bool("isThrough", "through") ?? true,
                    depth: max(0.4, action.double("depth") ?? 6.0),
                    counterboreEnabled: action.bool("counterboreEnabled", "counterbore") ?? false,
                    counterboreDiameter: action.double("counterboreDiameter", "counterbore_diameter") ?? 10.0,
                    counterboreDepth: action.double("counterboreDepth", "counterbore_depth") ?? 3.0,
                    surfacePoint: localPt,
                    surfaceNormal: faceN,
                    rotationDeg: action.double("rotationDeg", "rotation") ?? 0.0,
                    isThreaded: action.bool("isThreaded", "threaded") ?? false,
                    threadPitch: max(0.5, action.double("threadPitch", "pitch") ?? 2.0)
                )

                if let shapeStr = action.string("shape")?.lowercased() {
                    switch shapeStr {
                    case "square", "rect", "rectangle": hole.shape = .square
                    case "slot", "pill":                hole.shape = .slot
                    case "hex", "hexagon":              hole.shape = .hex
                    default:                            hole.shape = .circle
                    }
                }

                // Apply optional real-world Maker Cutout or ISO Metric Screw preset!
                // Check exact MakerCutoutPreset ID, then exact ISO Metric Screw size ("m2".."m12"), BEFORE substring fallback
                // so "m4" always maps to M4 Screw instead of matching "M4 Brass Heat-Set Insert" (hsi_m4)!
                if let presetRaw = action.string("preset")?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) {
                    if let exactMaker = MakerCutoutPreset.all.first(where: { $0.id.lowercased() == presetRaw }) {
                        exactMaker.apply(to: &hole)
                        if let explicitThrough = action.bool("isThrough", "through") { hole.isThrough = explicitThrough }
                        if let explicitDepth = action.double("depth") { hole.depth = max(0.4, explicitDepth) }
                    } else if let metricSize = MetricScrewSize.allCases.first(where: { $0.displayName.lowercased() == presetRaw }) {
                        let styleRaw = (action.string("screwStyle", "style") ?? "clearance").lowercased()
                        let style: ScrewHoleStyle
                        switch styleRaw {
                        case "selftapping", "self_tapping":          style = .selfTapping
                        case "heatset", "heatsetinsert", "hsi":      style = .heatSetInsert
                        case "printed", "printedthread", "threaded": style = .printedThread
                        default:                                     style = .clearance
                        }
                        hole.applyMetricScrewPreset(
                            size: metricSize,
                            style: style,
                            withCounterbore: action.bool("counterboreEnabled", "counterbore") ?? false
                        )
                    } else if let fuzzyMaker = MakerCutoutPreset.all.first(where: {
                        $0.name.lowercased().replacingOccurrences(of: " ", with: "").contains(presetRaw.replacingOccurrences(of: "_", with: ""))
                    }) {
                        fuzzyMaker.apply(to: &hole)
                        if let explicitThrough = action.bool("isThrough", "through") { hole.isThrough = explicitThrough }
                        if let explicitDepth = action.double("depth") { hole.depth = max(0.4, explicitDepth) }
                    }
                    if let explicitName = action.string("name") { hole.name = explicitName }
                }

                if hole.counterboreEnabled && hole.counterboreDiameter <= hole.diameter + 0.6 {
                    hole.counterboreDiameter = hole.diameter + 3.4
                }

                DocumentOperations.addHole(hole, toPartID: pid, in: &document.parts)
                lastTouchedPartID = pid
                lastTouchedHoleID = hole.id
                currentSelectedParts = [pid]
                currentSelectedHole = hole.id
                modified = true
                summaries.append("Punched \(hole.measurementLabel) on \"\(eval.node.name)\" (\(action.string("face") ?? "top"))")

            case "modify_hole", "edit_hole", "resize_hole":
                guard let hid = resolveHoleID(target: action.string("target", "hole"), partTarget: action.string("partTarget", "part")) else {
                    warnings.append("Skipped modify_hole: target hole not found.")
                    continue
                }
                DocumentOperations.updateHole(holeID: hid, in: &document.parts) { h in
                    if let d = action.double("diameter", "size") { h.diameter = max(0.5, d) }
                    if let s = action.double("secondarySize", "length") { h.secondarySize = max(0.5, s) }
                    if let thr = action.bool("isThrough", "through") { h.isThrough = thr }
                    if let dep = action.double("depth") { h.depth = max(0.4, dep) }
                    if let th = action.bool("isThreaded", "threaded") { h.isThreaded = th }
                    if let pt = action.double("threadPitch", "pitch") { h.threadPitch = max(0.5, pt) }
                    if let cb = action.bool("counterboreEnabled", "counterbore") { h.counterboreEnabled = cb }
                    if let cbd = action.double("counterboreDiameter") { h.counterboreDiameter = max(h.diameter + 0.6, cbd) }
                    if let cbdep = action.double("counterboreDepth") { h.counterboreDepth = max(0.4, cbdep) }
                    if let rot = action.double("rotationDeg", "rotation") { h.rotationDeg = rot }
                }
                lastTouchedHoleID = hid
                currentSelectedHole = hid
                modified = true
                summaries.append("Updated hole properties")

            case "delete_hole", "remove_hole":
                guard let hid = resolveHoleID(target: action.string("target", "hole"), partTarget: action.string("partTarget", "part")) else {
                    warnings.append("Skipped delete_hole: target hole not found.")
                    continue
                }
                DocumentOperations.removeHole(holeID: hid, in: &document.parts)
                if currentSelectedHole == hid { currentSelectedHole = nil }
                modified = true
                summaries.append("Removed hole")

            case "set_shell", "hollow", "shell":
                guard let pid = resolvePartID(action.string("target", "part")) else {
                    warnings.append("Skipped set_shell: target part not found.")
                    continue
                }
                let enabled = action.bool("enabled") ?? true
                let wall = max(0.8, action.double("wallThicknessMM", "wallThickness", "wall") ?? 2.4)
                let floor = max(0.8, action.double("floorThicknessMM", "floorThickness", "floor") ?? wall)
                let face = parseShellFace(action.string("openFace", "open_face", "face"))
                var partName = "Part"
                DocumentOperations.updateNode(id: pid, in: &document.parts) { node in
                    node.shell = enabled ? ShellSpec(wallThicknessMM: wall, floorThicknessMM: floor, openFace: face) : nil
                    partName = node.name
                }
                lastTouchedPartID = pid
                currentSelectedParts = [pid]
                modified = true
                if enabled {
                    summaries.append(String(format: "Hollowed \"%@\" (%.1f mm walls, %@ open)", partName, wall, face.displayName))
                } else {
                    summaries.append("Removed hollow shell from \"\(partName)\"")
                }

            case "make_matching_lid", "add_lid", "create_lid":
                guard let pid = resolvePartID(action.string("target", "part")) else {
                    warnings.append("Skipped make_matching_lid: target part not found.")
                    continue
                }
                // Ensure the target actually has an open shell
                if let idx = document.parts.firstIndex(where: { $0.id == pid }), document.parts[idx].shell == nil {
                    document.parts[idx].shell = ShellSpec(wallThicknessMM: 2.4, floorThicknessMM: 2.4, openFace: .top)
                }
                let evals = evaluator.evaluate(document: document)
                guard let eval = evals.first(where: { $0.partID == pid }),
                      let lid = ShellBevelOperations.createMatchingLid(
                        for: eval,
                        lidThicknessMM: max(1.2, action.double("lidThicknessMM", "thickness") ?? 2.4),
                        lipDepthMM: max(1.0, action.double("lipDepthMM", "lipDepth") ?? 3.5),
                        clearanceMM: max(0.1, min(1.0, action.double("clearanceMM", "clearance") ?? 0.25)),
                        color: parseColor(action.string("color")) ?? nextPaletteColor()
                      ) else {
                    warnings.append("Could not generate matching lid for target.")
                    continue
                }
                document.parts.append(lid)
                lastTouchedPartID = lid.id
                currentSelectedParts = [lid.id]
                modified = true
                summaries.append("Created \"\(lid.name)\" flat on Z = 0")

            case "set_bevel", "bevel", "chamfer":
                guard let pid = resolvePartID(action.string("target", "part")) else {
                    warnings.append("Skipped set_bevel: target part not found.")
                    continue
                }
                let enabled = action.bool("enabled") ?? true
                let size = max(0.3, action.double("sizeMM", "size", "chamfer") ?? 1.2)
                let top = action.bool("applyTop", "top") ?? true
                let bot = action.bool("applyBottom", "bottom") ?? true
                var partName = "Part"
                DocumentOperations.updateNode(id: pid, in: &document.parts) { node in
                    node.bevel = enabled ? EdgeBevelSpec(sizeMM: size, applyTop: top, applyBottom: bot) : nil
                    partName = node.name
                }
                lastTouchedPartID = pid
                modified = true
                summaries.append(enabled ? String(format: "Added %.1f mm 45° chamfer to \"%@\"", size, partName) : "Removed chamfer from \"\(partName)\"")

            case "set_thread", "screwify":
                guard let pid = resolvePartID(action.string("target", "part")) else {
                    warnings.append("Skipped set_thread: target part not found.")
                    continue
                }
                let enabled = action.bool("enabled") ?? true
                let pitch = max(0.8, action.double("pitch") ?? 2.5)
                let depth = min(pitch * 0.42, max(0.2, action.double("depth") ?? (pitch * 0.36)))
                let regionStr = (action.string("region") ?? "full").lowercased()
                let region: ThreadRegion = regionStr == "top" ? .top : (regionStr == "bottom" ? .bottom : .full)
                let lh = action.bool("leftHanded") ?? false
                var partName = "Part"
                DocumentOperations.updateNode(id: pid, in: &document.parts) { node in
                    node.thread = enabled ? ThreadSpec(pitch: pitch, depth: depth, region: region, leftHanded: lh) : nil
                    partName = node.name
                }
                lastTouchedPartID = pid
                modified = true
                summaries.append(enabled ? String(format: "Screwified \"%@\" (%.2f mm pitch)", partName, pitch) : "Removed threads from \"\(partName)\"")

            case "add_honeycomb", "honeycomb":
                guard let pid = resolvePartID(action.string("target", "part")) else {
                    warnings.append("Skipped add_honeycomb: target part not found.")
                    continue
                }
                let evals = evaluator.evaluate(document: document)
                guard let eval = evals.first(where: { $0.partID == pid }) else { continue }
                let faceN = parseFaceNormal(action.string("face"))
                let basis = faceCenterAndBasis(for: eval, localNormal: faceN)
                let att = HoneycombAttachment(
                    name: "Honeycomb",
                    surfacePoint: basis.center,
                    surfaceNormal: faceN,
                    cellSizeMM: max(3.0, action.double("cellSizeMM", "cellSize") ?? 8.0),
                    wallThicknessMM: max(1.0, action.double("wallThicknessMM", "wallThickness") ?? 1.8),
                    outerBorderMM: max(1.5, action.double("outerBorderMM", "outerBorder", "border") ?? 3.5),
                    isThrough: action.bool("isThrough", "through") ?? true,
                    depthMM: max(0.8, action.double("depthMM", "depth") ?? 3.0),
                    rotationDeg: action.double("rotationDeg", "rotation") ?? 0.0
                )
                DocumentOperations.updateNode(id: pid, in: &document.parts) { node in
                    node.honeycombs.append(att)
                }
                lastTouchedPartID = pid
                modified = true
                summaries.append("Added Honeycomb grid to \"\(eval.node.name)\"")

            case "add_text", "stamp_text":
                guard let pid = resolvePartID(action.string("target", "part")) else {
                    warnings.append("Skipped add_text: target part not found.")
                    continue
                }
                let evals = evaluator.evaluate(document: document)
                guard let eval = evals.first(where: { $0.partID == pid }) else { continue }
                let textStr = action.string("text", "label") ?? "ezy3D"
                let faceN = parseFaceNormal(action.string("face"))
                let basis = faceCenterAndBasis(for: eval, localNormal: faceN)
                let offU = action.double("offsetU", "u") ?? 0.0
                let offV = action.double("offsetV", "v") ?? 0.0
                let modeRaw = (action.string("mode") ?? "emboss").lowercased()
                let mode: TextStampMode = modeRaw.contains("engrave") ? .engrave : (modeRaw.contains("cut") ? .cutThrough : .emboss)
                let fontRaw = (action.string("fontStyle", "font") ?? "boldSans").lowercased()
                let font: TextFontStyle = fontRaw.contains("round") ? .rounded : (fontRaw.contains("mono") || fontRaw.contains("tech") ? .mono : (fontRaw.contains("serif") ? .serif : .boldSans))
                let customFont = action.string("fontName", "customFontName")

                let stamp = TextAttachment(
                    text: textStr,
                    fontStyle: font,
                    customFontName: customFont,
                    mode: mode,
                    sizeMM: max(3.0, action.double("sizeMM", "size") ?? 10.0),
                    depthMM: max(0.4, action.double("depthMM", "depth", "height") ?? 1.5),
                    rotationDeg: action.double("rotationDeg", "rotation") ?? 0.0,
                    surfacePoint: basis.center + basis.u * offU + basis.v * offV,
                    surfaceNormal: faceN
                )
                DocumentOperations.updateNode(id: pid, in: &document.parts) { node in
                    node.texts.append(stamp)
                }
                lastTouchedPartID = pid
                modified = true
                summaries.append("Stamped \(mode.displayName.lowercased()) text \"\(textStr)\" on \"\(eval.node.name)\"")

            case "add_standalone_text":
                let textStr = action.string("text", "label") ?? "ezy3D"
                let fontRaw = (action.string("fontStyle", "font") ?? "boldSans").lowercased()
                let font: TextFontStyle = fontRaw.contains("round") ? .rounded : (fontRaw.contains("mono") || fontRaw.contains("tech") ? .mono : (fontRaw.contains("serif") ? .serif : .boldSans))
                let customFont = action.string("fontName", "customFontName")
                let spec = Text3DSpec(
                    text: textStr,
                    fontStyle: font,
                    customFontName: customFont,
                    sizeMM: max(5.0, action.double("sizeMM", "size") ?? 18.0),
                    heightMM: max(0.8, action.double("heightMM", "height") ?? 4.0),
                    hasBackingPlate: action.bool("hasBackingPlate", "backingPlate") ?? true,
                    backingThicknessMM: max(0.8, action.double("backingThicknessMM") ?? 2.0)
                )
                var posXY = SIMD2<Double>.zero
                if let p3 = action.vec3("position") {
                    posXY = SIMD2(p3.x, p3.y)
                } else if case .array(let arr) = action.params["position"], arr.count >= 2,
                          let x = arr[0].doubleValue, let y = arr[1].doubleValue {
                    posXY = SIMD2(x, y)
                }
                let node = PartNode.makeStandaloneText(
                    spec: spec,
                    name: action.string("name"),
                    color: parseColor(action.string("color")) ?? nextPaletteColor(),
                    positionXY: posXY
                )
                document.parts.append(node)
                lastTouchedPartID = node.id
                currentSelectedParts = [node.id]
                modified = true
                summaries.append("Created 3D Text \"\(textStr)\"")

            case "pattern_part":
                guard let pid = resolvePartID(action.string("target", "part")) else {
                    warnings.append("Skipped pattern_part: target part not found.")
                    continue
                }
                let kind = (action.string("kind") ?? "linear").lowercased()
                if kind == "circular" || kind == "circle" || kind == "ring" {
                    let count = max(2, action.int("count") ?? 6)
                    let radius = max(3.0, action.double("radiusMM", "radius") ?? 28.0)
                    let rot = action.bool("rotateCopies") ?? true
                    let created = PatternOperations.createCircularPartPattern(partID: pid, count: count, radiusMM: radius, rotateCopies: rot, in: &document.parts)
                    if !created.isEmpty {
                        modified = true
                        summaries.append("Created \(count)-part circular pattern (R \(Int(radius)) mm)")
                    }
                } else {
                    let cx = max(1, action.int("countX") ?? 2)
                    let cy = max(1, action.int("countY") ?? 2)
                    let sx = max(2.0, action.double("spacingXMM", "spacingX") ?? 36.0)
                    let sy = max(2.0, action.double("spacingYMM", "spacingY") ?? 36.0)
                    let created = PatternOperations.createLinearPartPattern(partID: pid, countX: cx, countY: cy, spacingXMM: sx, spacingYMM: sy, in: &document.parts)
                    if !created.isEmpty {
                        modified = true
                        summaries.append("Created \(cx) × \(cy) part grid")
                    }
                }

            case "pattern_hole":
                guard let hid = resolveHoleID(target: action.string("target", "hole"), partTarget: action.string("partTarget", "part")) else {
                    warnings.append("Skipped pattern_hole: target hole not found.")
                    continue
                }
                let kind = (action.string("kind") ?? "circular").lowercased()
                if kind == "linear" || kind == "grid" {
                    let cu = max(1, action.int("countU", "countX") ?? 2)
                    let cv = max(1, action.int("countV", "countY") ?? 2)
                    let su = max(2.0, action.double("spacingUMM", "spacingU", "spacingX") ?? 16.0)
                    let sv = max(2.0, action.double("spacingVMM", "spacingV", "spacingY") ?? 16.0)
                    let created = PatternOperations.createLinearHolePattern(holeID: hid, countU: cu, countV: cv, spacingUMM: su, spacingVMM: sv, in: &document.parts)
                    if !created.isEmpty {
                        modified = true
                        summaries.append("Created \(cu) × \(cv) hole grid")
                    }
                } else {
                    let count = max(2, action.int("count") ?? 4)
                    let radius = max(2.0, action.double("radiusMM", "radius") ?? 12.0)
                    let created = PatternOperations.createCircularHolePattern(holeID: hid, count: count, radiusMM: radius, in: &document.parts)
                    if !created.isEmpty {
                        modified = true
                        summaries.append("Created \(count)-hole Bolt Circle (R \(Int(radius)) mm)")
                    }
                }

            case "boolean_op", "merge", "subtract":
                let opStr = (action.string("op") ?? action.type).lowercased()
                let rawTargets = action.stringArray("targets", "parts") ?? []
                let ids: [UUID]
                if rawTargets.count >= 2 {
                    ids = rawTargets.compactMap { resolvePartID($0) }
                } else if currentSelectedParts.count >= 2 {
                    ids = Array(currentSelectedParts)
                } else {
                    ids = []
                }
                guard ids.count >= 2 else {
                    warnings.append("Skipped \(action.type): need at least 2 valid parts.")
                    continue
                }
                let resultNode: PartNode?
                if opStr == "subtract" || opStr == "cut" || opStr == "difference" {
                    resultNode = DocumentOperations.subtractParts(baseID: ids[0], cutterIDs: Array(ids.dropFirst()), in: &document.parts)
                } else {
                    resultNode = DocumentOperations.mergeParts(ids: ids, in: &document.parts)
                }
                if let res = resultNode {
                    if let newName = action.string("newName", "name") {
                        DocumentOperations.updateNode(id: res.id, in: &document.parts) { $0.name = newName }
                    }
                    lastTouchedPartID = res.id
                    currentSelectedParts = [res.id]
                    modified = true
                    summaries.append(opStr == "subtract" ? "Subtracted parts non-destructively" : "Merged \(ids.count) parts")
                }

            case "mirror_part", "mirror":
                guard let pid = resolvePartID(action.string("target", "part")) else {
                    warnings.append("Skipped mirror_part: target not found.")
                    continue
                }
                let axisStr = (action.string("axis") ?? "x").lowercased()
                let axis: MirrorAxis = axisStr == "y" ? .y : (axisStr == "z" ? .z : .x)
                let makeCopy = action.bool("makeCopy", "copy") ?? true
                let evals = evaluator.evaluate(document: document)
                guard let eval = evals.first(where: { $0.partID == pid }) else { continue }
                if makeCopy {
                    if let twin = AlignMirrorOperations.mirrorCopyPart(partID: pid, axis: axis, evaluated: eval, evaluator: evaluator, in: &document.parts) {
                        lastTouchedPartID = twin.id
                        currentSelectedParts = [twin.id]
                        modified = true
                        summaries.append("Mirrored copy across \(axis.label)")
                    }
                } else {
                    AlignMirrorOperations.mirrorPartInPlace(partID: pid, axis: axis, evaluated: eval, evaluator: evaluator, in: &document.parts)
                    modified = true
                    summaries.append("Flipped part across \(axis.label)")
                }

            case "align_parts", "align":
                let rawTargets = action.stringArray("targets", "parts") ?? []
                let ids: Set<UUID> = rawTargets.count >= 2
                    ? Set(rawTargets.compactMap { resolvePartID($0) })
                    : (currentSelectedParts.count >= 2 ? currentSelectedParts : Set(document.parts.map(\.id)))
                guard ids.count >= 2 else { continue }
                let axisStr = (action.string("axis") ?? "x").lowercased()
                let axis: AlignAxis = axisStr == "y" ? .y : (axisStr == "z" ? .z : .x)
                let modeStr = (action.string("mode") ?? "center").lowercased()
                let mode: AlignMode = modeStr == "min" ? .min : (modeStr == "max" ? .max : .center)
                let evals = evaluator.evaluate(document: document)
                AlignMirrorOperations.alignParts(partIDs: ids, axis: axis, mode: mode, evaluatedParts: evals, in: &document.parts)
                modified = true
                summaries.append("Aligned \(ids.count) parts (\(axis.label) \(modeStr))")

            case "drop_to_bed":
                let targetRaw = (action.string("target") ?? "all").lowercased()
                let evals = evaluator.evaluate(document: document)
                let targetIDs: [UUID] = (targetRaw == "all")
                    ? document.parts.map(\.id)
                    : [resolvePartID(action.string("target"))].compactMap { $0 }
                for pid in targetIDs {
                    if let eval = evals.first(where: { $0.partID == pid }) {
                        DocumentOperations.dropToBed(partID: pid, evaluated: eval, in: &document.parts)
                        modified = true
                    }
                }
                if !targetIDs.isEmpty {
                    summaries.append("Dropped \(targetIDs.count) part\(targetIDs.count == 1 ? "" : "s") flat to Z = 0")
                }

            case "auto_pack":
                let evals = evaluator.evaluate(document: document)
                let gap = max(2.0, action.double("gapMM", "gap") ?? 6.0)
                let res = BedAutoPacker.packFlatOnBed(parts: &document.parts, evaluatedParts: evals, bed: document.printBed, bedCount: document.bedCount, gapMM: gap)
                if res.packedCount > 0 {
                    modified = true
                    summaries.append("Auto-packed \(res.packedCount) parts flat across \(document.bedCount) bed\(document.bedCount == 1 ? "" : "s")")
                }

            case "set_print_bed":
                if let pStr = action.string("preset")?.lowercased() {
                    let compact = pStr.replacingOccurrences(of: " ", with: "")
                    if let preset = PrintBedLibrary.allBeds().first(where: {
                        $0.id.lowercased() == pStr
                            || $0.name.lowercased().contains(pStr)
                            || $0.name.lowercased().replacingOccurrences(of: " ", with: "").contains(compact)
                    }) {
                        document.printBed = preset.spec
                        modified = true
                        summaries.append("Set print bed to \(preset.spec.name)")
                    }
                } else if let w = action.double("width"), let d = action.double("depth") {
                    let h = action.double("height") ?? 250.0
                    let name = action.string("name") ?? String(format: "%.0f × %.0f mm", w, d)
                    document.printBed = PrintBedSpec(name: name, width: max(50, w), depth: max(50, d), height: max(50, h))
                    modified = true
                    summaries.append("Set print bed to \(name)")
                }
                if let count = action.int("bedCount", "beds", "plates") {
                    let clamped = max(1, min(PrintBedSpec.maxBedCount, count))
                    document.bedCount = clamped
                    modified = true
                    summaries.append("Set active build plates to \(clamped) bed\(clamped == 1 ? "" : "s")")
                }

            case "add_gear", "create_gear", "gear":
                let styleRaw = (action.string("style", "gearStyle") ?? "spur").lowercased()
                let style: GearStyle
                if styleRaw.contains("herring") || styleRaw.contains("double") {
                    style = .herringbone
                } else if styleRaw.contains("helic") {
                    style = .helical
                } else {
                    style = .spur
                }

                let boreRaw = (action.string("boreStyle", "bore_style", "shaftStyle") ?? "round").lowercased()
                let boreStyle: GearBoreStyle
                if boreRaw == "none" || boreRaw == "solid" {
                    boreStyle = .none
                } else if boreRaw.contains("d") && boreRaw != "round" {
                    boreStyle = .dShaft
                } else if boreRaw.contains("hex") {
                    boreStyle = .hex
                } else {
                    boreStyle = .round
                }

                let spec = GearSpec(
                    teeth: action.int("teeth", "toothCount") ?? 20,
                    moduleMM: action.double("moduleMM", "module") ?? 2.0,
                    thicknessMM: action.double("thicknessMM", "thickness", "height") ?? 8.0,
                    pressureAngleDeg: action.double("pressureAngleDeg", "pressureAngle") ?? 20.0,
                    backlashMM: action.double("backlashMM", "backlash", "clearance") ?? 0.15,
                    style: style,
                    helixAngleDeg: action.double("helixAngleDeg", "helixAngle") ?? 22.0,
                    boreStyle: boreStyle,
                    boreDiameterMM: action.double("boreDiameterMM", "boreDiameter", "bore") ?? 5.2,
                    lightenHoles: action.bool("lightenHoles", "spokes") ?? false
                )
                var pos = SIMD3<Double>(0, 0, spec.thicknessMM * 0.5)
                if let p3 = action.vec3("position") {
                    pos = p3
                } else if case .array(let arr) = action.params["position"], arr.count == 2,
                          let px = arr[0].doubleValue, let py = arr[1].doubleValue {
                    pos = SIMD3<Double>(px, py, spec.thicknessMM * 0.5)
                } else {
                    if let px = action.double("x") { pos.x = px }
                    if let py = action.double("y") { pos.y = py }
                    if let pz = action.double("z") { pos.z = pz }
                }
                var node = PartNode.makeGear(
                    spec: spec,
                    name: action.string("name"),
                    color: parseColor(action.string("color")) ?? nextPaletteColor(),
                    positionXY: SIMD2(pos.x, pos.y)
                )
                node.transform.position = pos
                if let rot = action.vec3("rotationDeg", "rotation") { node.transform.rotationDeg = rot }
                document.parts.append(node)
                lastTouchedPartID = node.id
                currentSelectedParts = [node.id]
                currentSelectedHole = nil
                modified = true
                summaries.append(String(format: "Added %@ \"%@\" (%dT, M%.1f, Pitch Ø %.1f mm)", style.displayName, node.name, spec.teeth, spec.moduleMM, spec.pitchDiameterMM))

            case "make_meshing_gear", "add_mate_gear", "meshing_gear":
                guard let pid = resolvePartID(action.string("target", "part")) else {
                    warnings.append("Skipped make_meshing_gear: target gear not found.")
                    continue
                }
                let evals = evaluator.evaluate(document: document)
                guard let eval = evals.first(where: { $0.partID == pid }) else { continue }
                let mateTeeth = action.int("mateTeeth", "teeth") ?? 12
                let radClear = action.double("radialClearanceMM", "clearanceMM", "clearance") ?? 0.15
                let mateColor = parseColor(action.string("color", "mateColor")) ?? nextPaletteColor()
                guard let mate = GearBuilder.createMeshingMate(for: eval, mateTeeth: mateTeeth, radialClearanceMM: radClear, color: mateColor) else {
                    warnings.append("Target part \"\(eval.node.name)\" is not a parametric Gear.")
                    continue
                }
                document.parts.append(mate)
                lastTouchedPartID = mate.id
                currentSelectedParts = [mate.id]
                modified = true
                summaries.append("Added meshing mate \"\(mate.name)\" engaged with \"\(eval.node.name)\"")

            case "set_morpho", "morpho", "morph_part":
                guard let pid = resolvePartID(action.string("target", "part")) else {
                    warnings.append("Skipped set_morpho: target part not found.")
                    continue
                }
                let enabled = action.bool("enabled") ?? true
                let reset = action.bool("reset") ?? false
                var partName = "Part"
                var summaryDesc = ""

                DocumentOperations.updateNode(id: pid, in: &document.parts) { node in
                    partName = node.name
                    if !enabled || reset {
                        node.morpho = nil
                        summaryDesc = "Reset Morpho on \"\(node.name)\""
                        return
                    }
                    var spec = node.morpho ?? MorphoSpec()
                    if let presetRaw = action.string("preset")?.lowercased().replacingOccurrences(of: "_", with: "").replacingOccurrences(of: " ", with: "") {
                        if let match = MorphoPreset.allCases.first(where: {
                            $0.rawValue.lowercased() == presetRaw || $0.displayName.lowercased().replacingOccurrences(of: " ", with: "") == presetRaw
                        }) {
                            let existingStrokes = spec.sculptStrokes
                            spec = match.spec
                            spec.sculptStrokes = existingStrokes
                        }
                    }
                    if let v = action.double("twistDeg", "twist") { spec.twistDeg = max(-360, min(360, v)) }
                    if let v = action.double("taperPercent", "taper") { spec.taperPercent = max(-75, min(100, v)) }
                    if let v = action.double("bulgePercent", "bulge", "pinch") { spec.bulgePercent = max(-60, min(80, v)) }
                    if let v = action.double("bendDeg", "bend") { spec.bendDeg = max(-180, min(180, v)) }
                    if let v = action.double("waveAmplitudeMM", "waveAmp", "wave") { spec.waveAmplitudeMM = max(0, min(8, v)) }
                    if let v = action.int("waveFrequency", "waveFreq", "flutes", "ripples") { spec.waveFrequency = max(2, min(18, v)) }
                    if let wm = action.string("waveMode", "wave_mode")?.lowercased() {
                        if wm.contains("ripple") || wm.contains("horiz") { spec.waveMode = .horizontalRipples }
                        else if wm.contains("spiral") { spec.waveMode = .spiral }
                        else { spec.waveMode = .radialFlutes }
                    }
                    node.morpho = spec.isIdentity ? nil : spec
                    summaryDesc = spec.isIdentity ? "Reset Morpho on \"\(node.name)\"" : "Applied Morpho (\(spec.summaryLabel)) to \"\(node.name)\""
                }
                lastTouchedPartID = pid
                currentSelectedParts = [pid]
                modified = true
                summaries.append(summaryDesc.isEmpty ? "Updated Morpho on \"\(partName)\"" : summaryDesc)

            case "add_sweet_teeth", "sweet_teeth", "add_teeth":
                guard let pid = resolvePartID(action.string("target", "part")) else {
                    warnings.append("Skipped add_sweet_teeth: target part not found.")
                    continue
                }
                let evals = evaluator.evaluate(document: document)
                guard let eval = evals.first(where: { $0.partID == pid }) else { continue }
                let faceN = parseFaceNormal(action.string("face"))
                let basis = faceCenterAndBasis(for: eval, localNormal: faceN)
                let offU = action.double("offsetU", "u") ?? 0.0
                let offV = action.double("offsetV", "v") ?? 0.0
                let rotDeg = action.double("rotationDeg", "rotation") ?? 0.0

                let profRaw = (action.string("profile", "style", "kind") ?? "ratchet").lowercased()
                let profile: SweetTeethProfile
                if profRaw.contains("rack") || profRaw.contains("gear") { profile = .gearRack }
                else if profRaw.contains("grip") || profRaw.contains("knurl") || profRaw.contains("serr") { profile = .grip }
                else if profRaw.contains("sq") || profRaw.contains("belt") || profRaw.contains("detent") { profile = .square }
                else { profile = .ratchet }

                let modeRaw = (action.string("mode") ?? "raised").lowercased()
                let mode: SweetTeethMode = (modeRaw.contains("cut") || modeRaw.contains("recess") || modeRaw.contains("engrave")) ? .recessed : .raised

                let localBox = eval.hostLocalBoundingBox.isEmpty ? eval.boundingBox : eval.hostLocalBoundingBox
                let autoFit = SweetTeethBuilder.autoFitStripDimensions(hostLocalBBox: localBox, localNormal: faceN, rotationDeg: rotDeg)

                let pitch = action.double("pitchMM", "pitch") ?? (action.double("moduleMM", "module").map { $0 * Double.pi } ?? profile.defaultPitchMM)
                let height = action.double("toothHeightMM", "toothHeight", "height") ?? (action.double("moduleMM", "module").map { $0 * 2.25 } ?? profile.defaultHeightMM)
                let length = action.double("lengthMM", "length") ?? autoFit.lengthMM
                let width = action.double("stripWidthMM", "stripWidth", "width") ?? autoFit.stripWidthMM

                let att = SweetTeethAttachment(
                    name: action.string("name") ?? "\(profile.displayName) Teeth",
                    profile: profile,
                    mode: mode,
                    pitchMM: pitch,
                    toothHeightMM: height,
                    lengthMM: length,
                    stripWidthMM: width,
                    rotationDeg: rotDeg,
                    flipDirection: action.bool("flipDirection", "flip") ?? false,
                    surfacePoint: basis.center + basis.u * offU + basis.v * offV,
                    surfaceNormal: faceN
                )
                DocumentOperations.updateNode(id: pid, in: &document.parts) { node in
                    node.sweetTeeth.append(att)
                }
                lastTouchedPartID = pid
                currentSelectedParts = [pid]
                modified = true
                summaries.append("Added \(mode.displayName) \(profile.displayName) Sweet Teeth (\(att.toothCount) teeth) on \"\(eval.node.name)\"")

            case "add_zip_tie", "zip_tie":
                var posXY = SIMD2<Double>.zero
                if let p3 = action.vec3("position") {
                    posXY = SIMD2(p3.x, p3.y)
                } else if case .array(let arr) = action.params["position"], arr.count >= 2,
                          let x = arr[0].doubleValue, let y = arr[1].doubleValue {
                    posXY = SIMD2(x, y)
                }
                let node = PartNode.makeZipTie(
                    lengthMM: action.double("lengthMM", "length") ?? 110.0,
                    widthMM: action.double("widthMM", "width") ?? 8.0,
                    thicknessMM: action.double("thicknessMM", "thickness") ?? 1.6,
                    name: action.string("name") ?? "Zip-Tie Strap",
                    color: parseColor(action.string("color")) ?? nextPaletteColor(),
                    positionXY: posXY
                )
                document.parts.append(node)
                lastTouchedPartID = node.id
                currentSelectedParts = [node.id]
                modified = true
                summaries.append("Created 3D-printable \"\(node.name)\" with Ratchet Sweet Teeth")

            case "add_gear_rack", "gear_rack":
                var posXY = SIMD2<Double>.zero
                if let p3 = action.vec3("position") {
                    posXY = SIMD2(p3.x, p3.y)
                } else if case .array(let arr) = action.params["position"], arr.count >= 2,
                          let x = arr[0].doubleValue, let y = arr[1].doubleValue {
                    posXY = SIMD2(x, y)
                }
                let node = PartNode.makeGearRack(
                    moduleMM: action.double("moduleMM", "module") ?? 2.0,
                    teethCount: action.int("teethCount", "teeth") ?? 12,
                    barDepthMM: action.double("barDepthMM", "barDepth", "depth") ?? 9.0,
                    thicknessMM: action.double("thicknessMM", "thickness", "height") ?? 8.0,
                    name: action.string("name"),
                    color: parseColor(action.string("color")) ?? nextPaletteColor(),
                    positionXY: posXY
                )
                document.parts.append(node)
                lastTouchedPartID = node.id
                currentSelectedParts = [node.id]
                modified = true
                summaries.append("Created Linear \"\(node.name)\" flat on Z = 0")

            case "assemblo_mate", "mate_parts":
                guard let movingID = resolvePartID(action.string("moving", "partA", "part")),
                      let targetID = resolvePartID(action.string("target", "partB")),
                      movingID != targetID else {
                    warnings.append("Skipped assemblo_mate: need two distinct part names/IDs ('moving' and 'target').")
                    continue
                }
                let evals = evaluator.evaluate(document: document)
                guard let movingEval = evals.first(where: { $0.partID == movingID }),
                      let targetEval = evals.first(where: { $0.partID == targetID }),
                      let movingIdx = document.parts.firstIndex(where: { $0.id == movingID }) else { continue }

                let anchorsA = AssembloEngine.extractAnchors(for: movingEval)
                let anchorsB = AssembloEngine.extractAnchors(for: targetEval)

                let forcedKind: AssembloMateKind?
                switch (action.string("mateKind", "kind") ?? "auto").lowercased() {
                case "facetoface", "face", "flush": forcedKind = .faceToFace
                case "coaxialinsert", "insert", "pininhole", "coaxial": forcedKind = .coaxialInsert
                case "gearmesh", "gear": forcedKind = .gearMesh
                case "rackpinion", "rack": forcedKind = .rackPinion
                case "coaxialstack", "stack": forcedKind = .coaxialStack
                case "alignflush", "align": forcedKind = .alignFlush
                default: forcedKind = nil
                }

                func pickBestAnchor(_ anchors: [AssembloAnchor], faceStr: String?, preferredKind: AssembloMateKind?, isMoving: Bool) -> AssembloAnchor {
                    if let f = faceStr, !f.isEmpty {
                        let targetN = parseFaceNormal(f)
                        if let match = anchors.filter({ $0.kind == .face }).max(by: { simd_dot($0.worldNormal, targetN) < simd_dot($1.worldNormal, targetN) }) {
                            return match
                        }
                    }
                    if preferredKind == .gearMesh, let g = anchors.first(where: { $0.kind == .gearPitch }) { return g }
                    if preferredKind == .rackPinion {
                        if let r = anchors.first(where: { $0.kind == .rackStrip }) { return r }
                        if let g = anchors.first(where: { $0.kind == .gearPitch }) { return g }
                    }
                    if preferredKind == .coaxialInsert {
                        if isMoving, let s = anchors.first(where: { $0.kind == .shaftAxis }) { return s }
                        if let h = anchors.first(where: { $0.kind == .hole || $0.kind == .gearBore }) { return h }
                        if let s = anchors.first(where: { $0.kind == .shaftAxis }) { return s }
                    }
                    // Auto smart preference: rackStrip > gearPitch > shaftAxis (moving) / hole|gearBore (target) > face
                    if let r = anchors.first(where: { $0.kind == .rackStrip }) { return r }
                    if let g = anchors.first(where: { $0.kind == .gearPitch }) { return g }
                    if isMoving, let s = anchors.first(where: { $0.kind == .shaftAxis }) { return s }
                    if !isMoving, let h = anchors.first(where: { $0.kind == .hole || $0.kind == .gearBore }) { return h }
                    if let s = anchors.first(where: { $0.kind == .shaftAxis }) { return s }
                    if let h = anchors.first(where: { $0.kind == .hole || $0.kind == .gearBore }) { return h }
                    return anchors.first ?? AssembloAnchor(
                        id: "fallback",
                        partID: isMoving ? movingID : targetID,
                        partName: isMoving ? movingEval.node.name : targetEval.node.name,
                        kind: .face,
                        worldPoint: (isMoving ? movingEval : targetEval).boundingBox.center,
                        worldNormal: SIMD3<Double>(0, 0, isMoving ? -1 : 1)
                    )
                }

                let aA = pickBestAnchor(anchorsA, faceStr: action.string("movingFace"), preferredKind: forcedKind, isMoving: true)
                let aB = pickBestAnchor(anchorsB, faceStr: action.string("targetFace"), preferredKind: forcedKind, isMoving: false)
                let clr = action.double("clearanceMM", "clearance") ?? 0.20
                let flipped = action.bool("flipped") ?? false
                let spin = action.double("spinDeg", "rotationDeg") ?? 0.0

                let prev = AssembloEngine.computeSmartMate(
                    movingPart: movingEval,
                    anchorA: aA,
                    targetPart: targetEval,
                    anchorB: aB,
                    clearanceMM: clr,
                    flipped: flipped,
                    spinDeg: spin,
                    forcedKind: forcedKind
                )
                var finalTransform = prev.proposedTransform
                if action.bool("autoClear") == true {
                    let cleared = AssembloEngine.autoClearCollision(
                        movingPart: movingEval,
                        proposedTransform: finalTransform,
                        against: targetEval,
                        alongAxis: prev.clearanceAxis,
                        safetyMarginMM: max(0.15, clr)
                    )
                    finalTransform = cleared.transform
                }
                document.parts[movingIdx].transform = finalTransform
                document.isPrintLayoutActive = false
                lastTouchedPartID = movingID
                currentSelectedParts = [movingID]
                modified = true
                summaries.append("Assemblo \(prev.summary) (\(prev.detail))")

            case "assemblo_connector", "add_connector":
                guard let idA = resolvePartID(action.string("partA", "moving", "target")),
                      let idB = resolvePartID(action.string("partB", "partner")),
                      idA != idB else {
                    warnings.append("Skipped assemblo_connector: need two touching parts ('partA' and 'partB').")
                    continue
                }
                let evals = evaluator.evaluate(document: document)
                guard let evalA = evals.first(where: { $0.partID == idA }),
                      let evalB = evals.first(where: { $0.partID == idB }) else { continue }

                let kindStr = (action.string("kind", "connectorKind") ?? "alignmentPins").lowercased()
                let cKind: AssembloConnectorKind
                if kindStr.contains("magnet") { cKind = .magnetPockets }
                else if kindStr.contains("hex") { cKind = .hexKey }
                else if kindStr.contains("single") || kindStr.contains("center") { cKind = .singlePeg }
                else { cKind = .alignmentPins }

                let spec = AssembloConnectorSpec(
                    kind: cKind,
                    diameterMM: action.double("diameterMM", "diameter") ?? cKind.defaultDiameterMM,
                    lengthMM: action.double("lengthMM", "length", "depth") ?? cKind.defaultLengthMM,
                    clearanceMM: action.double("clearanceMM", "clearance") ?? 0.25
                )
                let midHit = FacePick(
                    partID: idA,
                    worldPoint: (evalA.boundingBox.center + evalB.boundingBox.center) * 0.5,
                    worldNormal: simd_normalize(evalB.boundingBox.center - evalA.boundingBox.center)
                )
                guard let prev = AssembloEngine.detectSeamConnectorPreview(hit: midHit, parts: [evalA, evalB], spec: spec) else {
                    warnings.append("Skipped assemblo_connector: \"\(evalA.node.name)\" and \"\(evalB.node.name)\" do not share a touching seam within 5 mm.")
                    continue
                }
                let msg = AssembloEngine.applyConnector(preview: prev, parts: &document.parts, evaluatedParts: evals)
                lastTouchedPartID = idA
                currentSelectedParts = [idA, idB]
                modified = true
                summaries.append(msg)

            case "assemblo_magic", "magic_assemble":
                let evals = evaluator.evaluate(document: document)
                let clr = action.double("clearanceMM", "clearance") ?? 0.22
                let suggestions = AssembloEngine.discoverMagicAssemblies(in: evals, clearanceMM: clr)
                if suggestions.isEmpty {
                    summaries.append("Assemblo Magic: all compatible parts are already assembled.")
                } else {
                    for s in suggestions {
                        if let idx = document.parts.firstIndex(where: { $0.id == s.movingPartID }) {
                            document.parts[idx].transform = s.proposedTransform
                            modified = true
                        }
                    }
                    document.isPrintLayoutActive = false
                    summaries.append("Assemblo Magic snapped \(suggestions.count) part\(suggestions.count == 1 ? "" : "s") together.")
                }

            case "assemblo_layout":
                let mode = (action.string("mode") ?? "printBed").lowercased()
                let evals = evaluator.evaluate(document: document)
                if mode == "savepose" || mode == "save" {
                    var snap: [String: Transform3D] = [:]
                    for p in document.parts { snap[p.id.uuidString] = p.transform }
                    document.assembledPoseSnapshots = snap
                    document.isPrintLayoutActive = false
                    modified = true
                    summaries.append("Saved Assembled Pose for \(snap.count) parts.")
                } else if mode == "assembled" || mode == "restore" {
                    var restored = 0
                    for idx in document.parts.indices {
                        if let saved = document.assembledPoseSnapshots[document.parts[idx].id.uuidString] {
                            document.parts[idx].transform = saved
                            restored += 1
                        }
                    }
                    document.isPrintLayoutActive = false
                    modified = true
                    summaries.append("Restored Assembled 3D Layout (\(restored) parts).")
                } else {
                    if !document.isPrintLayoutActive {
                        var snap: [String: Transform3D] = [:]
                        for p in document.parts { snap[p.id.uuidString] = p.transform }
                        document.assembledPoseSnapshots = snap
                    }
                    let res = BedAutoPacker.packFlatOnBed(parts: &document.parts, evaluatedParts: evals, bed: document.printBed, bedCount: document.bedCount, gapMM: 8.0)
                    document.isPrintLayoutActive = true
                    modified = true
                    summaries.append("Laid \(res.packedCount) parts flat on Z = 0 Print Bed (assembled pose saved).")
                }

            case "set_print_prep", "print_prep":
                let allIDs = document.parts.map(\.id)
                if let brimNames = action.stringArray("brimTargets") {
                    let ids = brimNames.compactMap { resolvePartID($0) }
                    document.printPrep.brimApplyToAll = false
                    document.printPrep.brimPartIDs = ids
                    document.printPrep.brim.isEnabled = !ids.isEmpty
                } else if let bEn = action.bool("brimEnabled", "brim") {
                    document.printPrep.setBrim(enabled: bEn, for: [], allPartIDs: allIDs)
                }
                if let bStyle = action.string("brimStyle")?.lowercased() {
                    document.printPrep.brim.style = bStyle.contains("ear") || bStyle.contains("mouse") ? .mouseEars : .outerBrim
                }
                if let bw = action.double("brimWidthMM", "brimWidth") {
                    document.printPrep.brim.widthMM = max(1.0, min(25.0, bw))
                }
                if let bt = action.double("brimThicknessMM", "brimHeightMM") {
                    document.printPrep.brim.thicknessMM = max(0.16, min(1.2, bt))
                }
                if let pg = action.double("peelGapMM", "brimGapMM") {
                    document.printPrep.brim.peelGapMM = max(0.0, min(1.0, pg))
                }
                if let ed = action.double("earDiameterMM") {
                    document.printPrep.brim.earDiameterMM = max(6.0, min(32.0, ed))
                }
                if let ih = action.bool("includeInnerHoles") {
                    document.printPrep.brim.includeInnerHoles = ih
                }
                if let supNames = action.stringArray("supportTargets") {
                    let ids = supNames.compactMap { resolvePartID($0) }
                    document.printPrep.supportApplyToAll = false
                    document.printPrep.supportPartIDs = ids
                    document.printPrep.supports.isEnabled = !ids.isEmpty
                } else if let sEn = action.bool("supportsEnabled", "supports") {
                    document.printPrep.setSupports(enabled: sEn, for: [], allPartIDs: allIDs)
                }
                if let sStyle = action.string("supportStyle")?.lowercased() {
                    document.printPrep.supports.style = sStyle.contains("tree") ? .tree : .pillars
                }
                if let pl = action.string("placement")?.lowercased() {
                    document.printPrep.supports.placement = pl.contains("bed") ? .bedOnly : .everywhere
                }
                if let ang = action.double("overhangAngleDeg", "angle") {
                    document.printPrep.supports.overhangAngleDeg = max(25.0, min(75.0, ang))
                }
                if let den = action.string("density")?.lowercased() {
                    if den.contains("light") { document.printPrep.supports.density = .light }
                    else if den.contains("dense") { document.printPrep.supports.density = .dense }
                    else { document.printPrep.supports.density = .normal }
                }
                if let zg = action.double("zGapMM", "zGap") {
                    document.printPrep.supports.zGapMM = max(0.05, min(0.60, zg))
                }
                let evals = evaluator.evaluate(document: document)
                let prep = PrintPrepEngine.evaluate(spec: document.printPrep, parts: evals)
                modified = true
                var partsDesc: [String] = []
                if document.printPrep.brim.isEnabled {
                    partsDesc.append("\(document.printPrep.brim.style.displayName) (\(Int(document.printPrep.brim.widthMM)) mm)")
                }
                if document.printPrep.supports.isEnabled {
                    partsDesc.append("\(prep.supportContactCount) \(document.printPrep.supports.style.displayName) Supports")
                }
                summaries.append(partsDesc.isEmpty
                    ? "Disabled Print Prep Brim & Supports"
                    : "Configured Print Prep: \(partsDesc.joined(separator: " + ")) (+\(String(format: "%.1f", prep.totalPrepGramsPLA)) g PLA)")

            case "smart_supports":
                let evals = evaluator.evaluate(document: document)
                let angle = action.double("overhangAngleDeg", "angle") ?? document.printPrep.supports.overhangAngleDeg
                let bridge = action.double("maxBridgeSpanMM", "bridgeSpanMM") ?? 13.5
                var plan = SmartSupportAnalyzer.analyzeScene(
                    parts: evals,
                    currentSpec: document.printPrep,
                    overhangAngleDeg: angle,
                    maxBridgeSpanMM: bridge
                )
                if let supStr = action.string("supportStyle")?.lowercased() {
                    plan.recommendedSupportStyle = supStr.contains("pillar") ? .pillars : .tree
                }
                if let brimStr = action.string("brimStyle")?.lowercased() {
                    plan.recommendedBrimStyle = (brimStr.contains("ear") || brimStr.contains("mouse")) ? .mouseEars : .outerBrim
                }
                if let brimNames = action.stringArray("brimTargets") {
                    plan.recommendedBrimPartIDs = brimNames.compactMap { resolvePartID($0) }
                }

                // Optional explicit custom pin coordinates [[x, y, z], ...] chosen directly by an AI agent!
                var customPinOverride: [ManualSupportPin]? = nil
                if case .array(let pinArr) = action.params["customPins"] {
                    var parsedPins: [ManualSupportPin] = []
                    for item in pinArr {
                        if case .array(let coords) = item, coords.count >= 3,
                           let x = coords[0].doubleValue,
                           let y = coords[1].doubleValue,
                           let z = coords[2].doubleValue,
                           let pin = PrintPrepEngine.makeManualPin(
                               at: SIMD3<Double>(x, y, z),
                               parts: evals,
                               spec: document.printPrep.supports
                           ) {
                            parsedPins.append(pin)
                        }
                    }
                    customPinOverride = parsedPins
                }

                let reorient = action.bool("applyReorientations", "reorient") ?? false
                let msg = SmartSupportAnalyzer.applyPlan(
                    plan,
                    to: &document,
                    evaluator: evaluator,
                    applyReorientations: reorient,
                    customPinsOverride: customPinOverride
                )
                modified = true
                summaries.append(msg)

            default:
                warnings.append("Ignored unknown action type \"\(action.type)\".")
            }
        }

        return AICADExecutionReport(
            appliedSummaries: summaries,
            warnings: warnings,
            selectedPartIDs: currentSelectedParts,
            selectedHoleID: currentSelectedHole,
            didModifyDocument: modified
        )
    }
}
