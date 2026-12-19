//
//  AIConfig.swift
//  Sorty
//
//  AI Configuration Model
//

import Foundation
import SwiftUI
import SortyFileSystem

/// Immutable request facts for reliability reporting. Retains no credentials,
/// model IDs, URLs, prompts, or file metadata from the source configuration.
public struct AIRequestDiagnosticContext: Sendable {
    public enum EndpointKind: String, Sendable {
        case provider, local, custom
        case onDevice = "on_device"
    }

    public let provider: AIProvider
    public let authentication: ProviderAuthMethod
    public let mode: OrganizationMode
    public let streaming: Bool
    public let visionEnabled: Bool
    public let endpointKind: EndpointKind
    public let modelFamily: String
    public let timeoutSeconds: Int
    public let outputTokenLimit: Int
    public let fileCount: Int?
    public let attachmentCount: Int?

    public init(config: AIConfig, fileCount: Int? = nil, attachmentCount: Int? = nil) {
        provider = config.provider
        authentication = config.authMethod(for: config.provider)
        mode = config.mode
        streaming = config.enableStreaming
        visionEnabled = config.enableVision
        let model = config.model.lowercased().split(separator: "/").last.map(String.init) ?? ""
        modelFamily = ["gpt", "claude", "gemini", "llama", "qwen", "deepseek"]
            .first { model.hasPrefix($0) } ?? "other"
        let host = config.apiURL.flatMap(URL.init(string:))?.host?.lowercased()
        let providerHost = config.provider.defaultAPIURL.flatMap(URL.init(string:))?.host?.lowercased()
        if config.provider == .appleFoundationModel {
            endpointKind = .onDevice
        } else if let host, ["localhost", "127.0.0.1", "::1", "[::1]"].contains(host) {
            endpointKind = .local
        } else if let host, host == providerHost {
            endpointKind = .provider
        } else {
            endpointKind = .custom
        }
        timeoutSeconds = config.requestTimeout.isFinite
            ? Int(min(max(config.requestTimeout, 0), 3_600)) : 0
        outputTokenLimit = min(max(config.maxTokens ?? config.provider.defaultOrganizeMaxTokens, 0), 1_000_000)
        self.fileCount = fileCount.map { min(max($0, 0), 1_000_000) }
        self.attachmentCount = attachmentCount.map { min(max($0, 0), 1_000_000) }
    }
}

public enum ProviderAuthMethod: String, Codable, CaseIterable, Sendable {
    case apiKey = "api_key"
    case accountSignIn = "account_sign_in"
    case manualSessionToken = "manual_session_token"

    public var displayName: String {
        switch self {
        case .apiKey:
            return "API Key"
        case .accountSignIn:
            return "Codex CLI (Subscription)"
        case .manualSessionToken:
            return "API Key"
        }
    }
}

public struct ReasoningEffort: RawRepresentable, Codable, Hashable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public static let automatic = Self(rawValue: "automatic")
    public static let none = Self(rawValue: "none")
    public static let minimal = Self(rawValue: "minimal")
    public static let low = Self(rawValue: "low")
    public static let medium = Self(rawValue: "medium")
    public static let high = Self(rawValue: "high")
    public static let xhigh = Self(rawValue: "xhigh")
    public static let max = Self(rawValue: "max")
    public static let ultra = Self(rawValue: "ultra")

    private var info: (name: String, help: String) {
        switch self {
        case .automatic: ("Automatic", "Let the model choose how much reasoning to use.")
        case .none: ("None", "Skip additional reasoning when the model allows it.")
        case .minimal: ("Minimal", "Use the model's smallest reasoning level.")
        case .low: ("Low", "Use less reasoning for quicker results.")
        case .medium: ("Medium", "Balance response time with more careful decisions.")
        case .high: ("High", "Use more reasoning for difficult or ambiguous folders.")
        case .xhigh: ("Extra High", "Use extra reasoning for complex folders.")
        case .max: ("Max", "Use the model's maximum reasoning depth.")
        case .ultra: ("Ultra", "Use the model's most intensive reasoning mode.")
        default:
            (
                rawValue.replacingOccurrences(of: "_", with: " ").capitalized,
                "Use the provider's \(rawValue.replacingOccurrences(of: "_", with: " ").lowercased()) reasoning level."
            )
        }
    }

    public var displayName: String { info.name }
    public var helpText: String { info.help }

    public var requestValue: String? {
        self == .automatic ? nil : rawValue
    }
}

public enum OpenCodeAPIFormat: Equatable, Sendable {
    case chatCompletions, messages, responses, gemini, systemOne
}

public enum AIProvider: String, Codable, CaseIterable, Sendable {
    case unavailableProvider = "unavailable_provider"
    case openAI = "openai"
    case openCodeZen = "opencode_zen"
    case openCodeGo = "opencode_go"
    case groq = "groq"
    case openAICompatible = "openai_compatible"
    case openRouter = "open_router"
    case ollama = "ollama"
    case anthropic = "anthropic"
    case gemini = "gemini"
    case appleFoundationModel = "apple_foundation_model"

    public static let appleFoundationModelName = "Apple Foundation Model"

