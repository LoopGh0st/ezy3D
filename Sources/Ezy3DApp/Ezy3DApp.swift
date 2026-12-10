import AppKit
import Ezy3DCore
import SwiftUI

final class Ezy3DAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
enum Ezy3DEntryPoint {
    static func main() {
        let args = CommandLine.arguments
        if args.contains("--mcp-stdio") {
            var port = AISettingsStore.load().mcpPort
            if let idx = args.firstIndex(of: "--port"), idx + 1 < args.count, let parsed = Int(args[idx + 1]) {
                port = parsed
            }
            MCPStdioBridge.run(port: port)
        }
        Ezy3DApplication.main()
    }
}

struct Ezy3DApplication: App {
    @NSApplicationDelegateAdaptor(Ezy3DAppDelegate.self) private var appDelegate
    @StateObject private var viewModel = StudioViewModel()

    var body: some Scene {
        WindowGroup("ezy3D") {
            StudioRootView(viewModel: viewModel)
                .frame(minWidth: 1020, minHeight: 680)
                .onOpenURL { url in
                    viewModel.handleDroppedFiles([url])
                }
        }
        .defaultSize(width: 1320, height: 840)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("AI & MCP Settings…") {
                    viewModel.openAISettings(tab: 0)
                }
                .keyboardShortcut(",", modifiers: .command)
            }

            CommandGroup(replacing: .newItem) {
                Button("New Design…") {
                    viewModel.newDocument(showPrompt: true)
                }
                .keyboardShortcut("n", modifiers: .command)

                Button("Open Project (.ezy3d)…") {
                    viewModel.openProject()
                }
                .keyboardShortcut("o", modifiers: .command)

                Divider()

                Button("Save Project") {
                    viewModel.saveProject()
                }
                .keyboardShortcut("s", modifiers: .command)

                Button("Save Project As…") {
                    viewModel.saveProjectAs()
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])

                Divider()

                Button("Import .STL to Remix…") {
                    viewModel.importSTL()
                }
                .keyboardShortcut("i", modifiers: .command)

                Button("Import .SVG Logo / Outline…") {
                    viewModel.importSVG()
                }
                .keyboardShortcut("i", modifiers: [.command, .shift])

                Divider()

                Button("Export .3MF (Recommended)…") {
                    viewModel.exportModel(format: .threeMF)
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(viewModel.evaluatedParts.isEmpty)

                Button("Export Binary .STL…") {
                    viewModel.exportModel(format: .stl)
                }
                .keyboardShortcut("e", modifiers: [.command, .option])
                .disabled(viewModel.evaluatedParts.isEmpty)
            }

            CommandGroup(replacing: .undoRedo) {
                Button("Undo") {
                    viewModel.undo()
                }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!viewModel.canUndo)

