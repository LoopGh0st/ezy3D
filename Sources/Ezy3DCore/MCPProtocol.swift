import Foundation
import simd

// MARK: - Live MCP Tool Activity Record

public struct MCPActivityEntry: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var timestamp: Date
    public var method: String
    public var summary: String
    public var isError: Bool

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        method: String,
        summary: String,
        isError: Bool = false
    ) {
        self.id = id
        self.timestamp = timestamp
        self.method = method
        self.summary = summary
        self.isError = isError
    }
}

public struct MCPRenderResult: Sendable {
    public var pngData: Data
    public var width: Int
    public var height: Int
    public var view: String
    public var savedPath: String?
    public var partCount: Int

    public init(
        pngData: Data,
        width: Int,
        height: Int,
        view: String,
        savedPath: String? = nil,
        partCount: Int
    ) {
        self.pngData = pngData
        self.width = width
        self.height = height
        self.view = view
        self.savedPath = savedPath
        self.partCount = partCount
    }
}

// MARK: - Host Bridge Protocol (implemented on @MainActor by StudioViewModel or headless test host)

@MainActor
public protocol MCPCADHost: AnyObject {
    func mcpGetSceneJSON() -> String
    func mcpGetPrintabilityJSON(overhangThresholdDeg: Double?) -> String
    func mcpAnalyzeSmartSupportsJSON(overhangAngleDeg: Double, maxBridgeSpanMM: Double) -> String
    func mcpRunTestModeloJSON(samples: Int, explodeFactor: Double, openInteractiveMode: Bool) -> String
    func mcpApplyCADActions(_ actions: [AICADAction], summaryTitle: String?) -> AICADExecutionReport
    func mcpExportModel(format: String, path: String, selectedOnly: Bool) throws -> String
    func mcpSaveProject(path: String) throws -> String
    func mcpOpenProject(path: String) throws -> String
    func mcpImportFile(path: String) throws -> String
    func mcpUndo() -> Bool
    func mcpRedo() -> Bool
    func mcpClearScene() -> String
    func mcpSetCameraPreset(_ presetName: String) -> String
    func mcpRenderScreenshot(view: String, width: Int, height: Int, showOverhangs: Bool?, savePath: String?) throws -> MCPRenderResult
    func mcpGetSketchPackage(sketchName: String?, view: String, includeImages: Bool, width: Int, height: Int) -> SketchExportPackage
    func mcpRecordActivity(method: String, summary: String, isError: Bool)
}

public extension MCPCADHost {
    func mcpAnalyzeSmartSupportsJSON(overhangAngleDeg: Double, maxBridgeSpanMM: Double) -> String {
        "{\"error\":\"Smart supports analysis unavailable on this host\"}"
    }

    func mcpRenderScreenshot(view: String, width: Int, height: Int, showOverhangs: Bool?, savePath: String?) throws -> MCPRenderResult {
        throw NSError(domain: "ezy3D.MCP", code: 501, userInfo: [NSLocalizedDescriptionKey: "Offscreen viewport rendering is unavailable on this headless host."])
    }

    func mcpGetSketchPackage(sketchName: String?, view: String, includeImages: Bool, width: Int, height: Int) -> SketchExportPackage {
        SketchExportPackage(blueprintJSON: "{\"sketches\":[],\"connections\":[]}", sheets: [])
    }
}

// MARK: - MCP JSON-RPC 2.0 Router (Streamable HTTP 2025-03-26 + 2024-11-05 Compatible)

public enum MCPProtocolRouter {
    public static let serverName = "ezy3d"
    public static let serverVersion = "2.1.1"
    public static let latestProtocolVersion = "2025-03-26"

    public struct RouteResult: Sendable {
        /// `nil` means the input was a JSON-RPC notification (caller should return HTTP 202 Accepted with empty body).
        public var responseData: Data?
        public var statusCode: Int
    }

    /// Processes a single JSON-RPC 2.0 request OR batch array of requests against `host`.
    @MainActor
    public static func handleJSONRPC(body: Data, host: any MCPCADHost) -> RouteResult {
        guard let parsed = try? JSONSerialization.jsonObject(with: body) else {
            return RouteResult(
                responseData: encodeError(id: nil, code: -32700, message: "Parse error: invalid JSON"),
                statusCode: 400
            )
        }

        if let batch = parsed as? [[String: Any]] {
            var responses: [[String: Any]] = []
            for req in batch {
                if let resp = dispatchSingle(req, host: host) {
                    responses.append(resp)
                }
            }
            if responses.isEmpty {
                return RouteResult(responseData: nil, statusCode: 202)
            }
            let data = try? JSONSerialization.data(withJSONObject: responses)
            return RouteResult(responseData: data, statusCode: 200)
        }

        guard let single = parsed as? [String: Any] else {
            return RouteResult(
                responseData: encodeError(id: nil, code: -32600, message: "Invalid Request: expected JSON object"),
                statusCode: 400
            )
        }

        guard let resp = dispatchSingle(single, host: host) else {
            return RouteResult(responseData: nil, statusCode: 202)
        }
        let data = try? JSONSerialization.data(withJSONObject: resp)
        return RouteResult(responseData: data, statusCode: 200)
    }

