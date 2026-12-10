import Ezy3DCore
import Foundation

// MARK: - AI Provider & Settings Configuration (BYOK)

public enum AIProvider: String, Codable, CaseIterable, Identifiable, Sendable {
    case gemini
    case openAI
    case anthropic
    case customOpenAICompatible

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .gemini:                  return "Gemini"
        case .openAI:                  return "OpenAI"
        case .anthropic:               return "Claude"
        case .customOpenAICompatible:  return "Custom / Local"
        }
    }

    public var defaultModel: String {
        switch self {
        case .gemini:                  return "gemini-2.5-flash"
        case .openAI:                  return "gpt-4.1-mini"
        case .anthropic:               return "claude-sonnet-4-20250514"
        case .customOpenAICompatible:  return "llama3.1"
        }
    }

    public var suggestedModels: [String] {
        switch self {
        case .gemini:
            return ["gemini-2.5-flash", "gemini-2.5-pro", "gemini-2.0-flash"]
        case .openAI:
            return ["gpt-4.1-mini", "gpt-4.1", "gpt-4o", "o4-mini"]
        case .anthropic:
            return ["claude-sonnet-4-20250514", "claude-3-7-sonnet-20250219", "claude-3-5-haiku-20241022"]
        case .customOpenAICompatible:
            return ["llama3.1", "qwen2.5-coder:14b", "deepseek-chat"]
        }
    }

    public var keyPlaceholder: String {
        switch self {
        case .gemini:                  return "AIzaSy..."
        case .openAI:                  return "sk-..."
        case .anthropic:               return "sk-ant-..."
        case .customOpenAICompatible:  return "Optional for Ollama / API key for OpenRouter"
        }
    }

    public var keyHintURL: String {
        switch self {
        case .gemini:                  return "aistudio.google.com/apikey"
        case .openAI:                  return "platform.openai.com/api-keys"
        case .anthropic:               return "console.anthropic.com/settings/keys"
        case .customOpenAICompatible:  return "http://localhost:11434/v1/chat/completions"
        }
    }

    public var requiresAPIKey: Bool {
        self != .customOpenAICompatible
    }
}

public struct AISettings: Codable, Equatable, Sendable {
    public var provider: AIProvider
    public var apiKeys: [String: String] // provider.rawValue -> key (stored privately in 0600 file, NEVER in .ezy3d!)
    public var models: [String: String]  // provider.rawValue -> model name
    public var customEndpointURL: String
    public var mcpEnabled: Bool
    public var mcpPort: Int

    public init(
        provider: AIProvider = .gemini,
        apiKeys: [String: String] = [:],
        models: [String: String] = [:],
        customEndpointURL: String = "http://localhost:11434/v1/chat/completions",
        mcpEnabled: Bool = true,
        mcpPort: Int = 41932
    ) {
        self.provider = provider
        self.apiKeys = apiKeys
        self.models = models
        self.customEndpointURL = customEndpointURL
        self.mcpEnabled = mcpEnabled
        self.mcpPort = mcpPort
    }

    private enum CodingKeys: String, CodingKey {
        case provider, apiKeys, models, customEndpointURL, mcpEnabled, mcpPort
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.provider = try c.decodeIfPresent(AIProvider.self, forKey: .provider) ?? .gemini
        self.apiKeys = try c.decodeIfPresent([String: String].self, forKey: .apiKeys) ?? [:]
        self.models = try c.decodeIfPresent([String: String].self, forKey: .models) ?? [:]
        self.customEndpointURL = try c.decodeIfPresent(String.self, forKey: .customEndpointURL) ?? "http://localhost:11434/v1/chat/completions"
        self.mcpEnabled = try c.decodeIfPresent(Bool.self, forKey: .mcpEnabled) ?? true
        self.mcpPort = try c.decodeIfPresent(Int.self, forKey: .mcpPort) ?? 41932
    }

    public var activeAPIKey: String {
        get { apiKeys[provider.rawValue] ?? "" }
        set { apiKeys[provider.rawValue] = newValue }
    }

    public var activeModel: String {
        get {
            let stored = models[provider.rawValue]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return stored.isEmpty ? provider.defaultModel : stored
        }
        set {
            models[provider.rawValue] = newValue
        }
    }