    public static var userSelectableProviders: [AIProvider] {
        allCases.filter { $0 != .unavailableProvider }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let rawValue = try container.decode(String.self)
        if rawValue == "github_copilot" {
            self = .unavailableProvider
        } else if let provider = Self(rawValue: rawValue) {
            self = provider
        } else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unknown AI provider: \(rawValue)"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
    
    private struct Spec {
        let displayName: String
        let defaultAPIURL: String?
        let defaultModel: String
        let requiresAPIKey: Bool
        let apiKeyHelpText: String
        let apiKeyURL: String?
        let apiKeyLinkLabel: String
        let logoImageName: String
        let brandColor: Color
        let recommendedModels: [String]
        let defaultOrganizeMaxTokens: Int
        let keychainKey: String
    }

    private var spec: Spec {
        switch self {
        case .unavailableProvider:
            return Spec(
                displayName: "Provider unavailable",
                defaultAPIURL: nil,
                defaultModel: "",
                requiresAPIKey: false,
                apiKeyHelpText: "Choose an AI provider in Settings.",
                apiKeyURL: nil,
                apiKeyLinkLabel: "",
                logoImageName: "exclamationmark.triangle",
                brandColor: .orange,
                recommendedModels: [],
                defaultOrganizeMaxTokens: 4096,
                keychainKey: "unavailableProvider"
            )
        case .openAI:
            return Spec(
                displayName: "OpenAI",
                defaultAPIURL: "https://api.openai.com",
                defaultModel: "gpt-6-luna",
                requiresAPIKey: true,
                apiKeyHelpText: "Get your API key from platform.openai.com",
                apiKeyURL: "https://platform.openai.com/api-keys",
                apiKeyLinkLabel: "platform.openai.com",
                logoImageName: "ChatGPT",
                brandColor: Color(red: 0.13, green: 0.71, blue: 0.42),
                recommendedModels: ["gpt-6-luna", "gpt-6.1-sol", "gpt-6-astra", "gpt-6-sol", "gpt-5.6-luna", "gpt-5.6-terra", "gpt-5.6-sol", "gpt-5.5", "gpt-5.4", "gpt-5.4-mini", "gpt-5.2"],
                defaultOrganizeMaxTokens: 8192,
                keychainKey: "openAIAPIKey"
            )
        case .openCodeZen:
            // Offline defaults across the supported OpenCode protocols.
            return Spec(
                displayName: "OpenCode Zen",
                defaultAPIURL: "https://opencode.ai/zen/v1",
                defaultModel: "glm-5.3",
                requiresAPIKey: true,
                apiKeyHelpText: "Get your OpenCode API key from opencode.ai/auth",
                apiKeyURL: "https://opencode.ai/auth",
                apiKeyLinkLabel: "opencode.ai/auth",
                logoImageName: "OpenCodeZen",
                brandColor: Color(red: 0.32, green: 0.35, blue: 0.94),
                recommendedModels: ["gpt-6-luna", "grok-4.7", "qwen3.8-max", "minimax-m3", "glm-5.3", "glm-5.3-flash", "glm-5.2", "glm-5.1", "kimi-k3", "kimi-k2.7-code", "kimi-k2.6", "deepseek-v4.1-flash", "deepseek-v4-pro", "deepseek-v4.1-flash-free", "minimax-m2.7", "big-pickle", "longcat-2.5-preview-free", "mimo-v2.6-flash-free", "nemotron-3-ultra-free", "nemotron-3.5-lightning-free", "claude-sonnet-4-6", "claude-haiku-5-5", "gemini-3.1-pro", "qwen3.8-flash"],
                defaultOrganizeMaxTokens: 8192,
                keychainKey: "openCodeZenAPIKey"
            )
        case .openCodeGo:
            // Go routes Qwen and MiniMax through Messages.
            return Spec(
                displayName: "OpenCode Go",
                defaultAPIURL: "https://opencode.ai/zen/go/v1",
                defaultModel: "glm-5.3",
                requiresAPIKey: true,
                apiKeyHelpText: "Get your OpenCode API key from opencode.ai/auth",
                apiKeyURL: "https://opencode.ai/auth",
                apiKeyLinkLabel: "opencode.ai/auth",
                logoImageName: "OpenCodeGo",
                brandColor: Color(red: 0.32, green: 0.35, blue: 0.94),
                recommendedModels: ["gpt-6-luna", "grok-4.7", "qwen3.8-max", "minimax-m3", "minimax-m3.1-flash", "glm-5.3", "glm-5.3-flash", "glm-5.2", "kimi-k3", "kimi-k2.7-code", "longcat-2.0", "deepseek-v4.1-flash", "deepseek-v4-pro", "mimo-v2.6-flash", "mimo-v2.6-pro", "mimo-v2.5", "mimo-v2.5-pro", "hy4-preview", "hy3", "longcat-2.5-preview-free", "claude-haiku-5-5"],
                defaultOrganizeMaxTokens: 8192,
                keychainKey: "openCodeGoAPIKey"
            )
        case .groq:
            return Spec(
                displayName: "Groq",
                defaultAPIURL: "https://api.groq.com/openai",
                defaultModel: "openai/gpt-oss-20b",
                requiresAPIKey: true,
                apiKeyHelpText: "Get your API key from console.groq.com",
                apiKeyURL: "https://console.groq.com/keys",
                apiKeyLinkLabel: "console.groq.com",
                logoImageName: "Groq",
                brandColor: Color(red: 0.95, green: 0.45, blue: 0.25),
                recommendedModels: ["openai/gpt-oss-120b", "openai/gpt-oss-20b", "llama-3.3-70b-versatile", "llama-3.1-8b-instant"],
                defaultOrganizeMaxTokens: 8192,
                keychainKey: "groqAPIKey"
            )
        case .openAICompatible:
            return Spec(
                displayName: "OpenAI-Compatible API",
                defaultAPIURL: "https://api.openai.com",
                defaultModel: "gpt-5.4-mini",
                requiresAPIKey: true,
                apiKeyHelpText: "Enter your API key for the compatible provider",
                apiKeyURL: nil,
                apiKeyLinkLabel: "your provider's website",
                logoImageName: "server.rack",
                brandColor: .blue,
                recommendedModels: ["gpt-5.4-mini", "gpt-5.4", "gpt-5.2", "gpt-oss-20b"],
                defaultOrganizeMaxTokens: 4096,
                keychainKey: "openAICompatibleAPIKey"
            )
        case .openRouter:
            return Spec(
                displayName: "OpenRouter",
                defaultAPIURL: "https://openrouter.ai/api/v1",
                defaultModel: "anthropic/claude-haiku-5.5",
                requiresAPIKey: true,
                apiKeyHelpText: "Get your API key from openrouter.ai/keys",
                apiKeyURL: "https://openrouter.ai/keys",
                apiKeyLinkLabel: "openrouter.ai/keys",
                logoImageName: "OpenRouter",
                brandColor: Color(red: 0.4627, green: 0.1412, blue: 0.9569),
                recommendedModels: ["anthropic/claude-haiku-5.5", "anthropic/claude-sonnet-4.6", "anthropic/claude-opus-5.5", "openai/gpt-5.4-mini", "google/gemini-2.5-pro", "google/gemini-2.5-flash", "meta-llama/llama-4-scout"],
                defaultOrganizeMaxTokens: 8192,
                keychainKey: "openRouterAPIKey"
            )
        case .ollama:
            return Spec(
                displayName: "Ollama",
                defaultAPIURL: "http://localhost:11434",
                defaultModel: "llama3.1",
                requiresAPIKey: false,
                apiKeyHelpText: "Find local models in the Ollama library",
                apiKeyURL: "https://ollama.com/search",
                apiKeyLinkLabel: "ollama.com/search",
                logoImageName: "Ollama",
                brandColor: .primary,
                recommendedModels: ["llava", "llama3.2-vision", "qwen2.5vl", "gemma3", "llama4", "moondream", "llama3.1"],
                defaultOrganizeMaxTokens: 4096,
                keychainKey: "ollamaAPIKey"
            )
        case .anthropic:
            return Spec(
                displayName: "Anthropic (Claude)",
                defaultAPIURL: "https://api.anthropic.com/v1/messages",
                defaultModel: "claude-haiku-5-5",
                requiresAPIKey: true,
                apiKeyHelpText: "Get your API key from console.anthropic.com",
                apiKeyURL: "https://console.anthropic.com/settings/keys",
                apiKeyLinkLabel: "console.anthropic.com",
                logoImageName: "Claude",
                brandColor: Color(red: 0.85, green: 0.55, blue: 0.35),
                recommendedModels: ["claude-haiku-5-5", "claude-sonnet-5-5", "claude-opus-5-5", "claude-fable-5-1", "claude-sonnet-4-6", "claude-opus-4-6", "claude-haiku-4-5"],
                defaultOrganizeMaxTokens: 8192,
                keychainKey: "anthropicAPIKey"
            )
        case .gemini:
            // 2.5 models only serve keys that used them before, so new keys 404.
            return Spec(
                displayName: "Google Gemini",
                defaultAPIURL: "https://generativelanguage.googleapis.com/v1beta/openai",
                defaultModel: "gemini-3.5-flash-lite",
                requiresAPIKey: true,
                apiKeyHelpText: "Get your API key from aistudio.google.com",
                apiKeyURL: "https://aistudio.google.com/app/apikey",
                apiKeyLinkLabel: "aistudio.google.com",
                logoImageName: "Gemini",
                brandColor: .cyan,
                recommendedModels: ["gemini-3.8-flash", "gemini-3.6-flash", "gemini-3.5-flash-lite", "gemini-3.1-flash-lite", "gemini-3.1-pro-preview", "gemini-3-flash-preview", "gemini-2.5-pro", "gemini-2.5-flash", "gemini-2.5-flash-lite"],
                defaultOrganizeMaxTokens: 8192,
                keychainKey: "geminiAPIKey"
            )
        case .appleFoundationModel:
            // CRITICAL: Apple Foundation Model runs strictly on-device via FoundationModels.framework
            // it does NOT use an API key and this must remain 'false'.
            return Spec(
                displayName: "Apple",
                defaultAPIURL: nil,
                defaultModel: Self.appleFoundationModelName,
                requiresAPIKey: false,
                apiKeyHelpText: "No API key required",
                apiKeyURL: nil,
                apiKeyLinkLabel: "",
                logoImageName: "apple.logo",
                brandColor: .gray,
                recommendedModels: [Self.appleFoundationModelName],
                defaultOrganizeMaxTokens: 4096,
                keychainKey: "appleFoundationAPIKey"
            )
        }
    }

    public var displayName: String { spec.displayName }
    public var isAvailable: Bool { self != .unavailableProvider }
    public var unavailabilityReason: String? {
        isAvailable ? nil : "Choose another provider before organizing files."
    }
    /// Default API URL for this provider
    public var defaultAPIURL: String? { spec.defaultAPIURL }
    /// Default model for this provider
    public var defaultModel: String { spec.defaultModel }
    /// Whether this provider typically requires an API key
    public var typicallyRequiresAPIKey: Bool { spec.requiresAPIKey }
    /// Help text for obtaining API keys
    public var apiKeyHelpText: String { spec.apiKeyHelpText }
    /// URL where users can get their API key
    public var apiKeyURL: URL? { spec.apiKeyURL.flatMap(URL.init(string:)) }
    /// Short label for the API key link
    public var apiKeyLinkLabel: String { spec.apiKeyLinkLabel }
    public var logoImageName: String { spec.logoImageName }

    /// Whether this provider supports deep scanning (analyzing file content)
    /// Some providers (like Apple Foundation Model) have limited context windows
    /// that make deep scanning impractical or risky for stability.
    public var supportsDeepScan: Bool { self != .appleFoundationModel }

    public var usesSystemImage: Bool {
        self == .unavailableProvider || self == .openAICompatible || self == .appleFoundationModel
    }

    public var brandColor: Color { spec.brandColor }
    public var hasColorLogo: Bool { self == .gemini || self == .openAI }
    /// Recommended models for this provider
    public var recommendedModels: [String] { spec.recommendedModels }

    /// Routes OpenCode models using the plan-specific endpoint tables.
    public func openCodeAPIFormat(for model: String) -> OpenCodeAPIFormat? {
        guard self == .openCodeZen || self == .openCodeGo else { return nil }
        let id = model.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if id.hasPrefix("jev-") { return .systemOne }
        if id.hasPrefix("gpt-") || id.hasPrefix("grok-") || id.hasPrefix("muse-") {
            return .responses
        }
        if id.hasPrefix("gemini-") { return .gemini }
        if id.hasPrefix("claude-") || openCodeMessagesModelIDs.contains(id)
            || (self == .openCodeGo && id.hasPrefix("qwen")) {
            return .messages
        }
        return .chatCompletions
    }

    /// Non-Claude models served through Messages; Go also routes all Qwen there.
    private var openCodeMessagesModelIDs: [String] {
        switch self {
        case .openCodeZen:
            // Messages-only on Zen; qwen3.8-max stays because it is chat.
            return ["qwen3.8-flash", "qwen3.7-max", "qwen3.7-plus", "qwen3.6-plus", "qwen3.5-plus"]
        case .openCodeGo:
            // Other MiniMax models on Go use Chat Completions.
            return ["minimax-m3"]
        case .unavailableProvider, .openAI, .groq, .openAICompatible, .openRouter, .ollama, .anthropic, .gemini, .appleFoundationModel:
            return []
        }
    }

    /// OpenCode tags free models with a `-free` suffix; Big Pickle is free on
    /// Zen without one. Their live catalog carries no pricing to check instead.
    public func isOpenCodeFreeModel(_ model: String) -> Bool {
        guard self == .openCodeZen || self == .openCodeGo else { return false }
        let id = model.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return id.hasSuffix("-free") || (self == .openCodeZen && id == "big-pickle")
    }

    /// The protocol-specific inference endpoint for an OpenCode model. The
    /// legacy `/zen/...` completion paths reject Bearer auth for Messages and
    /// Gemini, so completions always use `/inference/...`. Model lists stay
    /// on `defaultAPIURL`, the only path that serves `/models`.
    public func openCodeEndpoint(for model: String, streaming: Bool = false) -> URL? {
        let root: String
        switch self {
        case .openCodeZen: root = "https://opencode.ai/inference"
        case .openCodeGo: root = "https://opencode.ai/inference/go"
        default: return nil
        }
        let id = model.trimmingCharacters(in: .whitespacesAndNewlines)
        switch openCodeAPIFormat(for: id) {
        case .chatCompletions: return URL(string: root + "/openai/v1/chat/completions")
        case .responses: return URL(string: root + "/openai/v1/responses")
        case .messages: return URL(string: root + "/anthropic/v1/messages")
        case .gemini:
            guard var components = URLComponents(string: root + "/google/v1beta/models") else { return nil }
            components.path += "/\(id):\(streaming ? "streamGenerateContent" : "generateContent")"
            if streaming { components.queryItems = [URLQueryItem(name: "alt", value: "sse")] }
            return components.url
        case .systemOne, nil: return nil
        }
    }

    /// Default `max_tokens` for organization requests. Sorty's own cap was
    /// the binding constraint on large batches: a plan entry costs tens of
    /// tokens per file, so 4096 truncates batches these models could otherwise
    /// finish (surfacing as OUTPUT_LIMIT). Cloud models with >=8k output get
    /// 8192; local/custom endpoints keep 4096 to stay inside small contexts.
    public var defaultOrganizeMaxTokens: Int { spec.defaultOrganizeMaxTokens }

    /// The key used in Keychain to store the API key for this provider
    public var keychainKey: String { spec.keychainKey }

    public var supportsSubscriptionAuth: Bool { self == .openAI }

    public var supportedAuthMethods: [ProviderAuthMethod] {
        supportsSubscriptionAuth ? [.apiKey, .accountSignIn] : [.apiKey]
    }
}

public enum OrganizationMode: String, Codable, CaseIterable, Sendable {
    case organize          // Move files, no rename
    case organizeAndRename // Move + rename
    case renameOnly        // Rename in place, no moves