    @MainActor
    private static func dispatchSingle(_ req: [String: Any], host: any MCPCADHost) -> [String: Any]? {
        let id = req["id"]
        let isNotification = (id == nil || id is NSNull)

        guard let method = req["method"] as? String else {
            if isNotification { return nil }
            return makeErrorDict(id: id, code: -32600, message: "Missing 'method' field")
        }

        let params = (req["params"] as? [String: Any]) ?? [:]

        switch method {
        case "initialize":
            let clientVersion = (params["protocolVersion"] as? String) ?? latestProtocolVersion
            let negotiated = (clientVersion == "2024-11-05" || clientVersion == "2025-03-26" || clientVersion == "2025-06-18")
                ? clientVersion
                : latestProtocolVersion
            host.mcpRecordActivity(method: "initialize", summary: "MCP client connected (\(negotiated))", isError: false)
            return makeResultDict(id: id, result: [
                "protocolVersion": negotiated,
                "capabilities": [
                    "tools": ["listChanged": false],
                    "resources": ["subscribe": false, "listChanged": false]
                ],
                "serverInfo": [
                    "name": serverName,
                    "version": serverVersion
                ],
                "instructions": """
                You are connected live to ezy3D, a native macOS 3D CAD studio for 3D printing.
                Coordinate system: millimeters (mm), Z-up, print bed lies at Z = 0 centered at (0,0,0), +X right, +Y back, +Z up.
                Call `get_scene` first to inspect existing parts, dimensions, holes, and print bed.
                Use `add_shape`, `modify_part`, `add_hole`, `hollow_and_lid`, or `apply_cad_actions` to build and edit models live—every change renders immediately in the user's 3D viewport and is undoable with ⌘Z.
                Use `screenshot` anytime to visually inspect the live 3D render from any angle (`iso`, `iso_back`, `front`, `back`, `left`, `right`, `top`, `bottom`, or `current`, optionally with `showOverhangs: true`).
                """
            ])

        case "notifications/initialized", "notifications/cancelled":
            return nil

        case "ping":
            return makeResultDict(id: id, result: [:])

        case "tools/list":
            return makeResultDict(id: id, result: [
                "tools": toolDefinitions()
            ])

        case "tools/call":
            guard let toolName = params["name"] as? String else {
                return makeErrorDict(id: id, code: -32602, message: "Missing tool 'name'")
            }
            let args = (params["arguments"] as? [String: Any]) ?? [:]
            let toolResp = executeTool(name: toolName, arguments: args, host: host)
            return makeResultDict(id: id, result: toolResp)

        case "resources/list":
            return makeResultDict(id: id, result: [
                "resources": [
                    [
                        "uri": "ezy3d://scene",
                        "name": "Live 3D Scene",
                        "description": "Current ezy3D document parts, exact millimeter dimensions, holes, shells, and print bed.",
                        "mimeType": "application/json"
                    ],
                    [
                        "uri": "ezy3d://printability",
                        "name": "3D Printability Report",
                        "description": "Live overhang percentage, support requirement, estimated PLA weight, watertight check, and bed fit.",
                        "mimeType": "application/json"
                    ]
                ]
            ])

        case "resources/read":
            guard let uri = params["uri"] as? String else {
                return makeErrorDict(id: id, code: -32602, message: "Missing resource 'uri'")
            }
            switch uri {
            case "ezy3d://scene":
                return makeResultDict(id: id, result: [
                    "contents": [[
                        "uri": uri,
                        "mimeType": "application/json",
                        "text": host.mcpGetSceneJSON()
                    ]]
                ])
            case "ezy3d://printability":
                return makeResultDict(id: id, result: [
                    "contents": [[
                        "uri": uri,
                        "mimeType": "application/json",
                        "text": host.mcpGetPrintabilityJSON(overhangThresholdDeg: nil)
                    ]]
                ])
            default:
                return makeErrorDict(id: id, code: -32602, message: "Unknown resource URI: \(uri)")
            }

        default:
            if isNotification { return nil }
            return makeErrorDict(id: id, code: -32601, message: "Method not found: \(method)")
        }
    }

    // MARK: - Tool Execution

