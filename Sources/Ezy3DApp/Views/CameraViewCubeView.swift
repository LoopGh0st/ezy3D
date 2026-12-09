import SwiftUI
import simd

/// Interactive 3D ViewCube synced live to `OrbitCamera`.
/// Click any of the 6 sides (Top, Bottom, Front, Back, Left, Right) to snap to that view,
/// drag the cube to orbit the scene, or click the `3D` button next to it to return to isometric 3D.
struct CameraViewCubeView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.colorScheme) private var colorScheme

    @State private var hoveredPreset: CameraPreset? = nil
    @State private var lastDragLocation: CGPoint? = nil
    @State private var isDraggingCube: Bool = false

    private let cubeSize: CGFloat = 78

    private struct CubeFaceSpec {
        let preset: CameraPreset
        let shortLabel: String
        let normal: SIMD3<Double>
        /// Local horizontal (+right) axis on this face when looking directly at it.
        let uAxis: SIMD3<Double>
        /// Local vertical (+up) axis on this face when looking directly at it.
        let vAxis: SIMD3<Double>

        var corners: [SIMD3<Double>] {
            // Ordered counter-clockwise when viewed from outside along +normal
            [
                normal - uAxis - vAxis,
                normal + uAxis - vAxis,
                normal + uAxis + vAxis,
                normal - uAxis + vAxis
            ]
        }
    }

    private static let faces: [CubeFaceSpec] = [
        // Matches OrbitCamera eyePosition:
        // Front = -Y, Back = +Y, Right = +X, Left = -X, Top = +Z, Bottom = -Z
        CubeFaceSpec(
            preset: .front,
            shortLabel: "FRONT",
            normal: SIMD3(0, -1, 0),
            uAxis: SIMD3(1, 0, 0),
            vAxis: SIMD3(0, 0, 1)
        ),
        CubeFaceSpec(
            preset: .back,
            shortLabel: "BACK",
            normal: SIMD3(0, 1, 0),
            uAxis: SIMD3(-1, 0, 0),
            vAxis: SIMD3(0, 0, 1)
        ),
        CubeFaceSpec(
            preset: .right,
            shortLabel: "RIGHT",
            normal: SIMD3(1, 0, 0),
            uAxis: SIMD3(0, 1, 0),
            vAxis: SIMD3(0, 0, 1)
        ),
        CubeFaceSpec(
            preset: .left,
            shortLabel: "LEFT",
            normal: SIMD3(-1, 0, 0),
            uAxis: SIMD3(0, -1, 0),
            vAxis: SIMD3(0, 0, 1)
        ),
        CubeFaceSpec(
            preset: .top,
            shortLabel: "TOP",
            normal: SIMD3(0, 0, 1),
            uAxis: SIMD3(1, 0, 0),
            vAxis: SIMD3(0, 1, 0)
        ),
        CubeFaceSpec(
            preset: .bottom,
            shortLabel: "BOT",
            normal: SIMD3(0, 0, -1),
            uAxis: SIMD3(1, 0, 0),
            vAxis: SIMD3(0, -1, 0)
        )
    ]

    private struct ProjectedFace {
        let spec: CubeFaceSpec
        let points: [CGPoint]
        let center: CGPoint
        let uScreen: CGPoint
        let vScreen: CGPoint
        let depth: Double
        let facing: Double
    }

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            // Live interactive 3D ViewCube
            ZStack {
                Canvas { context, size in
                    drawViewCube(in: &context, size: size)
                }
                .frame(width: cubeSize, height: cubeSize)
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let pt):
                        if !isDraggingCube {
                            hoveredPreset = hitTestFace(at: pt, size: CGSize(width: cubeSize, height: cubeSize))
                        }
                    case .ended:
                        hoveredPreset = nil
                    }
                }
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let travel = hypot(value.translation.width, value.translation.height)
                            if travel >= 4.0 {
                                isDraggingCube = true
                                hoveredPreset = nil
                                if let last = lastDragLocation {
                                    let dx = Double(value.location.x - last.x)
                                    let dy = Double(value.location.y - last.y)
                                    viewModel.camera.orbit(deltaX: dx * 1.45, deltaY: dy * 1.45)
                                }
                                lastDragLocation = value.location
                            } else {
                                lastDragLocation = value.location
                            }
                        }
                        .onEnded { value in
                            let wasDrag = isDraggingCube
                            isDraggingCube = false
                            lastDragLocation = nil
                            if !wasDrag {
                                if let hit = hitTestFace(at: value.location, size: CGSize(width: cubeSize, height: cubeSize)) {
                                    viewModel.setCameraPreset(hit)
                                }
                            }
                        }
                )
            }
            .padding(4)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        hoveredPreset != nil ? Color.accentColor.opacity(0.42) : Color.primary.opacity(0.10),
                        lineWidth: 1
                    )
            )
            .shadow(color: .black.opacity(0.14), radius: 10, y: 3)
            .help(hoveredPreset.map { "Click for \($0.rawValue) view · Drag to orbit" } ?? "Click any side to snap view · Drag to orbit")

            // Compact "3D" isometric reset + Frame Selection buttons right next to the cube
            VStack(spacing: 5) {
                Button {
                    viewModel.setCameraPreset(.iso3D)
                } label: {
                    Text("3D")
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .frame(width: 34, height: 34)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
                        )
                        .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
                }
                .buttonStyle(.plain)
                .help("Reset to 3D Isometric View")

                Button {
                    viewModel.frameCameraOnSelection()
                } label: {
                    Image(systemName: "viewfinder")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 34, height: 30)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
                        )
                        .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
                }
                .buttonStyle(.plain)
                .help("Frame Selection (F)")
            }
        }
    }

    // MARK: - 3D Projection & Drawing

    private func projectPoint(_ p: SIMD3<Double>, size: CGSize) -> (point: CGPoint, depth: Double) {
        let cam = viewModel.camera
        let right = cam.right
        let up = cam.up
        let viewDir = -cam.forward // points from origin toward eye

        let cx = simd_dot(p, right)
        let cy = simd_dot(p, up)
        let cz = simd_dot(p, viewDir)

        // Subtle perspective projection centered in the cube canvas
        let camDist = 5.4
        let persp = camDist / max(1.0, camDist - cz)
        let scale = Double(min(size.width, size.height)) * 0.255

        let sx = Double(size.width) * 0.5 + cx * persp * scale
        let sy = Double(size.height) * 0.5 - cy * persp * scale
        return (CGPoint(x: sx, y: sy), cz)
    }

    private func visibleProjectedFaces(size: CGSize) -> [ProjectedFace] {
        let viewDir = -viewModel.camera.forward
        var result: [ProjectedFace] = []
        result.reserveCapacity(6)

        for spec in Self.faces {
            let facing = simd_dot(spec.normal, viewDir)
            guard facing > 0.02 else { continue }

            let projCorners = spec.corners.map { projectPoint($0, size: size) }
            let centerProj = projectPoint(spec.normal, size: size)
            let uEnd = projectPoint(spec.normal + spec.uAxis * 0.55, size: size).point
            let vEnd = projectPoint(spec.normal + spec.vAxis * 0.55, size: size).point

            let avgDepth = projCorners.reduce(0.0) { $0 + $1.depth } / 4.0
            result.append(ProjectedFace(
                spec: spec,
                points: projCorners.map(\.point),
                center: centerProj.point,
                uScreen: CGPoint(x: uEnd.x - centerProj.point.x, y: uEnd.y - centerProj.point.y),
                vScreen: CGPoint(x: vEnd.x - centerProj.point.x, y: vEnd.y - centerProj.point.y),
                depth: avgDepth,
                facing: facing
            ))
        }

        // Painter's order: draw farther faces first, closest face last
        return result.sorted { $0.depth < $1.depth }
    }

    private func drawViewCube(in context: inout GraphicsContext, size: CGSize) {
        let faces = visibleProjectedFaces(size: size)
        let isDark = (colorScheme == .dark)

        // Draw subtle X/Y/Z orientation axes emerging from the back-bottom-left corner (-1, -1, -1)
        let originPt = projectPoint(SIMD3(-1.12, -1.12, -1.12), size: size).point
        let axes: [(SIMD3<Double>, Color)] = [
            (SIMD3(-0.25, -1.12, -1.12), Color.red.opacity(0.85)),
            (SIMD3(-1.12, -0.25, -1.12), Color.green.opacity(0.85)),
            (SIMD3(-1.12, -1.12, -0.25), Color.blue.opacity(0.85))
        ]
        for (tip3D, color) in axes {
            let tipPt = projectPoint(tip3D, size: size).point
            var p = Path()
            p.move(to: originPt)
            p.addLine(to: tipPt)
            context.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
        }

        // Draw visible faces with CAD directional shading + perspective-tilted labels
        let keyLight = simd_normalize(SIMD3<Double>(-0.35, -0.55, 0.78))

        for face in faces {
            let isHovered = (hoveredPreset == face.spec.preset)
            var path = Path()
            path.move(to: face.points[0])
            for pt in face.points.dropFirst() {
                path.addLine(to: pt)
            }
            path.closeSubpath()

            let lit = max(0.0, simd_dot(face.spec.normal, keyLight))
            let fillColor: Color
            if isHovered {
                fillColor = Color.accentColor.opacity(isDark ? 0.72 : 0.82)
            } else if isDark {
                let shade = 0.22 + 0.16 * lit + 0.06 * face.facing
                fillColor = Color(white: shade)
            } else {
                let shade = 0.80 + 0.14 * lit + 0.04 * face.facing
                fillColor = Color(white: shade)
            }

            context.fill(path, with: .color(fillColor))

            let strokeColor: Color = isHovered
                ? Color.white.opacity(0.95)
                : (isDark ? Color.white.opacity(0.24) : Color.black.opacity(0.22))
            context.stroke(
                path,
                with: .color(strokeColor),
                style: StrokeStyle(lineWidth: isHovered ? 1.5 : 1.0, lineJoin: .round)
            )

            // Only draw label when face is visible enough to read crisply
            if face.facing > 0.16 {
                let textColor: Color = isHovered
                    ? .white
                    : (isDark ? Color.white.opacity(0.92) : Color.black.opacity(0.78))
                let labelText = context.resolve(
                    Text(face.spec.shortLabel)
                        .font(.system(size: 8.5, weight: .bold, design: .rounded))
                        .foregroundStyle(textColor)
                )

                // Affine transform maps local text coordinates onto the tilted 3D cube face
                // (vScreen points upward in 3D, so flip Y for CoreGraphics top-down coordinates)
                let scaleFactor: CGFloat = 1.0 / 13.5
                let transform = CGAffineTransform(
                    a: face.uScreen.x * scaleFactor,
                    b: face.uScreen.y * scaleFactor,
                    c: -face.vScreen.x * scaleFactor,
                    d: -face.vScreen.y * scaleFactor,
                    tx: face.center.x,
                    ty: face.center.y
                )

                context.drawLayer { layer in
                    layer.concatenate(transform)
                    layer.draw(labelText, at: .zero, anchor: .center)
                }
            }
        }
    }

    // MARK: - Exact 2D Polygon Hit Testing

    private func hitTestFace(at pt: CGPoint, size: CGSize) -> CameraPreset? {
        // Test front-most face first
        let faces = visibleProjectedFaces(size: size).reversed()
        for face in faces {
            if pointInPolygon(pt, polygon: face.points) {
                return face.spec.preset
            }
        }
        return nil
    }

    private func pointInPolygon(_ pt: CGPoint, polygon: [CGPoint]) -> Bool {
        guard polygon.count >= 3 else { return false }
        var inside = false
        var j = polygon.count - 1
        for i in 0..<polygon.count {
            let pi = polygon[i]
            let pj = polygon[j]
            let intersects = ((pi.y > pt.y) != (pj.y > pt.y))
                && (pt.x < (pj.x - pi.x) * (pt.y - pi.y) / ((pj.y - pi.y) == 0 ? 1e-9 : (pj.y - pi.y)) + pi.x)
            if intersects { inside.toggle() }
            j = i
        }
        return inside
    }
}