    private var copy: (
        displayName: String, description: String, subtitle: String, iconName: String,
        actionVerb: String, workflowTitle: String, gerund: String,
        completionTitle: String, completionMessage: String
    ) {
        switch self {
        case .organize:
            ("Organize Only", "Move files into descriptive folders without changing filenames",
             "Keep original names", "folder.badge.plus", "Organize", "Organize Files",
             "organizing", "Organization Complete",
             "Successfully organized your files into a clean structure.")
        case .organizeAndRename:
            ("Organize & Rename", "Move files into descriptive folders and improve their names",
             "Move & Rename", "text.badge.checkmark", "Organize & Rename", "Organize & Rename Files",
             "organizing and renaming", "Organization & Renaming Complete",
             "Successfully organized your files and improved their names.")
        case .renameOnly:
            ("Rename Only", "Keep files where they are but improve their names",
             "In-place Rename", "pencil.line", "Rename", "Rename Files",
             "renaming", "Renaming Complete",
             "Successfully renamed your files in place.")
        }
    }

    public var displayName: String { copy.displayName }
    public var description: String { copy.description }
    public var subtitle: String { copy.subtitle }
    public var iconName: String { copy.iconName }
    public var actionVerb: String { copy.actionVerb }
    public var workflowTitle: String { copy.workflowTitle }
    public var gerund: String { copy.gerund }
    public var completionTitle: String { copy.completionTitle }
    public var completionMessage: String { copy.completionMessage }
}

public enum DuplicateHandlingMode: String, CaseIterable, Identifiable, Sendable {
    case off = "Off"
    case detectOnly = "Detect in Preview"
    case detectAndPreserveMetadata = "Detect + Preserve Metadata"