    @MainActor
    private static func executeTool(name: String, arguments: [String: Any], host: any MCPCADHost) -> [String: Any] {
        func ok(_ text: String) -> [String: Any] {
            ["content": [["type": "text", "text": text]], "isError": false]
        }
        func fail(_ text: String) -> [String: Any] {
            host.mcpRecordActivity(method: name, summary: text, isError: true)
            return ["content": [["type": "text", "text": text]], "isError": true]
        }

        switch name {
        case "get_scene":
            let json = host.mcpGetSceneJSON()
            host.mcpRecordActivity(method: "get_scene", summary: "Read live 3D scene", isError: false)
            return ok(json)

        case "check_printability":
            let deg = (arguments["overhangThresholdDeg"] as? NSNumber)?.doubleValue
            let json = host.mcpGetPrintabilityJSON(overhangThresholdDeg: deg)
            host.mcpRecordActivity(method: "check_printability", summary: "Checked printability & overhangs", isError: false)
            return ok(json)

        case "test_modelo":
            let samples = (arguments["samples"] as? NSNumber)?.intValue ?? 7
            let explode = (arguments["explodeFactor"] as? NSNumber)?.doubleValue ?? 0.0
            let openUI = (arguments["openInteractiveMode"] as? Bool) ?? false
            let json = host.mcpRunTestModeloJSON(samples: samples, explodeFactor: explode, openInteractiveMode: openUI)
            host.mcpRecordActivity(method: "test_modelo", summary: "Ran Test-Modelo motion & collision sweep (\(samples) poses)", isError: false)
            return ok(json)

        case "assemblo":
            let op = (arguments["operation"] as? String ?? "magic").lowercased()
            let actionType: String
            switch op {
            case "mate": actionType = "assemblo_mate"
            case "connector": actionType = "assemblo_connector"
            case "printbed", "assembled", "savepose", "layout": actionType = "assemblo_layout"
            default: actionType = "assemblo_magic"
            }
            var rawArgs = arguments
            if actionType == "assemblo_layout" && rawArgs["mode"] == nil {
                rawArgs["mode"] = op
            }
            let action = makeAction(type: actionType, from: rawArgs)
            let report = host.mcpApplyCADActions([action], summaryTitle: "MCP assemblo (\(op))")
            return formatActionReport(toolName: name, report: report, host: host)

        case "print_prep":
            let action = makeAction(type: "set_print_prep", from: arguments)
            let report = host.mcpApplyCADActions([action], summaryTitle: "MCP print_prep")
            return formatActionReport(toolName: name, report: report, host: host)

        case "smart_supports":
            let mode = (arguments["mode"] as? String ?? "analyze").lowercased()
            let angle = (arguments["overhangAngleDeg"] as? NSNumber)?.doubleValue ?? 50.0
            let bridge = (arguments["maxBridgeSpanMM"] as? NSNumber)?.doubleValue ?? 13.5
            if mode == "analyze" {
                let json = host.mcpAnalyzeSmartSupportsJSON(overhangAngleDeg: angle, maxBridgeSpanMM: bridge)
                host.mcpRecordActivity(method: "smart_supports", summary: "Analyzed 6 orientations, bridges & minimal support pins", isError: false)
                return ok(json)
            } else {
                let action = makeAction(type: "smart_supports", from: arguments)
                let report = host.mcpApplyCADActions([action], summaryTitle: "MCP smart_supports (apply)")
                return formatActionReport(toolName: name, report: report, host: host)
            }

        case "add_shape":
            let action = makeAction(type: "add_primitive", from: arguments)
            let report = host.mcpApplyCADActions([action], summaryTitle: "MCP add_shape")
            return formatActionReport(toolName: name, report: report, host: host)

        case "modify_part":
            let action = makeAction(type: "modify_part", from: arguments)
            let report = host.mcpApplyCADActions([action], summaryTitle: "MCP modify_part")
            return formatActionReport(toolName: name, report: report, host: host)

        case "add_hole":
            let action = makeAction(type: "add_hole", from: arguments)
            let report = host.mcpApplyCADActions([action], summaryTitle: "MCP add_hole")
            return formatActionReport(toolName: name, report: report, host: host)

        case "hollow_and_lid":
            var actions: [AICADAction] = [makeAction(type: "set_shell", from: arguments)]
            if (arguments["makeLid"] as? Bool) == true {
                var lidArgs: [String: Any] = [:]
                if let t = arguments["target"] { lidArgs["target"] = t }
                if let lt = arguments["lidThicknessMM"] { lidArgs["lidThicknessMM"] = lt }
                if let ld = arguments["lipDepthMM"] { lidArgs["lipDepthMM"] = ld }
                if let clr = arguments["clearanceMM"] { lidArgs["clearanceMM"] = clr }
                if let col = arguments["lidColor"] { lidArgs["color"] = col }
                actions.append(makeAction(type: "make_matching_lid", from: lidArgs))
            }
            let report = host.mcpApplyCADActions(actions, summaryTitle: "MCP hollow_and_lid")
            return formatActionReport(toolName: name, report: report, host: host)

        case "add_gear":
            var actions: [AICADAction] = [makeAction(type: "add_gear", from: arguments)]
            if (arguments["makeMate"] as? Bool) == true {
                var mateArgs: [String: Any] = ["target": "selected"]
                if let mt = arguments["mateTeeth"] { mateArgs["mateTeeth"] = mt }
                if let clr = arguments["radialClearanceMM"] { mateArgs["radialClearanceMM"] = clr }
                if let col = arguments["mateColor"] { mateArgs["color"] = col }
                actions.append(makeAction(type: "make_meshing_gear", from: mateArgs))
            }
            let report = host.mcpApplyCADActions(actions, summaryTitle: "MCP add_gear")
            return formatActionReport(toolName: name, report: report, host: host)

        case "morpho_shape":
            let action = makeAction(type: "set_morpho", from: arguments)
            let report = host.mcpApplyCADActions([action], summaryTitle: "MCP morpho_shape")
            return formatActionReport(toolName: name, report: report, host: host)

        case "add_sweet_teeth":
            let templateRaw = (arguments["template"] as? String)?.lowercased()
            let action: AICADAction
            if templateRaw == "ziptie" || templateRaw == "zip_tie" {
                action = makeAction(type: "add_zip_tie", from: arguments)
            } else if templateRaw == "gearrack" || templateRaw == "gear_rack" {
                action = makeAction(type: "add_gear_rack", from: arguments)
            } else {
                action = makeAction(type: "add_sweet_teeth", from: arguments)
            }
            let report = host.mcpApplyCADActions([action], summaryTitle: "MCP add_sweet_teeth")
            return formatActionReport(toolName: name, report: report, host: host)

        case "apply_cad_actions":
            guard let rawList = arguments["actions"] as? [[String: Any]], !rawList.isEmpty else {
                return fail("Expected non-empty 'actions' array.")
            }
            var actions: [AICADAction] = []
            for item in rawList {
                guard let t = (item["type"] ?? item["action"]) as? String else { continue }
                actions.append(makeAction(type: t.lowercased(), from: item))
            }
            guard !actions.isEmpty else { return fail("No valid actions found in 'actions' array.") }
            let report = host.mcpApplyCADActions(actions, summaryTitle: "MCP batch (\(actions.count) ops)")
            return formatActionReport(toolName: name, report: report, host: host)

        case "export_model":
            guard let path = arguments["path"] as? String, !path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return fail("Missing required 'path' parameter.")
            }
            let fmt = (arguments["format"] as? String)?.lowercased() ?? (path.lowercased().hasSuffix(".stl") ? "stl" : "3mf")
            let selectedOnly = (arguments["selectedOnly"] as? Bool) ?? false
            do {
                let msg = try host.mcpExportModel(format: fmt, path: path, selectedOnly: selectedOnly)
                host.mcpRecordActivity(method: "export_model", summary: msg, isError: false)
                return ok(msg)
            } catch {
                return fail("Export failed: \(error.localizedDescription)")
            }

        case "save_project":
            guard let path = arguments["path"] as? String, !path.isEmpty else {
                return fail("Missing required 'path' parameter (.ezy3d).")
            }
            do {
                let msg = try host.mcpSaveProject(path: path)
                host.mcpRecordActivity(method: "save_project", summary: msg, isError: false)
                return ok(msg)
            } catch {
                return fail("Save failed: \(error.localizedDescription)")
            }

        case "open_project":
            guard let path = arguments["path"] as? String, !path.isEmpty else {
                return fail("Missing required 'path' parameter (.ezy3d).")
            }
            do {
                let msg = try host.mcpOpenProject(path: path)
                host.mcpRecordActivity(method: "open_project", summary: msg, isError: false)
                return ok(msg)
            } catch {
                return fail("Open failed: \(error.localizedDescription)")
            }

        case "import_file":
            guard let path = arguments["path"] as? String, !path.isEmpty else {
                return fail("Missing required 'path' parameter (.stl or .svg).")
            }
            do {
                let msg = try host.mcpImportFile(path: path)
                host.mcpRecordActivity(method: "import_file", summary: msg, isError: false)
                return ok(msg)
            } catch {
                return fail("Import failed: \(error.localizedDescription)")
            }

        case "undo":
            let did = host.mcpUndo()
            let msg = did ? "Undid last edit." : "Nothing to undo."
            host.mcpRecordActivity(method: "undo", summary: msg, isError: false)
            return ok(msg)

        case "redo":
            let did = host.mcpRedo()
            let msg = did ? "Redid edit." : "Nothing to redo."
            host.mcpRecordActivity(method: "redo", summary: msg, isError: false)
            return ok(msg)

        case "clear_scene":
            let msg = host.mcpClearScene()
            host.mcpRecordActivity(method: "clear_scene", summary: msg, isError: false)
            return ok(msg)

        case "set_camera":
            let preset = (arguments["preset"] as? String) ?? "frame"
            let msg = host.mcpSetCameraPreset(preset)
            host.mcpRecordActivity(method: "set_camera", summary: msg, isError: false)
            return ok(msg)

        case "screenshot":
            let viewName = ((arguments["view"] as? String) ?? "iso").lowercased()
            let rawW = (arguments["width"] as? NSNumber)?.intValue ?? 640
            let rawH = (arguments["height"] as? NSNumber)?.intValue ?? 420
            let w = max(240, min(1280, rawW))
            let h = max(180, min(960, rawH))
            let showOverhangs: Bool? = {
                if let num = arguments["showOverhangs"] as? NSNumber, CFGetTypeID(num) == CFBooleanGetTypeID() {
                    return num.boolValue
                }
                return arguments["showOverhangs"] as? Bool
            }()
            let savePath = (arguments["savePath"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanSavePath = (savePath?.isEmpty == false) ? savePath : nil
            do {
                let rendered = try host.mcpRenderScreenshot(
                    view: viewName,
                    width: w,
                    height: h,
                    showOverhangs: showOverhangs,
                    savePath: cleanSavePath
                )
                var meta: [String: Any] = [
                    "view": rendered.view,
                    "width": rendered.width,
                    "height": rendered.height,
                    "bytes": rendered.pngData.count,
                    "partCount": rendered.partCount,
                    "renderer": "metal-msaa4x"
                ]
                if let sp = rendered.savedPath {
                    meta["savedPath"] = sp
                }
                let metaText: String
                if let d = try? JSONSerialization.data(withJSONObject: meta, options: [.sortedKeys]),
                   let s = String(data: d, encoding: .utf8) {
                    metaText = s
                } else {
                    metaText = "Rendered \(rendered.view) (\(rendered.width)×\(rendered.height))"
                }
                host.mcpRecordActivity(
                    method: "screenshot",
                    summary: "Rendered \(rendered.view) view (\(rendered.width)×\(rendered.height) PNG)",
                    isError: false
                )
                return [
                    "content": [
                        [
                            "type": "image",
                            "data": rendered.pngData.base64EncodedString(),
                            "mimeType": "image/png"
                        ],
                        [
                            "type": "text",
                            "text": metaText
                        ]
                    ],
                    "isError": false
                ]
            } catch {
                host.mcpRecordActivity(method: "screenshot", summary: error.localizedDescription, isError: true)
                return fail(error.localizedDescription)
            }

        case "get_sketch":
            let sketchFilter = (arguments["sketchName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let viewMode = ((arguments["view"] as? String) ?? "all").lowercased()
            let includeImages: Bool = {
                if let num = arguments["includeImages"] as? NSNumber, CFGetTypeID(num) == CFBooleanGetTypeID() {
                    return num.boolValue
                }
                return (arguments["includeImages"] as? Bool) ?? true
            }()
            let rawW = (arguments["width"] as? NSNumber)?.intValue ?? 960
            let rawH = (arguments["height"] as? NSNumber)?.intValue ?? 640
            let w = max(320, min(1400, rawW))
            let h = max(240, min(1000, rawH))
            let saveDir = (arguments["saveDir"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)

            let pkg = host.mcpGetSketchPackage(
                sketchName: (sketchFilter?.isEmpty == false) ? sketchFilter : nil,
                view: viewMode,
                includeImages: includeImages,
                width: w,
                height: h
            )

            var contentBlocks: [[String: Any]] = []
            var savedFiles: [String] = []
            if let dir = saveDir, !dir.isEmpty {
                let dirURL = URL(fileURLWithPath: dir, isDirectory: true)
                try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
                for sheet in pkg.sheets {
                    let safeTag = sheet.viewTag.replacingOccurrences(of: " ", with: "_").replacingOccurrences(of: "/", with: "_")
                    let outURL = dirURL.appendingPathComponent("sketch_\(safeTag).png")
                    if (try? sheet.pngData.write(to: outURL, options: .atomic)) != nil {
                        savedFiles.append(outURL.path)
                    }
                }
            }

            for sheet in pkg.sheets {
                contentBlocks.append([
                    "type": "image",
                    "data": sheet.pngData.base64EncodedString(),
                    "mimeType": "image/png"
                ])
            }
            var textPayload = pkg.blueprintJSON
            if !savedFiles.isEmpty {
                textPayload += "\n\nSAVED_SKETCH_PNGS:\n" + savedFiles.joined(separator: "\n")
            }
            contentBlocks.append([
                "type": "text",
                "text": textPayload
            ])

            host.mcpRecordActivity(
                method: "get_sketch",
                summary: "Sent Sketch Me blueprint (\(pkg.sheets.count) rendered image\(pkg.sheets.count == 1 ? "" : "s"))",
                isError: false
            )
            return [
                "content": contentBlocks,
                "isError": false
            ]

        default:
            return fail("Unknown tool: \(name)")
        }
    }

    @MainActor
    private static func formatActionReport(toolName: String, report: AICADExecutionReport, host: any MCPCADHost) -> [String: Any] {
        let summaryText = report.appliedSummaries.isEmpty
            ? (report.warnings.first ?? "No changes applied.")
            : report.appliedSummaries.joined(separator: "; ")
        host.mcpRecordActivity(
            method: toolName,
            summary: summaryText,
            isError: !report.didModifyDocument && !report.warnings.isEmpty
        )

        var payload: [String: Any] = [
            "applied": report.appliedSummaries,
            "warnings": report.warnings,
            "didModifyDocument": report.didModifyDocument
        ]
        if let sceneData = host.mcpGetSceneJSON().data(using: .utf8),
           let sceneObj = try? JSONSerialization.jsonObject(with: sceneData) {
            payload["scene"] = sceneObj
        }
        let text: String
        if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]),
           let s = String(data: data, encoding: .utf8) {
            text = s
        } else {
            text = summaryText
        }
        return [
            "content": [["type": "text", "text": text]],
            "isError": !report.didModifyDocument && !report.warnings.isEmpty
        ]
    }

    private static func makeAction(type: String, from dict: [String: Any]) -> AICADAction {
        var params: [String: JSONValue] = [:]
        for (k, v) in dict {
            params[k] = toJSONValue(v)
        }
        return AICADAction(type: type, params: params)
    }

    private static func toJSONValue(_ value: Any) -> JSONValue {
        if let b = value as? Bool {
            // Check CFBoolean explicitly because NSNumber bridges Bool & Double in Foundation!
            if let num = value as? NSNumber, CFGetTypeID(num) == CFBooleanGetTypeID() {
                return .bool(b)
            }
        }
        if let num = value as? NSNumber {
            if CFGetTypeID(num) == CFBooleanGetTypeID() {
                return .bool(num.boolValue)
            }
            return .number(num.doubleValue)
        }
        if let s = value as? String { return .string(s) }
        if let arr = value as? [Any] { return .array(arr.map { toJSONValue($0) }) }
        if let obj = value as? [String: Any] {
            var mapped: [String: JSONValue] = [:]
            for (k, v) in obj { mapped[k] = toJSONValue(v) }
            return .object(mapped)
        }
        return .null
    }

    // MARK: - MCP Tool Catalog & JSON Schemas

    public static func toolDefinitions() -> [[String: Any]] {
        [
            [
                "name": "get_scene",
                "description": "Inspect the live ezy3D 3D scene in millimeters (Z-up): returns all parts, exact dimensions, bounding boxes, holes, shells, bevels, threads, print bed, and current selection.",
                "inputSchema": [
                    "type": "object",
                    "properties": [:] as [String: Any]
                ]
            ],
            [
                "name": "apply_cad_actions",
                "description": """
                Execute one or more non-destructive, guaranteed-watertight ezy3D CAD actions atomically (single Undo step).
                Supported action `type` values:
                - `add_primitive` (kind: box|roundedBox|cylinder|sphere|cone|hexPrism|tube|wedge, name, color, width, depth, height, diameter, topDiameter, innerDiameter, cornerRadius, position, rotationDeg)
                - `modify_part` (target, name, color, width, depth, height, diameter, cornerRadius, position, moveDelta, rotationDeg, rotateDelta, scaleFactor)
                - `delete_part` (target)
                - `duplicate_part` (target, newName, offset)
                - `add_hole` (target, name, face: top|bottom|front|back|left|right, shape: circle|square|slot|hex, diameter, secondarySize, isThrough, depth, offsetU, offsetV, counterboreEnabled, isThreaded, threadPitch, preset: m2..m12|mag_6x2|mag_6x3|mag_8x3|mag_10x3|hsi_m2..m5|port_usbc|port_microsd|mount_keychain|mount_ziptie, screwStyle)
                - `modify_hole` / `delete_hole` (target, partTarget, diameter, secondarySize, isThrough, depth, isThreaded, threadPitch)
                - `set_shell` (target, enabled, wallThicknessMM, floorThicknessMM, openFace: top|bottom|front|back|left|right|closed)
                - `make_matching_lid` (target, lidThicknessMM, lipDepthMM, clearanceMM, color)
                - `set_bevel` (target, enabled, sizeMM, applyTop, applyBottom)
                - `set_thread` (target, enabled, pitch, depth, region: full|top|bottom, leftHanded)
                - `add_honeycomb` (target, face, cellSizeMM, wallThicknessMM, outerBorderMM, isThrough, depthMM, rotationDeg)
                - `add_text` (target, text, face, mode: emboss|engrave|cutThrough, fontStyle: boldSans|rounded|serif|mono, fontName: optional Arabic/English macOS font family, sizeMM, depthMM, offsetU, offsetV)
                - `add_standalone_text` (text, name, fontStyle, fontName: optional Arabic/English macOS font family, sizeMM, heightMM, hasBackingPlate, backingThicknessMM, color, position)
                - `pattern_part` (target, kind: linear|circular, countX, countY, spacingXMM, spacingYMM, count, radiusMM, rotateCopies)
                - `pattern_hole` (target, partTarget, kind: linear|circular, countU, countV, spacingUMM, spacingVMM, count, radiusMM)
                - `boolean_op` (op: union|subtract, targets: [name1, name2], newName)
                - `mirror_part` (target, axis: x|y|z, makeCopy)
                - `align_parts` (targets, axis: x|y|z, mode: min|center|max)
                - `drop_to_bed` (target: name|'all')
                - `auto_pack` (gapMM)
                - `set_print_bed` (preset: a1mini|ender3|prusamk4|bambu256|voron300|voron350 OR width/depth/height)
                - `add_gear` (name, teeth, moduleMM, thicknessMM, style: spur|helical|herringbone, helixAngleDeg, backlashMM, boreStyle: none|round|dShaft|hex, boreDiameterMM, lightenHoles, color, position)
                - `make_meshing_gear` (target, mateTeeth, radialClearanceMM, color)
                - `set_morpho` (target, enabled, preset: twistedVase|hourglass|ribbedGrip|curvedArch|spiralShell|rippleForm, twistDeg, taperPercent, bulgePercent, bendDeg, waveAmplitudeMM, waveFrequency, waveMode: radialFlutes|horizontalRipples|spiral)
                - `add_sweet_teeth` (target, face, profile: ratchet|gearRack|grip|square, mode: raised|recessed, pitchMM, toothHeightMM, lengthMM, stripWidthMM, rotationDeg, flipDirection, offsetU, offsetV)
                - `add_zip_tie` (name, lengthMM, widthMM, thicknessMM, color, position)
                - `add_gear_rack` (name, moduleMM, teethCount, barDepthMM, thicknessMM, color, position)
                """,
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "actions": [
                            "type": "array",
                            "description": "Ordered list of ezy3D CAD action objects to apply atomically.",
                            "items": ["type": "object"]
                        ]
                    ],
                    "required": ["actions"]
                ]
            ],
            [
                "name": "add_shape",
                "description": "Add a watertight 3D primitive shape grounded flat on the Z=0 print bed.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "kind": ["type": "string", "enum": ["box", "roundedBox", "cylinder", "sphere", "cone", "hexPrism", "tube", "wedge"]],
                        "name": ["type": "string"],
                        "color": ["type": "string", "enum": ["studioBlue", "warmClay", "sageGreen", "coral", "slate", "amber", "lavender", "ivory"]],
                        "width": ["type": "number", "description": "Width in mm (box/roundedBox/wedge)"],
                        "depth": ["type": "number", "description": "Depth in mm (box/roundedBox/wedge)"],
                        "height": ["type": "number", "description": "Height in mm"],
                        "diameter": ["type": "number", "description": "Outer diameter or across-flats in mm (cylinder/sphere/cone/hexPrism/tube)"],
                        "innerDiameter": ["type": "number", "description": "Inner bore diameter in mm (tube)"],
                        "cornerRadius": ["type": "number", "description": "Corner radius in mm (roundedBox)"],
                        "position": ["type": "array", "items": ["type": "number"], "description": "Optional [x, y] or [x, y, z] in mm; omitting z grounds flat on Z=0"]
                    ],
                    "required": ["kind"]
                ]
            ],
            [
                "name": "modify_part",
                "description": "Resize, move, rotate, recolor, rename, or scale an existing 3D part in the scene.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "target": ["type": "string", "description": "Part name, UUID, or 'selected'"],
                        "name": ["type": "string"],
                        "color": ["type": "string"],
                        "width": ["type": "number"],
                        "depth": ["type": "number"],
                        "height": ["type": "number"],
                        "diameter": ["type": "number"],
                        "cornerRadius": ["type": "number"],
                        "position": ["type": "array", "items": ["type": "number"]],
                        "moveDelta": ["type": "array", "items": ["type": "number"]],
                        "rotationDeg": ["type": "array", "items": ["type": "number"]],
                        "scaleFactor": ["type": "number"]
                    ]
                ]
            ],
            [
                "name": "add_hole",
                "description": "Punch an editable hole, threaded bore, M2–M12 screw hole, press-fit magnet pocket, brass heat-set insert bore, or USB-C/microSD cutout onto any face of a part.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "target": ["type": "string", "description": "Target part name, UUID, or 'selected'"],
                        "name": ["type": "string"],
                        "face": ["type": "string", "enum": ["top", "bottom", "front", "back", "left", "right"]],
                        "shape": ["type": "string", "enum": ["circle", "square", "slot", "hex"]],
                        "diameter": ["type": "number"],
                        "secondarySize": ["type": "number"],
                        "isThrough": ["type": "boolean"],
                        "depth": ["type": "number"],
                        "offsetU": ["type": "number", "description": "Horizontal offset from face center in mm"],
                        "offsetV": ["type": "number", "description": "Vertical offset from face center in mm"],
                        "isThreaded": ["type": "boolean"],
                        "threadPitch": ["type": "number"],
                        "counterboreEnabled": ["type": "boolean"],
                        "preset": ["type": "string", "description": "Optional preset: m2..m12, mag_6x2, mag_6x3, mag_8x3, mag_10x3, hsi_m2..m5, port_usbc, port_microsd, mount_keychain, mount_ziptie"],
                        "screwStyle": ["type": "string", "enum": ["clearance", "selfTapping", "heatSetInsert", "printedThread"]]
                    ]
                ]
            ],
            [
                "name": "hollow_and_lid",
                "description": "Hollow any shape into a 3D-printable enclosure with exact wall & floor thickness, and optionally spawn a matching flat-on-bed drop-in lid beside it.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "target": ["type": "string", "description": "Target part name, UUID, or 'selected'"],
                        "wallThicknessMM": ["type": "number", "description": "Wall thickness in mm (default 2.4)"],
                        "floorThicknessMM": ["type": "number", "description": "Floor thickness in mm (default 2.4)"],
                        "openFace": ["type": "string", "enum": ["top", "bottom", "front", "back", "left", "right", "closed"]],
                        "makeLid": ["type": "boolean", "description": "If true, spawns a watertight upside-down matching lid flat on Z=0"],
                        "clearanceMM": ["type": "number", "description": "Lid fit clearance in mm (default 0.25)"]
                    ]
                ]
            ],
            [
                "name": "add_gear",
                "description": "Create a precision 3D-printable Involute Gear (Spur, Helical, or Herringbone) with straight motor-shaft bore and optional 1-click auto-meshed companion mate gear!",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "name": ["type": "string"],
                        "teeth": ["type": "integer", "description": "Number of teeth (6..120, default 20)"],
                        "moduleMM": ["type": "number", "description": "Metric module in mm (Pitch Ø = module × teeth, default 2.0)"],
                        "thicknessMM": ["type": "number", "description": "Face width / height in mm (default 8.0)"],
                        "style": ["type": "string", "enum": ["spur", "helical", "herringbone"]],
                        "helixAngleDeg": ["type": "number", "description": "Helix angle in degrees for helical/herringbone (default 22)"],
                        "backlashMM": ["type": "number", "description": "3D-print tooth clearance in mm (default 0.15)"],
                        "boreStyle": ["type": "string", "enum": ["none", "round", "dShaft", "hex"]],
                        "boreDiameterMM": ["type": "number", "description": "Center shaft bore diameter in mm (default 5.2)"],
                        "lightenHoles": ["type": "boolean", "description": "Add spoke weight-saving holes when web is wide enough"],
                        "color": ["type": "string"],
                        "position": ["type": "array", "items": ["type": "number"]],
                        "makeMate": ["type": "boolean", "description": "If true, also spawns a perfectly meshed mate gear beside it!"],
                        "mateTeeth": ["type": "integer", "description": "Tooth count for the meshing mate gear (default 12)"],
                        "mateColor": ["type": "string"]
                    ]
                ]
            ],
            [
                "name": "morpho_shape",
                "description": "Morph any 3D shape non-destructively with ezy3D Morpho: helical Twist, Taper, Bulge/Pinch, Circular Bend, Radial Flutes / Horizontal Ripples / Spiral Waves, or 1-click presets.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "target": ["type": "string", "description": "Target part name, UUID, or 'selected'"],
                        "enabled": ["type": "boolean", "description": "Set false to clear Morpho and restore original shape"],
                        "preset": ["type": "string", "enum": ["twistedVase", "hourglass", "ribbedGrip", "curvedArch", "spiralShell", "rippleForm"]],
                        "twistDeg": ["type": "number", "description": "Helical twist from bottom to top in degrees (-360..360)"],
                        "taperPercent": ["type": "number", "description": "Linear top taper in percent (-75..100)"],
                        "bulgePercent": ["type": "number", "description": "Mid-height bulge (+) or hourglass pinch (-) in percent (-60..80)"],
                        "bendDeg": ["type": "number", "description": "Circular arch bend along X-Z in degrees (-180..180)"],
                        "waveAmplitudeMM": ["type": "number", "description": "Wave / flute / ripple depth in mm (0..8)"],
                        "waveFrequency": ["type": "integer", "description": "Number of flutes or ripples (2..18)"],
                        "waveMode": ["type": "string", "enum": ["radialFlutes", "horizontalRipples", "spiral"]]
                    ]
                ]
            ],
            [
                "name": "add_sweet_teeth",
                "description": "Sweet Teeth tool — stamp Raised or Cut-In Zip-Tie Ratchet teeth, Linear Gear Rack teeth, Grip serrations, or Square timing/detent teeth onto any face of a part (or spawn a ready-to-print zip_tie or gear_rack template).",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "template": ["type": "string", "enum": ["zip_tie", "gear_rack"], "description": "Optional: spawn a standalone Zip-Tie Strap or Gear Rack template instead of stamping onto a target part"],
                        "target": ["type": "string", "description": "Target part name, UUID, or 'selected'"],
                        "face": ["type": "string", "enum": ["top", "bottom", "front", "back", "left", "right"]],
                        "profile": ["type": "string", "enum": ["ratchet", "gearRack", "grip", "square"]],
                        "mode": ["type": "string", "enum": ["raised", "recessed"]],
                        "pitchMM": ["type": "number", "description": "Tooth pitch in mm"],
                        "toothHeightMM": ["type": "number", "description": "Tooth height in mm"],
                        "lengthMM": ["type": "number", "description": "Total toothed strip length in mm"],
                        "stripWidthMM": ["type": "number", "description": "Width across tooth crests in mm"],
                        "rotationDeg": ["type": "number"],
                        "flipDirection": ["type": "boolean", "description": "Flip one-way ratchet lock direction"],
                        "moduleMM": ["type": "number", "description": "Metric module for Gear Rack (default 2.0)"],
                        "teethCount": ["type": "integer", "description": "Tooth count for Gear Rack template (default 12)"]
                    ]
                ]
            ],
            [
                "name": "check_printability",
                "description": "Analyze the live scene for 3D-printing overhangs, support requirements, estimated PLA filament grams, watertightness, floating parts, and print-bed fit.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "overhangThresholdDeg": ["type": "number", "description": "Overhang limit angle in degrees (default 45)"]
                    ]
                ]
            ],
            [
                "name": "assemblo",
                "description": "ezy3D Assemblo Smart Assembly Engine: magnetically snap parts together (Face-to-Face, Pin-in-Hole, Gear Mesh, Rack & Pinion, Coaxial Stack), add 3D-printable Alignment Pins / Hex Key / Magnet Pockets across touching seams, run 1-click Magic Auto-Assemble, or toggle cleanly between Assembled 3D View and flat-on-bed Print Layout.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "operation": ["type": "string", "enum": ["mate", "connector", "magic", "printBed", "assembled", "savePose"], "description": "Assembly action to perform"],
                        "moving": ["type": "string", "description": "For mate: moving part name or ID"],
                        "target": ["type": "string", "description": "For mate: stationary target part name or ID"],
                        "mateKind": ["type": "string", "enum": ["auto", "faceToFace", "coaxialInsert", "gearMesh", "rackPinion", "coaxialStack", "alignFlush"]],
                        "movingFace": ["type": "string", "enum": ["top", "bottom", "front", "back", "left", "right"]],
                        "targetFace": ["type": "string", "enum": ["top", "bottom", "front", "back", "left", "right"]],
                        "partA": ["type": "string", "description": "For connector: first touching part name or ID"],
                        "partB": ["type": "string", "description": "For connector: second touching part name or ID"],
                        "kind": ["type": "string", "enum": ["alignmentPins", "singlePeg", "hexKey", "magnetPockets"]],
                        "diameterMM": ["type": "number"],
                        "lengthMM": ["type": "number"],
                        "clearanceMM": ["type": "number"],
                        "flipped": ["type": "boolean"],
                        "spinDeg": ["type": "number"],
                        "autoClear": ["type": "boolean"]
                    ],
                    "required": ["operation"]
                ]
            ],
            [
                "name": "print_prep",
                "description": "Prepare models for Creality Slicer / Cura / Bambu Studio by adding built-in 3D-printable Outer Brim or Corner Mouse Ears (exact Z=0 footprint) and Auto Breakaway Supports (Pillars or Tree Branches with exact Z breakaway gap), automatically baked into STL & 3MF exports.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "brimEnabled": ["type": "boolean"],
                        "brimTargets": ["type": "array", "items": ["type": "string"], "description": "Optional specific part names/IDs that get Brim (omit for all)"],
                        "brimStyle": ["type": "string", "enum": ["outerBrim", "mouseEars"]],
                        "brimWidthMM": ["type": "number"],
                        "brimThicknessMM": ["type": "number"],
                        "peelGapMM": ["type": "number"],
                        "earDiameterMM": ["type": "number"],
                        "includeInnerHoles": ["type": "boolean"],
                        "supportsEnabled": ["type": "boolean"],
                        "supportTargets": ["type": "array", "items": ["type": "string"], "description": "Optional specific part names/IDs that get Supports (omit for all)"],
                        "supportStyle": ["type": "string", "enum": ["pillars", "tree"]],
                        "placement": ["type": "string", "enum": ["bedOnly", "everywhere"]],
                        "overhangAngleDeg": ["type": "number"],
                        "density": ["type": "string", "enum": ["light", "normal", "dense"]],
                        "zGapMM": ["type": "number"]
                    ]
                ]
            ],
            [
                "name": "smart_supports",
                "description": "AI Smart Supports Advisor: in 'analyze' mode returns a complete 6-orientation printability score, bridge-skip detection, overhang island coordinates, and surgical minimal pin plan for every part; in 'apply' mode installs bridge-aware surgical support pins (or AI-chosen customPins), selective per-part Brim/Mouse Ears, and optional optimal bed re-orientation.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "mode": ["type": "string", "enum": ["analyze", "apply"], "description": "'analyze' inspects all 6 orientations & overhang islands; 'apply' commits the minimal support strategy"],
                        "applyReorientations": ["type": "boolean", "description": "When mode='apply', also rotate parts onto their optimal low-support face on Z=0"],
                        "overhangAngleDeg": ["type": "number", "description": "Overhang limit from vertical in degrees (default 50)"],
                        "maxBridgeSpanMM": ["type": "number", "description": "Max span (mm) skipped as self-bridging without supports (default 13.5)"],
                        "supportStyle": ["type": "string", "enum": ["tree", "pillars"]],
                        "brimStyle": ["type": "string", "enum": ["outerBrim", "mouseEars"]],
                        "brimTargets": ["type": "array", "items": ["type": "string"]],
                        "customPins": ["type": "array", "description": "Optional explicit [[x, y, z], ...] top contact coordinates chosen by the AI"]
                    ],
                    "required": ["mode"]
                ]
            ],
            [
                "name": "test_modelo",
                "description": "Run ezy3D Test-Modelo (Fusion-style motion & 3D interference analysis): auto-detects meshing gear trains, hinges, dovetail/T-slot slides, and threaded screws, sweeps across their full motion cycle, and reports exact collision volumes in mm³ (optionally launching interactive live playback in the viewport).",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "samples": ["type": "integer", "description": "Number of poses to sweep across 0%..100% motion (default 7)"],
                        "explodeFactor": ["type": "number", "description": "Optional exploded assembly factor 0.0..1.0 (default 0.0)"],
                        "openInteractiveMode": ["type": "boolean", "description": "If true, opens live animated Test-Modelo playback right inside the ezy3D window"]
                    ]
                ]
            ],
            [
                "name": "export_model",
                "description": "Export the live 3D scene (or selected parts) as a guaranteed-watertight Binary .STL or .3MF file ready for slicing.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "path": ["type": "string", "description": "Absolute output file path ending in .3mf or .stl"],
                        "format": ["type": "string", "enum": ["3mf", "stl"]],
                        "selectedOnly": ["type": "boolean"]
                    ],
                    "required": ["path"]
                ]
            ],
            [
                "name": "save_project",
                "description": "Save the full editable ezy3D design as a .ezy3d project file.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "path": ["type": "string", "description": "Absolute file path ending in .ezy3d"]
                    ],
                    "required": ["path"]
                ]
            ],
            [
                "name": "open_project",
                "description": "Open an existing .ezy3d project file into the live ezy3D window.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "path": ["type": "string", "description": "Absolute path to a .ezy3d file"]
                    ],
                    "required": ["path"]
                ]
            ],
            [
                "name": "import_file",
                "description": "Import a Binary/ASCII .STL mesh or .SVG vector logo directly onto the live ezy3D print bed for remixing.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "path": ["type": "string", "description": "Absolute path to a .stl or .svg file"]
                    ],
                    "required": ["path"]
                ]
            ],
            [
                "name": "set_camera",
                "description": "Frame the scene or switch the 3D viewport camera angle.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "preset": ["type": "string", "enum": ["frame", "iso", "top", "front", "back", "left", "right"]]
                    ]
                ]
            ],
            [
                "name": "screenshot",
                "description": "Render the live ezy3D Metal 3D viewport offscreen and return a crisp PNG image so the AI can visually inspect the object from any angle without moving the user's camera.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "view": [
                            "type": "string",
                            "enum": ["iso", "iso_back", "front", "back", "left", "right", "top", "bottom", "current"],
                            "description": "Camera angle to render (default 'iso', tightly auto-framed on all parts; 'current' matches the user's live camera; 'bottom' looks through the transparent underside bed)."
                        ],
                        "width": ["type": "integer", "description": "Image width in pixels (240..1280, default 640)"],
                        "height": ["type": "integer", "description": "Image height in pixels (180..960, default 420)"],
                        "showOverhangs": ["type": "boolean", "description": "Optional: highlight steep overhangs in orange/red in this render only."],
                        "savePath": ["type": "string", "description": "Optional absolute file path to also save the rendered PNG on disk."]
                    ]
                ]
            ],
            [
                "name": "get_sketch",
                "description": "Read the user's Sketch Me 2.5D multi-sketch blueprint saved in ezy3D. Returns rendered PNG sheets (3D Angled assembly overview + per-view orthographic drawings WITH any traced reference photos visible) AND the exact millimeter JSON blueprint of all sketches, semantic shapes (solids, holes, screw holes, screws, gears, hinges), and cross-sketch connection arrows.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "view": [
                            "type": "string",
                            "enum": ["all", "overview", "top", "front", "right", "left", "back", "bottom"],
                            "description": "Which sketch views to render as PNG images (default 'all' returns the 3D Angled overview + all active views with reference images)."
                        ],
                        "sketchName": ["type": "string", "description": "Optional name filter to inspect a single sketch layer."],
                        "includeImages": ["type": "boolean", "description": "Return rendered PNG sheets alongside the millimeter JSON blueprint (default true)."],
                        "width": ["type": "integer", "description": "Rendered overview PNG width in pixels (320..1400, default 960)."],
                        "height": ["type": "integer", "description": "Rendered overview PNG height in pixels (240..1000, default 640)."],
                        "saveDir": ["type": "string", "description": "Optional directory path to also write the rendered sketch PNG sheets on disk."]
                    ]
                ]
            ],
            [
                "name": "undo",
                "description": "Undo the most recent modification in ezy3D.",
                "inputSchema": ["type": "object", "properties": [:] as [String: Any]]
            ],
            [
                "name": "redo",
                "description": "Redo a previously undone modification in ezy3D.",
                "inputSchema": ["type": "object", "properties": [:] as [String: Any]]
            ],
            [
                "name": "clear_scene",
                "description": "Clear all parts from the current ezy3D print bed (undoable with undo).",
                "inputSchema": ["type": "object", "properties": [:] as [String: Any]]
            ]
        ]
    }

    // MARK: - JSON-RPC Envelope Builders

    private static func makeResultDict(id: Any?, result: [String: Any]) -> [String: Any] {
        var dict: [String: Any] = ["jsonrpc": "2.0", "result": result]
        if let id { dict["id"] = id }
        return dict
    }

    private static func makeErrorDict(id: Any?, code: Int, message: String) -> [String: Any] {
        var dict: [String: Any] = [
            "jsonrpc": "2.0",
            "error": ["code": code, "message": message]
        ]
        dict["id"] = id ?? NSNull()
        return dict
    }

    private static func encodeError(id: Any?, code: Int, message: String) -> Data? {
        try? JSONSerialization.data(withJSONObject: makeErrorDict(id: id, code: code, message: message))
    }
}
