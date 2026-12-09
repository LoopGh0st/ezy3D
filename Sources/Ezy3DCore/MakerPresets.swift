import Foundation
import simd

// MARK: - Popular 3D Printer Bed Size Presets

public struct PrintBedPreset: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var subtitle: String
    public var spec: PrintBedSpec
    public var isCustom: Bool

    public init(
        id: String,
        name: String,
        subtitle: String,
        spec: PrintBedSpec,
        isCustom: Bool = false
    ) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.spec = spec
        self.isCustom = isCustom
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, subtitle, spec, isCustom
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        subtitle = try c.decode(String.self, forKey: .subtitle)
        spec = try c.decode(PrintBedSpec.self, forKey: .spec)
        isCustom = try c.decodeIfPresent(Bool.self, forKey: .isCustom) ?? false
    }

    public static let all: [PrintBedPreset] = [
        PrintBedPreset(
            id: "a1mini",
            name: "Bambu A1 mini",
            subtitle: "180 × 180 × 180 mm",
            spec: PrintBedSpec(name: "A1 mini · 180 × 180 mm", width: 180, depth: 180, height: 180)
        ),
        PrintBedPreset(
            id: "ender3",
            name: "Creality Ender 3 / K1",
            subtitle: "220 × 220 × 250 mm",
            spec: PrintBedSpec(name: "220 × 220 mm", width: 220, depth: 220, height: 250)
        ),
        PrintBedPreset(
            id: "prusamk4",
            name: "Prusa MK4 / Core One",
            subtitle: "250 × 210 × 220 mm",
            spec: PrintBedSpec(name: "Prusa · 250 × 210 mm", width: 250, depth: 210, height: 220)
        ),
        PrintBedPreset(
            id: "bambu256",
            name: "Bambu X1C / P1S / A1",
            subtitle: "256 × 256 × 256 mm",
            spec: PrintBedSpec(name: "Bambu · 256 × 256 mm", width: 256, depth: 256, height: 256)
        ),
        PrintBedPreset(
            id: "voron300",
            name: "Creality K2 Pro / Voron 300",
            subtitle: "300 × 300 × 300 mm",
            spec: PrintBedSpec(name: "K2 Pro · 300 × 300 mm", width: 300, depth: 300, height: 300)
        ),
        PrintBedPreset(
            id: "voron350",
            name: "Creality K2 Plus / Voron 350",
            subtitle: "350 × 350 × 350 mm",
            spec: PrintBedSpec(name: "K2 Plus · 350 × 350 mm", width: 350, depth: 350, height: 350)
        )
    ]
}

// MARK: - Persistent Printer Bed Preferences & Custom Printer Beds Library

public enum PrintBedLibrary {
    public static let lastBedKey = "ezy3d.lastPrintBed.v1"
    public static let customBedsKey = "ezy3d.customPrintBeds.v1"

    /// Returns the last printer bed selected by the user (or `.standard220` if none saved yet).
    public static func lastSelectedBed(defaults: UserDefaults = .standard) -> PrintBedSpec {
        guard let data = defaults.data(forKey: lastBedKey),
              let decoded = try? JSONDecoder().decode(PrintBedSpec.self, from: data),
              decoded.width >= 50.0, decoded.depth >= 50.0, decoded.height >= 50.0 else {
            return .standard220
        }
        return decoded
    }

    /// Saves the user's active printer bed so new documents and app launches open on it automatically.
    public static func saveLastSelectedBed(_ spec: PrintBedSpec, defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(spec) {
            defaults.set(data, forKey: lastBedKey)
        }
    }

    /// Loads all user-created custom printer beds.
    public static func customBeds(defaults: UserDefaults = .standard) -> [PrintBedPreset] {
        guard let data = defaults.data(forKey: customBedsKey),
              let decoded = try? JSONDecoder().decode([PrintBedPreset].self, from: data) else {
            return []
        }
        return decoded
    }

