import Foundation
import simd

public struct PrintabilityReport: Equatable, Sendable {
    public var totalSurfaceAreaMM2: Double
    public var overhangAreaMM2: Double
    public var overhangPercent: Double
    public var totalVolumeCM3: Double
    public var estimatedPLAGrams: Double
    public var floatingPartCount: Int
    public var allWatertight: Bool
    public var fitsOnBed: Bool
    public var thresholdDeg: Double

    public var needsSupports: Bool {
        overhangAreaMM2 > 4.0 && overhangPercent >= 0.4
    }

    public static let empty = PrintabilityReport(
        totalSurfaceAreaMM2: 0,
        overhangAreaMM2: 0,
        overhangPercent: 0,
        totalVolumeCM3: 0,
        estimatedPLAGrams: 0,
        floatingPartCount: 0,
        allWatertight: true,
        fitsOnBed: true,
        thresholdDeg: 45.0
    )
}

public enum PrintabilityAnalyzer {
    /// Analyzes evaluated parts in < 1 ms using their world-space render meshes to compute
    /// exact floating overhang surface area (> thresholdDeg from vertical, above Z = 0.2 mm),
    /// bed-fit checks, floating-part checks, and estimated PLA filament consumption.
    public static func analyze(
        parts: [EvaluatedPart],
        bed: PrintBedSpec,
        bedCount: Int = 1,
        overhangThresholdDeg: Double = 45.0
    ) -> PrintabilityReport {
        guard !parts.isEmpty else { return .empty }

        let clampedDeg = max(20.0, min(80.0, overhangThresholdDeg))
        let critSin = Float(sin(clampedDeg * .pi / 180.0))

        var totalArea: Double = 0
        var overhangArea: Double = 0
        var totalVolMM3: Double = 0
        var floatingCount = 0
        var allWatertight = true
        var fitsOnBed = true

        for part in parts {
            if !part.isWatertight { allWatertight = false }
            totalVolMM3 += max(0.0, part.volumeMM3)

            let box = part.boundingBox
            if !box.isEmpty {
                if box.min.z > 0.25 { floatingCount += 1 }
                if bed.fitsAnyPlate(box: box, bedCount: bedCount) == nil {
                    fitsOnBed = false
                }
            }

            let verts = part.renderMesh.vertices
            let idx = part.renderMesh.indices
            let triCount = idx.count / 3
            for t in 0..<triCount {
                let i0 = Int(idx[t * 3 + 0])
                let i1 = Int(idx[t * 3 + 1])
                let i2 = Int(idx[t * 3 + 2])
                guard i0 < verts.count, i1 < verts.count, i2 < verts.count else { continue }

                let p0 = verts[i0].position
                let p1 = verts[i1].position
                let p2 = verts[i2].position

                let cross = simd_cross(p1 - p0, p2 - p0)
                let len = simd_length(cross)
                guard len > 1e-7 else { continue }
                let area = Double(len) * 0.5
                totalArea += area

                let normal = cross / len
                let avgZ = (p0.z + p1.z + p2.z) / 3.0
                // Only flag downward faces floating above the print bed (Z > 0.20 mm)
                if avgZ > 0.20 && (-normal.z) >= critSin {
                    overhangArea += area
                }
            }
        }

        let pct = totalArea > 1e-4 ? min(100.0, (overhangArea / totalArea) * 100.0) : 0.0
        let volCM3 = totalVolMM3 / 1000.0
        // Realistic FDM estimate (3 walls + ~20% gyroid infill in PLA @ 1.24 g/cm³ ≈ 0.55 g/cm³ effective)
        let estGrams = volCM3 * 0.55

        return PrintabilityReport(
            totalSurfaceAreaMM2: totalArea,
            overhangAreaMM2: overhangArea,
            overhangPercent: pct,
            totalVolumeCM3: volCM3,
            estimatedPLAGrams: estGrams,
            floatingPartCount: floatingCount,
            allWatertight: allWatertight,
            fitsOnBed: fitsOnBed,
            thresholdDeg: clampedDeg
        )
    }
}