                Button("Redo") {
                    viewModel.redo()
                }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!viewModel.canRedo)
            }

            CommandMenu("Design") {
                Menu("Add Shape") {
                    ForEach(ShapeKind.allCases) { kind in
                        Button(kind.displayName) {
                            viewModel.spawnShape(kind)
                        }
                    }
                    Divider()
                    Button("Involute Gear") {
                        viewModel.spawnGear()
                    }
                    Button("Zip-Tie Strap") {
                        _ = viewModel.spawnZipTie()
                    }
                    Button("Linear Gear Rack") {
                        _ = viewModel.spawnGearRack()
                    }
                    Button("Honeycomb Plate") {
                        viewModel.spawnHoneycombPlate()
                    }
                    Button("3D Text") {
                        viewModel.spawnStandaloneText()
                    }
                }

                Divider()

                Button(viewModel.toolMode == .rotate ? "Exit Rotate Tool" : "Rotate Tool") {
                    viewModel.toggleRotateTool()
                }
                .keyboardShortcut("2", modifiers: .command)

                Button(viewModel.toolMode == .orientFace ? "Exit Orient by Side" : "Orient by Side (Space)") {
                    viewModel.toggleOrientFaceMode()
                }
                .disabled(viewModel.evaluatedParts.isEmpty)

                Button(viewModel.toolMode == .hole ? "Exit Hole Tool" : "Hole Tool") {
                    viewModel.toggleHoleTool()
                }
                .keyboardShortcut("3", modifiers: .command)

                Button(viewModel.toolMode == .stick ? "Cancel Stick & Merge" : "Stick Sides & Merge") {
                    viewModel.toggleStickMode()
                }
                .keyboardShortcut("4", modifiers: .command)
                .disabled(viewModel.document.parts.count < 2)

                Button(viewModel.toolMode == .fitHole ? "Cancel Fit the Hole" : "Fit Object to Hole") {
                    viewModel.toggleFitHoleMode()
                }
                .keyboardShortcut("5", modifiers: .command)
                .disabled(!viewModel.canUseFitHole)

                Button(viewModel.toolMode == .hinge ? "Exit Place Hinge Tool" : "Place Hinge Tool") {
                    viewModel.toggleHingeMode()
                }
                .keyboardShortcut("6", modifiers: .command)

                Button(viewModel.toolMode == .cut ? "Exit Cut Line Tool" : "Cut Line Tool") {
                    viewModel.toggleCutMode()
                }
                .keyboardShortcut("7", modifiers: .command)
                .disabled(viewModel.evaluatedParts.isEmpty)

                Button(viewModel.toolMode == .slide ? "Exit Slide Joint Tool" : "Interlocking Slide Tool") {
                    viewModel.toggleSlideMode()
                }
                .keyboardShortcut("8", modifiers: .command)
                .disabled(viewModel.document.parts.count < 2)

                Button(viewModel.toolMode == .text ? "Exit 3D Text Tool" : "3D Text Tool") {
                    viewModel.toggleTextTool()
                }
                .keyboardShortcut("9", modifiers: .command)

                Button(viewModel.toolMode == .honeycomb ? "Exit Honeycomb Tool" : "Honeycomb Plastic-Saver") {
                    viewModel.toggleHoneycombTool()
                }
                .keyboardShortcut("0", modifiers: .command)
                .disabled(viewModel.evaluatedParts.isEmpty)

                Button(viewModel.toolMode == .sweetTeeth ? "Exit Sweet Teeth Tool" : "Sweet Teeth (Zip-Tie / Rack / Grip) (K)") {
                    viewModel.toggleSweetTeethTool()
                }

                Button(viewModel.toolMode == .measure ? "Exit Measure Tool" : "Measure Caliper Tool") {
                    viewModel.toggleMeasureTool()
                }
                .disabled(viewModel.evaluatedParts.isEmpty)

                Button(viewModel.toolMode == .morpho ? "Exit Morpho Sculpt Tool" : "Morpho Shape Sculpt (W)") {
                    viewModel.toggleMorphoTool()
                }
                .disabled(viewModel.evaluatedParts.isEmpty)

                Button(viewModel.toolMode == .assemblo ? "Exit Assemblo" : "Assemblo Smart Assembly (A)") {
                    viewModel.toggleAssembloMode()
                }
                .disabled(viewModel.evaluatedParts.isEmpty)

                Button(viewModel.toolMode == .testModelo ? "Exit Test-Modelo" : "Test-Modelo Motion & Fit (V)") {
                    viewModel.toggleTestModelo()
                }
                .disabled(viewModel.evaluatedParts.isEmpty)

                Button(viewModel.toolMode == .printPrep ? "Exit Print Prep" : "Print Prep — Brim & Supports (P)") {
                    viewModel.togglePrintPrepMode()
                }
                .disabled(viewModel.evaluatedParts.isEmpty)

                Menu("Mirror Selected") {
                    Button("Flip X (In Place)") { viewModel.mirrorSelectedInPlace(axis: .x) }
                    Button("Flip Y (In Place)") { viewModel.mirrorSelectedInPlace(axis: .y) }
                    Button("Flip Z (In Place)") { viewModel.mirrorSelectedInPlace(axis: .z) }
                    Divider()
                    Button("Mirror Copy X (Left/Right Twin)") { viewModel.mirrorCopySelected(axis: .x) }
                    Button("Mirror Copy Y (Front/Back Twin)") { viewModel.mirrorCopySelected(axis: .y) }
                    Button("Mirror Copy Z") { viewModel.mirrorCopySelected(axis: .z) }
                }
                .disabled(viewModel.selectedPartIDs.isEmpty)

                Menu("Align Selected") {
                    Button("Align Left (X Min)") { viewModel.alignSelected(axis: .x, mode: .min) }
                    Button("Align Center X") { viewModel.alignSelected(axis: .x, mode: .center) }
                    Button("Align Right (X Max)") { viewModel.alignSelected(axis: .x, mode: .max) }
                    Divider()
                    Button("Align Front (Y Min)") { viewModel.alignSelected(axis: .y, mode: .min) }
                    Button("Align Center Y") { viewModel.alignSelected(axis: .y, mode: .center) }
                    Button("Align Back (Y Max)") { viewModel.alignSelected(axis: .y, mode: .max) }
                    Divider()
                    Button("Align Bottom (Z Min)") { viewModel.alignSelected(axis: .z, mode: .min) }
                    Button("Align Center Z") { viewModel.alignSelected(axis: .z, mode: .center) }
                    Button("Align Top (Z Max)") { viewModel.alignSelected(axis: .z, mode: .max) }
                    Divider()
                    Button("Distribute Evenly along X") { viewModel.distributeSelected(axis: .x) }
                        .disabled(viewModel.selectedPartIDs.count < 3)
                    Button("Distribute Evenly along Y") { viewModel.distributeSelected(axis: .y) }
                        .disabled(viewModel.selectedPartIDs.count < 3)
                }
                .disabled(viewModel.selectedPartIDs.count < 2)

                Button(viewModel.isSelectionScrewified ? "Remove Screwify Threads" : "Screwify Selected") {
                    viewModel.toggleScrewifySelection()
                }
                .keyboardShortcut("t", modifiers: .command)
                .disabled(!viewModel.canScrewifySelection)

                Button("Merge Selected") {
                    viewModel.mergeSelected()
                }
                .keyboardShortcut("m", modifiers: .command)
                .disabled(!viewModel.canMergeSelection)

                Button("Subtract Selected") {
                    viewModel.subtractSelected()
                }
                .disabled(!viewModel.canSubtractSelection)

                Button("Unmerge Selected") {
                    viewModel.unmergeSelected()
                }
                .disabled(!viewModel.canUnmergeSelection)

                Divider()

                Button("Duplicate") {
                    viewModel.duplicateSelected()
                }
                .keyboardShortcut("d", modifiers: .command)
                .disabled(viewModel.primarySelectedPartID == nil)

                Button("Drop Flat to Print Bed") {
                    viewModel.dropSelectedToBed()
                }
                .disabled(viewModel.selectedPartIDs.isEmpty)

                Button("Auto-Pack All Parts on Print Bed") {
                    viewModel.autoPackPartsOnBed()
                }
                .keyboardShortcut("p", modifiers: [.command, .shift])
                .disabled(viewModel.evaluatedParts.isEmpty)

                Button(viewModel.showSectionView ? "Hide Cross-Section X-Ray" : "Cross-Section X-Ray View") {
                    viewModel.toggleSectionView()
                }
                .keyboardShortcut("\\", modifiers: .command)
                .disabled(viewModel.evaluatedParts.isEmpty)

                Button(viewModel.isSketchMeOpen ? "Close Sketch Me Studio" : "Sketch Me (2.5D Beta & Photo Studio)") {
                    viewModel.toggleSketchMe()
                }
                .keyboardShortcut("k", modifiers: [.command, .shift])

                Button(viewModel.showOverhangHeatmap ? "Hide Print Check Heatmap" : "Print Check (Overhang Heatmap)") {
                    viewModel.toggleOverhangHeatmap()
                }
                .keyboardShortcut("k", modifiers: .command)

                Button(viewModel.showAIAssistant ? "Hide AI Assistant" : "ezy3D AI Assistant") {
                    viewModel.toggleAIAssistant()
                }
                .keyboardShortcut("j", modifiers: .command)

                Button(viewModel.mcpServerRunning ? "Stop Live MCP Server" : "Start Live MCP Server") {
                    viewModel.setMCPEnabled(!viewModel.mcpServerRunning)
                }

                Button("MCP Server Setup & Config…") {
                    viewModel.openAISettings(tab: 1)
                }

                Button("Delete") {
                    viewModel.deleteSelection()
                }
                .keyboardShortcut(.delete, modifiers: [])
                .disabled(viewModel.selectedPartIDs.isEmpty && viewModel.selectedHoleID == nil)
            }

            CommandMenu("Camera") {
                ForEach(CameraPreset.allCases) { preset in
                    Button("\(preset.rawValue) View") {
                        viewModel.setCameraPreset(preset)
                    }
                }
                Divider()
                Button("Frame Selection") {
                    viewModel.frameCameraOnSelection()
                }
                .keyboardShortcut("f", modifiers: [])
            }
        }
    }
}
