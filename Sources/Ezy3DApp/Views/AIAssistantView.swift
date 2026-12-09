import Ezy3DCore
import SwiftUI

struct AIAssistantPanel: View {
    @ObservedObject var viewModel: StudioViewModel
    @State private var quickAPIKey: String = ""
    @State private var showQuickKey: Bool = false

    private let starterPrompts: [String] = [
        "Hollow this out with 2.4 mm walls and make a matching lid",
        "Make a 70×45×26 mm enclosure with rounded corners, USB-C cutout, and lid",
        "Add 4 M3 mounting holes in a grid on top and a 1.2 mm chamfer",
        "Add a honeycomb plastic-saver grid to save filament"
    ]

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.purple)
                VStack(alignment: .leading, spacing: 1) {
                    Text("ezy3D AI")
                        .font(.system(size: 12.5, weight: .bold))
                    Text("\(viewModel.aiSettings.provider.displayName) · \(viewModel.aiSettings.activeModel)")
                        .font(.system(size: 9.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                Button {
                    viewModel.openAISettings(tab: 1)
                } label: {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(viewModel.mcpServerRunning ? Color.green : Color.secondary.opacity(0.45))
                            .frame(width: 6, height: 6)
                        Text("MCP")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                    }
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2.5)
                    .background(
                        (viewModel.mcpServerRunning ? Color.green : Color.primary).opacity(0.12),
                        in: Capsule()
                    )
                    .foregroundStyle(viewModel.mcpServerRunning ? Color.green : Color.secondary)
                }
                .buttonStyle(.plain)
                .help(viewModel.mcpServerRunning ? "MCP Server live on 127.0.0.1:\(viewModel.aiSettings.mcpPort) — click for setup JSON" : "Configure Live MCP Server for Antigravity, Cursor & Claude Desktop")

                if !viewModel.aiMessages.isEmpty {
                    Button {
                        viewModel.clearAIChat()
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Clear conversation")
                }

                Button {
                    viewModel.openAISettings(tab: 0)
                } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(viewModel.aiSettings.isConfigured ? Color.secondary : Color.orange)
                }
                .buttonStyle(.plain)
                .help("Configure AI Provider & API Key (⌘,)")

                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        viewModel.showAIAssistant = false
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Close AI Panel (⌘J)")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)

            Divider()

            if !viewModel.aiSettings.isConfigured {
                quickKeySetupBody
            } else {
                chatBody
            }
        }
        .frame(width: 340, height: viewModel.aiSettings.isConfigured ? 430 : 320)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.purple.opacity(0.28), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.22), radius: 18, y: 6)
    }

    // MARK: - Inline Quick API Key Setup (Zero Friction!)

    private var quickKeySetupBody: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 7) {
                Image(systemName: "key.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(.purple)
                Text("Connect Your AI API Key")
                    .font(.system(size: 12.5, weight: .semibold))
            }

            Text("Let AI build enclosures, punch M3/USB-C cutouts, hollow shapes, add lids, honeycomb, or resize your live 3D models. Every edit is 100% undoable with ⌘Z.")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            // Provider picker pills
            HStack(spacing: 4) {
                ForEach(AIProvider.allCases) { p in
                    let active = viewModel.aiSettings.provider == p
                    Button(p.displayName) {
                        var s = viewModel.aiSettings
                        s.provider = p
                        viewModel.aiSettings = s
                        quickAPIKey = s.activeAPIKey
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .background(
                        active ? Color.purple.opacity(0.22) : Color.primary.opacity(0.05),
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                    )
                    .foregroundStyle(active ? Color.purple : Color.primary)
                }
            }

            if viewModel.aiSettings.provider == .customOpenAICompatible {
                Button {
                    viewModel.showAISettings = true
                } label: {
                    Label("Configure Custom / Local Endpoint…", systemImage: "gearshape")
                        .font(.system(size: 11.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.purple)
            } else {
                HStack(spacing: 6) {
                    Group {
                        if showQuickKey {
                            TextField(viewModel.aiSettings.provider.keyPlaceholder, text: $quickAPIKey)
                        } else {
                            SecureField(viewModel.aiSettings.provider.keyPlaceholder, text: $quickAPIKey)
                        }
                    }
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11.5, design: .monospaced))

                    Button {
                        showQuickKey.toggle()
                    } label: {
                        Image(systemName: showQuickKey ? "eye.slash" : "eye")
                            .font(.system(size: 11.5))
                    }
                    .buttonStyle(.borderless)
                }

                HStack {
                    Text("Stored privately on this Mac · never saved in .ezy3d files")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                }

                HStack(spacing: 8) {
                    Button {
                        var s = viewModel.aiSettings
                        s.activeAPIKey = quickAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
                        viewModel.saveAISettings(s)
                    } label: {
                        Text("Save Key & Start")
                            .font(.system(size: 11.5, weight: .semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.purple)
                    .disabled(quickAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    Button("MCP Server…") {
                        viewModel.openAISettings(tab: 1)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(14)
        .onAppear {
            quickAPIKey = viewModel.aiSettings.activeAPIKey
        }
    }

    // MARK: - Live Chat Thread + Prompt Composer

    private var chatBody: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if viewModel.aiMessages.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Ask AI to build or modify your 3D models:")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.secondary)

                                ForEach(starterPrompts, id: \.self) { prompt in
                                    Button {
                                        viewModel.sendAIPrompt(prompt)
                                    } label: {
                                        HStack(spacing: 6) {
                                            Image(systemName: "wand.and.stars")
                                                .font(.system(size: 10.5))
                                                .foregroundStyle(.purple)
                                            Text(prompt)
                                                .font(.system(size: 11))
                                                .foregroundStyle(.primary)
                                                .multilineTextAlignment(.leading)
                                            Spacer(minLength: 0)
                                        }
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 7)
                                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.top, 4)
                        } else {
                            ForEach(viewModel.aiMessages) { msg in
                                messageRow(msg)
                                    .id(msg.id)
                            }
                        }

                        if viewModel.aiIsGenerating {
                            HStack(spacing: 8) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Modifying scene with \(viewModel.aiSettings.provider.displayName)…")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(Color.purple.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .id("ai_loading_indicator")
                        }
                    }
                    .padding(12)
                }
                .onChange(of: viewModel.aiMessages.count) { _, _ in
                    if let lastID = viewModel.aiMessages.last?.id {
                        withAnimation(.easeOut(duration: 0.18)) {
                            proxy.scrollTo(lastID, anchor: .bottom)
                        }
                    }
                }
                .onChange(of: viewModel.aiIsGenerating) { _, loading in
                    if loading {
                        withAnimation(.easeOut(duration: 0.18)) {
                            proxy.scrollTo("ai_loading_indicator", anchor: .bottom)
                        }
                    }
                }
            }

            Divider()

            // Prompt input bar
            HStack(spacing: 7) {
                TextField("Describe a shape or edit (e.g. \"add 2mm walls & lid\")…", text: $viewModel.aiDraftPrompt)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11.5))
                    .disabled(viewModel.aiIsGenerating)
                    .onSubmit {
                        viewModel.sendAIPrompt()
                    }

                if viewModel.aiIsGenerating {
                    Button {
                        viewModel.cancelAIRequest()
                    } label: {
                        Image(systemName: "stop.circle.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(.red)
                    }
                    .buttonStyle(.plain)
                    .help("Stop request")
                } else {
                    Button {
                        viewModel.sendAIPrompt()
                    } label: {
                        Image(systemName: "paperplane.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 26, height: 24)
                            .background(
                                viewModel.aiDraftPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                    ? Color.secondary.opacity(0.3)
                                    : Color.purple,
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(viewModel.aiDraftPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .help("Send to AI (Return)")
                }
            }
            .padding(10)
        }
    }

    @ViewBuilder
    private func messageRow(_ msg: AIChatMessage) -> some View {
        switch msg.role {
        case .user:
            HStack {
                Spacer(minLength: 28)
                Text(msg.text)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            }

        case .assistant:
            VStack(alignment: .leading, spacing: 6) {
                Text(msg.text)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)

                if !msg.appliedActions.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(msg.appliedActions, id: \.self) { step in
                            HStack(alignment: .top, spacing: 5) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.green)
                                    .padding(.top, 1.5)
                                Text(step)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.green.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }

                if !msg.warnings.isEmpty {
                    ForEach(msg.warnings, id: \.self) { warn in
                        HStack(alignment: .top, spacing: 4) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 9.5))
                                .foregroundStyle(.orange)
                            Text(warn)
                                .font(.system(size: 10))
                                .foregroundStyle(.orange)
                        }
                    }
                }

                if msg.canUndo && viewModel.canUndo {
                    Button {
                        viewModel.undoLastAIEdit(messageID: msg.id)
                    } label: {
                        Label("Undo AI Edit (⌘Z)", systemImage: "arrow.uturn.backward.circle")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

        case .error:
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                Text(msg.text)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
    }
}

// MARK: - Dedicated AI & Live MCP Server Settings Sheet (⌘,)

struct AISettingsSheet: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var selectedTab: Int = 0
    @State private var draft: AISettings = AISettings()
    @State private var showKey: Bool = false
    @State private var isTesting: Bool = false
    @State private var testResult: (ok: Bool, text: String)? = nil
    @State private var selectedMCPClient: MCPClientPreset = .antigravity
    @State private var mcpPortText: String = "41932"

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Title Header
            HStack(spacing: 8) {
                Image(systemName: selectedTab == 0 ? "sparkles" : "cable.connector")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(selectedTab == 0 ? Color.purple : Color.green)
                VStack(alignment: .leading, spacing: 1) {
                    Text(selectedTab == 0 ? "ezy3D AI Settings" : "ezy3D Live MCP Server")
                        .font(.system(size: 16, weight: .bold))
                    Text(selectedTab == 0
                         ? "Use your own API key directly inside ezy3D (Gemini, OpenAI, Claude, Local)"
                         : "Connect Antigravity, Cursor, or Claude Desktop live to your open 3D scene")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            // Two Clean Option Tabs: Built-In API Key vs Live MCP Server
            HStack(spacing: 6) {
                tabButton(index: 0, title: "Built-In AI (API Key)", icon: "key.fill", accent: .purple)
                tabButton(index: 1, title: "MCP Server (Connect Agents)", icon: "cable.connector", accent: .green)
            }

            Divider()

            if selectedTab == 0 {
                apiKeyTabBody
            } else {
                mcpServerTabBody
            }
        }
        .padding(20)
        .frame(width: 530)
        .onAppear {
            draft = viewModel.aiSettings
            selectedTab = viewModel.aiSettingsInitialTab
            mcpPortText = "\(viewModel.aiSettings.mcpPort)"
        }
    }

    private func tabButton(index: Int, title: String, icon: String, accent: Color) -> some View {
        let active = selectedTab == index
        return Button {
            selectedTab = index
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(
                active ? accent.opacity(0.18) : Color.primary.opacity(0.05),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(active ? accent : Color.clear, lineWidth: 1.2)
            )
            .foregroundStyle(active ? accent : Color.primary)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Tab 1: Built-In AI (BYOK)

    @ViewBuilder
    private var apiKeyTabBody: some View {
        VStack(alignment: .leading, spacing: 13) {
            // Provider Selector
            VStack(alignment: .leading, spacing: 5) {
                Text("AI Provider")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    ForEach(AIProvider.allCases) { p in
                        let active = draft.provider == p
                        Button(p.displayName) {
                            draft.provider = p
                            testResult = nil
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(
                            active ? Color.purple.opacity(0.20) : Color.primary.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(active ? Color.purple : Color.clear, lineWidth: 1.2)
                        )
                        .foregroundStyle(active ? Color.purple : Color.primary)
                    }
                }
            }

            if draft.provider == .customOpenAICompatible {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Chat Completions Endpoint URL")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    TextField("http://localhost:11434/v1/chat/completions", text: $draft.customEndpointURL)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5, design: .monospaced))
                    Text("Works with Ollama, LM Studio, OpenRouter, Groq, or any OpenAI-compatible server.")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(draft.provider == .customOpenAICompatible ? "API Key (Optional for Local)" : "\(draft.provider.displayName) API Key")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(draft.provider.keyHintURL)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }

                HStack(spacing: 6) {
                    Group {
                        if showKey {
                            TextField(draft.provider.keyPlaceholder, text: Binding(
                                get: { draft.activeAPIKey },
                                set: { draft.activeAPIKey = $0 }
                            ))
                        } else {
                            SecureField(draft.provider.keyPlaceholder, text: Binding(
                                get: { draft.activeAPIKey },
                                set: { draft.activeAPIKey = $0 }
                            ))
                        }
                    }
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11.5, design: .monospaced))

                    Button {
                        showKey.toggle()
                    } label: {
                        Image(systemName: showKey ? "eye.slash" : "eye")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    if !draft.activeAPIKey.isEmpty {
                        Button("Clear") {
                            draft.activeAPIKey = ""
                            testResult = nil
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("Model")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                TextField(draft.provider.defaultModel, text: Binding(
                    get: { draft.activeModel },
                    set: { draft.activeModel = $0 }
                ))
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11.5, design: .monospaced))

                HStack(spacing: 5) {
                    ForEach(draft.provider.suggestedModels, id: \.self) { m in
                        let active = draft.activeModel == m
                        Button(m) {
                            draft.activeModel = m
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .tint(active ? .purple : nil)
                    }
                }
            }

            if let res = testResult {
                HStack(spacing: 6) {
                    Image(systemName: res.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(res.ok ? .green : .red)
                    Text(res.text)
                        .font(.system(size: 11))
                        .foregroundStyle(res.ok ? .green : .red)
                        .lineLimit(2)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background((res.ok ? Color.green : Color.red).opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            HStack(spacing: 6) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Text("Keys are saved locally in ~/Library/Application Support/ezy3D (0600) and never embedded in .ezy3d or exported files.")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            Divider()

            HStack {
                Button {
                    runConnectionTest()
                } label: {
                    HStack(spacing: 5) {
                        if isTesting {
                            ProgressView().controlSize(.mini)
                        }
                        Text(isTesting ? "Testing…" : "Test Connection")
                    }
                }
                .buttonStyle(.bordered)
                .disabled(isTesting || !draft.isConfigured)

                Spacer()

                Button("Cancel") { dismiss() }
                    .buttonStyle(.bordered)
                    .keyboardShortcut(.cancelAction)

                Button("Save Settings") {
                    viewModel.saveAISettings(draft)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .tint(.purple)
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    // MARK: - Tab 2: Built-In Live MCP Server (Antigravity / Cursor / Claude Desktop)

    @ViewBuilder
    private var mcpServerTabBody: some View {
        let port = viewModel.aiSettings.mcpPort
        let endpointURL = "http://127.0.0.1:\(port)/mcp"
        let snippet = selectedMCPClient.jsonSnippet(port: port, executablePath: viewModel.currentExecutablePath)

        VStack(alignment: .leading, spacing: 12) {
            // Live Server Toggle & Localhost Endpoint Banner
            HStack(spacing: 10) {
                Circle()
                    .fill(viewModel.mcpServerRunning ? Color.green : Color.secondary.opacity(0.45))
                    .frame(width: 9, height: 9)

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(viewModel.mcpServerRunning ? "MCP Server Running (Localhost Only)" : "MCP Server Stopped")
                        .font(.system(size: 12, weight: .semibold))
                    Text(endpointURL)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if viewModel.mcpServerRunning {
                    Button("Copy URL") {
                        viewModel.copyToClipboard(endpointURL, toastMessage: "Copied \(endpointURL)")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Toggle("", isOn: Binding(
                    get: { viewModel.aiSettings.mcpEnabled },
                    set: { viewModel.setMCPEnabled($0) }
                ))
                .toggleStyle(.switch)
                .labelsHidden()
            }
            .padding(10)
            .background(
                (viewModel.mcpServerRunning ? Color.green : Color.primary).opacity(0.07),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )

            if let err = viewModel.mcpServerError {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                    Text(err)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.red)
                }
            }

            // Port Setting + Request Count
            HStack(spacing: 10) {
                Text("Local Port (127.0.0.1):")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField("41932", text: $mcpPortText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11, design: .monospaced))
                    .frame(width: 72)
                Button("Apply") {
                    if let parsed = Int(mcpPortText.trimmingCharacters(in: .whitespaces)), parsed >= 1024, parsed <= 65535 {
                        viewModel.setMCPPort(parsed)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()

                Text("\(viewModel.mcpRequestCount) tool call\(viewModel.mcpRequestCount == 1 ? "" : "s")")
                    .font(.system(size: 10.5, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            // Client Setup Picker + Ready-to-Paste JSON Config
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Connect Client")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(selectedMCPClient.configPathHint)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }

                HStack(spacing: 5) {
                    ForEach(MCPClientPreset.allCases) { client in
                        let active = selectedMCPClient == client
                        Button(client.displayName) {
                            selectedMCPClient = client
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5.5)
                        .background(
                            active ? Color.green.opacity(0.20) : Color.primary.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(active ? Color.green : Color.clear, lineWidth: 1)
                        )
                        .foregroundStyle(active ? Color.green : Color.primary)
                    }
                }

                Text(selectedMCPClient.transportNote)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)

                ZStack(alignment: .topTrailing) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        Text(snippet)
                            .font(.system(size: 10.5, design: .monospaced))
                            .textSelection(.enabled)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                    Button {
                        viewModel.copyToClipboard(snippet, toastMessage: "Copied \(selectedMCPClient.displayName) MCP config ✓")
                    } label: {
                        Label("Copy JSON", systemImage: "doc.on.doc")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .padding(6)
                }
            }

            // Recent Live MCP Tool Calls
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Live Activity")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if !viewModel.mcpRecentActivity.isEmpty {
                        Button("Clear") { viewModel.clearMCPActivity() }
                            .buttonStyle(.borderless)
                            .font(.system(size: 10))
                    }
                }

                if viewModel.mcpRecentActivity.isEmpty {
                    Text("No external agent calls yet — paste the JSON above into \(selectedMCPClient.displayName) to edit your 3D models live (15 CAD tools exposed: get_scene, add_shape, modify_part, add_hole, hollow_and_lid, apply_cad_actions, export_model, check_printability…).")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(viewModel.mcpRecentActivity.prefix(8)) { entry in
                                HStack(spacing: 6) {
                                    Image(systemName: entry.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                                        .font(.system(size: 9.5))
                                        .foregroundStyle(entry.isError ? .red : .green)
                                    Text(entry.method)
                                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    Text(entry.summary)
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                    Spacer()
                                }
                            }
                        }
                        .padding(7)
                    }
                    .frame(height: 84)
                    .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
            }

            Divider()

            HStack {
                Label("Bound strictly to 127.0.0.1 · Every agent edit is undoable with ⌘Z", systemImage: "lock.shield.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Done") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func runConnectionTest() {
        isTesting = true
        testResult = nil
        let snapshot = draft
        Task {
            do {
                let reply = try await AICADService.testConnection(settings: snapshot)
                await MainActor.run {
                    isTesting = false
                    testResult = (true, "Success: \(reply)")
                }
            } catch {
                await MainActor.run {
                    isTesting = false
                    testResult = (false, error.localizedDescription)
                }
            }
        }
    }
}