    /// Persists the list of user-created custom printer beds.
    public static func saveCustomBeds(_ beds: [PrintBedPreset], defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(beds) {
            defaults.set(data, forKey: customBedsKey)
        }
    }

    /// Returns built-in printer presets followed by all saved custom beds.
    public static func allBeds(defaults: UserDefaults = .standard) -> [PrintBedPreset] {
        PrintBedPreset.all + customBeds(defaults: defaults)
    }

    /// Creates, validates, and persists a new custom printer bed preset.
    @discardableResult
    public static func addCustomBed(
        name: String,
        width: Double,
        depth: Double,
        height: Double,
        defaults: UserDefaults = .standard
    ) -> PrintBedPreset {
        let w = max(50.0, min(1000.0, width.rounded()))
        let d = max(50.0, min(1000.0, depth.rounded()))
        let h = max(50.0, min(1000.0, height.rounded()))
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayName = trimmed.isEmpty ? "Custom \(Int(w)) × \(Int(d))" : trimmed
        let subtitle = "\(Int(w)) × \(Int(d)) × \(Int(h)) mm"
        let specName = "\(displayName) · \(Int(w)) × \(Int(d)) mm"
        let preset = PrintBedPreset(
            id: "custom_\(UUID().uuidString)",
            name: displayName,
            subtitle: subtitle,
            spec: PrintBedSpec(name: specName, width: w, depth: d, height: h),
            isCustom: true
        )
        var list = customBeds(defaults: defaults)
        list.append(preset)
        saveCustomBeds(list, defaults: defaults)
        return preset
    }

    /// Deletes a custom printer bed preset by ID.
    public static func deleteCustomBed(id: String, defaults: UserDefaults = .standard) {
        var list = customBeds(defaults: defaults)
        list.removeAll { $0.id == id }
        saveCustomBeds(list, defaults: defaults)
    }
}

// MARK: - Real-World 3D-Printing Maker Cutout Presets (Magnets, Heat-Set Inserts, Ports)

public enum MakerCutoutCategory: String, CaseIterable, Identifiable, Sendable {
    case magnets
    case heatSetInserts
    case portsAndMounting

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .magnets:          return "Press-Fit Magnets (+0.15 mm)"
        case .heatSetInserts:   return "Brass Heat-Set Inserts"
        case .portsAndMounting: return "Ports & Hardware Slots"
        }
    }
}

public struct MakerCutoutPreset: Identifiable, Equatable, Sendable {
    public var id: String
    public var category: MakerCutoutCategory
    public var name: String
    public var detail: String
    public var shape: HoleShape
    public var diameterMM: Double
    public var secondarySizeMM: Double
    public var isThrough: Bool
    public var depthMM: Double

    /// Applies this tested 3D-printing hardware cutout preset to `hole` cleanly.
    public func apply(to hole: inout HoleSpec) {
        hole.name = name
        hole.shape = shape
        hole.diameter = diameterMM
        hole.secondarySize = secondarySizeMM
        hole.isThrough = isThrough
        if !isThrough {
            hole.depth = depthMM
        }
        hole.isThreaded = false
        hole.counterboreEnabled = false
    }

