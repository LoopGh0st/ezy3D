import Foundation
import simd

public enum ShellBevelOperations {
    /// Applies a non-destructive 45° edge chamfer to the top and/or bottom perimeter edges of `localSolid`.
    public static func applyBevel(_ spec: EdgeBevelSpec, to localSolid: ManifoldSolid) -> ManifoldSolid {
        guard !localSolid.isEmpty, (spec.applyTop || spec.applyBottom), spec.sizeMM >= 0.15 else {
            return localSolid
        }
        let result = localSolid.beveledZ(
            chamferSize: spec.sizeMM,
            applyTop: spec.applyTop,
            applyBottom: spec.applyBottom
        )
        return result.isEmpty ? localSolid : result
    }

    /// Hollows `localSolid` cleanly into an enclosure/tray (or closed cavity) with exact wall & floor thickness.
    public static func applyShell(_ spec: ShellSpec, to localSolid: ManifoldSolid) -> ManifoldSolid {
        guard !localSolid.isEmpty else { return localSolid }
        let n = spec.openFace.localNormal
        let frame = simd_double4x4.aligningPositiveZ(to: n)
        let toFace = frame.inverse
        let inFace = localSolid.transformed(by: toFace)
        let shelled = inFace.shelled(
            wallThickness: spec.wallThicknessMM,
            floorThickness: spec.floorThicknessMM,
            isClosed: spec.openFace == .closed
        )
        guard !shelled.isEmpty else { return localSolid }
        return shelled.transformed(by: frame)
    }

    /// Generates a 100% watertight, support-free matching snap/drop-in lid for any hollowed enclosure
    /// (Boxes, Rounded Boxes, Cylinders, Hexes, Booleans, or Imported STLs), resting flat upside-down on Z = 0!
    public static func createMatchingLid(
        for evaluated: EvaluatedPart,
        lidThicknessMM: Double = 2.4,
        lipDepthMM: Double = 3.5,
        clearanceMM: Double = 0.25,
        color: PartColor? = nil,
        spawnXY: SIMD2<Double>? = nil
    ) -> PartNode? {
        guard let shell = evaluated.node.shell, shell.openFace != .closed else { return nil }
        guard !evaluated.solid.isEmpty else { return nil }

        // Transform evaluated world solid into the open-face frame where +Z points out of the opening
        let worldNormal = simd_normalize(evaluated.node.transform.matrix.transformDirection(shell.openFace.localNormal))
        let toFace = simd_double4x4.aligningPositiveZ(to: worldNormal).inverse
        let inFace = evaluated.solid.transformed(by: toFace)

        let lidSolid = inFace.matchingLid(
            wallThickness: shell.wallThicknessMM,
            lidThickness: lidThicknessMM,
            lipDepth: lipDepthMM,
            clearance: clearanceMM
        )
        guard !lidSolid.isEmpty, lidSolid.isValid else { return nil }

        let mesh = lidSolid.extractExportMesh()
        guard !mesh.indices.isEmpty else { return nil }
        var flatPositions: [Float] = []
        flatPositions.reserveCapacity(mesh.positions.count * 3)
        for p in mesh.positions {
            flatPositions.append(p.x)
            flatPositions.append(p.y)
            flatPositions.append(p.z)
        }

        let bbox = lidSolid.boundingBox
        let lidSize = bbox.size
        let box = evaluated.boundingBox
        let posXY = spawnXY ?? SIMD2<Double>(box.max.x + lidSize.x * 0.5 + 8.0, box.center.y)

        return PartNode(
            name: "\(evaluated.node.name) Lid",
            color: color ?? evaluated.node.color,
            transform: Transform3D(position: SIMD3<Double>(posXY.x, posXY.y, lidSize.z * 0.5)),
            content: .importedMesh(ImportedMeshData(
                sourceFileName: "\(evaluated.node.name)_Lid",
                positions: flatPositions,
                indices: mesh.indices
            ))
        )
    }
}
