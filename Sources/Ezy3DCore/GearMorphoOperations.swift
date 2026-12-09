import Foundation
import simd

/// Builds precision 3D-printable involute gears (Spur, Helical, Herringbone) and auto-meshed mate gears.
public enum GearBuilder {
    public static func buildSolid(spec: GearSpec) -> ManifoldSolid {
        ManifoldSolid.gear(
            teeth: spec.teeth,
            moduleMM: spec.moduleMM,
            thickness: spec.thicknessMM,
            pressureAngleDeg: spec.pressureAngleDeg,
            backlashMM: spec.backlashMM,
            style: spec.style.kernelCode,
            helixAngleDeg: spec.helixAngleDeg,
            boreStyle: spec.boreStyle.kernelCode,
            boreDiameter: spec.boreDiameterMM,
            lightenHoles: spec.lightenHoles
        )
    }

    /// Exact center-to-center meshing pitch distance for two gears sharing `moduleMM` plus optional radial print clearance.
    public static func meshingCenterDistanceMM(
        teethA: Int,
        teethB: Int,
        moduleMM: Double,
        radialClearanceMM: Double = 0.15
    ) -> Double {
        0.5 * moduleMM * Double(teethA + teethB) + max(0.0, radialClearanceMM)
    }

    /// Generates a perfectly meshed mating gear beside `evaluated` along its local `+X` axis:
    /// - Identical `moduleMM`, `thicknessMM`, `pressureAngleDeg`, `backlashMM`, and `style`
    /// - Opposite `helixAngleDeg` sign for Helical & Herringbone gears so angled flanks interlock cleanly across every Z layer!
    /// - Exact tooth-valley phase rotation (`rotZ`) so Gear B's valley meets Gear A's `+X` tooth peak with zero collision!
    public static func createMeshingMate(
        for evaluated: EvaluatedPart,
        mateTeeth: Int,
        radialClearanceMM: Double = 0.15,
        color: PartColor = .studioBlue
    ) -> PartNode? {
        guard case .gear(let specA) = evaluated.node.content else { return nil }
        let clampedTeethB = max(6, min(120, mateTeeth))

        var specB = specA
        specB.teeth = clampedTeethB
        if specA.style != .spur {
            specB.helixAngleDeg = -specA.helixAngleDeg
        }
        // Keep bore safely inside the mate gear's root circle if the mate is smaller
        let maxSafeBoreB = max(0.0, specB.rootDiameterMM - 2.6)
        if specB.boreDiameterMM > maxSafeBoreB {
            specB.boreDiameterMM = maxSafeBoreB >= 2.0 ? maxSafeBoreB : 0.0
            if specB.boreDiameterMM < 1.5 {
                specB.boreStyle = .none
            }
        }

        // Exact center-to-center distance along Gear A's local +X direction (rotated by Gear A's transform)
        let centerDist = meshingCenterDistanceMM(
            teethA: specA.teeth,
            teethB: clampedTeethB,
            moduleMM: specA.moduleMM,
            radialClearanceMM: radialClearanceMM
        )
        let worldDirX = evaluated.node.transform.matrix.transformDirection(SIMD3<Double>(1, 0, 0))
        let unitX = simd_length(worldDirX) > 1e-6 ? simd_normalize(worldDirX) : SIMD3<Double>(1, 0, 0)

        var mateTransform = evaluated.node.transform
        mateTransform.position = evaluated.node.transform.position + unitX * centerDist

        // Gear A has tooth #0 centered at local angle 0° (+X).
        // Gear B's contact side is at local angle 180° (-X):
        // - If N2 is even, local 180° has tooth #(N2/2), so rotate by +180°/N2 to place a valley directly at 180°!
        // - If N2 is odd, local 180° is ALREADY the exact midpoint of a valley, so phase offset is 0°!
        let phaseOffsetDeg = (clampedTeethB % 2 == 0) ? (180.0 / Double(clampedTeethB)) : 0.0
        mateTransform.rotationDeg.z += phaseOffsetDeg

        let styleTag = specB.style == .spur ? "Gear" : "\(specB.style.displayName) Gear"
        return PartNode(
            name: "\(styleTag) \(clampedTeethB)T (Mate)",
            color: color,
            transform: mateTransform,
            content: .gear(specB)
        )
    }
}

/// Applies non-destructive Morpho organic deformations and 3D clay sculpt strokes in local part space.
public enum MorphoBuilder {
    public static func apply(_ spec: MorphoSpec, to localSolid: ManifoldSolid) -> ManifoldSolid {
        guard !localSolid.isEmpty, !spec.isIdentity else { return localSolid }

        var flatStrokes: [Double] = []
        if !spec.sculptStrokes.isEmpty {
            flatStrokes.reserveCapacity(spec.sculptStrokes.count * 8)
            for s in spec.sculptStrokes {
                let d = simd_length(s.localDirection) > 1e-6 ? simd_normalize(s.localDirection) : SIMD3<Double>(0, 0, 1)
                flatStrokes.append(s.localCenter.x)
                flatStrokes.append(s.localCenter.y)
                flatStrokes.append(s.localCenter.z)
                flatStrokes.append(d.x)
                flatStrokes.append(d.y)
                flatStrokes.append(d.z)
                flatStrokes.append(s.radiusMM)
                flatStrokes.append(s.strengthMM)
            }
        }

        return localSolid.morphed(
            twistDeg: spec.twistDeg,
            taperRatio: spec.taperPercent / 100.0,
            bulgeRatio: spec.bulgePercent / 100.0,
            bendDeg: spec.bendDeg,
            waveAmp: spec.waveAmplitudeMM,
            waveFreq: Double(spec.waveFrequency),
            waveMode: spec.waveMode.kernelCode,
            sculptFlatDoubles: flatStrokes
        )
    }
}