    public static let all: [MakerCutoutPreset] = [
        // Press-fit round neodymium magnet pockets (+0.15 mm diametral press clearance, +0.2 mm depth)
        MakerCutoutPreset(
            id: "mag_6x2", category: .magnets,
            name: "6×2 mm Magnet", detail: "Ø 6.15 × 2.2 mm pocket",
            shape: .circle, diameterMM: 6.15, secondarySizeMM: 6.15, isThrough: false, depthMM: 2.2
        ),
        MakerCutoutPreset(
            id: "mag_6x3", category: .magnets,
            name: "6×3 mm Magnet", detail: "Ø 6.15 × 3.2 mm pocket",
            shape: .circle, diameterMM: 6.15, secondarySizeMM: 6.15, isThrough: false, depthMM: 3.2
        ),
        MakerCutoutPreset(
            id: "mag_8x3", category: .magnets,
            name: "8×3 mm Magnet", detail: "Ø 8.15 × 3.2 mm pocket",
            shape: .circle, diameterMM: 8.15, secondarySizeMM: 8.15, isThrough: false, depthMM: 3.2
        ),
        MakerCutoutPreset(
            id: "mag_10x3", category: .magnets,
            name: "10×3 mm Magnet", detail: "Ø 10.15 × 3.2 mm pocket",
            shape: .circle, diameterMM: 10.15, secondarySizeMM: 10.15, isThrough: false, depthMM: 3.2
        ),

        // CNC Kitchen / Voron standard brass heat-set threaded insert bores
        MakerCutoutPreset(
            id: "hsi_m2", category: .heatSetInserts,
            name: "M2 Heat-Set Insert", detail: "Ø 3.2 × 4.5 mm blind",
            shape: .circle, diameterMM: 3.2, secondarySizeMM: 3.2, isThrough: false, depthMM: 4.5
        ),
        MakerCutoutPreset(
            id: "hsi_m3", category: .heatSetInserts,
            name: "M3 Heat-Set Insert", detail: "Ø 4.0 × 6.2 mm blind",
            shape: .circle, diameterMM: 4.0, secondarySizeMM: 4.0, isThrough: false, depthMM: 6.2
        ),
        MakerCutoutPreset(
            id: "hsi_m4", category: .heatSetInserts,
            name: "M4 Heat-Set Insert", detail: "Ø 5.6 × 8.5 mm blind",
            shape: .circle, diameterMM: 5.6, secondarySizeMM: 5.6, isThrough: false, depthMM: 8.5
        ),
        MakerCutoutPreset(
            id: "hsi_m5", category: .heatSetInserts,
            name: "M5 Heat-Set Insert", detail: "Ø 6.4 × 10.0 mm blind",
            shape: .circle, diameterMM: 6.4, secondarySizeMM: 6.4, isThrough: false, depthMM: 10.0
        ),

        // Everyday Electronics & Mounting Cutouts
        MakerCutoutPreset(
            id: "port_usbc", category: .portsAndMounting,
            name: "USB-C Port", detail: "3.8 × 9.6 mm rounded slot",
            shape: .slot, diameterMM: 3.8, secondarySizeMM: 9.6, isThrough: true, depthMM: 6.0
        ),
        MakerCutoutPreset(
            id: "port_microsd", category: .portsAndMounting,
            name: "microSD Slot", detail: "2.2 × 12.2 mm slot",
            shape: .square, diameterMM: 12.2, secondarySizeMM: 2.2, isThrough: true, depthMM: 6.0
        ),
        MakerCutoutPreset(
            id: "mount_keychain", category: .portsAndMounting,
            name: "Keychain Ring", detail: "Ø 4.5 mm through-hole",
            shape: .circle, diameterMM: 4.5, secondarySizeMM: 4.5, isThrough: true, depthMM: 6.0
        ),
        MakerCutoutPreset(
            id: "mount_ziptie", category: .portsAndMounting,
            name: "Zip-Tie Slot", detail: "2.5 × 5.5 mm pass-through",
            shape: .square, diameterMM: 5.5, secondarySizeMM: 2.5, isThrough: true, depthMM: 6.0
        )
    ]

    public static func presets(in category: MakerCutoutCategory) -> [MakerCutoutPreset] {
        all.filter { $0.category == category }
    }
}

// MARK: - Auto-Pack Parts Flat on Print Bed