    public var isConfigured: Bool {
        if provider == .customOpenAICompatible {
            return !customEndpointURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return !activeAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

// MARK: - Private User-Only Settings Store (~/Library/Application Support/ezy3D/ai_settings.json, POSIX 0600)

public enum AISettingsStore {
    private static var settingsURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("ezy3D", isDirectory: true).appendingPathComponent("ai_settings.json")
    }

    public static func load() -> AISettings {
        let url = settingsURL
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(AISettings.self, from: data) else {
            return AISettings()
        }
        return decoded
    }

    public static func save(_ settings: AISettings) {
        let url = settingsURL
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(settings) else { return }
        try? data.write(to: url, options: [.atomic])
        // Restrict file permissions to current user only (0600)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

// MARK: - Chat Message Model

public struct AIChatMessage: Identifiable, Equatable, Sendable {
    public enum Role: String, Sendable {
        case user
        case assistant
        case error
    }

    public let id: UUID
    public var role: Role
    public var text: String
    public var appliedActions: [String]
    public var warnings: [String]
    public var canUndo: Bool

    public init(
        id: UUID = UUID(),
        role: Role,
        text: String,
        appliedActions: [String] = [],
        warnings: [String] = [],
        canUndo: Bool = false
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.appliedActions = appliedActions
        self.warnings = warnings
        self.canUndo = canUndo
    }
}

// MARK: - Multimodal Image Attachment (Used by Sketch Me -> ezy3D AI Vision!)

public struct AIImageAttachment: Equatable, Sendable {
    public var label: String
    public var mimeType: String
    public var data: Data

    public init(label: String, mimeType: String = "image/png", data: Data) {
        self.label = label
        self.mimeType = mimeType
        self.data = data
    }
}

// MARK: - Multi-Provider HTTP Client

public enum AIServiceError: Error, LocalizedError {
    case missingAPIKey(AIProvider)
    case invalidEndpointURL(String)
    case httpError(Int, String)
    case unexpectedResponse(String)

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey(let p):
            return "Please enter your \(p.displayName) API key in AI Settings first."
        case .invalidEndpointURL(let u):
            return "Invalid endpoint URL: \(u)"
        case .httpError(let code, let detail):
            return "API error (\(code)): \(detail)"
        case .unexpectedResponse(let detail):
            return "Unexpected AI response: \(detail)"
        }
    }
}

public enum AICADService {
    /// Sends the user's request + live 3D scene JSON + recent conversation turns to the configured AI provider
    /// and returns a parsed, validated `AICADResponse`.
    public static func generateCADPlan(
        prompt: String,
        sceneJSON: String,
        history: [AIChatMessage],
        settings: AISettings,
        images: [AIImageAttachment] = []
    ) async throws -> AICADResponse {
        let key = settings.activeAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if settings.provider.requiresAPIKey && key.isEmpty {
            throw AIServiceError.missingAPIKey(settings.provider)
        }

        let userTurn = """
        CURRENT 3D SCENE (live millimeter state):
        \(sceneJSON)

        USER REQUEST:
        \(prompt)
        """

        // Keep last 6 messages of chat context so follow-ups ("make those walls thicker", "move that hole left") work cleanly!
        let recentHistory = history.suffix(6).filter { $0.role != .error }

        let rawText: String
        switch settings.provider {
        case .gemini:
            rawText = try await callGemini(
                apiKey: key,
                model: settings.activeModel,
                systemPrompt: AICADPromptBuilder.systemPrompt,
                history: recentHistory,
                userTurn: userTurn,
                images: images
            )
        case .openAI:
            rawText = try await callOpenAICompatible(
                endpointURL: "https://api.openai.com/v1/chat/completions",
                apiKey: key,
                model: settings.activeModel,
                systemPrompt: AICADPromptBuilder.systemPrompt,
                history: recentHistory,
                userTurn: userTurn,
                enforceJSONMode: true,
                images: images
            )
        case .anthropic:
            rawText = try await callAnthropic(
                apiKey: key,
                model: settings.activeModel,
                systemPrompt: AICADPromptBuilder.systemPrompt,
                history: recentHistory,
                userTurn: userTurn,
                images: images
            )
        case .customOpenAICompatible:
            rawText = try await callOpenAICompatible(
                endpointURL: settings.customEndpointURL.trimmingCharacters(in: .whitespacesAndNewlines),
                apiKey: key,
                model: settings.activeModel,
                systemPrompt: AICADPromptBuilder.systemPrompt,
                history: recentHistory,
                userTurn: userTurn,
                enforceJSONMode: false,
                images: images
            )
        }

        return try AICADResponseParser.parse(rawText: rawText)
    }

    /// Sends the local 6-orientation & bridge-skip geometric analysis to the user's configured AI provider
    /// (Gemini / OpenAI / Claude / Local Ollama) to craft an expert minimal-supports 3D printing strategy!
    public static func refineSmartSupportPlan(
        basePlan: SmartSupportPlan,
        settings: AISettings
    ) async throws -> SmartSupportPlan {
        let key = settings.activeAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if settings.provider.requiresAPIKey && key.isEmpty {
            throw AIServiceError.missingAPIKey(settings.provider)
        }

        let systemPrompt = """
        You are a master FDM 3D printing engineer optimizing a multi-part model for Creality Slicer / Cura / Bambu Studio so it uses the MINIMUM possible supports and prints strong with easy cleanup.
        Analyze the provided JSON geometric report (which already has exact 6-orientation overhang percentages, bed contact areas, self-bridging spans, and surgical support pin counts).
        Think carefully about:
        1. Functional print strength (e.g., C-clamps & hooks are stronger when layers run along the load curve; screw threads & gears MUST stay vertical/flat on Z=0 so teeth and threads print round!).
        2. Eliminating wasteful supports (short spans <= 13 mm bridge cleanly without supports; wide flat bases don't need brims, while tall narrow parts need an 8 mm Outer Brim and large sharp-corner boxes benefit from Mouse Ears).
        3. Choosing Tree vs Pillars and recommending exact per-part orientation ("bottom" = keep current, or "top"|"front"|"back"|"left"|"right").

        Respond with ONLY valid JSON matching this exact schema (no prose outside JSON):
        {
          "headline": "Short punchy headline (max 50 chars)",
          "summary": "2-sentence plain-English print strategy explaining how you minimized supports & maximized strength",
          "supportStyle": "tree" | "pillars",
          "brimStyle": "outerBrim" | "mouseEars",
          "slicerTip": "1-sentence practical Creality Slicer strength & support removal tip",
          "parts": [
            {
              "partName": "Exact part name",
              "recommendedFaceToBed": "bottom" | "top" | "front" | "back" | "left" | "right",
              "recommendedBrim": true | false,
              "reason": "1 concise sentence explaining orientation, supports & brim for this specific part"
            }
          ]
        }
        """

        let analysisJSON = SmartSupportAnalyzer.serializePlanJSON(basePlan)
        let userTurn = """
        GEOMETRIC PRINTABILITY & OVERHANG ISLAND ANALYSIS:
        \(analysisJSON)

        Return the optimal minimal-support JSON strategy now.
        """

        let rawText: String
        switch settings.provider {
        case .gemini:
            rawText = try await callGemini(
                apiKey: key,
                model: settings.activeModel,
                systemPrompt: systemPrompt,
                history: [],
                userTurn: userTurn
            )
        case .openAI:
            rawText = try await callOpenAICompatible(
                endpointURL: "https://api.openai.com/v1/chat/completions",
                apiKey: key,
                model: settings.activeModel,
                systemPrompt: systemPrompt,
                history: [],
                userTurn: userTurn,
                enforceJSONMode: true
            )
        case .anthropic:
            rawText = try await callAnthropic(
                apiKey: key,
                model: settings.activeModel,
                systemPrompt: systemPrompt,
                history: [],
                userTurn: userTurn
            )
        case .customOpenAICompatible:
            rawText = try await callOpenAICompatible(
                endpointURL: settings.customEndpointURL.trimmingCharacters(in: .whitespacesAndNewlines),
                apiKey: key,
                model: settings.activeModel,
                systemPrompt: systemPrompt,
                history: [],
                userTurn: userTurn,
                enforceJSONMode: false
            )
        }

        var merged = SmartSupportAnalyzer.mergingAIAdvice(jsonText: rawText, into: basePlan)
        merged.usedAIModel = "\(settings.provider.displayName) · \(settings.activeModel)"
        return merged
    }

    /// Quick lightweight key & endpoint verification ping for Settings UI.
    public static func testConnection(settings: AISettings) async throws -> String {
        let resp = try await generateCADPlan(
            prompt: "Do not modify anything; return actions: [] and reply 'Connected to ezy3D!' in message.",
            sceneJSON: "{\"parts\":[]}",
            history: [],
            settings: settings
        )
        return resp.message.isEmpty ? "Connected ✓" : resp.message
    }

    // MARK: - Google Gemini API

    private static func callGemini(
        apiKey: String,
        model: String,
        systemPrompt: String,
        history: [AIChatMessage],
        userTurn: String,
        images: [AIImageAttachment] = []
    ) async throws -> String {
        let encodedModel = model.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? model
        let encodedKey = apiKey.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? apiKey
        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(encodedModel):generateContent?key=\(encodedKey)") else {
            throw AIServiceError.invalidEndpointURL(model)
        }

        var contents: [[String: Any]] = []
        for msg in history {
            let role = msg.role == .user ? "user" : "model"
            contents.append(["role": role, "parts": [["text": msg.text]]])
        }
        var userParts: [[String: Any]] = [["text": userTurn]]
        for img in images {
            userParts.append([
                "inline_data": [
                    "mime_type": img.mimeType,
                    "data": img.data.base64EncodedString()
                ]
            ])
        }
        contents.append(["role": "user", "parts": userParts])

        let body: [String: Any] = [
            "systemInstruction": ["parts": [["text": systemPrompt]]],
            "contents": contents,
            "generationConfig": [
                "temperature": 0.2,
                "responseMimeType": "application/json"
            ]
        ]

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 60
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: req)
        try validateHTTP(response: response, data: data)

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let first = candidates.first,
              let content = first["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]],
              let text = parts.compactMap({ $0["text"] as? String }).first else {
            throw AIServiceError.unexpectedResponse("Gemini returned no text candidate.")
        }
        return text
    }

    // MARK: - OpenAI & OpenAI-Compatible (OpenRouter, Ollama, LM Studio, Groq, DeepSeek)

    private static func callOpenAICompatible(
        endpointURL: String,
        apiKey: String,
        model: String,
        systemPrompt: String,
        history: [AIChatMessage],
        userTurn: String,
        enforceJSONMode: Bool,
        images: [AIImageAttachment] = []
    ) async throws -> String {
        guard let url = URL(string: endpointURL), url.scheme != nil else {
            throw AIServiceError.invalidEndpointURL(endpointURL)
        }

        var messages: [[String: Any]] = [
            ["role": "system", "content": systemPrompt]
        ]
        for msg in history {
            messages.append(["role": msg.role == .user ? "user" : "assistant", "content": msg.text])
        }
        if images.isEmpty {
            messages.append(["role": "user", "content": userTurn])
        } else {
            var contentArray: [[String: Any]] = [["type": "text", "text": userTurn]]
            for img in images {
                contentArray.append([
                    "type": "image_url",
                    "image_url": ["url": "data:\(img.mimeType);base64,\(img.data.base64EncodedString())"]
                ])
            }
            messages.append(["role": "user", "content": contentArray])
        }

        var body: [String: Any] = [
            "model": model,
            "messages": messages
        ]
        // o-series reasoning models reject custom temperature; keep standard models deterministic!
        if !model.lowercased().hasPrefix("o1") && !model.lowercased().hasPrefix("o3") && !model.lowercased().hasPrefix("o4") {
            body["temperature"] = 0.2
        }
        if enforceJSONMode {
            body["response_format"] = ["type": "json_object"]
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 75
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !apiKey.isEmpty {
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: req)
        try validateHTTP(response: response, data: data)

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any],
              let text = message["content"] as? String else {
            throw AIServiceError.unexpectedResponse("OpenAI-compatible endpoint returned no message content.")
        }
        return text
    }

    // MARK: - Anthropic Claude API

    private static func callAnthropic(
        apiKey: String,
        model: String,
        systemPrompt: String,
        history: [AIChatMessage],
        userTurn: String,
        images: [AIImageAttachment] = []
    ) async throws -> String {
        guard let url = URL(string: "https://api.anthropic.com/v1/messages") else {
            throw AIServiceError.invalidEndpointURL("Anthropic API")
        }

        var messages: [[String: Any]] = []
        for msg in history {
            messages.append(["role": msg.role == .user ? "user" : "assistant", "content": msg.text])
        }
        if images.isEmpty {
            messages.append(["role": "user", "content": userTurn])
        } else {
            var contentBlocks: [[String: Any]] = []
            for img in images {
                contentBlocks.append([
                    "type": "image",
                    "source": [
                        "type": "base64",
                        "media_type": img.mimeType,
                        "data": img.data.base64EncodedString()
                    ]
                ])
            }
            contentBlocks.append(["type": "text", "text": userTurn])
            messages.append(["role": "user", "content": contentBlocks])
        }

        let body: [String: Any] = [
            "model": model,
            "max_tokens": 2048,
            "temperature": 0.2,
            "system": systemPrompt,
            "messages": messages
        ]

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 60
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: req)
        try validateHTTP(response: response, data: data)

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let contentBlocks = json["content"] as? [[String: Any]],
              let text = contentBlocks.compactMap({ $0["text"] as? String }).first else {
            throw AIServiceError.unexpectedResponse("Claude returned no text block.")
        }
        return text
    }

    private static func validateHTTP(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { return }
        guard (200...299).contains(http.statusCode) else {
            var detail = HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let err = json["error"] as? [String: Any], let msg = err["message"] as? String {
                    detail = msg
                } else if let msg = json["message"] as? String {
                    detail = msg
                }
            } else if let raw = String(data: data, encoding: .utf8), !raw.isEmpty {
                detail = String(raw.prefix(240))
            }
            throw AIServiceError.httpError(http.statusCode, detail)
        }
    }
}