    public var id: String { rawValue }

    public var description: String {
        switch self {
        case .off: "Skip duplicate detection when generating plans."
        case .detectOnly: "Detect duplicates and surface them in preview insights."
        case .detectAndPreserveMetadata: "Detect duplicates and preserve metadata for safer cleanup workflows."
        }
    }
}

public enum VisionDetailLevel: String, Codable, CaseIterable, Sendable {
    case low, auto, high

    public var displayName: String { rawValue.capitalized }

    public static func defaultFor(provider: AIProvider) -> VisionDetailLevel { .auto }
}

public enum VisionBatchStrategy: String, Codable, CaseIterable, Sendable {
    case firstN, random, noText

    private var info: (name: String, detail: String) {
        switch self {
        case .firstN: ("First N", "Analyze the first N images in scan order.")
        case .random: ("Random", "Analyze a random sample of images.")
        case .noText: ("Prioritize No OCR Text", "Prioritize images without OCR text before other images.")
        }
    }

    public var displayName: String { info.name }
    public var description: String { info.detail }
}

public enum OpenCodeAuthSource: String, Codable, Sendable {
    case automatic
    case connected
    case apiKey
}

public struct AIConfig: Codable, Sendable, Equatable {
    /// Default sampling temperature for organization runs. Low so the same
    /// folder regenerates the same names/structure instead of drifting.
    public static let organizationTemperature = 0.2
    /// Creative helpers (persona/naming generation via `generateText`) keep a
    /// higher temperature; they benefit from varied phrasing.
    public static let generationTemperature = 0.7

    /// Battery guard: a single organize batch must never hold the radio for
    /// the legacy 600s resource timeout. Per-batch resource timeout is capped
    /// at 120-180s; multi-batch runs share one global deadline below.
    public static let maxOrganizeResourceTimeout: TimeInterval = 180
    public static let minOrganizeResourceTimeout: TimeInterval = 120
    /// Effective range for the request timeout. Consumers cap organize calls
    /// at 300s and interactive probes lower still, so decoded values are
    /// clamped here instead of reaching `URLSession` as 0/negative values.
    public static let minRequestTimeout: TimeInterval = 30
    public static let maxRequestTimeout: TimeInterval = 300

    public var provider: AIProvider {
        didSet {
            if provider != oldValue {
                apiKey = nil
            }
        }
    }
    public var apiURL: String?
    public var apiKey: String?
    public var openCodeAuthSources: [String: OpenCodeAuthSource] = [:]

