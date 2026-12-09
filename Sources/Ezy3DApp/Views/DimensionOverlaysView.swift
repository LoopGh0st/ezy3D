import Ezy3DCore
import SwiftUI
import simd

struct DimensionOverlaysView: View {
    @ObservedObject var viewModel: StudioViewModel
    @State private var editingAxis: Int? = nil
    @State private var editingHoleID: UUID? = nil
    @State private var editingEdgeSlot: EdgeGuideSlot? = nil
    @State private var draftNumberText: String = ""

    var body: some View {
        GeometryReader { geo in
            let viewSize = geo.size
            ZStack {
                // 1. Live W / D / H dimension pills for a single selected primitive part
                if viewModel.toolMode == .select,
                   viewModel.selectedHoleID == nil,
                   !viewModel.showResizeHandles,
                   viewModel.selectedPartIDs.count == 1,
                   viewModel.selectedSubNodeID == nil,
                   let evalPart = viewModel.primarySelectedEvaluatedPart,
                   !evalPart.boundingBox.isEmpty {
                    partDimensionPills(for: evalPart, viewSize: viewSize)
                }

                // 1b. Hold-Control Tactile Corner & Edge Resize Dots (for selected shape OR selected hole!)
                if viewModel.showResizeHandles {
                    resizeHandleDots(viewSize: viewSize)
                } else if viewModel.showHoleResizeHandles {
                    holeResizeHandleDots(viewSize: viewSize)
                }

                // 2. Live Edge-to-Edge distance pills (hidden automatically while holding ⌃ Control to resize)
                if let guides = viewModel.activeHoleEdgeGuides {
                    holeEdgeDistancePills(for: guides, viewSize: viewSize)
                }

                // 3. Live Hole diameter pills on selected part(s) — hidden while holding ⌃ Control so they NEVER cover or steal clicks from object or hole resize dots!
                if viewModel.toolMode == .select,
                   !viewModel.showResizeHandles,
                   !viewModel.showHoleResizeHandles,
                   let evalPart = viewModel.primarySelectedEvaluatedPart {
                    ForEach(evalPart.holePreviews, id: \.holeID) { preview in
                        holePill(for: preview, viewSize: viewSize)
                    }
                }

                // 4. Live Hole-Tool hover measurement badge
                if viewModel.toolMode == .hole,
                   let hover = viewModel.hoverHoleCandidate,
                   let screenPt = viewModel.camera.project(
                        hover.worldEntryPoint + hover.worldNormal * 2.0,
                        viewportSize: viewSize
                   ) {
                    HStack(spacing: 5) {
                        if hover.piercedObjectCount >= 2 {
                            Text("Through \(hover.piercedObjectCount) objects")
                                .font(.system(size: 10, weight: .bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(Color.white.opacity(0.28), in: Capsule())
                        }
                        if hover.snappedToCenter {
                            Text("Center")
                                .font(.system(size: 10, weight: .bold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Color.white.opacity(0.25), in: Capsule())
                        }
                        Text(hover.localSpec.measurementLabel)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                        Text("·")
                        Text(hover.localSpec.depthLabel)
                            .font(.system(size: 10, weight: .medium))
                            .opacity(0.9)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule().fill(Color.orange.gradient)
                            .shadow(color: .black.opacity(0.22), radius: 6, y: 2)
                    )
                    .position(x: screenPt.x, y: max(54, screenPt.y - 26))
                    .allowsHitTesting(false)
                }

                // 4b. Live 3D Text-Tool hover badge
                if viewModel.toolMode == .text,
                   let hover = viewModel.hoverTextCandidate,
                   let screenPt = viewModel.camera.project(
                        hover.worldPoint + hover.worldNormal * 3.0,
                        viewportSize: viewSize
                   ) {
                    let isRaised = hover.localAttachment.mode == .emboss
                    HStack(spacing: 5) {
                        if hover.snappedToCenter {
                            Text("Center")
                                .font(.system(size: 10, weight: .bold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Color.white.opacity(0.25), in: Capsule())
                        }
                        Text("\(hover.localAttachment.mode.displayName) \"\(hover.localAttachment.text)\"")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                        Text("·")
                        Text(String(format: "%.0f mm · R rotate", hover.localAttachment.sizeMM))
                            .font(.system(size: 10, weight: .medium))
                            .opacity(0.92)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule().fill((isRaised ? Color.cyan : Color.orange).gradient)
                            .shadow(color: .black.opacity(0.22), radius: 6, y: 2)
                    )
                    .position(clampedPoint(CGPoint(x: screenPt.x, y: max(54, screenPt.y - 26)), in: viewSize))
                    .allowsHitTesting(false)
                }

                // 4c. Live Honeycomb Plastic-Saver hover badge
                if viewModel.toolMode == .honeycomb,
                   let hover = viewModel.hoverHoneycombCandidate,
                   let screenPt = viewModel.camera.project(
                        hover.worldPoint + hover.worldNormal * 3.0,
                        viewportSize: viewSize
                   ) {
                    let hasCells = !hover.previewMesh.vertices.isEmpty
                    HStack(spacing: 5) {
                        Image(systemName: "circle.hexagongrid.fill")
                            .font(.system(size: 10.5, weight: .bold))
                        if hasCells {
                            Text(String(format: "Honeycomb · Saves ~%.0f%% plastic", hover.estimatedSavingsPercent))
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                            Text("· Click to cut")
                                .font(.system(size: 10, weight: .medium))
                                .opacity(0.9)
                        } else {
                            Text("Face too small for current cell/border")
                                .font(.system(size: 11, weight: .semibold))
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule().fill((hasCells ? Color.orange : Color.red).gradient)
                            .shadow(color: .black.opacity(0.22), radius: 6, y: 2)
                    )
                    .position(clampedPoint(CGPoint(x: screenPt.x, y: max(54, screenPt.y - 26)), in: viewSize))
                    .allowsHitTesting(false)
                }

                // 5. 3D Rotation Ring X / Y / Z Axis Badges & Live Angle Readout
                if viewModel.toolMode == .rotate,
                   let gizmo = viewModel.rotationGizmoState {
                    rotationRingAxisBadges(for: gizmo, viewSize: viewSize)

                    if let activeAxis = gizmo.activeAxis,
                       let screenPt = viewModel.camera.project(
                            gizmo.center + SIMD3<Double>(0, 0, gizmo.radius * 0.55),
                            viewportSize: viewSize
                       ) {
                        let axisColor: Color = activeAxis == .x ? .red : (activeAxis == .y ? .green : .blue)
                        let sign = gizmo.activeDeltaDeg >= 0 ? "+" : ""
                        Text("Rotate \(activeAxis.label): \(sign)\(Int(gizmo.activeDeltaDeg.rounded()))°")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5)
                            .background(
                                Capsule().fill(axisColor.gradient)
                                    .shadow(color: .black.opacity(0.24), radius: 6, y: 2)
                            )
                            .position(clampedPoint(CGPoint(x: screenPt.x, y: screenPt.y - 24), in: viewSize))
                            .allowsHitTesting(false)
                    }
                }

                // 5b. Spacebar Orient-by-Side Cursor Badge
                if viewModel.toolMode == .orientFace,
                   let face = viewModel.orientHoveredFace,
                   let pt = viewModel.camera.project(
                        face.worldPoint + face.worldNormal * 13.0,
                        viewportSize: viewSize
                   ) {
                    Label(viewModel.orientFaceTarget.shortAction, systemImage: "arrow.down.to.line.compact")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4.5)
                        .background(
                            Capsule().fill(Color.cyan.gradient)
                                .shadow(color: .black.opacity(0.24), radius: 6, y: 2)
                        )
                        .position(clampedPoint(pt, in: viewSize))
                        .allowsHitTesting(false)
                }

                // 6. Stick & Merge Face Target Labels (Side 1 locked + Side 2 hover)
                if viewModel.toolMode == .stick {
                    if let anchor = viewModel.stickAnchorFace,
                       let pt = viewModel.camera.project(
                            anchor.worldPoint + anchor.worldNormal * 13.0,
                            viewportSize: viewSize
                       ) {
                        Label("Side 1 Locked", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.green.gradient).shadow(color: .black.opacity(0.22), radius: 5, y: 2))
                            .position(clampedPoint(pt, in: viewSize))
                            .allowsHitTesting(false)
                    }

                    if let hover = viewModel.stickHoveredFace,
                       let pt = viewModel.camera.project(
                            hover.worldPoint + hover.worldNormal * 13.0,
                            viewportSize: viewSize
                       ) {
                        let text = viewModel.stickAnchorFace == nil
                            ? "Click Side 1"
                            : (viewModel.stickAutoMerge ? "Click to Stick & Merge" : "Click to Stick Flush")
                        Text(text)
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(
                                Capsule().fill((viewModel.stickAnchorFace == nil ? Color.accentColor : Color.green).gradient)
                                    .shadow(color: .black.opacity(0.22), radius: 5, y: 2)
                            )
                            .position(clampedPoint(pt, in: viewSize))
                            .allowsHitTesting(false)
                    }
                }

                // 6b. Direct Place-Hinge Live Cursor Badge (shows exact orientation + detected pair + R-to-flip hint!)
                if viewModel.toolMode == .hinge,
                   let cand = viewModel.hoverHingeCandidate,
                   let pt = viewModel.camera.project(
                        cand.worldCenter + cand.worldNormal * 4.0,
                        viewportSize: viewSize
                   ) {
                    let badgeText: String = {
                        if cand.canConnectTwoParts {
                            let a = cand.partAName ?? "Part A"
                            let b = cand.partBName ?? "Part B"
                            return String(format: "Place %@ · %@ ↔ %@ (%.0f mm)", cand.orientation.label, a, b, cand.lengthMM)
                        }
                        if cand.isOnBed {
                            return String(format: "Place Standalone Hinge (%@ · %.0f mm)", cand.orientation.label, cand.lengthMM)
                        }
                        if cand.wouldConnectIfRotated90 {
                            return "Press R to flip \(cand.orientation.toggled.label) — connects 2 objects!"
                        }
                        return "Move to seam between 2 objects · R flips \(cand.orientation.toggled.label)"
                    }()

                    let badgeColor: Color = cand.canConnectTwoParts
                        ? .indigo
                        : (cand.isOnBed ? .blue : .orange)

                    HStack(spacing: 5) {
                        Image(systemName: cand.canConnectTwoParts ? "checkmark.circle.fill" : (cand.isOnBed ? "plus.circle.fill" : "arrow.triangle.2.circlepath"))
                            .font(.system(size: 10.5, weight: .bold))
                        Text(badgeText)
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule().fill(badgeColor.gradient)
                            .shadow(color: .black.opacity(0.24), radius: 6, y: 2)
                    )
                    .position(clampedPoint(CGPoint(x: pt.x, y: pt.y - 26), in: viewSize))
                    .allowsHitTesting(false)
                }

                // 6b2. Interlocking Slide Live Cursor Badge
                if viewModel.toolMode == .slide,
                   let cand = viewModel.hoverSlideCandidate,
                   let pt = viewModel.camera.project(
                        cand.worldOrigin + cand.worldNormal * 4.0,
                        viewportSize: viewSize
                   ) {
                    let badgeText: String = {
                        if cand.canConnectTwoParts {
                            let r = cand.railPartName ?? "Part A"
                            let g = cand.groovePartName ?? "Part B"
                            return "\(cand.profile.displayName) \(cand.axisMode.label) · Rail \(r) → Groove \(g)"
                        }
                        return "Move to seam between 2 objects · R flips \(cand.axisMode.toggled.label)"
                    }()
                    let badgeColor: Color = cand.canConnectTwoParts ? .mint : .orange

                    HStack(spacing: 5) {
                        Image(systemName: cand.canConnectTwoParts ? "checkmark.circle.fill" : "arrow.left.arrow.right")
                            .font(.system(size: 10.5, weight: .bold))
                        Text(badgeText)
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule().fill(badgeColor.gradient)
                            .shadow(color: .black.opacity(0.24), radius: 6, y: 2)
                    )
                    .position(clampedPoint(CGPoint(x: pt.x, y: pt.y - 26), in: viewSize))
                    .allowsHitTesting(false)
                }

                // 6c. Fit-the-Hole Interactive Pills (Step 1 clickable holes, Step 2 target hole + hovered object)
                if viewModel.toolMode == .fitHole {
                    fitHoleOverlays(viewSize: viewSize)
                }

                // 6d. Straight-Line Cut Tool Live Laser Line & Angle/Target Readout
                if viewModel.toolMode == .cut, let cutDrag = viewModel.activeCutDrag {
                    cutLineOverlay(drag: cutDrag, viewSize: viewSize)
                }

                // 6e. Measure Caliper Tool Anchor Pins & Direct mm + ΔX/ΔY/ΔZ Readout
                if viewModel.toolMode == .measure || viewModel.activeMeasureReading != nil {
                    measureCaliperOverlay(viewSize: viewSize)
                }

                // 7. Interactive 3D ViewCube + 3D Reset & Frame Buttons
                VStack {
                    HStack {
                        Spacer()
                        CameraViewCubeView(viewModel: viewModel)
                            .padding(14)
                    }
                    Spacer()
                }
            }
            .frame(width: viewSize.width, height: viewSize.height)
            .clipped()
        }
    }

    @ViewBuilder
    private func measureCaliperOverlay(viewSize: CGSize) -> some View {
        // Hover cursor dot & snap indicator (before point 1 or while picking point 2)
        if viewModel.toolMode == .measure,
           let hov = viewModel.measureHovered,
           let pt = viewModel.camera.project(hov.worldPoint, viewportSize: viewSize) {
            Circle()
                .fill(Color.yellow)
                .frame(width: 9, height: 9)
                .overlay(Circle().strokeBorder(Color.black.opacity(0.65), lineWidth: 1.5))
                .position(pt)
                .allowsHitTesting(false)

            if hov.snapKind != .surface {
                Text(hov.label)
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(Capsule().fill(Color.cyan.gradient))
                    .position(clampedPoint(CGPoint(x: pt.x, y: pt.y - 18), in: viewSize))
                    .allowsHitTesting(false)
            }
        }

        // Point A pin
        if let start = viewModel.measureStart,
           let ptA = viewModel.camera.project(start.worldPoint, viewportSize: viewSize) {
            Circle()
                .fill(Color.orange)
                .frame(width: 11, height: 11)
                .overlay(Circle().strokeBorder(Color.white, lineWidth: 2))
                .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                .position(ptA)
                .allowsHitTesting(false)
        }

        // Point B pin
        if let end = viewModel.measureEnd,
           let ptB = viewModel.camera.project(end.worldPoint, viewportSize: viewSize) {
            Circle()
                .fill(Color.orange)
                .frame(width: 11, height: 11)
                .overlay(Circle().strokeBorder(Color.white, lineWidth: 2))
                .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                .position(ptB)
                .allowsHitTesting(false)
        }

        // Midpoint direct distance + ΔX / ΔY / ΔZ badge
        if let reading = viewModel.activeMeasureReading,
           let midPt = viewModel.camera.project(reading.midpoint, viewportSize: viewSize) {
            VStack(spacing: 1) {
                Text(reading.primaryLabel)
                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text(reading.breakdownLabel)
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .opacity(0.92)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.orange.gradient)
                    .shadow(color: .black.opacity(0.28), radius: 8, y: 3)
            )
            .position(clampedPoint(CGPoint(x: midPt.x, y: midPt.y - 26), in: viewSize))
            .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private func cutLineOverlay(drag: ActiveCutDrag, viewSize: CGSize) -> some View {
        let hitCount = drag.targetedPartIDs.count
        let lineColor: Color = hitCount > 0 ? .red : .orange

        ZStack {
            // Crisp laser cut line + soft halo + start/end dots
            Canvas { context, _ in
                var p = Path()
                p.move(to: drag.screenStart)
                p.addLine(to: drag.screenEnd)

                // Soft glowing outer halo
                context.stroke(
                    p,
                    with: .color(lineColor.opacity(0.32)),
                    style: StrokeStyle(lineWidth: 7, lineCap: .round)
                )
                // Crisp inner dashed or solid blade line
                context.stroke(
                    p,
                    with: .color(lineColor),
                    style: StrokeStyle(
                        lineWidth: 2.2,
                        lineCap: .round,
                        dash: drag.isAngleSnapped ? [] : [7, 4]
                    )
                )

                // Start & end anchor dots
                for pt in [drag.screenStart, drag.screenEnd] {
                    let rect = CGRect(x: pt.x - 4.5, y: pt.y - 4.5, width: 9, height: 9)
                    context.fill(Path(ellipseIn: rect), with: .color(.white))
                    context.stroke(Path(ellipseIn: rect), with: .color(lineColor), lineWidth: 2.0)
                }
            }
            .allowsHitTesting(false)

            // Live readout badge next to the cursor end of the line
            if hypot(drag.screenEnd.x - drag.screenStart.x, drag.screenEnd.y - drag.screenStart.y) >= 8 {
                let angleLabel: String = {
                    if abs(drag.snappedAngleDeg) < 0.5 { return "0° Horizontal" }
                    if abs(drag.snappedAngleDeg - 90.0) < 0.5 { return "90° Vertical" }
                    if abs(drag.snappedAngleDeg - 45.0) < 0.5 { return "45°" }
                    if abs(drag.snappedAngleDeg - 135.0) < 0.5 { return "135°" }
                    return String(format: "%.0f°", drag.snappedAngleDeg)
                }()
                let actionLabel = hitCount > 0
                    ? "Cut \(hitCount) object\(hitCount == 1 ? "" : "s")"
                    : "Pull across object"

                HStack(spacing: 5) {
                    Image(systemName: "scissors")
                        .font(.system(size: 10.5, weight: .bold))
                    Text(actionLabel)
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                    Text("·")
                        .opacity(0.75)
                    Text(angleLabel)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Capsule().fill(lineColor.gradient)
                        .shadow(color: .black.opacity(0.24), radius: 6, y: 2)
                )
                .position(clampedPoint(CGPoint(x: drag.screenEnd.x, y: drag.screenEnd.y - 24), in: viewSize))
                .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder
    private func fitHoleOverlays(viewSize: CGSize) -> some View {
        if viewModel.fitTargetHoleID == nil {
            // Step 1: show clickable pills on EVERY hole across the entire print bed!
            ForEach(viewModel.evaluatedParts, id: \.partID) { part in
                ForEach(part.holePreviews, id: \.holeID) { preview in
                    if let pt = viewModel.camera.project(
                        preview.worldEntryPoint + preview.worldNormal * 3.0,
                        viewportSize: viewSize
                    ) {
                        let isHov = viewModel.hoveredHoleID == preview.holeID
                        Button {
                            viewModel.pickFitTargetHole(holeID: preview.holeID)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.down.to.line.circle.fill")
                                    .font(.system(size: 10, weight: .bold))
                                Text("Pick \(preview.spec.measurementLabel)")
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                Capsule().fill((isHov ? Color.purple : Color.orange).gradient)
                                    .shadow(color: .black.opacity(0.24), radius: 6, y: 2)
                            )
                        }
                        .buttonStyle(.plain)
                        .position(clampedPoint(CGPoint(x: pt.x, y: pt.y - 16), in: viewSize))
                    }
                }
            }
        } else if let target = viewModel.fitTargetHolePreview {
            // Step 2: show locked purple Target Hole badge + live hover badge on candidate object
            if let pt = viewModel.camera.project(
                target.hole.worldEntryPoint + target.hole.worldNormal * 4.0,
                viewportSize: viewSize
            ) {
                Label("Target: \(target.hole.spec.measurementLabel)", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4.5)
                    .background(
                        Capsule().fill(Color.purple.gradient)
                            .shadow(color: .black.opacity(0.24), radius: 6, y: 2)
                    )
                    .position(clampedPoint(CGPoint(x: pt.x, y: pt.y - 18), in: viewSize))
                    .allowsHitTesting(false)
            }

            if let hovID = viewModel.fitHoveredPartID,
               let hovPart = viewModel.evaluatedParts.first(where: { $0.partID == hovID }),
               let pt = viewModel.camera.project(
                    SIMD3<Double>(hovPart.boundingBox.center.x, hovPart.boundingBox.center.y, hovPart.boundingBox.max.z + 4.0),
                    viewportSize: viewSize
               ) {
                Label("Click to Fit into Hole", systemImage: "arrow.down.to.line.circle.fill")
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(
                        Capsule().fill(Color.purple.gradient)
                            .shadow(color: .black.opacity(0.26), radius: 6, y: 2)
                    )
                    .position(clampedPoint(CGPoint(x: pt.x, y: pt.y - 14), in: viewSize))
                    .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder
    private func resizeHandleDots(viewSize: CGSize) -> some View {
        let handles = viewModel.activeResizeHandles
        let eye = viewModel.camera.eyePosition
        let centerDist = viewModel.primarySelectedEvaluatedPart.map {
            simd_length($0.boundingBox.center - eye)
        } ?? 100.0

        // Sort back-to-front so front-facing dots draw crisply on top of rear dots
        let sorted = handles.sorted {
            simd_length($0.worldPosition - eye) > simd_length($1.worldPosition - eye)
        }

        ForEach(sorted) { handle in
            if let pt = viewModel.camera.project(handle.worldPosition, viewportSize: viewSize) {
                let isHovered = viewModel.hoveredResizeHandleID == handle.id
                let isActive = viewModel.activeResizeHandleID == handle.id
                let isFrontFacing = simd_length(handle.worldPosition - eye) <= centerDist + 4.0
                let isCorner = handle.kind.isCorner
                let accent: Color = isCorner ? .blue : .orange
                let dotSize: CGFloat = isActive ? 15 : (isHovered ? 14 : (isCorner ? 11 : 10))

                ZStack {
                    if isCorner {
                        // Blue circular dot for proportional (keep-shape) corner resize
                        Circle()
                            .fill(isActive || isHovered ? accent : Color.white)
                            .frame(width: dotSize, height: dotSize)
                            .overlay(
                                Circle()
                                    .strokeBorder(isActive || isHovered ? Color.white : accent, lineWidth: isActive ? 2.5 : 2)
                            )
                            .shadow(color: .black.opacity(0.28), radius: 3, y: 1)
                    } else {
                        // Orange rounded-square dot for single-axis side/edge resize
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(isActive || isHovered ? accent : Color.white)
                            .frame(width: dotSize, height: dotSize)
                            .overlay(
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .strokeBorder(isActive || isHovered ? Color.white : accent, lineWidth: isActive ? 2.5 : 2)
                            )
                            .shadow(color: .black.opacity(0.28), radius: 3, y: 1)
                    }
                }
                .opacity(isActive || isHovered ? 1.0 : (isFrontFacing ? 0.96 : 0.55))
                .position(pt)
                .allowsHitTesting(false)

                // Live readout badge next to the active (or hovered) dot!
                if isActive, let readout = viewModel.activeResizeReadout {
                    Text(readout)
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule().fill(accent.gradient)
                                .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
                        )
                        .position(clampedPoint(CGPoint(x: pt.x, y: pt.y - 24), in: viewSize))
                        .allowsHitTesting(false)
                } else if isHovered && viewModel.activeResizeHandleID == nil {
                    Text(handle.kind.label)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(
                            Capsule().fill(accent.gradient)
                                .shadow(color: .black.opacity(0.2), radius: 4, y: 1)
                        )
                        .position(clampedPoint(CGPoint(x: pt.x, y: pt.y - 20), in: viewSize))
                        .allowsHitTesting(false)
                }
            }
        }
    }

    @ViewBuilder
    private func holeResizeHandleDots(viewSize: CGSize) -> some View {
        let handles = viewModel.activeHoleResizeHandles

        // Subtle dashed stem line for blind-hole depth handle so its inward direction is immediately obvious
        if let depthHandle = handles.first(where: { $0.kind == .depth }),
           let pCenter = viewModel.camera.project(depthHandle.worldCenter, viewportSize: viewSize),
           let pFloor = viewModel.camera.project(depthHandle.worldPosition, viewportSize: viewSize) {
            Canvas { context, _ in
                var p = Path()
                p.move(to: pCenter)
                p.addLine(to: pFloor)
                context.stroke(
                    p,
                    with: .color(Color.purple.opacity(0.75)),
                    style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [4, 3])
                )
            }
            .allowsHitTesting(false)
        }

        ForEach(handles) { handle in
            if let pt = viewModel.camera.project(handle.worldPosition, viewportSize: viewSize) {
                let isHovered = viewModel.hoveredResizeHandleID == handle.id
                let isActive = viewModel.activeResizeHandleID == handle.id
                let isCircular = handle.kind.isCircularDot
                let accent: Color = handle.kind == .depth ? .purple : .orange
                let dotSize: CGFloat = isActive ? 15 : (isHovered ? 14 : (isCircular ? 11 : 10))

                ZStack {
                    if isCircular {
                        Circle()
                            .fill(isActive || isHovered ? accent : Color.white)
                            .frame(width: dotSize, height: dotSize)
                            .overlay(
                                Circle()
                                    .strokeBorder(isActive || isHovered ? Color.white : accent, lineWidth: isActive ? 2.5 : 2)
                            )
                            .shadow(color: .black.opacity(0.30), radius: 3, y: 1)
                    } else {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(isActive || isHovered ? accent : Color.white)
                            .frame(width: dotSize, height: dotSize)
                            .overlay(
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .strokeBorder(isActive || isHovered ? Color.white : accent, lineWidth: isActive ? 2.5 : 2)
                            )
                            .shadow(color: .black.opacity(0.30), radius: 3, y: 1)
                    }
                }
                .position(pt)
                .allowsHitTesting(false)

                if isActive, let readout = viewModel.activeResizeReadout {
                    Text(readout)
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule().fill(accent.gradient)
                                .shadow(color: .black.opacity(0.26), radius: 6, y: 2)
                        )
                        .position(clampedPoint(CGPoint(x: pt.x, y: pt.y - 24), in: viewSize))
                        .allowsHitTesting(false)
                } else if isHovered && viewModel.activeResizeHandleID == nil {
                    Text(handle.kind.label)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(
                            Capsule().fill(accent.gradient)
                                .shadow(color: .black.opacity(0.22), radius: 4, y: 1)
                        )
                        .position(clampedPoint(CGPoint(x: pt.x, y: pt.y - 20), in: viewSize))
                        .allowsHitTesting(false)
                }
            }
        }
    }

    @ViewBuilder
    private func rotationRingAxisBadges(for gizmo: RotationGizmoState, viewSize: CGSize) -> some View {
        let anchors: [(RotationAxis, SIMD3<Double>, Color)] = [
            (.x, gizmo.center + SIMD3<Double>(0, gizmo.radius, 0), .red),
            (.y, gizmo.center + SIMD3<Double>(gizmo.radius, 0, 0), .green),
            (.z, gizmo.center + SIMD3<Double>(0, -gizmo.radius, 0), .blue)
        ]

        ForEach(anchors, id: \.0) { axis, worldPt, color in
            if let pt = viewModel.camera.project(worldPt, viewportSize: viewSize) {
                let isSelected = viewModel.selectedRotationAxis == axis || gizmo.activeAxis == axis
                Button {
                    viewModel.selectedRotationAxis = axis
                } label: {
                    Text(axis.label)
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(color.gradient))
                        .overlay(
                            Circle().strokeBorder(Color.white.opacity(isSelected ? 0.95 : 0.45), lineWidth: isSelected ? 2 : 1)
                        )
                        .shadow(color: .black.opacity(0.25), radius: 4, y: 1)
                }
                .buttonStyle(.plain)
                .help("Rotate around \(axis.label) axis (or drag the \(axis.label) ring)")
                .position(clampedPoint(pt, in: viewSize))
            }
        }
    }

    @ViewBuilder
    private func partDimensionPills(for evalPart: EvaluatedPart, viewSize: CGSize) -> some View {
        let box = evalPart.boundingBox
        let size = box.size
        let center = box.center
        let eye = viewModel.camera.eyePosition
        let isEditablePrimitive = evalPart.node.primitiveSpec != nil
        let isCircular = {
            if let kind = evalPart.node.primitiveSpec?.kind {
                return kind == .cylinder || kind == .sphere || kind == .cone || kind == .tube
            }
            return false
        }()

        // Dynamically choose camera-facing outer edges so W / D / H ALWAYS align cleanly with the visible silhouette!
        let nearX = eye.x >= center.x ? box.max.x : box.min.x
        let farX  = eye.x >= center.x ? box.min.x : box.max.x
        let nearY = eye.y >= center.y ? box.max.y : box.min.y
        let farY  = eye.y >= center.y ? box.min.y : box.max.y

        let midX = (box.min.x + box.max.x) * 0.5
        let midY = (box.min.y + box.max.y) * 0.5
        let midZ = (box.min.z + box.max.z) * 0.5

        // W (X span) along bottom front-most edge
        let xWorld = SIMD3<Double>(midX, nearY, box.min.z)
        // D (Y span) along bottom closest side edge
        let yWorld = SIMD3<Double>(nearX, midY, box.min.z)
        // H (Z span) along the outermost vertical corner edge (most visible silhouette side)
        let hCandA = SIMD3<Double>(farX, nearY, midZ)
        let hCandB = SIMD3<Double>(nearX, farY, midZ)

        let pCenter = viewModel.camera.project(center, viewportSize: viewSize)

        if let pX = viewModel.camera.project(xWorld, viewportSize: viewSize) {
            let pos = outwardOffset(from: pX, awayFrom: pCenter, distance: 18)
            dimensionPill(
                label: isCircular ? "Ø" : "W",
                value: size.x,
                axis: 0,
                partID: evalPart.partID,
                editable: isEditablePrimitive,
                position: pos,
                viewSize: viewSize
            )
        }

        if !isCircular, let pY = viewModel.camera.project(yWorld, viewportSize: viewSize) {
            let pos = outwardOffset(from: pY, awayFrom: pCenter, distance: 18)
            dimensionPill(
                label: "D",
                value: size.y,
                axis: 1,
                partID: evalPart.partID,
                editable: isEditablePrimitive,
                position: pos,
                viewSize: viewSize
            )
        }

        // Pick whichever vertical silhouette corner sits further out horizontally from center
        let pHA = viewModel.camera.project(hCandA, viewportSize: viewSize)
        let pHB = viewModel.camera.project(hCandB, viewportSize: viewSize)
        let chosenPH: CGPoint? = {
            switch (pHA, pHB, pCenter) {
            case let (a?, b?, c?):
                return abs(a.x - c.x) >= abs(b.x - c.x) ? a : b
            case let (a?, nil, _):
                return a
            case let (nil, b?, _):
                return b
            default:
                return pHA ?? pHB
            }
        }()

        if let pZ = chosenPH {
            let dirX: CGFloat = (pCenter != nil && pZ.x < pCenter!.x) ? -26 : 26
            dimensionPill(
                label: "H",
                value: size.z,
                axis: 2,
                partID: evalPart.partID,
                editable: isEditablePrimitive,
                position: CGPoint(x: pZ.x + dirX, y: pZ.y),
                viewSize: viewSize
            )
        }
    }

    private func outwardOffset(from edgePoint: CGPoint, awayFrom center: CGPoint?, distance: CGFloat) -> CGPoint {
        guard let c = center else {
            return CGPoint(x: edgePoint.x, y: edgePoint.y + distance)
        }
        let dx = edgePoint.x - c.x
        let dy = edgePoint.y - c.y
        let len = hypot(dx, dy)
        guard len > 2 else {
            return CGPoint(x: edgePoint.x, y: edgePoint.y + distance)
        }
        return CGPoint(x: edgePoint.x + (dx / len) * distance, y: edgePoint.y + (dy / len) * distance)
    }

    @ViewBuilder
    private func dimensionPill(
        label: String,
        value: Double,
        axis: Int,
        partID: UUID,
        editable: Bool,
        position: CGPoint,
        viewSize: CGSize
    ) -> some View {
        let isPopoverOpen = Binding<Bool>(
            get: { editingAxis == axis },
            set: { if !$0 { editingAxis = nil } }
        )

        Button {
            guard editable else { return }
            draftNumberText = String(format: "%.1f", value)
            editingAxis = axis
        } label: {
            HStack(spacing: 4) {
                Text(label)
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(.secondary)
                Text(String(format: "%.1f mm", value))
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.regularMaterial, in: Capsule())
            .overlay(
                Capsule().strokeBorder(Color.accentColor.opacity(editable ? 0.45 : 0.2), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.12), radius: 4, y: 1)
        }
        .buttonStyle(.plain)
        .help(editable ? "Click to enter exact millimeter size" : "Overall bounding size")
        .popover(isPresented: isPopoverOpen, arrowEdge: .bottom) {
            InlineNumberEditor(
                title: label == "Ø" ? "Diameter (mm)" : (axis == 0 ? "Width (mm)" : axis == 1 ? "Depth (mm)" : "Height (mm)"),
                text: $draftNumberText
            ) { newVal in
                viewModel.resizeNode(nodeID: partID, axis: axis, value: newVal)
                editingAxis = nil
            }
        }
        .position(clampedPoint(position, in: viewSize))
    }

    @ViewBuilder
    private func holeEdgeDistancePills(for guides: HoleEdgeGuides, viewSize: CGSize) -> some View {
        let mode = viewModel.holeEdgeReferenceMode
        let isEditable = (guides.holeID != nil && viewModel.toolMode == .select)
        let hostColor = hostPartColor(for: guides.hostPartID)
        let inv = hostColor.invertedGuideColors
        let uAccent = Color(red: Double(inv.u.x), green: Double(inv.u.y), blue: Double(inv.u.z))
        let vAccent = Color(red: Double(inv.v.x), green: Double(inv.v.y), blue: Double(inv.v.z))

        ForEach(guides.segments, id: \.slot) { seg in
            let dist = seg.displayedDistance(mode: mode)
            if seg.centerDistanceMM >= 0.3,
               let pStart = viewModel.camera.project(seg.worldStart, viewportSize: viewSize),
               let pEnd = viewModel.camera.project(seg.worldEnd, viewportSize: viewSize),
               let pCenter = viewModel.camera.project(guides.worldHoleCenter, viewportSize: viewSize) {
                let segScreenLen = hypot(pEnd.x - pStart.x, pEnd.y - pStart.y)
                if segScreenLen >= 18 {
                    let mid = CGPoint(x: (pStart.x + pEnd.x) * 0.5, y: (pStart.y + pEnd.y) * 0.5)
                    let pillPos = edgePillAdjustedPosition(midpoint: mid, holeCenter: pCenter, start: pStart, end: pEnd)
                    let accent: Color = seg.slot.isPrimaryUAxis ? uAccent : vAccent
                    let isThinWall = (mode == .rim && dist < 1.2)

                    if isEditable, let holeID = guides.holeID {
                        let isPopoverOpen = Binding<Bool>(
                            get: { editingEdgeSlot == seg.slot },
                            set: { if !$0 { editingEdgeSlot = nil } }
                        )

                        Button {
                            draftNumberText = String(format: "%.1f", max(0, dist))
                            editingEdgeSlot = seg.slot
                        } label: {
                            edgeDistanceBadge(
                                edgeLabel: seg.edgeLabel,
                                valueMM: dist,
                                accent: isThinWall ? .red : accent,
                                isNearest: seg.isNearestOnAxis,
                                isRimMode: mode == .rim,
                                interactive: true
                            )
                        }
                        .buttonStyle(.plain)
                        .help("Click to set exact distance from \(seg.edgeLabel) edge")
                        .popover(isPresented: isPopoverOpen, arrowEdge: .bottom) {
                            InlineNumberEditor(
                                title: "\(seg.edgeLabel) Edge to \(mode.displayName) (mm)",
                                text: $draftNumberText
                            ) { newVal in
                                viewModel.setHoleEdgeDistance(holeID: holeID, slot: seg.slot, distanceMM: newVal)
                                editingEdgeSlot = nil
                            }
                        }
                        .position(clampedPoint(pillPos, in: viewSize))
                    } else {
                        edgeDistanceBadge(
                            edgeLabel: seg.edgeLabel,
                            valueMM: dist,
                            accent: isThinWall ? .red : accent,
                            isNearest: seg.isNearestOnAxis,
                            isRimMode: mode == .rim,
                            interactive: false
                        )
                        .position(clampedPoint(pillPos, in: viewSize))
                        .allowsHitTesting(false)
                    }
                }
            }
        }
    }

    private func edgeDistanceBadge(
        edgeLabel: String,
        valueMM: Double,
        accent: Color,
        isNearest: Bool,
        isRimMode: Bool,
        interactive: Bool
    ) -> some View {
        HStack(spacing: 4) {
            Text(edgeLabel)
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(accent)
            Text(String(format: "%.1f mm", valueMM))
                .font(.system(size: 10.5, weight: isNearest ? .bold : .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.primary)
            if isRimMode {
                Text("wall")
                    .font(.system(size: 8.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(.regularMaterial, in: Capsule())
        .overlay(
            Capsule().strokeBorder(
                accent.opacity(isNearest ? (interactive ? 0.75 : 0.65) : 0.35),
                lineWidth: isNearest ? 1.2 : 0.9
            )
        )
        .opacity(isNearest ? 1.0 : 0.88)
        .shadow(color: .black.opacity(0.14), radius: 4, y: 1)
    }

    /// Gently offsets an edge pill away from the hole center badge if they would otherwise overlap on screen.
    private func edgePillAdjustedPosition(
        midpoint: CGPoint,
        holeCenter: CGPoint,
        start: CGPoint,
        end: CGPoint
    ) -> CGPoint {
        let dx = midpoint.x - holeCenter.x
        let dy = midpoint.y - holeCenter.y
        let dist = hypot(dx, dy)
        let minClearance: CGFloat = 34
        if dist < minClearance && dist > 1 {
            let scale = minClearance / dist
            let pushed = CGPoint(x: holeCenter.x + dx * scale, y: holeCenter.y + dy * scale)
            // Keep within the outer endpoint so it stays right on the object
            let outer = hypot(start.x - holeCenter.x, start.y - holeCenter.y) > hypot(end.x - holeCenter.x, end.y - holeCenter.y) ? start : end
            return CGPoint(
                x: (pushed.x + outer.x) * 0.5,
                y: (pushed.y + outer.y) * 0.5
            )
        }
        return midpoint
    }

    private func hostPartColor(for hostPartID: UUID) -> PartColor {
        for part in viewModel.evaluatedParts {
            if part.partID == hostPartID {
                return part.node.color
            }
            if part.holePreviews.contains(where: { $0.ownerPartID == hostPartID }) {
                return part.node.color
            }
        }
        return .studioBlue
    }

    @ViewBuilder
    private func holePill(for preview: EvaluatedHolePreview, viewSize: CGSize) -> some View {
        if let pt = viewModel.camera.project(
            preview.worldEntryPoint + preview.worldNormal * 2.5,
            viewportSize: viewSize
        ) {
            let isSelected = viewModel.selectedHoleID == preview.holeID
            let isPopoverOpen = Binding<Bool>(
                get: { editingHoleID == preview.holeID },
                set: { if !$0 { editingHoleID = nil } }
            )

            Button {
                if isSelected {
                    draftNumberText = String(format: "%.1f", preview.spec.diameter)
                    editingHoleID = preview.holeID
                } else {
                    viewModel.selectHole(holeID: preview.holeID)
                }
            } label: {
                let isThreadedHole = (preview.spec.shape == .circle && preview.spec.isThreaded)
                let pillAccent: Color = isThreadedHole ? .teal : .orange
                HStack(spacing: 4) {
                    Image(systemName: isThreadedHole ? "cylinder.split.1x2.fill" : preview.spec.shape.symbolName)
                        .font(.system(size: 9, weight: .bold))
                    Text(preview.spec.measurementLabel)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
                .foregroundStyle(isSelected ? .white : .primary)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background {
                    if isSelected {
                        Capsule().fill(pillAccent.gradient)
                    } else {
                        Capsule().fill(.regularMaterial)
                    }
                }
                .overlay(
                    Capsule().strokeBorder(
                        isSelected ? Color.white.opacity(0.45) : pillAccent.opacity(0.60),
                        lineWidth: 1
                    )
                )
                .shadow(color: .black.opacity(0.16), radius: 5, y: 2)
            }
            .buttonStyle(.plain)
            .help(isSelected ? "Click to edit hole diameter" : "Click to select & edit hole")
            .popover(isPresented: isPopoverOpen, arrowEdge: .bottom) {
                InlineNumberEditor(
                    title: preview.spec.shape == .circle ? "Hole Diameter (mm)" : "Hole Size (mm)",
                    text: $draftNumberText
                ) { newVal in
                    viewModel.updateHole(holeID: preview.holeID) { h in
                        h.diameter = max(0.5, newVal)
                        if h.shape == .square {
                            h.secondarySize = max(0.5, newVal)
                        }
                    }
                    editingHoleID = nil
                }
            }
            .position(clampedPoint(CGPoint(x: pt.x, y: pt.y - 16), in: viewSize))
        }
    }

    private func clampedPoint(_ p: CGPoint, in size: CGSize) -> CGPoint {
        let w = max(100, size.width)
        let h = max(100, size.height)
        return CGPoint(
            x: min(max(p.x, 54), w - 54),
            y: min(max(p.y, 56), h - 68)
        )
    }
}

struct InlineNumberEditor: View {
    let title: String
    @Binding var text: String
    let onCommit: (Double) -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                TextField("mm", text: $text)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 90)
                    .monospacedDigit()
                    .focused($isFocused)
                    .onSubmit(commit)
                Button("Apply", action: commit)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
        }
        .padding(12)
        .onAppear {
            isFocused = true
        }
    }

    private func commit() {
        let cleaned = text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        if let val = Double(cleaned), val >= 0 {
            onCommit(val)
        }
    }
}