public enum BedAutoPacker {
    /// Grounds every visible part flat to `Z = 0` and arranges them cleanly in non-overlapping rows
    /// centered across `1...bedCount` side-by-side print beds with `gapMM` spacing between bounding boxes.
    /// Returns the number of arranged parts and whether the entire packed layout fits inside the available beds.
    @discardableResult
    public static func packFlatOnBed(
        parts: inout [PartNode],
        evaluatedParts: [EvaluatedPart],
        bed: PrintBedSpec,
        bedCount: Int = 1,
        gapMM: Double = 6.0
    ) -> (packedCount: Int, fitsOnBed: Bool) {
        struct Item {
            var id: UUID
            var box: BoundingBox3D
            var width: Double
            var depth: Double
        }
        struct Placement {
            var id: UUID
            var oldBox: BoundingBox3D
            var plateIdx: Int
            var localMinX: Double
            var localMinY: Double
        }

        let plateCount = max(1, min(PrintBedSpec.maxBedCount, bedCount))
        let gap = max(2.0, gapMM)
        var items: [Item] = []
        for eval in evaluatedParts where !eval.boundingBox.isEmpty {
            let sz = eval.boundingBox.size
            items.append(Item(id: eval.partID, box: eval.boundingBox, width: sz.x, depth: sz.y))
        }
        guard !items.isEmpty else { return (0, true) }

        // Sort tallest-depth first for compact shelf packing
        items.sort { ($0.depth, $0.width) > ($1.depth, $1.width) }

        let usableW = max(bed.width - gap * 2.0, 20.0)
        let usableD = max(bed.depth - gap * 2.0, 20.0)

        var platePlacements: [[Placement]] = Array(repeating: [], count: plateCount)
        var plateMaxX: [Double] = Array(repeating: 0.0, count: plateCount)
        var plateMaxY: [Double] = Array(repeating: 0.0, count: plateCount)

        var plateIdx = 0
        var curX = 0.0
        var curY = 0.0
        var rowHeight = 0.0

        for item in items {
            // Would placing this item start a new row?
            var nextX = curX
            var nextY = curY
            var nextRowH = rowHeight

            if curX > 0 && curX + item.width > usableW {
                nextX = 0.0
                nextY = curY + rowHeight + gap
                nextRowH = 0.0
            }

            // If this plate already has parts and adding `item` overflows this plate's depth, spill onto the next plate!
            if !platePlacements[plateIdx].isEmpty &&
               (nextY + item.depth > usableD || (nextX > 0 && nextX + item.width > usableW)) &&
               plateIdx + 1 < plateCount {
                plateIdx += 1
                nextX = 0.0
                nextY = 0.0
                nextRowH = 0.0
            }

            platePlacements[plateIdx].append(Placement(
                id: item.id,
                oldBox: item.box,
                plateIdx: plateIdx,
                localMinX: nextX,
                localMinY: nextY
            ))
            plateMaxX[plateIdx] = max(plateMaxX[plateIdx], nextX + item.width)
            plateMaxY[plateIdx] = max(plateMaxY[plateIdx], nextY + item.depth)
            curX = nextX + item.width + gap
            curY = nextY
            rowHeight = max(nextRowH, item.depth)
        }

        var allFit = true
        var packedTotal = 0

        for pIdx in 0..<plateCount {
            let group = platePlacements[pIdx]
            guard !group.isEmpty else { continue }
            let centerXY = bed.plateCenterXY(index: pIdx)
            let offsetX = centerXY.x - plateMaxX[pIdx] * 0.5
            let offsetY = centerXY.y - plateMaxY[pIdx] * 0.5

            if plateMaxX[pIdx] > bed.width + 0.2 || plateMaxY[pIdx] > bed.depth + 0.2 {
                allFit = false
            }

            for p in group {
                let desiredMinX = p.localMinX + offsetX
                let desiredMinY = p.localMinY + offsetY
                let dx = desiredMinX - p.oldBox.min.x
                let dy = desiredMinY - p.oldBox.min.y
                let dz = -p.oldBox.min.z // Ground flush onto Z = 0!
                if p.oldBox.size.z > bed.height + 0.2 {
                    allFit = false
                }
                DocumentOperations.updateNode(id: p.id, in: &parts) { node in
                    node.transform.position += SIMD3<Double>(dx, dy, dz)
                }
                packedTotal += 1
            }
        }

        return (packedTotal, allFit)
    }
}
