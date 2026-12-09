import Foundation

public enum MetricScrewSize: String, Codable, CaseIterable, Identifiable, Sendable {
    case m2   = "M2"
    case m2_5 = "M2.5"
    case m3   = "M3"
    case m4   = "M4"
    case m5   = "M5"
    case m6   = "M6"
    case m8   = "M8"
    case m10  = "M10"
    case m12  = "M12"

    public var id: String { rawValue }
    public var displayName: String { rawValue }

    /// Nominal major diameter of the ISO metric bolt (mm).
    public var nominalDiameterMM: Double {
        switch self {
        case .m2:   return 2.0
        case .m2_5: return 2.5
        case .m3:   return 3.0
        case .m4:   return 4.0
        case .m5:   return 5.0
        case .m6:   return 6.0
        case .m8:   return 8.0
        case .m10:  return 10.0
        case .m12:  return 12.0
        }
    }

    /// Standard ISO coarse thread pitch (mm).
    public var isoPitchMM: Double {
        switch self {
        case .m2:   return 0.40
        case .m2_5: return 0.45
        case .m3:   return 0.50
        case .m4:   return 0.70
        case .m5:   return 0.80
        case .m6:   return 1.00
        case .m8:   return 1.25
        case .m10:  return 1.50
        case .m12:  return 1.75
        }
    }

    /// 3D-printed pass-through clearance hole diameter (mm, tuned for standard FDM printers).
    public var clearanceDiameterMM: Double {
        switch self {
        case .m2:   return 2.3
        case .m2_5: return 2.8
        case .m3:   return 3.4
        case .m4:   return 4.4
        case .m5:   return 5.4
        case .m6:   return 6.4
        case .m8:   return 8.5
        case .m10:  return 10.6
        case .m12:  return 12.6
        }
    }

    /// Self-tapping pilot hole diameter for threading metal screws directly into PLA/PETG/ABS (mm).
    public var selfTappingDiameterMM: Double {
        switch self {
        case .m2:   return 1.8
        case .m2_5: return 2.2
        case .m3:   return 2.8
        case .m4:   return 3.7
        case .m5:   return 4.6
        case .m6:   return 5.5
        case .m8:   return 7.3
        case .m10:  return 9.2
        case .m12:  return 11.0
        }
    }

    /// Recommended hole diameter & blind depth for standard brass heat-set inserts (CNC Kitchen / Ruthex).
    public var heatSetInsertSpec: (diameterMM: Double, depthMM: Double) {
        switch self {
        case .m2:   return (3.2, 4.0)
        case .m2_5: return (3.6, 4.5)
        case .m3:   return (4.6, 5.5)
        case .m4:   return (5.6, 6.5)
        case .m5:   return (6.4, 7.5)
        case .m6:   return (8.0, 9.5)
        case .m8:   return (10.0, 11.5)
        case .m10:  return (12.5, 13.5)
        case .m12:  return (14.5, 15.5)
        }
    }

    /// DIN 912 Socket Head Cap Screw counterbore clearance diameter & depth (mm).
    public var socketHeadCounterbore: (diameterMM: Double, depthMM: Double) {
        switch self {
        case .m2:   return (4.2, 2.2)
        case .m2_5: return (4.9, 2.7)
        case .m3:   return (6.0, 3.2)
        case .m4:   return (7.5, 4.2)
        case .m5:   return (9.0, 5.2)
        case .m6:   return (10.5, 6.2)
        case .m8:   return (13.6, 8.2)
        case .m10:  return (16.8, 10.2)
        case .m12:  return (18.8, 12.2)
        }
    }

    /// Whether direct FDM-printed ISO internal threads are practical on a standard 0.4 mm nozzle.
    public var supportsDirectPrintedThread: Bool {
        switch self {
        case .m2, .m2_5, .m3:
            return false
        case .m4, .m5, .m6, .m8, .m10, .m12:
            return true
        }
    }
}

public enum ScrewHoleStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case clearance
    case selfTapping
    case heatSetInsert
    case printedThread

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .clearance:     return "Clearance"
        case .selfTapping:   return "Self-Tapping"
        case .heatSetInsert: return "Heat-Set Insert"
        case .printedThread: return "Printed Thread"
        }
    }

    public var shortDescription: String {
        switch self {
        case .clearance:     return "Bolt slides smoothly through"
        case .selfTapping:   return "Metal screw bites into plastic"
        case .heatSetInsert: return "Sized for brass melt-in inserts"
        case .printedThread: return "Direct ISO threads (M4–M12)"
        }
    }
}

public extension HoleSpec {
    /// Applies a real-world ISO metric hardware screw preset to this hole (updating shape, diameter,
    /// threading, depth mode, and DIN 912 socket-head counterbore dimensions).
    mutating func applyMetricScrewPreset(
        size: MetricScrewSize,
        style: ScrewHoleStyle,
        withCounterbore: Bool? = nil
    ) {
        self.shape = .circle
        let cb = size.socketHeadCounterbore
        self.counterboreDiameter = cb.diameterMM
        self.counterboreDepth = cb.depthMM
        if let cbFlag = withCounterbore {
            self.counterboreEnabled = cbFlag
        }

        switch style {
        case .clearance:
            self.diameter = size.clearanceDiameterMM
            self.isThreaded = false
            self.isThrough = true
            self.name = "\(size.displayName) Clearance"

        case .selfTapping:
            self.diameter = size.selfTappingDiameterMM
            self.isThreaded = false
            self.name = "\(size.displayName) Self-Tap"

        case .heatSetInsert:
            let ins = size.heatSetInsertSpec
            self.diameter = ins.diameterMM
            self.isThreaded = false
            self.isThrough = false
            self.depth = ins.depthMM
            self.counterboreEnabled = false
            self.name = "\(size.displayName) Heat-Set"

        case .printedThread:
            self.diameter = size.nominalDiameterMM
            self.isThreaded = true
            self.threadPitch = max(0.5, size.isoPitchMM)
            self.threadLeftHanded = false
            self.name = "\(size.displayName) Threaded"
        }
    }
}
