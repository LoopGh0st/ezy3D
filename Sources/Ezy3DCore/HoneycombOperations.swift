import Foundation
import simd

public enum HoneycombBuilder {
    /// Builds a guaranteed-watertight hexagonal honeycomb cutter solid in `hostLocalSolid`'s coordinate frame.
    /// Automatically conforms to any object silhouette (Box, Rounded Box, Cylinder, Hex, Cut half, Merged L-bracket)
    /// and preserves a solid `outerBorderMM` perimeter AND protective ring around every existing screw hole!
    public static func buildCutter(
        attachment: HoneycombAttachment,
        hostLocalSolid: ManifoldSolid
    ) -> ManifoldSolid {
        guard !hostLocalSolid.isEmpty else { return .empty() }

        let n = simd_length(attachment.surfaceNormal) > 1e-6
            ? simd_normalize(attachment.surfaceNormal)
            : SIMD3<Double>(0, 0, 1)

        // Transform host solid into face-aligned frame: origin at `surfacePoint`, outward face normal along `+Z`
        let frame = Text3DBuilder.surfaceReadingFrame(for: n)
        let faceToLocal = simd_double4x4.translation(attachment.surfacePoint) * frame
        let localToFace = faceToLocal.inverse

        let hostInFace = hostLocalSolid.transformed(by: localToFace)
        let faceBBox = hostInFace.boundingBox
        guard !faceBBox.isEmpty else { return .empty() }

        // Entry surface sits near z = 0 (clamp to actual top of solid in case face was slightly offset)
        let topZ = min(0.0, faceBBox.max.z)
        let bottomOfSolidZ = faceBBox.min.z
        let thickness = max(0.1, topZ - bottomOfSolidZ)

        let sampleTopZ = topZ
        let sampleBotZ: Double
        let extrudeMinZ: Double
        let extrudeMaxZ: Double

        if attachment.isThrough {
            sampleBotZ = bottomOfSolidZ
            extrudeMinZ = bottomOfSolidZ - 1.5
            extrudeMaxZ = faceBBox.max.z + 1.5
        } else {
            let cutDepth = min(thickness - 0.4, max(0.4, attachment.depthMM))
            guard cutDepth >= 0.4 else { return .empty() }
            sampleBotZ = topZ - cutDepth
            extrudeMinZ = topZ - cutDepth
            extrudeMaxZ = topZ + 1.2
        }

        let cutterInFace = hostInFace.honeycombCutter(
            sampleTopZ: sampleTopZ,
            sampleBottomZ: sampleBotZ,
            extrudeMinZ: extrudeMinZ,
            extrudeMaxZ: extrudeMaxZ,
            cellSize: attachment.cellSizeMM,
            wallThickness: attachment.wallThicknessMM,
            outerBorder: attachment.outerBorderMM,
            rotationDeg: attachment.rotationDeg
        )
        guard !cutterInFace.isEmpty else { return .empty() }
        return cutterInFace.transformed(by: faceToLocal)
    }

    /// Subtracts the honeycomb grid from `localSolid` cleanly.
    public static func apply(
        attachment: HoneycombAttachment,
        to localSolid: ManifoldSolid
    ) -> ManifoldSolid {
        guard !localSolid.isEmpty else { return localSolid }
        let cutter = buildCutter(attachment: attachment, hostLocalSolid: localSolid)
        guard !cutter.isEmpty else { return localSolid }
        return localSolid.subtracting(cutter)
    }

    /// Builds a live world-space X-ray preview mesh showing the exact hexagonal cells that will be cut out!
    public static func buildHoverPreview(
        attachment: HoneycombAttachment,
        hostPart: EvaluatedPart
    ) -> (mesh: RenderMesh, estimatedSavingsPercent: Double) {
        let localSolid = hostPart.solid.transformed(by: hostPart.node.transform.inverseMatrix)
        guard !localSolid.isEmpty else { return (.empty, 0.0) }
        let cutterLocal = buildCutter(attachment: attachment, hostLocalSolid: localSolid)
        guard !cutterLocal.isEmpty else { return (.empty, 0.0) }

        let cutterWorld = cutterLocal.transformed(by: hostPart.node.transform.matrix)
        let hostVol = max(1e-6, hostPart.volumeMM3)
        let cutVol = hostPart.solid.intersecting(cutterWorld).volume
        let pct = min(99.0, max(0.0, (cutVol / hostVol) * 100.0))

        return (
            mesh: cutterWorld.extractRenderMesh(sharpAngleDeg: 42.0, creaseAngleDeg: 28.0),
            estimatedSavingsPercent: pct
        )
    }
}