    public func openCodeAuthSource(for provider: AIProvider) -> OpenCodeAuthSource {
        guard provider == .openCodeZen || provider == .openCodeGo else { return .apiKey }
        return openCodeAuthSources[provider.rawValue] ?? .automatic
    }

    public func usesConnectedOpenCodeCredentials(for provider: AIProvider) -> Bool {
        openCodeAuthSource(for: provider) == .connected
    }
    public var model: String
    /// Organize-path sampling temperature. Per-run overrides passed to
    /// `analyze(temperature:)` win; otherwise clients use this value.
    public var temperature: Double
    
    // Advanced Settings
    public var requestTimeout: TimeInterval
    public var resourceTimeout: TimeInterval
    public var systemPromptOverride: String?
    public var maxTokens: Int?
    public var enableStreaming: Bool
    /// Whether the current provider requires an API key. 
    /// NOTE: For .appleFoundationModel and .ollama (usually), this should be false.
    public var requiresAPIKey: Bool
    public var enableReasoning: Bool  // Ask AI to explain organization decisions
    public var reasoningEffortByModel: [String: ReasoningEffort]
    
    // Deep Scanning & Duplicate Detection
    public var mode: OrganizationMode
    public var enableDeepScan: Bool   // Analyze file content (PDF text, EXIF, etc.)
    public var enableSmartRename: Bool // AI suggests better filenames
    public var detectDuplicates: Bool // Find duplicate files by hash
    public var enableFileTagging: Bool // Apply Finder tags to files
    public var showStatsForNerds: Bool // Show detailed stats about generation
    public var storeDuplicateMetadata: Bool // Save original metadata for duplicates (opt-in)
    public var strictExclusions: Bool // Higher-level screening for exclusions
    
    // Vision & Multimodal
    public var enableVision: Bool // Use AI vision to analyze image content
    public var namingStyle: NamingStyle // Preferred naming convention
    public var renameNamingOptions: RenameNamingOptions // Detailed filename formatting preferences
    public var customNamingInstructions: String? // Custom naming preferences
    public var renameRules: [RenameRule] // Custom find/replace rename rules
    public var renameRuleMode: RenameRuleApplicationMode // How custom rules interact with AI renaming
    public var selectedNamingPresetId: UUID? // Selected naming preset ID
    public var limitVisionImages: Bool // If false, send all detected images to the AI
    public var visionBatchSize: Int // Number of images to process in one AI call
    public var visionBatchStrategy: VisionBatchStrategy = .firstN // How images are selected for vision analysis
    public var visionDetailLevel: VisionDetailLevel = .auto // Provider image detail hint for multimodal APIs
    public var ocrLanguages: [String] = ["en-US"] // Apple Vision OCR language hints (BCP-47 codes)
    public var customOCRKeywords: [String]? // Custom keywords for OCR document type detection
    
    // Automation-specific settings (for background/watched folder operations)
    public var automationProvider: AIProvider?  // nil = use main provider
    public var automationModel: String?         // required when automationProvider is set
    public var openAIAuthMethod: ProviderAuthMethod = .apiKey
    public var anthropicAuthMethod: ProviderAuthMethod = .apiKey

    public init(
        provider: AIProvider = .openAICompatible,
        apiURL: String? = nil,
        apiKey: String? = nil,
        model: String = AIProvider.openAICompatible.defaultModel,
        temperature: Double = AIConfig.organizationTemperature,
        requestTimeout: TimeInterval = 120,
        resourceTimeout: TimeInterval = 600,
        systemPromptOverride: String? = nil,
        maxTokens: Int? = nil,
        enableStreaming: Bool = true,
        requiresAPIKey: Bool = true,
        enableReasoning: Bool = false,
        reasoningEffortByModel: [String: ReasoningEffort] = [:],
        mode: OrganizationMode = .organize,
        enableDeepScan: Bool = true,
        enableSmartRename: Bool = true,
        detectDuplicates: Bool = false,
        enableFileTagging: Bool = true,
        showStatsForNerds: Bool = false,
        storeDuplicateMetadata: Bool = true,
        strictExclusions: Bool = true,
        enableVision: Bool = true,
        namingStyle: NamingStyle = .descriptive,
        renameNamingOptions: RenameNamingOptions = .default,
        customNamingInstructions: String? = nil,
        renameRules: [RenameRule] = [],
        renameRuleMode: RenameRuleApplicationMode = .beforeAI,
        selectedNamingPresetId: UUID? = nil,
        limitVisionImages: Bool = true,
        visionBatchSize: Int = 12,
        visionBatchStrategy: VisionBatchStrategy = .noText,
        visionDetailLevel: VisionDetailLevel? = nil,
        ocrLanguages: [String] = ["en-US"],
        customOCRKeywords: [String]? = nil,
        automationProvider: AIProvider? = nil,
        automationModel: String? = nil,
        openAIAuthMethod: ProviderAuthMethod = .apiKey,
        anthropicAuthMethod: ProviderAuthMethod = .apiKey
    ) {
        self.provider = provider
        self.apiURL = apiURL
        self.apiKey = apiKey
        self.model = model
        self.temperature = Self.clampedTemperature(temperature)
        // Clamp request/resource timeouts into the ranges consumers honor so a
        // programmatic 0/negative value can never reach URLSession.
        self.requestTimeout = min(max(requestTimeout, Self.minRequestTimeout), Self.maxRequestTimeout)
        self.resourceTimeout = min(max(resourceTimeout, Self.minOrganizeResourceTimeout), Self.maxOrganizeResourceTimeout)
        self.systemPromptOverride = systemPromptOverride
        self.maxTokens = maxTokens
        self.enableStreaming = enableStreaming
        self.requiresAPIKey = requiresAPIKey
        self.enableReasoning = enableReasoning
        self.reasoningEffortByModel = reasoningEffortByModel
        self.mode = mode
        self.enableDeepScan = enableDeepScan
        self.enableSmartRename = enableSmartRename
        self.detectDuplicates = detectDuplicates
        self.enableFileTagging = enableFileTagging
        self.showStatsForNerds = showStatsForNerds
        self.storeDuplicateMetadata = storeDuplicateMetadata
        self.strictExclusions = strictExclusions
        self.enableVision = enableVision
        self.namingStyle = namingStyle
        self.renameNamingOptions = renameNamingOptions
        self.customNamingInstructions = customNamingInstructions
        self.renameRules = renameRules
        self.renameRuleMode = renameRuleMode
        self.selectedNamingPresetId = selectedNamingPresetId
        self.limitVisionImages = limitVisionImages
        self.visionBatchSize = visionBatchSize
        self.visionBatchStrategy = visionBatchStrategy
        self.visionDetailLevel = visionDetailLevel ?? VisionDetailLevel.defaultFor(provider: provider)
        self.ocrLanguages = ocrLanguages
        self.customOCRKeywords = customOCRKeywords
        self.automationProvider = automationProvider
        self.automationModel = automationModel
        self.openAIAuthMethod = openAIAuthMethod
        self.anthropicAuthMethod = anthropicAuthMethod
    }

    enum CodingKeys: String, CodingKey {
        case provider
        case apiURL
        case apiKey
        case openCodeAuthSources
        case model
        case temperature
        case requestTimeout
        case resourceTimeout
        case systemPromptOverride
        case maxTokens
        case enableStreaming
        case requiresAPIKey
        case enableReasoning
        case reasoningEffortByModel
        case mode
        case enableDeepScan
        case enableSmartRename
        case detectDuplicates
        case enableFileTagging
        case showStatsForNerds
        case storeDuplicateMetadata
        case strictExclusions
        case enableVision
        case namingStyle
        case renameNamingOptions
        case customNamingInstructions
        case renameRules
        case renameRuleMode
        case selectedNamingPresetId
        case limitVisionImages
        case visionBatchSize
        case visionBatchStrategy
        case visionDetailLevel
        case ocrLanguages
        case customOCRKeywords
        case automationProvider
        case automationModel
        case openAIAuthMethod
        case anthropicAuthMethod
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        let hadCopilotProvider = (try? container.decode(String.self, forKey: .provider)) == "github_copilot"
        let storedAutomationProvider = try container.decodeIfPresent(AIProvider.self, forKey: .automationProvider)
        let storedAutomationModel = try container.decodeIfPresent(String.self, forKey: .automationModel)
        let automationModelChoice = storedAutomationModel?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let fallbackProvider = storedAutomationProvider.flatMap { provider in
            provider.isAvailable && provider != .openAICompatible && !automationModelChoice.isEmpty
                ? provider : nil
        }
        let decodedProvider = hadCopilotProvider
            ? fallbackProvider ?? .unavailableProvider
            : try container.decodeIfPresent(AIProvider.self, forKey: .provider) ?? .openAICompatible
        provider = decodedProvider
        apiURL = hadCopilotProvider
            ? provider.defaultAPIURL
            : try container.decodeIfPresent(String.self, forKey: .apiURL)
        apiKey = hadCopilotProvider ? nil : try container.decodeIfPresent(String.self, forKey: .apiKey)
        openCodeAuthSources = try container.decodeIfPresent([String: OpenCodeAuthSource].self, forKey: .openCodeAuthSources) ?? [:]
        let decodedModel = try container.decodeIfPresent(String.self, forKey: .model)
        model = hadCopilotProvider ? (fallbackProvider == nil ? "" : automationModelChoice) : decodedModel ?? provider.defaultModel
        temperature = Self.clampedTemperature(
            try container.decodeIfPresent(Double.self, forKey: .temperature)
                ?? Self.organizationTemperature
        )
        let decodedRequestTimeout = try container.decodeIfPresent(TimeInterval.self, forKey: .requestTimeout) ?? 120
        requestTimeout = min(
            max(decodedRequestTimeout.isFinite ? decodedRequestTimeout : 120, Self.minRequestTimeout),
            Self.maxRequestTimeout
        )
        let decodedResourceTimeout = try container.decodeIfPresent(TimeInterval.self, forKey: .resourceTimeout) ?? 600
        resourceTimeout = min(
            max(decodedResourceTimeout.isFinite ? decodedResourceTimeout : 600, Self.minOrganizeResourceTimeout),
            Self.maxOrganizeResourceTimeout
        )
        systemPromptOverride = try container.decodeIfPresent(String.self, forKey: .systemPromptOverride)
        maxTokens = try container.decodeIfPresent(Int.self, forKey: .maxTokens)
        enableStreaming = try container.decodeIfPresent(Bool.self, forKey: .enableStreaming) ?? true
        requiresAPIKey = hadCopilotProvider
            ? provider.typicallyRequiresAPIKey
            : try container.decodeIfPresent(Bool.self, forKey: .requiresAPIKey) ?? provider.typicallyRequiresAPIKey
        enableReasoning = try container.decodeIfPresent(Bool.self, forKey: .enableReasoning) ?? false
        reasoningEffortByModel = try container.decodeIfPresent(
            [String: ReasoningEffort].self,
            forKey: .reasoningEffortByModel
        ) ?? [:]
        mode = try container.decodeIfPresent(OrganizationMode.self, forKey: .mode) ?? .organize
        enableDeepScan = try container.decodeIfPresent(Bool.self, forKey: .enableDeepScan) ?? true
        enableSmartRename = try container.decodeIfPresent(Bool.self, forKey: .enableSmartRename) ?? true
        detectDuplicates = try container.decodeIfPresent(Bool.self, forKey: .detectDuplicates) ?? false
        enableFileTagging = try container.decodeIfPresent(Bool.self, forKey: .enableFileTagging) ?? true
        showStatsForNerds = try container.decodeIfPresent(Bool.self, forKey: .showStatsForNerds) ?? false
        storeDuplicateMetadata = try container.decodeIfPresent(Bool.self, forKey: .storeDuplicateMetadata) ?? true
        strictExclusions = try container.decodeIfPresent(Bool.self, forKey: .strictExclusions) ?? true
        enableVision = try container.decodeIfPresent(Bool.self, forKey: .enableVision) ?? true
        namingStyle = try container.decodeIfPresent(NamingStyle.self, forKey: .namingStyle) ?? .descriptive
        renameNamingOptions = try container.decodeIfPresent(RenameNamingOptions.self, forKey: .renameNamingOptions) ?? .default
        customNamingInstructions = try container.decodeIfPresent(String.self, forKey: .customNamingInstructions)
        renameRules = try container.decodeIfPresent([RenameRule].self, forKey: .renameRules) ?? []
        renameRuleMode = try container.decodeIfPresent(RenameRuleApplicationMode.self, forKey: .renameRuleMode) ?? .beforeAI
        selectedNamingPresetId = try container.decodeIfPresent(UUID.self, forKey: .selectedNamingPresetId)
        limitVisionImages = try container.decodeIfPresent(Bool.self, forKey: .limitVisionImages) ?? true
        let decodedVisionBatchSize = try container.decodeIfPresent(Int.self, forKey: .visionBatchSize) ?? 12
        let decodedVisionBatchStrategy = try container.decodeIfPresent(VisionBatchStrategy.self, forKey: .visionBatchStrategy) ?? .noText
        if limitVisionImages,
           decodedVisionBatchSize == 5,
           decodedVisionBatchStrategy == .firstN {
            // Migrate the former hidden defaults to a broader, higher-value sample.
            visionBatchSize = 12
            visionBatchStrategy = .noText
        } else {
            visionBatchSize = decodedVisionBatchSize
            visionBatchStrategy = decodedVisionBatchStrategy
        }
        visionDetailLevel = try container.decodeIfPresent(VisionDetailLevel.self, forKey: .visionDetailLevel) ?? VisionDetailLevel.defaultFor(provider: provider)
        ocrLanguages = try container.decodeIfPresent([String].self, forKey: .ocrLanguages) ?? ["en-US"]
        customOCRKeywords = try container.decodeIfPresent([String].self, forKey: .customOCRKeywords)
        automationProvider = storedAutomationProvider
        automationModel = storedAutomationModel
        openAIAuthMethod = try container.decodeIfPresent(ProviderAuthMethod.self, forKey: .openAIAuthMethod) ?? .apiKey
        anthropicAuthMethod = try container.decodeIfPresent(ProviderAuthMethod.self, forKey: .anthropicAuthMethod) ?? .apiKey
    }


    public var reasoningEffort: ReasoningEffort {
        reasoningEffort(for: provider, model: model)
    }

    public mutating func setReasoningEffort(_ effort: ReasoningEffort) {
        setReasoningEffort(effort, for: provider, model: model)
    }

    /// Pair-keyed access so any selection surface can read/write effort for the
    /// picked model without switching the active config first.
    public func reasoningEffort(for provider: AIProvider, model: String) -> ReasoningEffort {
        reasoningEffortByModel[Self.reasoningPreferenceKey(provider: provider, model: model)] ?? .automatic
    }

    public mutating func setReasoningEffort(_ effort: ReasoningEffort, for provider: AIProvider, model: String) {
        let key = Self.reasoningPreferenceKey(provider: provider, model: model)
        if effort == .automatic {
            reasoningEffortByModel.removeValue(forKey: key)
        } else {
            reasoningEffortByModel[key] = effort
        }
    }

    private static func reasoningPreferenceKey(provider: AIProvider, model: String) -> String {
        "\(provider.rawValue)|\(model.lowercased())"
    }

    public static let `default` = AIConfig(apiURL: "https://api.openai.com")
}

public extension AIConfig {
    public func authMethod(for provider: AIProvider) -> ProviderAuthMethod {
        switch provider {
        case .openAI:
            return openAIAuthMethod
        case .anthropic:
            return anthropicAuthMethod
        default:
            return .apiKey
        }
    }

    mutating func setAuthMethod(_ method: ProviderAuthMethod, for provider: AIProvider) {
        switch provider {
        case .openAI:
            openAIAuthMethod = method
        case .anthropic:
            anthropicAuthMethod = method
        default:
            break
        }
    }

    public var effectiveVisionDetailLevel: VisionDetailLevel {
        return visionDetailLevel
    }

    /// Per-batch resource timeout capped to 120-180s so one organize call
    /// cannot pin the radio for the legacy 600s default.
    public var effectiveOrganizeResourceTimeout: TimeInterval {
        min(max(resourceTimeout, Self.minOrganizeResourceTimeout), Self.maxOrganizeResourceTimeout)
    }

    /// Keeps a programmatically supplied temperature inside the range
    /// providers accept, so a stored or passed 0/negative/NaN value can
    /// never reach the API as-is.
    private static func clampedTemperature(_ value: Double) -> Double {
        guard value.isFinite else { return organizationTemperature }
        return min(max(value, 0), 2)
    }

    public var duplicateHandlingMode: DuplicateHandlingMode {
        get {
            guard detectDuplicates else { return .off }
            return storeDuplicateMetadata ? .detectAndPreserveMetadata : .detectOnly
        }
        set {
            switch newValue {
            case .off:
                detectDuplicates = false
            case .detectOnly:
                detectDuplicates = true
                storeDuplicateMetadata = false
            case .detectAndPreserveMetadata:
                detectDuplicates = true
                storeDuplicateMetadata = true
            }
        }
    }
}

public struct RenameNamingOptions: Codable, Sendable, Equatable {
    public var separator: RenameSeparatorPreference
    public var caseStyle: RenameCaseStyle
    public var maxFilenameLength: Int
    public var outputLanguage: String
    public var datePolicy: RenameDatePolicy

    public init(
        separator: RenameSeparatorPreference = .spaces,
        caseStyle: RenameCaseStyle = .natural,
        maxFilenameLength: Int = 80,
        outputLanguage: String = "English",
        datePolicy: RenameDatePolicy = .whenFound
    ) {
        self.separator = separator
        self.caseStyle = caseStyle
        self.maxFilenameLength = min(max(maxFilenameLength, 20), 180)
        self.outputLanguage = outputLanguage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "English" : outputLanguage
        self.datePolicy = datePolicy
    }

    public static let `default` = RenameNamingOptions()

    public var promptInstructions: String {
        """
        Filename formatting preferences:
        - Separator: \(separator.promptDescription)
        - Case style: \(caseStyle.promptDescription)
        - Maximum filename length, including extension: \(maxFilenameLength) characters.
        - Output language: \(outputLanguage).
        - Date usage: \(datePolicy.promptDescription)
        """
    }

    public var exampleFilename: String {
        let candidates: [(source: String, original: String)] = [
            ("Invoice.pdf", "scan.pdf"),
            ("Receipt 2026.pdf", "scan.pdf"),
            ("2026-03-19 Invoice.pdf", "scan_001.pdf"),
            ("2026-03-19 Acme Invoice.pdf", "scan_002.pdf"),
            ("2026-03-19 Service Agreement.pdf", "scan_003.pdf"),
            ("2026-03-19 Signed Service Agreement.pdf", "scan_004.pdf"),
            ("2026-03-19 Acme Signed Service Agreement.pdf", "scan_005.pdf"),
            ("2026-03-19 Acme Corporation Service Agreement.pdf", "scan_006.pdf"),
            ("2026-03-19 Acme Corporation Signed Service Agreement.pdf", "scan_007.pdf"),
            ("2026-03-19 Acme Corporation Signed Master Service Agreement.pdf", "scan_008.pdf"),
            ("2026-03-19 Acme Corporation Signed Master Service Agreement Final.pdf", "scan_009.pdf"),
            ("2026-03-19 Acme Corporation Signed Master Service Agreement Final Executed.pdf", "scan_010.pdf"),
            ("2026-03-19 Acme Corporation Signed Master Service Agreement Final Executed Version.pdf", "scan_011.pdf"),
            ("2026-03-19 Acme Corporation Signed Master Service Agreement Final Executed Version Counterparty Approved.pdf", "scan_012.pdf"),
            ("2026-03-19 Acme Corporation Legal Department Signed Master Service Agreement Final Executed Version Counterparty Approved.pdf", "scan_013.pdf"),
            ("2026-03-19 Acme Corporation Legal Department Signed Master Service Agreement Final Executed Version Counterparty Approved Archival Copy.pdf", "scan_014.pdf"),
            ("2026-03-19 Acme Corporation Legal Department Confidential Signed Master Service Agreement Final Executed Version Counterparty Approved Archival Copy.pdf", "scan_015.pdf"),
            ("2026-03-19 Acme Corporation Legal Department Confidential Signed Master Service Agreement Final Executed Version Counterparty Approved Archival Copy Authorized Signatories.pdf", "scan_016.pdf")
        ]

        let unboundedOptions = RenameNamingOptions(
            separator: separator,
            caseStyle: caseStyle,
            maxFilenameLength: 999,
            outputLanguage: outputLanguage,
            datePolicy: datePolicy
        )

        // Mirror the date policy so the preview reflects the Dates picker.
        let datePrefix = "2026-03-19 "
        let datedCandidates = candidates.map { candidate -> (source: String, original: String) in
            let undated = candidate.source.hasPrefix(datePrefix)
                ? String(candidate.source.dropFirst(datePrefix.count))
                : candidate.source
            switch datePolicy {
            case .never: return (undated, candidate.original)
            case .whenFound: return candidate
            case .alwaysWhenReliable: return (datePrefix + undated, candidate.original)
            }
        }

        let formatted: [String] = datedCandidates.compactMap { candidate in
            FilenameNormalizer.normalize(
                candidate.source,
                originalFilename: candidate.original,
                options: unboundedOptions
            ) ?? candidate.source
        }

        let fitting = formatted.filter { $0.count <= maxFilenameLength }
        if let longest = fitting.max(by: { $0.count < $1.count }) {
            return longest
        }

        return formatted.min(by: { $0.count < $1.count }) ?? "Invoice.pdf"
    }
}

public enum RenameSeparatorPreference: String, Codable, CaseIterable, Sendable {
    case spaces, hyphen, underscore, smart

    private var info: (name: String, prompt: String) {
        switch self {
        case .spaces: ("Spaces", "Use normal spaces between words. Spaces are allowed and often preferred.")
        case .hyphen: ("Hyphen", "Use hyphens between filename parts.")
        case .underscore: ("Underscore", "Use underscores between filename parts.")
        case .smart: ("Smart", "Choose spaces, hyphens, or underscores based on the selected template and file type.")
        }
    }

    public var displayName: String { info.name }
    public var promptDescription: String { info.prompt }
}

public enum RenameCaseStyle: String, Codable, CaseIterable, Sendable {
    case natural, title, sentence, camel, pascal, snake, kebab

    private var info: (name: String, prompt: String) {
        switch self {
        case .natural: ("Natural", "Use natural human-readable capitalization.")
        case .title: ("Title", "Use Title Case.")
        case .sentence: ("Sentence", "Use sentence case.")
        case .camel: ("camelCase", "Use camelCase for the base filename.")
        case .pascal: ("PascalCase", "Use PascalCase for the base filename.")
        case .snake: ("snake_case", "Use snake_case for the base filename.")
        case .kebab: ("kebab-case", "Use kebab-case for the base filename.")
        }
    }

    public var displayName: String { info.name }
    public var promptDescription: String { info.prompt }
}

public enum RenameDatePolicy: String, Codable, CaseIterable, Sendable {
    case never, whenFound, alwaysWhenReliable

    private var info: (name: String, prompt: String) {
        switch self {
        case .never: ("Never", "Do not add dates unless the current filename already has one and removing it would lose meaning.")
        case .whenFound: ("When Found", "Include dates only when found in file content, OCR, EXIF, metadata, or the current filename.")
        case .alwaysWhenReliable: ("When Reliable", "Prefer a leading date when a reliable date can be inferred from content or metadata.")
        }
    }

    public var displayName: String { info.name }
    public var promptDescription: String { info.prompt }
}

public enum NamingStyle: String, Codable, CaseIterable, Sendable {
    case descriptive // Natural document names with reliable dates when useful
    case minimalist  // Subject
    case technical   // TYPE_DATE_ID
    case datePrefix  // YYYY-MM-DD - Subject - Type
    case screenshotFriendly
    case custom      // User-defined naming style

    private var info: (name: String, instructions: String) {
        switch self {
        case .descriptive:
            ("Natural Document Name", "Use natural, readable names with spaces when helpful, such as 2026-03-19 Signed Service Agreement.pdf. Include dates only when reliable.")
        case .minimalist:
            ("Subject Only", "Use the clearest subject only, such as Vendor Contract Notes.docx. Keep names short and omit dates or IDs unless essential.")
        case .technical:
            ("Technical", "Use a structured technical style, such as INVOICE_20251204_ACME_1843.pdf. Prefer uppercase type and compact identifiers.")
        case .datePrefix:
            ("Date - Client - Type", "Use date, client or source, and document type when available, such as 2025-12-04 - Acme Co - Invoice 1843.pdf.")
        case .screenshotFriendly:
            ("Screenshot Friendly", "Use screenshot-friendly names with visible context, such as 2026-03-12 Checkout Error Screenshot.png.")
        case .custom:
            ("Custom", "Follow the custom naming instructions provided by the user exactly as specified.")
        }
    }

    public var displayName: String { info.name }
    public var promptInstructions: String { info.instructions }
}

// Display name for providers that support account subscriptions.
extension AIProvider {
    var subscriptionProductName: String {
        self == .openAI ? "ChatGPT" : displayName
    }
}
