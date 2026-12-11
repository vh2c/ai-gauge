import Cocoa
import WebKit

// MARK: - Data Models
struct Bucket: Codable {
    let id: String?
    let name: String
    let remaining_pct: Int
    let reset_in: String?
    let detail: String?
    let ai_credits: Int?
}

struct ProviderActivity: Codable, Equatable {
    let status: String
    let sessions_count: Int?
    let project: String?
    let summary: String?
    let detail: String?
    let updated_at_ms: Double?
    let age_seconds: Int?
}

struct ActivitySummary: Codable, Equatable {
    let overall_status: String
    let active_count: Int?
    let working_count: Int?
    let waiting_count: Int?
    let recommended_poll_seconds: Int?
    let transition_to_idle: Bool?
    let transition_to_active: Bool?
    let checked_at: Double?
    let providers: [String: ProviderActivity]?

    var fingerprint: String {
        let keys = (providers ?? [:]).keys.sorted()
        let pStr = keys.map { k in
            let v = providers?[k]
            return "\(k):\(v?.status ?? ""):\(v?.detail ?? "")"
        }.joined(separator: "|")
        return "\(overall_status)|\(recommended_poll_seconds ?? 30)|\(pStr)"
    }
}

struct Group: Codable {
    let name: String
    let description: String?
    let provider: String?
    let buckets: [Bucket]
    var activity: ProviderActivity?
}

class UrlButton: NSButton {
    var targetUrl: String?
    var targetVersion: String?   // set on the "Update now" buttons
    
    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .pointingHand)
    }
}

struct UpdateInfo: Codable {
    let current_version: String?
    let latest_version: String?
    let update_available: Bool?
    let download_url: String?
    let release_notes: String?
}

struct AnnouncementInfo: Codable {
    let id: String?
    let type: String? // "info", "versao", "publicidade"
    let badge: String?
    let title: String?
    let message: String?
    let action_label: String?
    let action_url: String?
    let image_url: String?
    let image_fit: String?
    let image_position: String?
    let image_scale: Double?
    let duracao_segundos: Int?
}

struct QuotaData: Codable {
    let account: String
    let plan: String?
    let providers_count: Int?
    let groups: [Group]
    let updated_at: String?
    var from_cache: Bool?
    var cache_age_seconds: Int?
    var timestamp: Double?
    var needs_setup: Bool?
    var version: String?
    var tier: String?
    var update: UpdateInfo?
    var announcement: AnnouncementInfo?
    var promo: AnnouncementInfo?
    var activity: ActivitySummary?
    var recommended_poll_seconds: Int?
}

extension QuotaData {
    /// Fixed banner shown to FREE users only (independent from the dashboard-managed notice/toast).
    static let fixedFreeBanner = AnnouncementInfo(
        id: "fixed-free-help",
        type: "promo",
        badge: nil,
        title: "Help AI GAUGE developers team",
        message: "AI GAUGE is developed by independent developers. Support this initiative by making a donation of any amount.",
        action_label: "MAKE A DONATION!",
        action_url: "https://ai-gauge.vh2c.com.br/donate?mid={machine_id}",
        image_url: nil,
        image_fit: nil,
        image_position: nil,
        image_scale: nil,
        duracao_segundos: nil
    )

    /// Advertising toast: the API's `promo`, or (older API) an `announcement` of type "publicidade".
    var adPromo: AnnouncementInfo? {
        if let p = promo { return p }
        if let a = announcement, a.type == "publicidade" { return a }
        return nil
    }

    var isFreeTier: Bool {
        let t = (tier ?? "free").lowercased()
        return t != "pro" && t != "enterprise"
    }

    /// Top-of-window banners: the dashboard notice (version/info, never an ad) first, then the fixed FREE banner.
    var banners: [AnnouncementInfo] {
        var list: [AnnouncementInfo] = []
        let fixedTitle = (QuotaData.fixedFreeBanner.title ?? "").lowercased()
        if let ann = announcement, ann.type != "publicidade",
           let msg = ann.message, !msg.isEmpty,
           (ann.title ?? "").lowercased() != fixedTitle {
            list.append(ann)
        }
        if isFreeTier { list.append(QuotaData.fixedFreeBanner) }
        return list
    }
}

struct GaugeSection {
    let name: String
    let subtitle: String?
    let tag: String // "ANTIGRAVITY", "AI STUDIO", "OPENAI", "CLAUDE"
    let providerKey: String
    let accentColor: NSColor
    let activity: ProviderActivity?
    var items: [GaugeItem]
}

struct GaugeItem {
    let id: String
    let title: String
    let modelName: String
    let percentage: Int
    let resetIn: String?
    let detail: String?
    let provider: String?
    let sectionTag: String
    var aiCredits: Int? = nil
}

struct ProviderConfig: Codable {
    var enabled: Bool?
    var api_key: String?
    var token: String?
    var api_key_ok: Bool?

    init(enabled: Bool? = nil, api_key: String? = nil, token: String? = nil, api_key_ok: Bool? = nil) {
        self.enabled = enabled
        self.api_key = api_key
        self.token = token
        self.api_key_ok = api_key_ok
    }
}

struct AppConfig: Codable {
    var providers: [String: ProviderConfig]?
    var refresh_interval_seconds: Int?
    var hidden_hud_gauges: [String]?
    var onboarding_completed: Bool?
    var section_colors: [String: String]?
    var hud_auto_hide: Bool?
    var hud_show_on_activity: Bool?
    var launch_at_login: Bool?
}

enum LaunchAtLoginManager {
    private static let label = "br.com.vh2c.ai-gauge"

    private static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
            .appendingPathComponent("\(label).plist")
    }

    private static func resolvedAppPath() -> String {
        let bundlePath = Bundle.main.bundlePath
        if bundlePath.hasSuffix(".app") {
            return bundlePath
        }
        return "/Applications/AI Gauge.app"
    }

    static func setEnabled(_ enabled: Bool) {
        let fm = FileManager.default
        let url = plistURL
        if enabled {
            let dir = url.deletingLastPathComponent()
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let appPath = resolvedAppPath()
            let plist: [String: Any] = [
                "Label": label,
                "ProgramArguments": ["/usr/bin/open", appPath],
                "RunAtLoad": true,
                "KeepAlive": false
            ]
            if let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
                try? data.write(to: url, options: .atomic)
            }
        } else {
            if fm.fileExists(atPath: url.path) {
                try? fm.removeItem(at: url)
            }
        }
    }
}

struct PastelColor {
    let name: String
    let hex: String
    let color: NSColor
}

struct PastelTheme {
    static let palette: [PastelColor] = [
        PastelColor(name: "Sky Blue", hex: "#8FBCFF", color: NSColor(srgbRed: 0x8F/255.0, green: 0xBC/255.0, blue: 0xFF/255.0, alpha: 1.0)),
        PastelColor(name: "Mint", hex: "#8AE39A", color: NSColor(srgbRed: 0x8A/255.0, green: 0xE3/255.0, blue: 0x9A/255.0, alpha: 1.0)),
        PastelColor(name: "Coral", hex: "#FF5265", color: NSColor(srgbRed: 0xFF/255.0, green: 0x52/255.0, blue: 0x65/255.0, alpha: 1.0)),
        PastelColor(name: "Terracotta", hex: "#D78C68", color: NSColor(srgbRed: 0xD7/255.0, green: 0x8C/255.0, blue: 0x68/255.0, alpha: 1.0)),
        PastelColor(name: "Lavender", hex: "#C084FC", color: NSColor(srgbRed: 0xC0/255.0, green: 0x84/255.0, blue: 0xFC/255.0, alpha: 1.0)),
        PastelColor(name: "Cyan", hex: "#67E8F9", color: NSColor(srgbRed: 0x67/255.0, green: 0xE8/255.0, blue: 0xF9/255.0, alpha: 1.0))
    ]
    
    static let defaultColors: [String: String] = [
        "antigravity": "#8FBCFF",
        "claude_pro": "#D78C68",
        "chatgpt_subscription": "#8AE39A",
        "cursor": "#C084FC",
        "github_copilot": "#FF5265",
        "gemini": "#67E8F9"
    ]
    
    static func parseColor(hex: String?, fallbackHex: String) -> NSColor {
        let h = (hex?.isEmpty == false) ? hex! : fallbackHex
        var str = h.trimmingCharacters(in: .whitespacesAndNewlines)
        if str.hasPrefix("#") { str = String(str.dropFirst()) }
        if str.count == 6 {
            let r = Double(Int(str.prefix(2), radix: 16) ?? 0) / 255.0
            let g = Double(Int(str.dropFirst(2).prefix(2), radix: 16) ?? 0) / 255.0
            let b = Double(Int(str.suffix(2), radix: 16) ?? 0) / 255.0
            return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
        }
        return NSColor.white
    }
    
    static func getColor(for key: String, in colors: [String: String]?) -> NSColor {
        let fallback = defaultColors[key] ?? "#8FBCFF"
        let chosen = colors?[key]
        return parseColor(hex: chosen, fallbackHex: fallback)
    }
}

extension QuotaData {
    static func providerKey(groupName: String, provider: String?) -> String {
        let p = (provider ?? "").lowercased()
        let n = groupName.lowercased()
        if n.contains("claude and gpt") || p.contains("antigravity") || n.contains("antigravity") || n.contains("argon") {
            return "antigravity"
        } else if p.contains("anthropic") || n.contains("anthropic") {
            return "anthropic"
        } else if p.contains("claude") || n.contains("claude") {
            return "claude_pro"
        } else if p.contains("chatgpt") || n.contains("chatgpt") {
            return "chatgpt_subscription"
        } else if p.contains("cursor") || n.contains("cursor") {
            return "cursor"
        } else if p.contains("copilot") || n.contains("copilot") || p.contains("github") {
            return "github_copilot"
        } else if p.contains("studio") || p == "gemini" || p == "gemini_api" || n.contains("google gemini api") || n.contains("ai studio") || n.contains("gemini api") {
            return "gemini"
        } else if p.contains("openai") || n.contains("openai") {
            return "openai"
        }
        return "other"
    }

    var effectivePollSeconds: Int {
        return activity?.recommended_poll_seconds ?? recommended_poll_seconds ?? 30
    }

    func resolvedActivity(for providerKey: String, group: Group? = nil) -> ProviderActivity? {
        return activity?.providers?[providerKey] ?? group?.activity
    }

    func formatActivityTooltip(name: String, act: ProviderActivity?) -> String {
        let st = act?.status ?? "idle"
        let statusText: String
        switch st {
        case "working": statusText = "Working"
        case "waiting": statusText = "Waiting for input"
        default: statusText = "Idle"
        }
        let pollSecs = effectivePollSeconds
        let pollLabel = pollSecs >= 300 ? "5 min (idle)" : "\(pollSecs)s (active)"
        var lines = ["\(name) · \(statusText)"]
        if let d = act?.detail, !d.isEmpty {
            lines.append(d)
        } else if let p = act?.project, !p.isEmpty {
            lines.append("Project: \(p)")
        }
        if let age = act?.age_seconds, st != "idle" {
            lines.append("Updated \(age)s ago · Polling: \(pollLabel)")
        } else {
            lines.append("Polling: \(pollLabel)")
        }
        return lines.joined(separator: "\n")
    }

    func antigravityModelsLine(for group: Group) -> String? {
        guard QuotaData.providerKey(groupName: group.name, provider: group.provider) == "antigravity" else { return nil }
        let raw = (group.description ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        let prefix = "models within this group:"
        let cleaned: String
        if raw.lowercased().hasPrefix(prefix) {
            cleaned = String(raw.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            cleaned = raw
        }
        return cleaned.isEmpty ? nil : cleaned
    }

    func cardSessionLine(for group: Group) -> (text: String, status: String)? {
        let pk = QuotaData.providerKey(groupName: group.name, provider: group.provider)
        let act = resolvedActivity(for: pk, group: group)
        guard let a = act, (a.status == "working" || a.status == "waiting") else { return nil }
        let rawDetail = (a.detail ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawDetail.isEmpty else { return nil }
        let prefix = (a.status == "waiting") ? "Paused" : "Active"
        let ageStr = (a.age_seconds != nil) ? " · \(a.age_seconds!)s ago" : ""
        return ("\(prefix) · \(rawDetail)\(ageStr)", a.status)
    }

    var gaugeSections: [GaugeSection] {
        var sections: [GaugeSection] = []
        let customColors = QuotaManager.loadConfig().section_colors
        let antiColor = PastelTheme.getColor(for: "antigravity", in: customColors)
        let claudeColor = PastelTheme.getColor(for: "claude_pro", in: customColors)
        let chatgptColor = PastelTheme.getColor(for: "chatgpt_subscription", in: customColors)
        let cursorColor = PastelTheme.getColor(for: "cursor", in: customColors)
        let copilotColor = PastelTheme.getColor(for: "github_copilot", in: customColors)
        let geminiColor = PastelTheme.getColor(for: "gemini", in: customColors)
        let openColor = PastelTheme.getColor(for: "openai", in: customColors)
        let antColor = PastelTheme.getColor(for: "anthropic", in: customColors)
        
        var antiGroups: [Group] = []
        var claudeProGroups: [Group] = []
        var chatgptGroups: [Group] = []
        var cursorGroups: [Group] = []
        var copilotGroups: [Group] = []
        var studioGroups: [Group] = []
        var openGroups: [Group] = []
        var antGroups: [Group] = []
        var otherGroups: [Group] = []
        
        for g in groups {
            switch QuotaData.providerKey(groupName: g.name, provider: g.provider) {
            case "antigravity": antiGroups.append(g)
            case "claude_pro": claudeProGroups.append(g)
            case "chatgpt_subscription": chatgptGroups.append(g)
            case "cursor": cursorGroups.append(g)
            case "github_copilot": copilotGroups.append(g)
            case "gemini": studioGroups.append(g)
            case "openai": openGroups.append(g)
            case "anthropic": antGroups.append(g)
            default: otherGroups.append(g)
            }
        }
        
        if !antiGroups.isEmpty {
            var items: [GaugeItem] = []
            for g in antiGroups {
                let modelLabel: String
                let lowerG = g.name.lowercased()
                if lowerG.contains("gemini 4") || lowerG.contains("argon") {
                    modelLabel = "Argon"
                } else if lowerG.contains("claude") || lowerG.contains("gpt") {
                    modelLabel = "Claude/GPT"
                } else {
                    modelLabel = "Gemini"
                }
                for b in g.buckets {
                    let limitTitle: String
                    let lowerB = b.name.lowercased()
                    if lowerB.contains("five") || lowerB.contains("5") {
                        limitTitle = "5 hours Limit"
                    } else {
                        limitTitle = "Weekly Limit"
                    }
                    items.append(GaugeItem(
                        id: b.id ?? "",
                        title: limitTitle,
                        modelName: modelLabel,
                        percentage: b.remaining_pct,
                        resetIn: b.reset_in,
                        detail: b.detail,
                        provider: g.provider,
                        sectionTag: "ANTIGRAVITY",
                        aiCredits: b.ai_credits
                    ))
                }
            }
            sections.append(GaugeSection(
                name: "Antigravity",
                subtitle: "Live & Headless",
                tag: "ANTIGRAVITY",
                providerKey: "antigravity",
                accentColor: antiColor,
                activity: resolvedActivity(for: "antigravity", group: antiGroups.first),
                items: items
            ))
        }
        
        if !claudeProGroups.isEmpty {
            var items: [GaugeItem] = []
            for g in claudeProGroups {
                for b in g.buckets {
                    let limitTitle: String
                    let lowerB = b.name.lowercased()
                    let bId = (b.id ?? "").lowercased()
                    if lowerB.contains("5") || bId.contains("5h") {
                        limitTitle = "5 hours Limit"
                    } else {
                        limitTitle = "Weekly Limit"
                    }
                    items.append(GaugeItem(
                        id: b.id ?? "claude-pro",
                        title: limitTitle,
                        modelName: "Claude",
                        percentage: b.remaining_pct,
                        resetIn: b.reset_in,
                        detail: b.detail,
                        provider: g.provider,
                        sectionTag: "CLAUDE_PRO"
                    ))
                }
            }
            sections.append(GaugeSection(
                name: "Claude",
                subtitle: "Desktop Session",
                tag: "CLAUDE_PRO",
                providerKey: "claude_pro",
                accentColor: claudeColor,
                activity: resolvedActivity(for: "claude_pro", group: claudeProGroups.first),
                items: items
            ))
        }
        
        if !chatgptGroups.isEmpty {
            var items: [GaugeItem] = []
            for g in chatgptGroups {
                for b in g.buckets {
                    let limitTitle: String
                    let lowerB = b.name.lowercased()
                    let bId = (b.id ?? "").lowercased()
                    if lowerB.contains("3") || bId.contains("3h") || bId.contains("4o") {
                        limitTitle = "3 hours Limit"
                    } else {
                        limitTitle = "Weekly Limit"
                    }
                    items.append(GaugeItem(
                        id: b.id ?? "chatgpt-sub",
                        title: limitTitle,
                        modelName: bId.contains("o1") ? "o1 Reasoning" : "GPT-4o",
                        percentage: b.remaining_pct,
                        resetIn: b.reset_in,
                        detail: b.detail,
                        provider: g.provider,
                        sectionTag: "CHATGPT"
                    ))
                }
            }
            sections.append(GaugeSection(
                name: "ChatGPT",
                subtitle: "Web Session",
                tag: "CHATGPT",
                providerKey: "chatgpt_subscription",
                accentColor: chatgptColor,
                activity: resolvedActivity(for: "chatgpt_subscription", group: chatgptGroups.first),
                items: items
            ))
        }
        
        if !cursorGroups.isEmpty {
            var items: [GaugeItem] = []
            for g in cursorGroups {
                for b in g.buckets {
                    let limitTitle: String
                    let lowerB = b.name.lowercased()
                    if lowerB.contains("fast") || lowerB.contains("claude") {
                        limitTitle = "Fast Requests"
                    } else {
                        limitTitle = "Monthly Cycle"
                    }
                    items.append(GaugeItem(
                        id: b.id ?? "",
                        title: limitTitle,
                        modelName: "Cursor Pro",
                        percentage: b.remaining_pct,
                        resetIn: b.reset_in,
                        detail: b.detail,
                        provider: g.provider,
                        sectionTag: "CURSOR"
                    ))
                }
            }
            sections.append(GaugeSection(
                name: "Cursor",
                subtitle: "Cursor IDE",
                tag: "CURSOR",
                providerKey: "cursor",
                accentColor: cursorColor,
                activity: resolvedActivity(for: "cursor", group: cursorGroups.first),
                items: items
            ))
        }
        
        if !copilotGroups.isEmpty {
            var items: [GaugeItem] = []
            for g in copilotGroups {
                for b in g.buckets {
                    let limitTitle: String
                    let lowerB = b.name.lowercased()
                    if lowerB.contains("chat") || lowerB.contains("model") {
                        limitTitle = "Copilot Chat"
                    } else {
                        limitTitle = "Completions"
                    }
                    items.append(GaugeItem(
                        id: b.id ?? "",
                        title: limitTitle,
                        modelName: "Copilot",
                        percentage: b.remaining_pct,
                        resetIn: b.reset_in,
                        detail: b.detail,
                        provider: g.provider,
                        sectionTag: "COPILOT"
                    ))
                }
            }
            sections.append(GaugeSection(
                name: "Copilot",
                subtitle: "VS Code",
                tag: "COPILOT",
                providerKey: "github_copilot",
                accentColor: copilotColor,
                activity: resolvedActivity(for: "github_copilot", group: copilotGroups.first),
                items: items
            ))
        }
        
        if !studioGroups.isEmpty {
            var items: [GaugeItem] = []
            for g in studioGroups {
                for b in g.buckets {
                    let limitTitle: String
                    let modelLabel: String
                    let lowerB = b.name.lowercased()
                    let bId = (b.id ?? "").lowercased()
                    if lowerB.contains("flash") || bId.contains("flash") {
                        limitTitle = "Flash RPM"
                        modelLabel = "Gemini Flash"
                    } else if lowerB.contains("pro") || bId.contains("pro") {
                        limitTitle = "Pro RPM"
                        modelLabel = "Gemini Pro"
                    } else {
                        limitTitle = "API Key"
                        modelLabel = "Gemini"
                    }
                    items.append(GaugeItem(
                        id: b.id ?? "",
                        title: limitTitle,
                        modelName: modelLabel,
                        percentage: b.remaining_pct,
                        resetIn: b.reset_in,
                        detail: b.detail,
                        provider: g.provider,
                        sectionTag: "STUDIO"
                    ))
                }
            }
            sections.append(GaugeSection(
                name: "Gemini",
                subtitle: "Gemini API",
                tag: "AI STUDIO",
                providerKey: "gemini",
                accentColor: geminiColor,
                activity: resolvedActivity(for: "gemini", group: studioGroups.first),
                items: items
            ))
        }
        
        if !openGroups.isEmpty {
            var items: [GaugeItem] = []
            for g in openGroups {
                for b in g.buckets {
                    items.append(GaugeItem(
                        id: b.id ?? "",
                        title: "TPM / RPM",
                        modelName: "OpenAI",
                        percentage: b.remaining_pct,
                        resetIn: b.reset_in,
                        detail: b.detail,
                        provider: g.provider,
                        sectionTag: "OPENAI"
                    ))
                }
            }
            sections.append(GaugeSection(
                name: "OpenAI API",
                subtitle: "GPT Models",
                tag: "OPENAI",
                providerKey: "openai",
                accentColor: openColor,
                activity: resolvedActivity(for: "openai", group: openGroups.first),
                items: items
            ))
        }
        
        if !antGroups.isEmpty {
            var items: [GaugeItem] = []
            for g in antGroups {
                for b in g.buckets {
                    items.append(GaugeItem(
                        id: b.id ?? "",
                        title: "Rate Limit",
                        modelName: "Claude API",
                        percentage: b.remaining_pct,
                        resetIn: b.reset_in,
                        detail: b.detail,
                        provider: g.provider,
                        sectionTag: "CLAUDE"
                    ))
                }
            }
            sections.append(GaugeSection(
                name: "Anthropic Claude",
                subtitle: "Claude API",
                tag: "CLAUDE",
                providerKey: "anthropic",
                accentColor: antColor,
                activity: resolvedActivity(for: "anthropic", group: antGroups.first),
                items: items
            ))
        }
        
        if !otherGroups.isEmpty {
            var items: [GaugeItem] = []
            for g in otherGroups {
                for b in g.buckets {
                    items.append(GaugeItem(
                        id: b.id ?? "",
                        title: b.name,
                        modelName: g.name,
                        percentage: b.remaining_pct,
                        resetIn: b.reset_in,
                        detail: b.detail,
                        provider: g.provider,
                        sectionTag: "OTHER"
                    ))
                }
            }
            sections.append(GaugeSection(
                name: "Other Providers",
                subtitle: nil,
                tag: "OTHER",
                providerKey: "other",
                accentColor: NSColor(white: 0.7, alpha: 1.0),
                activity: otherGroups.first?.activity,
                items: items
            ))
        }
        
        return sections
    }
    
    var gaugeItems: [GaugeItem] {
        return gaugeSections.flatMap { $0.items }
    }
}

// MARK: - Quota Manager
class QuotaManager {
    static let appSupportDir: String = {
        let path = NSString(string: "~/Library/Application Support/UniversalAIQuota").expandingTildeInPath
        try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        return path
    }()
    
    static var cachePath: String {
        return (appSupportDir as NSString).appendingPathComponent("quota_cache.json")
    }
    
    static var configDir: String {
        let path = NSString(string: "~/.config/UniversalAIQuota").expandingTildeInPath
        try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        return path
    }
    
    static var configPath: String {
        return (configDir as NSString).appendingPathComponent("config.json")
    }
    
    static func hasAntigravity() -> Bool {
        let appPath = "/Applications/Antigravity.app"
        let geminiAnti = NSString(string: "~/.gemini/antigravity").expandingTildeInPath
        if FileManager.default.fileExists(atPath: appPath) || FileManager.default.fileExists(atPath: geminiAnti) {
            return true
        }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        task.arguments = ["-i", "Antigravity"]
        task.standardOutput = Pipe()
        task.standardError = Pipe()
        do {
            try task.run()
            task.waitUntilExit()
            return task.terminationStatus == 0
        } catch {
            return false
        }
    }
    
    static func hasClaudePro() -> Bool {
        if hasClaudeProKeychainSession() { return true }
        let claudeDir = NSString(string: "~/.claude").expandingTildeInPath
        let claudeApp = "/Applications/Claude.app"
        return FileManager.default.fileExists(atPath: claudeDir) || FileManager.default.fileExists(atPath: claudeApp)
    }
    
    static func hasChatGPT() -> Bool {
        if hasChatGPTKeychainSession() { return true }
        let chatgptApp = "/Applications/ChatGPT.app"
        return FileManager.default.fileExists(atPath: chatgptApp)
    }
    
    static func hasGemini() -> Bool {
        let cfg = loadConfig()
        if let key = cfg.providers?["gemini"]?.api_key, !key.isEmpty { return true }
        if let envKey = ProcessInfo.processInfo.environment["GEMINI_API_KEY"], !envKey.isEmpty { return true }
        return false
    }
    
    static func hasCursor() -> Bool {
        let appPath = "/Applications/Cursor.app"
        let cursorDir = NSString(string: "~/Library/Application Support/Cursor").expandingTildeInPath
        if FileManager.default.fileExists(atPath: appPath) || FileManager.default.fileExists(atPath: cursorDir) {
            return true
        }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        task.arguments = ["-i", "Cursor"]
        task.standardOutput = Pipe()
        task.standardError = Pipe()
        do {
            try task.run()
            task.waitUntilExit()
            return task.terminationStatus == 0
        } catch {
            return false
        }
    }
    
    static func hasCopilot() -> Bool {
        let vsApp = "/Applications/Visual Studio Code.app"
        let copilotStorage = NSString(string: "~/Library/Application Support/Code/User/globalStorage/github.copilot-chat").expandingTildeInPath
        return FileManager.default.fileExists(atPath: vsApp) || FileManager.default.fileExists(atPath: copilotStorage)
    }
    
    static func hasClaudeProKeychainSession() -> Bool {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        task.arguments = ["find-generic-password", "-a", NSUserName(), "-w", "-s", "Claude Code-credentials"]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = Pipe()
        do {
            try task.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            guard task.terminationStatus == 0 else { return false }
            // The item can exist with an empty token after Claude Code signs out: that is NOT an active session
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let oauth = json["claudeAiOauth"] as? [String: Any],
               let token = oauth["accessToken"] as? String {
                return !token.isEmpty
            }
            return false
        } catch {
            return false
        }
    }

    static func hasActiveClaudeProSession(latestQuota: QuotaData? = nil) -> Bool {
        if let groups = latestQuota?.groups {
            for g in groups where QuotaData.providerKey(groupName: g.name, provider: g.provider) == "claude_pro" {
                if g.buckets.contains(where: { $0.reset_in != "Outdated" }) {
                    return true
                }
            }
        }
        let tokenCachePath = (configDir as NSString).appendingPathComponent("claude_pro_token_cache.json")
        if let data = try? Data(contentsOf: URL(fileURLWithPath: tokenCachePath)),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let token = json["token"] as? String, !token.isEmpty {
            if let exp = json["expiresAt"] as? Double {
                if exp > (Date().timeIntervalSince1970 * 1000.0 + 60_000.0) {
                    return true
                }
            } else {
                return true
            }
        }
        let credsPath = NSString(string: "~/.claude/.credentials.json").expandingTildeInPath
        if let data = try? Data(contentsOf: URL(fileURLWithPath: credsPath)),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let oauth = json["claudeAiOauth"] as? [String: Any],
           let token = oauth["accessToken"] as? String, !token.isEmpty {
            return true
        }
        return hasClaudeProKeychainSession()
    }
    
    static func hasChatGPTKeychainSession() -> Bool {
        let codexAuth = NSString(string: "~/.codex/auth.json").expandingTildeInPath
        if FileManager.default.fileExists(atPath: codexAuth) { return true }
        
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        task.arguments = ["find-generic-password", "-a", NSUserName(), "-w", "-s", "ChatGPT-credentials"]
        task.standardOutput = Pipe()
        task.standardError = Pipe()
        do {
            try task.run()
            task.waitUntilExit()
            return task.terminationStatus == 0
        } catch {
            return false
        }
    }
    
    static func loadConfig() -> AppConfig {
        var cfg: AppConfig
        if let data = try? Data(contentsOf: URL(fileURLWithPath: configPath)),
           let decoded = try? JSONDecoder().decode(AppConfig.self, from: data) {
            cfg = decoded
        } else {
            cfg = AppConfig(
                providers: [
                    "antigravity": ProviderConfig(enabled: true, api_key: nil, token: nil),
                    "claude_pro": ProviderConfig(enabled: true, api_key: nil, token: nil),
                    "chatgpt_subscription": ProviderConfig(enabled: true, api_key: nil, token: nil),
                    "gemini": ProviderConfig(enabled: false, api_key: "", token: nil),
                    "openai": ProviderConfig(enabled: false, api_key: "", token: nil),
                    "anthropic": ProviderConfig(enabled: false, api_key: "", token: nil)
                ],
                refresh_interval_seconds: 30,
                hidden_hud_gauges: []
            )
        }
        if cfg.providers?["claude_pro"] == nil {
            if cfg.providers == nil { cfg.providers = [:] }
            cfg.providers?["claude_pro"] = ProviderConfig(enabled: true, api_key: nil, token: nil)
        }
        if cfg.providers?["chatgpt_subscription"] == nil {
            if cfg.providers == nil { cfg.providers = [:] }
            cfg.providers?["chatgpt_subscription"] = ProviderConfig(enabled: true, api_key: nil, token: nil)
        }
        if cfg.providers?["cursor"] == nil {
            if cfg.providers == nil { cfg.providers = [:] }
            cfg.providers?["cursor"] = ProviderConfig(enabled: true, api_key: nil, token: nil)
        }
        if cfg.providers?["github_copilot"] == nil {
            if cfg.providers == nil { cfg.providers = [:] }
            cfg.providers?["github_copilot"] = ProviderConfig(enabled: true, api_key: nil, token: nil)
        }
        if cfg.hidden_hud_gauges == nil {
            cfg.hidden_hud_gauges = []
        }
        return cfg
    }
    
    static func saveConfig(_ cfg: AppConfig) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        if let data = try? encoder.encode(cfg) {
            try? data.write(to: URL(fileURLWithPath: configPath))
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: configPath)
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: configDir)
        }
    }
    
    static var engineScript: String {
        let bundlePath = Bundle.main.bundlePath
        let candidate1 = (bundlePath as NSString).appendingPathComponent("Contents/Resources/core/engine.js")
        if FileManager.default.fileExists(atPath: candidate1) { return candidate1 }
        
        let candidate2 = NSString(string: "~/.gemini/antigravity/scratch/universal-ai-quota-monitor/core/engine.js").expandingTildeInPath
        if FileManager.default.fileExists(atPath: candidate2) { return candidate2 }
        
        return NSString(string: "~/universal-ai-quota-monitor/core/engine.js").expandingTildeInPath
    }
    
    /// True when a Node.js runtime can be found (the engine needs it on macOS)
    static func nodeAvailable() -> Bool {
        let bin = findNodeBinary()
        if bin.hasPrefix("/") { return FileManager.default.isExecutableFile(atPath: bin) }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        task.arguments = ["node", "-v"]
        task.standardOutput = Pipe()
        task.standardError = Pipe()
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:" + (env["PATH"] ?? "")
        task.environment = env
        do {
            try task.run()
            task.waitUntilExit()
            return task.terminationStatus == 0
        } catch {
            return false
        }
    }

    static func findNodeBinary() -> String {
        let fileManager = FileManager.default
        let wellKnownPaths = [
            "/opt/homebrew/bin/node",
            "/usr/local/bin/node",
            "/usr/bin/node",
            "/bin/node"
        ]
        for path in wellKnownPaths {
            if fileManager.isExecutableFile(atPath: path) {
                return path
            }
        }
        
        let nvmBase = NSString(string: "~/.nvm/versions/node").expandingTildeInPath
        if let versions = try? fileManager.contentsOfDirectory(atPath: nvmBase) {
            for v in versions.sorted().reversed() {
                let candidate = (nvmBase as NSString).appendingPathComponent("\(v)/bin/node")
                if fileManager.isExecutableFile(atPath: candidate) {
                    return candidate
                }
            }
        }
        return "node"
    }
    
    /// Version of the app that is running now (Info.plist), not the one that wrote the cache.
    static var runningVersion: String {
        return (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? ""
    }

    /// "1.2.10" > "1.2.9"; missing parts count as 0.
    static func isVersionNewer(_ latest: String, than current: String) -> Bool {
        func parts(_ v: String) -> [Int] {
            return v.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
                .split(separator: ".").map { Int($0.prefix(while: { $0.isNumber })) ?? 0 }
        }
        let a = parts(latest), b = parts(current)
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    /// Whether an update is available depends on the version running NOW. A cache written by an older version
    /// (e.g. right after "Update now") may still say "update available" for the version we just installed.
    static func reconcileUpdate(_ quota: QuotaData) -> QuotaData {
        guard let u = quota.update, u.update_available == true else { return quota }
        let running = runningVersion
        if running.isEmpty { return quota }
        if let latest = u.latest_version, !latest.isEmpty, isVersionNewer(latest, than: running) { return quota }
        var fixed = quota
        fixed.update = UpdateInfo(current_version: running, latest_version: u.latest_version, update_available: false,
                                  download_url: u.download_url, release_notes: u.release_notes)
        return fixed
    }

    static func loadQuota(force: Bool = false, maxRetries: Int = 3) -> QuotaData? {
        if !force {
            // A cache written by another app version is not "fresh": after an update the engine must run again
            // (it detects the upgrade and clears the old "new release" notice).
            let cacheIsFromThisVersion: (QuotaData) -> Bool = { c in
                guard let cv = c.update?.current_version, !cv.isEmpty, !runningVersion.isEmpty else { return true }
                return cv == runningVersion
            }
            if let cached = readCache(), cacheIsFromThisVersion(cached), let ts = cached.timestamp, (Date().timeIntervalSince1970 - ts) < 30 {
                var c = cached
                c.from_cache = true
                c.cache_age_seconds = Int(Date().timeIntervalSince1970 - ts)
                return c
            }
        }
        
        for attempt in 1...maxRetries {
            if let live = fetchLive() {
                return live
            }
            if attempt < maxRetries {
                Thread.sleep(forTimeInterval: 0.5)
            }
        }
        
        if let cached = readCache() {
            return cached
        }
        return nil
    }
    
    static func readCache() -> QuotaData? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: cachePath)) else { return nil }
        guard let decoded = try? JSONDecoder().decode(QuotaData.self, from: data) else { return nil }
        return reconcileUpdate(decoded)
    }
    
    private static var startupSent = false

    private static func configureNodeProcess(_ task: Process, args: [String]) {
        let nodeBin = findNodeBinary()
        if nodeBin.hasPrefix("/") {
            task.executableURL = URL(fileURLWithPath: nodeBin)
            task.arguments = [engineScript] + args
        } else {
            task.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            task.arguments = ["node", engineScript] + args
        }
        var env = ProcessInfo.processInfo.environment
        var searchPaths: [String] = [
            "/opt/homebrew/bin",
            "/opt/homebrew/sbin",
            "/usr/local/bin",
            "/usr/bin",
            "/bin",
            "/usr/sbin",
            "/sbin"
        ]
        let nvmBase = NSString(string: "~/.nvm/versions/node").expandingTildeInPath
        if let versions = try? FileManager.default.contentsOfDirectory(atPath: nvmBase) {
            for v in versions.sorted().reversed() {
                searchPaths.append((nvmBase as NSString).appendingPathComponent("\(v)/bin"))
            }
        }
        if let currentPath = env["PATH"] {
            searchPaths.append(currentPath)
        }
        env["PATH"] = searchPaths.joined(separator: ":")
        env["HOME"] = NSHomeDirectory()
        env["USER"] = NSUserName()
        task.environment = env
    }

    static func fetchActivityOnly() -> ActivitySummary? {
        let task = Process()
        configureNodeProcess(task, args: ["--activity-only"])
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = Pipe()
        do {
            try task.run()
            task.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            if task.terminationStatus == 0 {
                return try? JSONDecoder().decode(ActivitySummary.self, from: data)
            }
        } catch {}
        return nil
    }

    static func fetchLive() -> QuotaData? {
        let task = Process()
        // `--startup` tells the engine the app was just opened: it then contacts the AI Gauge API once
        // (version/announcements). Later refreshes only read the local cache (the engine re-checks after 24h).
        let startupArgs = startupSent ? [] : ["--startup"]
        configureNodeProcess(task, args: startupArgs)
        
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = Pipe()
        
        do {
            try task.run()
            task.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            if task.terminationStatus == 0, let quota = try? JSONDecoder().decode(QuotaData.self, from: data) {
                startupSent = true
                if let ad = quota.adPromo {
                    DispatchQueue.main.async {
                        PromoDockManager.shared.presentIfNeeded(ad)
                    }
                }
                var qWithTs = reconcileUpdate(quota)
                qWithTs.timestamp = Date().timeIntervalSince1970
                if let encoded = try? JSONEncoder().encode(qWithTs) {
                    try? encoded.write(to: URL(fileURLWithPath: cachePath))
                }
                return qWithTs
            }
        } catch {
            print("Fetch error: \(error)")
        }
        return nil
    }
}

// MARK: - Tachometer Gauge View
class TachometerGaugeView: NSView {
    var item: GaugeItem
    
    init(item: GaugeItem) {
        self.item = item
        super.init(frame: NSRect(x: 0, y: 0, width: 88, height: 96))
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        
        let cx = bounds.midX
        let cy: CGFloat = 52.0
        let radius: CGFloat = 34.0
        let center = CGPoint(x: cx, y: cy)
        
        let startAngleDeg: Double = 220.0
        let endAngleDeg: Double = -40.0
        let totalSweepDeg: Double = 260.0
        
        let toRad = { (deg: Double) -> Double in deg * Double.pi / 180.0 }
        
        // 1. Fundo do dial circular
        let dialBgRect = CGRect(x: cx - radius - 5, y: cy - radius - 5, width: (radius + 5) * 2, height: (radius + 5) * 2)
        context.setFillColor(NSColor(srgbRed: 0x14/255.0, green: 0x14/255.0, blue: 0x15/255.0, alpha: 0.95).cgColor)
        context.fillEllipse(in: dialBgRect)
        
        // 2. Trilho do Tacômetro
        let trackPath = CGMutablePath()
        trackPath.addArc(
            center: center,
            radius: radius,
            startAngle: CGFloat(toRad(startAngleDeg)),
            endAngle: CGFloat(toRad(endAngleDeg)),
            clockwise: true
        )
        context.setStrokeColor(NSColor(srgbRed: 0x2A/255.0, green: 0x2A/255.0, blue: 0x2D/255.0, alpha: 1.0).cgColor)
        context.setLineWidth(5.5)
        context.setLineCap(.round)
        context.addPath(trackPath)
        context.strokePath()
        
        // 3. Ticks e Graduações
        let numTicks = 24
        for i in 0...numTicks {
            let frac = Double(i) / Double(numTicks)
            let angleDeg = startAngleDeg - frac * totalSweepDeg
            let rad = toRad(angleDeg)
            let isMajor = (i % 6 == 0)
            let tickLen: CGFloat = isMajor ? 5.0 : 3.0
            let rInner = radius - 3.5
            let rOuter = rInner - tickLen
            
            let p1 = CGPoint(x: cx + CGFloat(cos(rad)) * rInner, y: cy + CGFloat(sin(rad)) * rInner)
            let p2 = CGPoint(x: cx + CGFloat(cos(rad)) * rOuter, y: cy + CGFloat(sin(rad)) * rOuter)
            
            let tickColor = isMajor
                ? NSColor(white: 0.55, alpha: 0.85).cgColor
                : NSColor(white: 0.32, alpha: 0.50).cgColor
            context.setStrokeColor(tickColor)
            context.setLineWidth(isMajor ? 1.2 : 0.8)
            context.strokeLineSegments(between: [p1, p2])
        }
        
        // 4. Arco Preenchido Dinâmico
        let isOutdated = (item.resetIn == "Outdated")
        let pct = isOutdated ? 0.0 : Double(min(max(item.percentage, 0), 100))
        let sweepPctDeg = (pct / 100.0) * totalSweepDeg
        let currentAngleDeg = startAngleDeg - sweepPctDeg
        
        let customColors = QuotaManager.loadConfig().section_colors
        let colorHealthy: NSColor
        if item.sectionTag == "STUDIO" || item.sectionTag == "AI STUDIO" || item.sectionTag == "GEMINI" {
            colorHealthy = PastelTheme.getColor(for: "gemini", in: customColors)
        } else if item.sectionTag == "CLAUDE_PRO" {
            colorHealthy = PastelTheme.getColor(for: "claude_pro", in: customColors)
        } else if item.sectionTag == "CHATGPT" {
            colorHealthy = PastelTheme.getColor(for: "chatgpt_subscription", in: customColors)
        } else if item.sectionTag == "CURSOR" {
            colorHealthy = PastelTheme.getColor(for: "cursor", in: customColors)
        } else if item.sectionTag == "COPILOT" {
            colorHealthy = PastelTheme.getColor(for: "github_copilot", in: customColors)
        } else if item.sectionTag == "OPENAI" {
            colorHealthy = PastelTheme.getColor(for: "openai", in: customColors)
        } else if item.sectionTag == "CLAUDE" {
            colorHealthy = PastelTheme.getColor(for: "anthropic", in: customColors)
        } else {
            colorHealthy = PastelTheme.getColor(for: "antigravity", in: customColors)
        }
        let colorYellow = NSColor(srgbRed: 0xF5/255.0, green: 0xA6/255.0, blue: 0x23/255.0, alpha: 1.0)
        let colorRed = NSColor(srgbRed: 0xFF/255.0, green: 0x4D/255.0, blue: 0x4F/255.0, alpha: 1.0)
        
        let activeColor: NSColor
        if isOutdated {
            activeColor = colorYellow
        } else if pct >= 50.0 {
            activeColor = colorHealthy
        } else if pct >= 20.0 {
            activeColor = colorYellow
        } else {
            activeColor = colorRed
        }
        
        if sweepPctDeg > 1.0 {
            let activePath = CGMutablePath()
            activePath.addArc(
                center: center,
                radius: radius,
                startAngle: CGFloat(toRad(startAngleDeg)),
                endAngle: CGFloat(toRad(currentAngleDeg)),
                clockwise: true
            )
            context.setStrokeColor(activeColor.cgColor)
            context.setLineWidth(5.5)
            context.setLineCap(.round)
            context.addPath(activePath)
            context.strokePath()
        }
        
        // 5. Ponteiro / Agulha Estilo Tacômetro
        let needleAngleRad = toRad(currentAngleDeg)
        let needleLen = radius - 8.0
        let tipPoint = CGPoint(
            x: cx + CGFloat(cos(needleAngleRad)) * needleLen,
            y: cy + CGFloat(sin(needleAngleRad)) * needleLen
        )
        let baseAngle1 = needleAngleRad + Double.pi / 2.0
        let baseAngle2 = needleAngleRad - Double.pi / 2.0
        let baseR: CGFloat = 2.5
        let baseP1 = CGPoint(x: cx + CGFloat(cos(baseAngle1)) * baseR, y: cy + CGFloat(sin(baseAngle1)) * baseR)
        let baseP2 = CGPoint(x: cx + CGFloat(cos(baseAngle2)) * baseR, y: cy + CGFloat(sin(baseAngle2)) * baseR)
        
        let needlePath = CGMutablePath()
        needlePath.move(to: baseP1)
        needlePath.addLine(to: tipPoint)
        needlePath.addLine(to: baseP2)
        needlePath.closeSubpath()
        
        context.setFillColor(NSColor(white: 0.95, alpha: 0.95).cgColor)
        context.addPath(needlePath)
        context.fillPath()
        
        // Hub central
        let hubRect = CGRect(x: cx - 4, y: cy - 4, width: 8, height: 8)
        context.setFillColor(NSColor(srgbRed: 0x2A/255.0, green: 0x2A/255.0, blue: 0x2E/255.0, alpha: 1.0).cgColor)
        context.fillEllipse(in: hubRect)
        context.setStrokeColor(activeColor.cgColor)
        context.setLineWidth(1.2)
        context.strokeEllipse(in: hubRect)
        
        // 6. Texto Curvado Superior
        drawCurvedText(
            text: item.title.uppercased(),
            center: center,
            radius: radius + 7.0,
            startAngleRad: toRad(170.0),
            totalSweepRad: toRad(160.0),
            context: context
        )
        
        // 7. Porcentagem no Centro Inferior (ou badge de AI Credits no centro se saldo for 0%)
        let showAiCredits = (!isOutdated && item.percentage == 0 && (item.aiCredits ?? 0) > 0)
        if showAiCredits, let credits = item.aiCredits {
            let nf = NumberFormatter()
            nf.numberStyle = .decimal
            nf.groupingSeparator = " "
            let formattedNum = nf.string(from: NSNumber(value: credits)) ?? "\(credits)"
            let badgeText = "\(formattedNum) CR" as NSString
            let badgeFontSize: CGFloat = (credits >= 100000) ? 9.5 : 11.0
            let badgeAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: badgeFontSize, weight: .bold),
                .foregroundColor: NSColor(srgbRed: 0x11/255.0, green: 0x11/255.0, blue: 0x13/255.0, alpha: 1.0)
            ]
            let textSize = badgeText.size(withAttributes: badgeAttrs)
            let padX: CGFloat = 7.0
            let padY: CGFloat = 3.0
            let pillW = textSize.width + padX * 2.0
            let pillH = textSize.height + padY * 2.0
            let pillRect = NSRect(x: cx - pillW / 2.0, y: cy - pillH / 2.0, width: pillW, height: pillH)
            let pillPath = NSBezierPath(roundedRect: pillRect, xRadius: pillH / 2.0, yRadius: pillH / 2.0)
            colorHealthy.setFill()
            pillPath.fill()
            badgeText.draw(
                at: CGPoint(x: cx - textSize.width / 2.0, y: cy - textSize.height / 2.0),
                withAttributes: badgeAttrs
            )
        } else {
            let pctStr = (isOutdated ? "--%" : "\(item.percentage)%") as NSString
            let pctAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .bold),
                .foregroundColor: isOutdated ? colorYellow : NSColor.white
            ]
            let pctSize = pctStr.size(withAttributes: pctAttrs)
            pctStr.draw(at: CGPoint(x: cx - pctSize.width / 2.0, y: cy - 23.0), withAttributes: pctAttrs)
        }
        
        // 8. Nome do Modelo e Reset Inferior
        let modelStr = item.modelName as NSString
        let modelAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 9.5, weight: .medium),
            .foregroundColor: NSColor(white: 0.70, alpha: 1.0)
        ]
        let mSize = modelStr.size(withAttributes: modelAttrs)
        modelStr.draw(at: CGPoint(x: cx - mSize.width / 2.0, y: 12.0), withAttributes: modelAttrs)
        
        if let reset = item.resetIn, !reset.isEmpty {
            let isItemOutdated = (reset == "Outdated")
            let rStr = (isItemOutdated ? "Outdated" : reset) as NSString
            let rAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 8.5, weight: .regular),
                .foregroundColor: isItemOutdated ? colorYellow : NSColor(white: 0.50, alpha: 1.0)
            ]
            let rSize = rStr.size(withAttributes: rAttrs)
            rStr.draw(at: CGPoint(x: cx - rSize.width / 2.0, y: 1.0), withAttributes: rAttrs)
        }
    }
    
    private func drawCurvedText(text: String, center: CGPoint, radius: CGFloat, startAngleRad: Double, totalSweepRad: Double, context: CGContext) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 7.0, weight: .semibold),
            .foregroundColor: NSColor(white: 0.45, alpha: 0.9)
        ]
        let chars = Array(text)
        guard !chars.isEmpty else { return }
        
        var totalWidth: CGFloat = 0
        var charWidths: [CGFloat] = []
        for ch in chars {
            let sz = String(ch).size(withAttributes: attrs)
            charWidths.append(sz.width)
            totalWidth += sz.width
        }
        
        let perimeterSpan = radius * CGFloat(totalSweepRad)
        let spacing = (perimeterSpan - totalWidth) / CGFloat(max(chars.count - 1, 1))
        
        var currentAngle = startAngleRad
        let charHeight: CGFloat = 7.0
        
        for (i, ch) in chars.enumerated() {
            let w = charWidths[i]
            let charAngle = Double(w + spacing) / Double(radius)
            let midAngle = currentAngle - (charAngle / 2.0)
            
            context.saveGState()
            let x = center.x + CGFloat(cos(midAngle)) * radius
            let y = center.y + CGFloat(sin(midAngle)) * radius
            
            context.translateBy(x: x, y: y)
            context.rotate(by: CGFloat(midAngle - Double.pi / 2.0))
            
            let chStr = String(ch) as NSString
            chStr.draw(at: CGPoint(x: -w / 2.0, y: -charHeight / 2.0), withAttributes: attrs)
            context.restoreGState()
            
            currentAngle -= charAngle
        }
    }
}

// MARK: - HUD Container View
class HudContainerView: NSView {
    weak var delegate: AppDelegate?
    private var hoverTrackingArea: NSTrackingArea?
    override var acceptsFirstResponder: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = hoverTrackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        delegate?.hudHoverChanged(true)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        delegate?.hudHoverChanged(false)
    }
    
    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command) {
            if event.charactersIgnoringModifiers == "m" {
                delegate?.switchToFullMode()
                return
            } else if event.charactersIgnoringModifiers == "o" {
                delegate?.toggleHudOrientation()
                return
            } else if event.charactersIgnoringModifiers == "r" {
                delegate?.refreshClicked()
                return
            } else if event.charactersIgnoringModifiers == "," {
                delegate?.openSettings()
                return
            }
        }
        if event.keyCode == 53 {
            delegate?.closeClicked()
            return
        }
        super.keyDown(with: event)
    }
}

class HudPeekView: NSView {
    weak var delegate: AppDelegate?
    private var peekTrackingArea: NSTrackingArea?
    var pillLayer: CALayer?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = peekTrackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        peekTrackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        delegate?.hudPeekTriggered()
    }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        delegate?.hudPeekTriggered()
    }
}

enum DisplayMode: String {
    case full
    case hud
}

enum HudOrientation: String {
    case vertical
    case horizontal
}

class FlippedContentView: NSView {
    override var isFlipped: Bool { return true }
}

class FlippedBox: NSView {
    override var isFlipped: Bool { return true }
    
    var boxType: NSBox.BoxType = .custom
    
    var fillColor: NSColor = .clear {
        didSet {
            wantsLayer = true
            layer?.backgroundColor = fillColor.cgColor
        }
    }
    
    var borderColor: NSColor = .clear {
        didSet {
            wantsLayer = true
            layer?.borderColor = borderColor.cgColor
        }
    }
    
    var borderWidth: CGFloat = 0 {
        didSet {
            wantsLayer = true
            layer?.borderWidth = borderWidth
        }
    }
    
    var cornerRadius: CGFloat = 0 {
        didSet {
            wantsLayer = true
            layer?.cornerRadius = cornerRadius
            layer?.masksToBounds = true
        }
    }
    
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }
    
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
    }
}

class VerticallyCenteredTextFieldCell: NSTextFieldCell {
    override func drawingRect(forBounds theRect: NSRect) -> NSRect {
        var r = theRect
        let textSize = cellSize(forBounds: theRect)
        let delta = (theRect.size.height - textSize.height) / 2.0
        if delta > 0 {
            r.origin.y += delta.rounded()
            r.size.height = textSize.height
        }
        r.origin.x += 12.0
        r.size.width = max(theRect.size.width - 24.0, 10.0)
        return r
    }
    
    override func titleRect(forBounds theRect: NSRect) -> NSRect {
        return drawingRect(forBounds: theRect)
    }
    
    override func edit(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, event: NSEvent?) {
        super.edit(withFrame: drawingRect(forBounds: rect), in: controlView, editor: textObj, delegate: delegate, event: event)
    }
    
    override func select(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, start selStart: Int, length selLength: Int) {
        super.select(withFrame: drawingRect(forBounds: rect), in: controlView, editor: textObj, delegate: delegate, start: selStart, length: selLength)
    }
}

func makeCenteredDarkField(frame: NSRect, placeholder: String, value: String) -> NSTextField {
    let field = NSTextField(frame: frame)
    field.cell = VerticallyCenteredTextFieldCell(textCell: value)
    field.isBordered = false
    field.focusRingType = .none
    field.wantsLayer = true
    field.backgroundColor = NSColor(srgbRed: 0x14/255.0, green: 0x14/255.0, blue: 0x16/255.0, alpha: 1.0)
    field.textColor = .white
    field.font = NSFont.systemFont(ofSize: 12.0)
    field.layer?.borderColor = NSColor(srgbRed: 0x2E/255.0, green: 0x2E/255.0, blue: 0x33/255.0, alpha: 1.0).cgColor
    field.layer?.borderWidth = 1.0
    field.layer?.cornerRadius = 6.0
    field.placeholderAttributedString = NSAttributedString(
        string: placeholder,
        attributes: [
            .foregroundColor: NSColor(white: 0.40, alpha: 1.0),
            .font: NSFont.systemFont(ofSize: 12.0)
        ]
    )
    field.stringValue = value
    return field
}

func makeCenteredDarkSecureField(frame: NSRect, placeholder: String, value: String) -> NSSecureTextField {
    let field = NSSecureTextField(frame: frame)
    field.isBordered = false
    field.focusRingType = .none
    field.wantsLayer = true
    field.backgroundColor = NSColor(srgbRed: 0x14/255.0, green: 0x14/255.0, blue: 0x16/255.0, alpha: 1.0)
    field.textColor = .white
    field.font = NSFont.systemFont(ofSize: 12.0)
    field.layer?.borderColor = NSColor(srgbRed: 0x2E/255.0, green: 0x2E/255.0, blue: 0x33/255.0, alpha: 1.0).cgColor
    field.layer?.borderWidth = 1.0
    field.layer?.cornerRadius = 6.0
    field.placeholderAttributedString = NSAttributedString(
        string: placeholder,
        attributes: [
            .foregroundColor: NSColor(white: 0.40, alpha: 1.0),
            .font: NSFont.systemFont(ofSize: 12.0)
        ]
    )
    field.stringValue = value
    return field
}

class ContrastCheckbox: NSButton {
    var checkAccentColor: NSColor = NSColor(srgbRed: 0x0A/255.0, green: 0x84/255.0, blue: 0xFF/255.0, alpha: 1.0)
    private var isHovered: Bool = false
    private var trackingArea: NSTrackingArea?
    
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    
    override var state: NSControl.StateValue {
        didSet {
            needsDisplay = true
        }
    }
    
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        commonInit()
    }
    
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }
    
    private func commonInit() {
        self.isBordered = false
        self.wantsLayer = true
        self.focusRingType = .none
    }
    
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let ta = trackingArea { removeTrackingArea(ta) }
        let ta = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp], owner: self, userInfo: nil)
        addTrackingArea(ta)
        trackingArea = ta
    }
    
    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        needsDisplay = true
    }
    
    override func mouseExited(with event: NSEvent) {
        isHovered = false
        needsDisplay = true
    }
    
    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .pointingHand)
    }
    
    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        state = (state == .on) ? .off : .on
        needsDisplay = true
        if let action = action {
            NSApp.sendAction(action, to: target, from: self)
        }
    }
    
    override func keyDown(with event: NSEvent) {
        if event.characters == " " {
            guard isEnabled else { return }
            state = (state == .on) ? .off : .on
            needsDisplay = true
            if let action = action {
                NSApp.sendAction(action, to: target, from: self)
            }
        } else {
            super.keyDown(with: event)
        }
    }
    
    override func draw(_ dirtyRect: NSRect) {
        let boxSize: CGFloat = min(16, max(14, bounds.height - 4))
        let boxY = (bounds.height - boxSize) / 2.0
        let boxX: CGFloat = 1.0
        let boxRect = NSRect(x: boxX, y: boxY, width: boxSize, height: boxSize)
        let cornerRadius: CGFloat = 3.5
        let boxPath = NSBezierPath(roundedRect: boxRect, xRadius: cornerRadius, yRadius: cornerRadius)
        
        let isChecked = (state == .on)
        
        if isChecked {
            // Marcado: fundo de destaque + borda refinada + checkmark branco puro
            checkAccentColor.setFill()
            boxPath.fill()
            
            let strokeColor = isHovered ? NSColor.white : (checkAccentColor.blended(withFraction: 0.25, of: .white) ?? checkAccentColor)
            strokeColor.setStroke()
            boxPath.lineWidth = 1.2
            boxPath.stroke()
            
            let check = NSBezierPath()
            check.move(to: NSPoint(x: boxRect.minX + boxSize * 0.22, y: boxRect.minY + boxSize * 0.50))
            check.line(to: NSPoint(x: boxRect.minX + boxSize * 0.44, y: boxRect.minY + boxSize * 0.74))
            check.line(to: NSPoint(x: boxRect.minX + boxSize * 0.78, y: boxRect.minY + boxSize * 0.26))
            check.lineWidth = 2.0
            check.lineCapStyle = .round
            check.lineJoinStyle = .round
            NSColor.white.setStroke()
            check.stroke()
        } else {
            // DESMARCADO: ALTO CONTRASTE - Fundo escuro visível + Borda de aço/platina bem destacada
            let bgFill = isHovered
                ? NSColor(srgbRed: 0x36/255.0, green: 0x3E/255.0, blue: 0x4D/255.0, alpha: 1.0)
                : NSColor(srgbRed: 0x22/255.0, green: 0x26/255.0, blue: 0x30/255.0, alpha: 1.0)
            bgFill.setFill()
            boxPath.fill()
            
            let borderColor = isHovered
                ? NSColor.white
                : NSColor(srgbRed: 0xB0/255.0, green: 0xBC/255.0, blue: 0xD0/255.0, alpha: 1.0)
            borderColor.setStroke()
            boxPath.lineWidth = 1.8
            boxPath.stroke()
        }
        
        let textX = boxRect.maxX + 8.0
        let maxTextW = max(0, bounds.width - textX)
        if attributedTitle.length > 0 {
            let attr = attributedTitle
            let plain = attr.string
            let trimmed = plain.trimmingCharacters(in: .whitespaces)
            let drawAttr: NSAttributedString
            if trimmed != plain {
                let font = attr.attribute(.font, at: 0, effectiveRange: nil) as? NSFont ?? NSFont.systemFont(ofSize: 11, weight: .medium)
                let color = attr.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor ?? NSColor.white
                drawAttr = NSAttributedString(string: trimmed, attributes: [.font: font, .foregroundColor: color])
            } else {
                drawAttr = attr
            }
            let size = drawAttr.size()
            let textY = max(0, (bounds.height - size.height) / 2.0)
            drawAttr.draw(in: NSRect(x: textX, y: textY, width: maxTextW, height: size.height))
        } else if !title.isEmpty {
            let font = self.font ?? NSFont.systemFont(ofSize: 11, weight: .medium)
            let textColor = isEnabled ? NSColor(white: 0.9, alpha: 1.0) : NSColor(white: 0.5, alpha: 1.0)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: textColor
            ]
            let size = (title as NSString).size(withAttributes: attrs)
            let textY = max(0, (bounds.height - size.height) / 2.0)
            (title as NSString).draw(in: NSRect(x: textX, y: textY, width: maxTextW, height: size.height), withAttributes: attrs)
        }
    }
}

class PastelColorPickerView: NSView {
    var selectedHex: String {
        didSet {
            updateSelection()
        }
    }
    var onColorChanged: ((String) -> Void)?
    private var buttons: [NSButton] = []
    
    init(frame: NSRect, selectedHex: String, onColorChanged: @escaping (String) -> Void) {
        self.selectedHex = selectedHex.uppercased()
        self.onColorChanged = onColorChanged
        super.init(frame: frame)
        self.wantsLayer = true
        setupSwatches()
    }
    
    required init?(coder: NSCoder) { fatalError("init(coder:) not implemented") }
    
    private func setupSwatches() {
        subviews.forEach { $0.removeFromSuperview() }
        buttons.removeAll()
        
        let swatchSize: CGFloat = 13
        let gap: CGFloat = 4
        var x: CGFloat = 0
        
        for pc in PastelTheme.palette {
            let hexNorm = pc.hex.uppercased()
            let isSelected = (hexNorm == selectedHex)
            let btn = NSButton(frame: NSRect(x: x, y: (bounds.height - swatchSize) / 2.0, width: swatchSize, height: swatchSize))
            btn.title = ""
            btn.attributedTitle = NSAttributedString(string: "")
            btn.isBordered = false
            btn.wantsLayer = true
            btn.layer?.cornerRadius = swatchSize / 2.0
            btn.layer?.backgroundColor = pc.color.cgColor
            btn.layer?.borderColor = isSelected ? NSColor.white.cgColor : NSColor(white: 0.28, alpha: 1.0).cgColor
            btn.layer?.borderWidth = isSelected ? 2.0 : 1.0
            btn.toolTip = "\(pc.name) (\(pc.hex))"
            btn.target = self
            btn.action = #selector(swatchClicked(_:))
            btn.identifier = NSUserInterfaceItemIdentifier(hexNorm)
            addSubview(btn)
            buttons.append(btn)
            x += swatchSize + gap
        }
    }
    
    private func updateSelection() {
        for btn in buttons {
            let isSel = (btn.identifier?.rawValue == selectedHex)
            btn.layer?.borderColor = isSel ? NSColor.white.cgColor : NSColor(white: 0.28, alpha: 1.0).cgColor
            btn.layer?.borderWidth = isSel ? 2.0 : 1.0
        }
    }
    
    @objc private func swatchClicked(_ sender: NSButton) {
        guard let hex = sender.identifier?.rawValue else { return }
        selectedHex = hex
        onColorChanged?(hex)
    }
}

func drawActivityGlyph(in ctx: CGContext, center: CGPoint, radius: CGFloat, status: String, accentColor: NSColor, phase: Double) {
    let amber = NSColor(srgbRed: 0xF5/255.0, green: 0xA6/255.0, blue: 0x23/255.0, alpha: 1.0)
    ctx.saveGState()
    if status == "working" {
        ctx.setStrokeColor(accentColor.withAlphaComponent(0.24).cgColor)
        ctx.setLineWidth(1.5)
        ctx.strokeEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))

        let arcPath = CGMutablePath()
        let start = CGFloat(-phase)
        arcPath.addArc(center: center, radius: radius, startAngle: start, endAngle: start + CGFloat(Double.pi * 0.85), clockwise: false)
        ctx.setStrokeColor(accentColor.cgColor)
        ctx.setLineWidth(1.7)
        ctx.setLineCap(.round)
        ctx.addPath(arcPath)
        ctx.strokePath()
    } else if status == "waiting" {
        let cycle = (phase.truncatingRemainder(dividingBy: Double.pi * 2.0)) / (Double.pi * 2.0)
        let ringR = radius * CGFloat(0.65 + cycle * 0.65)
        let ringAlpha = CGFloat(max(0.0, 0.72 * (1.0 - cycle)))
        ctx.setStrokeColor(amber.withAlphaComponent(ringAlpha).cgColor)
        ctx.setLineWidth(1.2)
        ctx.strokeEllipse(in: CGRect(x: center.x - ringR, y: center.y - ringR, width: ringR * 2, height: ringR * 2))

        let dotAlpha = CGFloat(0.68 + 0.32 * (0.5 + 0.5 * sin(phase)))
        let dotR = radius * 0.62
        ctx.setFillColor(amber.withAlphaComponent(dotAlpha).cgColor)
        ctx.fillEllipse(in: CGRect(x: center.x - dotR, y: center.y - dotR, width: dotR * 2, height: dotR * 2))
    } else {
        let idleR = radius * 0.66
        ctx.setStrokeColor(NSColor(white: 0.48, alpha: 0.75).cgColor)
        ctx.setLineWidth(1.25)
        ctx.strokeEllipse(in: CGRect(x: center.x - idleR, y: center.y - idleR, width: idleR * 2, height: idleR * 2))
    }
    ctx.restoreGState()
}

class ActivityGlyphView: NSView {
    let status: String
    let accentColor: NSColor
    private var animTimer: Timer?
    private var phase: Double = 0.0

    init(frame: NSRect, status: String, accentColor: NSColor) {
        self.status = status
        self.accentColor = accentColor
        super.init(frame: frame)
        self.wantsLayer = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        animTimer?.invalidate()
        animTimer = nil
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil {
            animTimer?.invalidate()
            animTimer = nil
        } else if (status == "working" || status == "waiting") && animTimer == nil {
            animTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
                guard let self = self else { return }
                self.phase += (self.status == "working") ? 0.28 : 0.18
                self.needsDisplay = true
            }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let r = min(bounds.width, bounds.height) * 0.36
        drawActivityGlyph(in: ctx, center: CGPoint(x: bounds.midX, y: bounds.midY), radius: r, status: status, accentColor: accentColor, phase: phase)
    }
}

class SectionFrameView: NSView {
    let title: String
    let accentColor: NSColor
    let activityStatus: String
    private var animTimer: Timer?
    private var phase: Double = 0.0
    
    init(frame: NSRect, title: String, accentColor: NSColor, activityStatus: String = "idle", tooltipText: String? = nil) {
        self.title = title
        self.accentColor = accentColor
        self.activityStatus = activityStatus
        super.init(frame: frame)
        self.wantsLayer = true
        self.toolTip = tooltipText
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        animTimer?.invalidate()
        animTimer = nil
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil {
            animTimer?.invalidate()
            animTimer = nil
        } else if (activityStatus == "working" || activityStatus == "waiting") && animTimer == nil {
            animTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
                guard let self = self else { return }
                self.phase += (self.activityStatus == "working") ? 0.28 : 0.18
                self.needsDisplay = true
            }
        }
    }
    
    override var isFlipped: Bool { return true }
    
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        
        let amber = NSColor(srgbRed: 0xF5/255.0, green: 0xA6/255.0, blue: 0x23/255.0, alpha: 1.0)
        let borderColor: NSColor
        let titleColor: NSColor
        if activityStatus == "waiting" {
            let pulse = 0.52 + 0.48 * (0.5 + 0.5 * sin(phase))
            borderColor = amber.withAlphaComponent(CGFloat(pulse))
            titleColor = amber
        } else if activityStatus == "working" {
            borderColor = accentColor
            titleColor = accentColor
        } else {
            borderColor = accentColor.withAlphaComponent(0.42)
            titleColor = accentColor.withAlphaComponent(0.75)
        }

        let fontSize: CGFloat = title.count >= 10 ? 10.0 : 10.5
        let titleFont = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: titleFont,
            .foregroundColor: titleColor
        ]
        let titleStr = title as NSString
        let titleSize = titleStr.size(withAttributes: titleAttrs)
        let glyphDiameter: CGFloat = 8.0
        let glyphGap: CGFloat = 4.0
        let headerContentW = glyphDiameter + glyphGap + titleSize.width
        
        let strokeW: CGFloat = 1.8
        let r: CGFloat = 12.0
        let inset = strokeW / 2.0
        let topY: CGFloat = 8.0
        let boxRect = CGRect(
            x: inset,
            y: topY,
            width: bounds.width - strokeW,
            height: bounds.height - topY - inset
        )
        
        let cx = bounds.midX
        let maxHalfGap = max(12.0, (bounds.width / 2.0) - r - 1.0)
        let halfGap = min(maxHalfGap, (headerContentW / 2.0) + 4.5)
        let gapStart = cx - halfGap
        let gapEnd = cx + halfGap
        
        // Rounded border with open top gap for the status glyph + title
        let path = CGMutablePath()
        path.move(to: CGPoint(x: gapEnd, y: boxRect.minY))
        path.addLine(to: CGPoint(x: boxRect.maxX - r, y: boxRect.minY))
        path.addArc(
            tangent1End: CGPoint(x: boxRect.maxX, y: boxRect.minY),
            tangent2End: CGPoint(x: boxRect.maxX, y: boxRect.minY + r),
            radius: r
        )
        path.addLine(to: CGPoint(x: boxRect.maxX, y: boxRect.maxY - r))
        path.addArc(
            tangent1End: CGPoint(x: boxRect.maxX, y: boxRect.maxY),
            tangent2End: CGPoint(x: boxRect.maxX - r, y: boxRect.maxY),
            radius: r
        )
        path.addLine(to: CGPoint(x: boxRect.minX + r, y: boxRect.maxY))
        path.addArc(
            tangent1End: CGPoint(x: boxRect.minX, y: boxRect.maxY),
            tangent2End: CGPoint(x: boxRect.minX, y: boxRect.maxY - r),
            radius: r
        )
        path.addLine(to: CGPoint(x: boxRect.minX, y: boxRect.minY + r))
        path.addArc(
            tangent1End: CGPoint(x: boxRect.minX, y: boxRect.minY),
            tangent2End: CGPoint(x: boxRect.minX + r, y: boxRect.minY),
            radius: r
        )
        path.addLine(to: CGPoint(x: gapStart, y: boxRect.minY))
        
        ctx.setStrokeColor(borderColor.cgColor)
        ctx.setLineWidth(strokeW)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.addPath(path)
        ctx.strokePath()
        
        // Draw live activity glyph + title centered on the top gap line
        let contentStartX = cx - (headerContentW / 2.0)
        let glyphCenter = CGPoint(x: contentStartX + (glyphDiameter / 2.0), y: topY)
        drawActivityGlyph(in: ctx, center: glyphCenter, radius: 3.6, status: activityStatus, accentColor: accentColor, phase: phase)

        let textX = contentStartX + glyphDiameter + glyphGap
        let textY = topY - (titleSize.height / 2.0)
        titleStr.draw(at: CGPoint(x: textX, y: textY), withAttributes: titleAttrs)
    }
}

// MARK: - App Delegate
class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSTextFieldDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }
    var fullWindow: NSWindow?
    var hudWindow: NSPanel?
    var hudPeekWindow: NSPanel?
    var settingsWindow: NSWindow?
    var statusItem: NSStatusItem?
    
    var currentMode: DisplayMode = .full
    var hudOrientation: HudOrientation = .vertical
    var isAlwaysOnTop: Bool = true
    
    var autoRefreshTimer: Timer?
    var activityProbeTimer: Timer?
    var currentPollInterval: TimeInterval = 30.0
    var lastQuotaFetchDate: Date = .distantPast
    var hudIdleSince: Date?
    var hudManualOverride: Bool = false
    var isHoveringHud: Bool = false
    var hudHoverRevealUntil: Date = .distantPast
    var hudHideWorkItem: DispatchWorkItem?
    var isHudFadingOut: Bool = false
    var isHudAnimatingIn: Bool = false
    var hudAnimToken: Int = 0
    var hudRestFrame: NSRect?
    var hudMoveEndTimer: Timer?
    var isProgrammaticHudMove: Bool = false
    var refreshBtn: NSButton?
    var isRefreshing: Bool = false
    var isFirstLaunch: Bool = true
    var latestQuota: QuotaData?
    
    // Settings fields
    var launchAtLoginCheck: NSButton?
    var hudAutoHideCheck: NSButton?
    var hudShowOnActivityCheck: NSButton?
    var geminiCheck: NSButton?
    var geminiKeyField: NSTextField?
    var geminiTestBtn: NSButton?
    var geminiStatusLabel: NSTextField?
    var antigravityCheck: NSButton?
    var claudeProCheck: NSButton?
    var claudeProTokenField: NSTextField?
    var claudeProStatusLabel: NSTextField?
    var chatgptCheck: NSButton?
    var chatgptTokenField: NSTextField?
    var chatgptStatusLabel: NSTextField?
    var cursorCheck: NSButton?
    var cursorTokenField: NSTextField?
    var copilotCheck: NSButton?
    var copilotTokenField: NSTextField?
    var openaiCheck: NSButton?
    var openaiKeyField: NSTextField?
    var openaiTestBtn: NSButton?
    var openaiStatusLabel: NSTextField?
    var anthropicCheck: NSButton?
    var anthropicKeyField: NSTextField?
    var anthropicTestBtn: NSButton?
    var anthropicStatusLabel: NSTextField?
    var settingsSaveBtn: NSButton?
    var validatedApiKeys: [String: Bool] = [:]
    var testedApiKeyValues: [String: String] = [:]
    
    var hudGaugeCheckboxes: [String: NSButton] = [:]
    var selectedSectionColors: [String: String] = [:]
    
    // Onboarding fields
    var onboardingWindow: NSWindow?
    var obAntigravityCheck: NSButton?
    var obClaudeCheck: NSButton?
    var obChatgptCheck: NSButton?
    var obCursorCheck: NSButton?
    var obCopilotCheck: NSButton?
    var obGeminiCheck: NSButton?
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        SelfUpdater.shared.onStateChange = { [weak self] in self?.renderCurrentMode() }
        setupStatusItem()
        // Telemetry heartbeat is sent by the Node engine (core/telemetry.js, throttled to 6h) so launches
        // are not counted twice and the API answer (announcements) is cached in one place.
        
        if let savedMode = UserDefaults.standard.string(forKey: "uaqm_display_mode"),
           let mode = DisplayMode(rawValue: savedMode) {
            currentMode = mode
        }
        if let savedOrient = UserDefaults.standard.string(forKey: "uaqm_hud_orientation"),
           let orient = HudOrientation(rawValue: savedOrient) {
            hudOrientation = orient
        }
        
        let cfg = QuotaManager.loadConfig()
        LaunchAtLoginManager.setEnabled(cfg.launch_at_login ?? true)
        let configExists = FileManager.default.fileExists(atPath: QuotaManager.configPath)
        let onboardingDone = UserDefaults.standard.bool(forKey: "aigauge_onboarding_completed") || (cfg.onboarding_completed == true)
        
        if !onboardingDone && !configExists {
            startFirstRun()
            return
        }
        
        let force = CommandLine.arguments.contains("--force")
        if let initialQuota = QuotaManager.loadQuota(force: force, maxRetries: 3) {
            self.latestQuota = initialQuota
            self.lastQuotaFetchDate = Date()
            self.currentPollInterval = TimeInterval(initialQuota.effectivePollSeconds)
            renderCurrentMode()
            startAutoRefreshTimer()
            // Settings never open by themselves: an empty screen already explains what to do (and has a button)
            if CommandLine.arguments.contains("--settings") {
                openSettings()
            } else if CommandLine.arguments.contains("--onboarding") {
                openOnboarding()
            }
        } else if !QuotaManager.nodeAvailable() {
            showNodeRequiredAlert()
        } else {
            openSettings()
        }
    }
    
    /// First launch: detect what the user already has, start monitoring right away, and say so in one small dialog.
    /// (No wizard and no Settings window: those stay available from the menu and with Cmd+,)
    func startFirstRun() {
        var cfg = QuotaManager.loadConfig()
        if cfg.providers == nil { cfg.providers = [:] }

        let anti = QuotaManager.hasAntigravity()
        let claude = QuotaManager.hasClaudePro()
        let chatgpt = QuotaManager.hasChatGPT()
        let cursor = QuotaManager.hasCursor()
        let copilot = QuotaManager.hasCopilot()
        let gemini = QuotaManager.hasGemini()

        cfg.providers?["antigravity"] = ProviderConfig(enabled: anti, api_key: nil, token: nil)
        cfg.providers?["claude_pro"] = ProviderConfig(enabled: claude, api_key: nil, token: nil)
        cfg.providers?["chatgpt_subscription"] = ProviderConfig(enabled: chatgpt, api_key: nil, token: nil)
        cfg.providers?["cursor"] = ProviderConfig(enabled: cursor, api_key: nil, token: nil)
        cfg.providers?["github_copilot"] = ProviderConfig(enabled: copilot, api_key: nil, token: nil)
        if cfg.providers?["gemini"] == nil {
            cfg.providers?["gemini"] = ProviderConfig(enabled: gemini, api_key: "", token: nil)
        } else {
            cfg.providers?["gemini"]?.enabled = gemini
        }
        cfg.onboarding_completed = true
        QuotaManager.saveConfig(cfg)
        UserDefaults.standard.set(true, forKey: "aigauge_onboarding_completed")

        var found: [String] = []
        if anti { found.append("Antigravity") }
        if claude { found.append("Claude") }
        if chatgpt { found.append("ChatGPT") }
        if cursor { found.append("Cursor") }
        if copilot { found.append("GitHub Copilot") }
        if gemini { found.append("Gemini") }

        switchToHudMode()
        performRefresh(animated: true)
        startAutoRefreshTimer()

        if !QuotaManager.nodeAvailable() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.showNodeRequiredAlert() }
        } else if !found.isEmpty {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in self?.showWelcome(found) }
        }
    }

    func showWelcome(_ names: [String]) {
        let list = names.count > 1
            ? names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
            : names.joined()
        let a = NSAlert()
        a.messageText = "Welcome to AI Gauge"
        a.informativeText = "We found \(list) on this Mac and started monitoring right away.\n\nThe bar on the edge of your screen shows your quotas. Click ⤢ for the full window, or press ⌘, at any time to choose what to monitor."
        a.addButton(withTitle: "Start")
        a.addButton(withTitle: "Choose what to monitor…")
        if a.runModal() == .alertSecondButtonReturn { openSettings() }
    }

    func showNodeRequiredAlert() {
        let a = NSAlert()
        a.alertStyle = .warning
        a.messageText = "Node.js is required"
        a.informativeText = "AI Gauge needs Node.js 18 or later to read your quotas. Download the LTS installer from nodejs.org, install it, then open AI Gauge again."
        a.addButton(withTitle: "Open nodejs.org")
        a.addButton(withTitle: "Later")
        if a.runModal() == .alertFirstButtonReturn, let url = URL(string: "https://nodejs.org") {
            NSWorkspace.shared.open(url)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if currentMode == .full {
            switchToFullMode()
            fullWindow?.makeKeyAndOrderFront(nil)
        } else {
            switchToHudMode()
            hudWindow?.makeKeyAndOrderFront(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
        return true
    }
    
    func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem?.button {
            if let img = NSImage(systemSymbolName: "gauge.with.needle", accessibilityDescription: "AI Gauge") {
                let cfg = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
                button.image = img.withSymbolConfiguration(cfg)
            } else {
                button.title = "⚡"
            }
            button.action = #selector(statusItemClicked)
            button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
    }
    
    func getMachineId() -> String {
        let devFile = NSString(string: "~/.config/UniversalAIQuota/device_id").expandingTildeInPath
        if let existing = try? String(contentsOfFile: devFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines), !existing.isEmpty {
            return existing
        }
        let fallback = UUID().uuidString.lowercased()
        try? fallback.write(toFile: devFile, atomically: true, encoding: .utf8)
        return fallback
    }
    

    
    @objc func statusItemClicked() {
        guard let event = NSApp.currentEvent else {
            toggleWindowVisibility()
            return
        }
        if event.type == .rightMouseUp {
            let menu = NSMenu()
            let titleItem = NSMenuItem(title: "⚡ AI Gauge", action: nil, keyEquivalent: "")
            titleItem.attributedTitle = NSAttributedString(
                string: "⚡ AI Gauge",
                attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .bold)]
            )
            menu.addItem(titleItem)
            menu.addItem(NSMenuItem.separator())
            menu.addItem(NSMenuItem(title: "Open Main Window", action: #selector(switchToFullMode), keyEquivalent: ""))
            menu.addItem(NSMenuItem(title: "HUD Bar Mode", action: #selector(switchToHudMode), keyEquivalent: ""))
            menu.addItem(NSMenuItem(title: "Settings... (⚙️)", action: #selector(openSettings), keyEquivalent: ","))
            menu.addItem(NSMenuItem(title: "Setup Assistant...", action: #selector(openOnboarding), keyEquivalent: ""))
            menu.addItem(NSMenuItem.separator())
            menu.addItem(NSMenuItem(title: "Refresh Data Now", action: #selector(refreshClicked), keyEquivalent: "r"))
            menu.addItem(NSMenuItem.separator())
            menu.addItem(NSMenuItem(title: "Quit AI Gauge", action: #selector(closeClicked), keyEquivalent: "q"))
            for item in menu.items { item.target = self }
            statusItem?.menu = menu
            statusItem?.button?.performClick(nil)
            statusItem?.menu = nil
        } else {
            toggleWindowVisibility()
        }
    }
    
    func toggleWindowVisibility() {
        if currentMode == .full {
            if let win = fullWindow, win.isVisible {
                win.orderOut(nil)
            } else {
                renderCurrentMode()
                NSApp.activate(ignoringOtherApps: true)
                fullWindow?.makeKeyAndOrderFront(nil)
                fullWindow?.orderFrontRegardless()
                if Date().timeIntervalSince(lastQuotaFetchDate) > 15 {
                    performRefresh(animated: false)
                }
            }
        } else {
            if let win = hudWindow, win.isVisible {
                hudManualOverride = false
                win.orderOut(nil)
            } else {
                hudManualOverride = true
                hudIdleSince = nil
                renderCurrentMode()
                hudWindow?.orderFront(nil)
                if Date().timeIntervalSince(lastQuotaFetchDate) > 15 {
                    performRefresh(animated: false)
                }
            }
        }
    }
    
    func updateStatusItemTitle() {
        guard let quota = latestQuota, let button = statusItem?.button else { return }
        var minPct = 100
        var hasValidBucket = false
        for g in quota.groups {
            for b in g.buckets {
                if b.reset_in != "Outdated" {
                    if b.remaining_pct < minPct { minPct = b.remaining_pct }
                    hasValidBucket = true
                }
            }
        }
        let baseTitle = (hasValidBucket && minPct < 100) ? " \(minPct)%" : ""
        let overall = quota.activity?.overall_status ?? "idle"
        let attr = NSMutableAttributedString()
        if !baseTitle.isEmpty {
            attr.append(NSAttributedString(
                string: baseTitle,
                attributes: [.font: NSFont.menuBarFont(ofSize: 0)]
            ))
        }
        if overall == "waiting" {
            let amber = NSColor(srgbRed: 0xF5/255.0, green: 0xA6/255.0, blue: 0x23/255.0, alpha: 1.0)
            attr.append(NSAttributedString(
                string: " ●",
                attributes: [.foregroundColor: amber, .font: NSFont.systemFont(ofSize: 9.5, weight: .bold)]
            ))
        } else if overall == "working" {
            let healthy = NSColor(srgbRed: 0x00/255.0, green: 0xE6/255.0, blue: 0x99/255.0, alpha: 1.0)
            attr.append(NSAttributedString(
                string: " ●",
                attributes: [.foregroundColor: healthy, .font: NSFont.systemFont(ofSize: 9.5, weight: .bold)]
            ))
        }
        button.attributedTitle = attr

        let pollSecs = quota.effectivePollSeconds
        let pollText = pollSecs >= 300 ? "5 min (idle)" : "\(pollSecs)s (active)"
        if overall == "waiting" {
            let c = quota.activity?.waiting_count ?? 1
            button.toolTip = "AI Gauge · \(c) waiting for your input · Polling: \(pollText)"
        } else if overall == "working" {
            let c = quota.activity?.working_count ?? 1
            button.toolTip = "AI Gauge · \(c) agent working · Polling: \(pollText)"
        } else {
            button.toolTip = "AI Gauge · All agents idle · Polling: \(pollText)"
        }
    }

    private func scheduleAdaptiveRefreshTimer() {
        autoRefreshTimer?.invalidate()
        autoRefreshTimer = Timer.scheduledTimer(withTimeInterval: currentPollInterval, repeats: true) { [weak self] _ in
            self?.performRefresh(animated: false)
        }
    }

    func startAutoRefreshTimer() {
        scheduleAdaptiveRefreshTimer()
        activityProbeTimer?.invalidate()
        activityProbeTimer = Timer.scheduledTimer(withTimeInterval: 8.0, repeats: true) { [weak self] _ in
            self?.probeAgentActivity()
        }
    }

    private func isActiveWindowVisible() -> Bool {
        if currentMode == .full {
            return fullWindow?.isVisible == true
        }
        return hudWindow?.isVisible == true
    }

    private func shouldShowHudForAutoHide() -> Bool {
        let cfg = QuotaManager.loadConfig()
        guard cfg.hud_auto_hide == true else {
            hudIdleSince = nil
            return true
        }
        let showOnAct = (cfg.hud_show_on_activity ?? true)
        let overall = latestQuota?.activity?.overall_status ?? "idle"
        let isActive = (overall == "working" || overall == "waiting")
        if showOnAct && isActive {
            hudIdleSince = nil
            hudManualOverride = false
            return true
        }
        if isHoveringHud || Date() < hudHoverRevealUntil {
            return true
        }
        if hudManualOverride {
            return true
        }
        if hudIdleSince == nil {
            hudIdleSince = Date()
        }
        return Date().timeIntervalSince(hudIdleSince!) < 4.0
    }

    private func scheduleHudAutoHideCheck(delay: TimeInterval) {
        hudHideWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.applyHudAutoHidePolicy()
        }
        hudHideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    func hudHoverChanged(_ hovering: Bool) {
        isHoveringHud = hovering
        if hovering {
            hudHideWorkItem?.cancel()
            hudHoverRevealUntil = .distantPast
        } else {
            let cfg = QuotaManager.loadConfig()
            if currentMode == .hud && cfg.hud_auto_hide == true {
                hudManualOverride = false
                hudHoverRevealUntil = .distantPast
                if hudIdleSince == nil {
                    hudIdleSince = Date().addingTimeInterval(-3.0)
                }
                scheduleHudAutoHideCheck(delay: 1.5)
            }
        }
    }

    func hudPeekTriggered() {
        guard currentMode == .hud else { return }
        hudHoverRevealUntil = Date().addingTimeInterval(2.5)
        isHoveringHud = false
        hideHudPeekHandle()
        if hudWindow == nil, let quota = latestQuota {
            setupHudUI(with: quota)
        }
        showHudAnimated()
        scheduleHudAutoHideCheck(delay: 2.6)
    }

    private func screenForHudFrame(_ frame: NSRect) -> NSScreen? {
        let center = NSPoint(x: frame.midX, y: frame.midY)
        if let match = NSScreen.screens.first(where: { $0.frame.contains(center) }) {
            return match
        }
        var best: NSScreen? = nil
        var bestArea: CGFloat = 0
        for s in NSScreen.screens {
            let inter = s.frame.intersection(frame)
            if !inter.isNull {
                let area = inter.width * inter.height
                if area > bestArea {
                    bestArea = area
                    best = s
                }
            }
        }
        return best ?? hudWindow?.screen ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func clampedOnscreenHudFrame(for frame: NSRect) -> NSRect {
        guard let screen = screenForHudFrame(frame) else { return frame }
        let vf = screen.visibleFrame
        var f = frame
        if f.minX >= vf.maxX {
            f.origin.x = vf.maxX - f.width - 12
        } else if f.maxX <= vf.minX {
            f.origin.x = vf.minX + 12
        }
        if f.minY >= vf.maxY {
            f.origin.y = vf.maxY - f.height - 12
        } else if f.maxY <= vf.minY {
            f.origin.y = vf.minY + 12
        }
        f.origin.x = max(vf.minX, min(f.origin.x, max(vf.minX, vf.maxX - f.width)))
        f.origin.y = max(vf.minY, min(f.origin.y, max(vf.minY, vf.maxY - f.height)))
        return f
    }

    private func offscreenHudFrame(for restFrame: NSRect) -> NSRect {
        let screen = screenForHudFrame(restFrame)
        let sf = screen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let vf = screen?.visibleFrame ?? sf
        var off = restFrame
        if hudOrientation == .vertical {
            let onRight = restFrame.midX >= vf.midX
            off.origin.x = onRight ? sf.maxX + 8 : (sf.minX - restFrame.width - 8)
        } else {
            let onTop = restFrame.midY >= vf.midY
            off.origin.y = onTop ? (vf.maxY + 8) : (sf.minY - restFrame.height - 8)
        }
        return off
    }

    private func showHudAnimated() {
        guard let panel = hudWindow else { return }
        let wasFadingOut = isHudFadingOut
        let wasAnimatingIn = isHudAnimatingIn
        let rawRest = hudRestFrame ?? panel.frame
        let rest = clampedOnscreenHudFrame(for: rawRest)
        hudRestFrame = rest

        if wasAnimatingIn && panel.isVisible && !wasFadingOut {
            return
        }

        hudAnimToken += 1
        let token = hudAnimToken
        isHudFadingOut = false

        if !panel.isVisible || wasFadingOut || panel.alphaValue < 0.99 || !panel.frame.equalTo(rest) {
            isHudAnimatingIn = true
            isProgrammaticHudMove = true
            if !panel.isVisible {
                panel.setFrame(offscreenHudFrame(for: rest), display: false, animate: false)
                panel.alphaValue = 0.0
            }
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.28
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(rest, display: true)
                panel.animator().alphaValue = 1.0
            }, completionHandler: { [weak self] in
                guard let self = self, self.hudAnimToken == token else { return }
                self.isHudAnimatingIn = false
                self.hudRestFrame = nil
                self.isProgrammaticHudMove = true
                panel.setFrame(rest, display: true, animate: false)
                panel.alphaValue = 1.0
                self.isProgrammaticHudMove = false
            })
        } else {
            isHudAnimatingIn = false
            isProgrammaticHudMove = false
            hudRestFrame = nil
            panel.orderFrontRegardless()
        }
    }

    private func hideHudAnimated(showPeekAfter: Bool) {
        guard let panel = hudWindow, panel.isVisible else {
            if showPeekAfter { showHudPeekHandle() }
            return
        }
        if isHudFadingOut { return }
        hudAnimToken += 1
        let token = hudAnimToken
        let rawRest = (isHudAnimatingIn ? hudRestFrame : nil) ?? panel.frame
        let rest = clampedOnscreenHudFrame(for: rawRest)
        hudRestFrame = rest
        isHudAnimatingIn = false
        isHudFadingOut = true
        isProgrammaticHudMove = true
        let offFrame = offscreenHudFrame(for: rest)
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.24
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().setFrame(offFrame, display: true)
            panel.animator().alphaValue = 0.0
        }, completionHandler: { [weak self] in
            guard let self = self, self.hudAnimToken == token else { return }
            self.isHudFadingOut = false
            panel.orderOut(nil)
            panel.setFrame(rest, display: false, animate: false)
            panel.alphaValue = 1.0
            self.isProgrammaticHudMove = false
            if showPeekAfter && self.currentMode == .hud {
                self.showHudPeekHandle()
            }
        })
    }

    private func hideHudPeekHandle() {
        guard let peek = hudPeekWindow, peek.isVisible else { return }
        peek.orderOut(nil)
        peek.alphaValue = 1.0
    }

    private func showHudPeekHandle() {
        guard currentMode == .hud else {
            hideHudPeekHandle()
            return
        }
        let rawHudFrame = hudRestFrame ?? hudWindow?.frame ?? NSRect(x: 0, y: 0, width: 114, height: 240)
        let screen = screenForHudFrame(rawHudFrame)
        guard let screen = screen else { return }
        let sf = screen.frame
        let vf = screen.visibleFrame
        let hudFrame = (hudRestFrame != nil || hudWindow != nil)
            ? clampedOnscreenHudFrame(for: rawHudFrame)
            : NSRect(x: vf.maxX - 134, y: vf.midY - 120, width: 114, height: 240)

        let peekW: CGFloat
        let peekH: CGFloat
        let peekX: CGFloat
        let peekY: CGFloat
        let pillFrame: NSRect

        if hudOrientation == .vertical {
            peekW = 10
            peekH = 76
            let onRight = hudFrame.midX >= vf.midX
            peekX = onRight ? (sf.maxX - peekW) : sf.minX
            let targetY = min(max(hudFrame.midY - peekH / 2.0, vf.minY + 12), vf.maxY - peekH - 12)
            peekY = targetY
            let pillX: CGFloat = onRight ? 4 : 2
            pillFrame = NSRect(x: pillX, y: 12, width: 4, height: 52)
        } else {
            peekW = 76
            peekH = 10
            let onTop = hudFrame.midY >= vf.midY
            peekY = onTop ? (vf.maxY - peekH) : sf.minY
            let targetX = min(max(hudFrame.midX - peekW / 2.0, vf.minX + 12), vf.maxX - peekW - 12)
            peekX = targetX
            let pillY: CGFloat = onTop ? 4 : 2
            pillFrame = NSRect(x: 12, y: pillY, width: 52, height: 4)
        }

        if hudPeekWindow == nil {
            let p = NSPanel(
                contentRect: NSRect(x: peekX, y: peekY, width: peekW, height: peekH),
                styleMask: [.nonactivatingPanel, .borderless],
                backing: .buffered,
                defer: false
            )
            p.isFloatingPanel = true
            p.level = .floating
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.backgroundColor = .clear
            p.isOpaque = false
            p.hasShadow = false
            hudPeekWindow = p
        }

        guard let peekPanel = hudPeekWindow else { return }
        peekPanel.setFrame(NSRect(x: peekX, y: peekY, width: peekW, height: peekH), display: true, animate: false)

        let peekView = HudPeekView(frame: NSRect(x: 0, y: 0, width: peekW, height: peekH))
        peekView.delegate = self
        peekView.wantsLayer = true

        let pill = CALayer()
        pill.frame = pillFrame
        pill.backgroundColor = NSColor(white: 0.78, alpha: 0.48).cgColor
        pill.borderColor = NSColor(white: 1.0, alpha: 0.28).cgColor
        pill.borderWidth = 0.5
        pill.cornerRadius = 2.0
        peekView.layer?.addSublayer(pill)
        peekView.pillLayer = pill

        peekPanel.contentView = peekView
        if !peekPanel.isVisible {
            peekPanel.alphaValue = 0.0
            peekPanel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.20
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                peekPanel.animator().alphaValue = 1.0
            })
        } else {
            peekPanel.orderFrontRegardless()
        }
    }

    private func applyHudAutoHidePolicy() {
        guard currentMode == .hud else {
            hideHudPeekHandle()
            return
        }
        if settingsWindow != nil && settingsWindow?.isVisible == true { return }
        if shouldShowHudForAutoHide() {
            hideHudPeekHandle()
            if hudWindow == nil, let quota = latestQuota {
                setupHudUI(with: quota)
                return
            }
            showHudAnimated()
            let cfg = QuotaManager.loadConfig()
            if cfg.hud_auto_hide == true, let idleSince = hudIdleSince {
                let remaining = 4.0 - Date().timeIntervalSince(idleSince)
                if remaining > 0 {
                    scheduleHudAutoHideCheck(delay: remaining + 0.1)
                }
            }
        } else {
            hideHudAnimated(showPeekAfter: true)
        }
    }

    private func probeAgentActivity() {
        if isRefreshing { return }
        if settingsWindow != nil && settingsWindow?.isVisible == true { return }

        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let act = QuotaManager.fetchActivityOnly() else { return }
            DispatchQueue.main.async {
                guard let self = self, var quota = self.latestQuota else { return }
                let changed = (quota.activity?.fingerprint != act.fingerprint)
                quota.activity = act
                quota.recommended_poll_seconds = act.recommended_poll_seconds
                self.latestQuota = quota

                if act.transition_to_idle == true {
                    self.hudManualOverride = false
                    self.hudIdleSince = Date()
                }

                let targetInterval = TimeInterval(act.recommended_poll_seconds ?? 30)
                if abs(targetInterval - self.currentPollInterval) > 0.5 {
                    self.currentPollInterval = targetInterval
                    self.scheduleAdaptiveRefreshTimer()
                }

                if changed {
                    self.updateStatusItemTitle()
                    if self.isActiveWindowVisible() && (self.settingsWindow == nil || self.settingsWindow?.isVisible == false) {
                        self.renderCurrentMode()
                    }
                }
                self.applyHudAutoHidePolicy()

                if act.transition_to_idle == true || act.transition_to_active == true {
                    self.performRefresh(animated: false)
                }
            }
        }
    }
    
    @objc func refreshClicked() {
        performRefresh(animated: true)
    }
    
    func performRefresh(animated: Bool) {
        // Pausar auto-refresh periódico em background enquanto o usuário estiver na tela de configurações
        if !animated && settingsWindow != nil && settingsWindow?.isVisible == true {
            return
        }
        if isRefreshing { return }
        isRefreshing = true
        
        if animated {
            refreshBtn?.isEnabled = false
            refreshBtn?.attributedTitle = NSAttributedString(
                string: "Refreshing...",
                attributes: [
                    .foregroundColor: NSColor(white: 0.50, alpha: 1.0),
                    .font: NSFont.systemFont(ofSize: 12, weight: .semibold)
                ]
            )
        }
        
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let quota = QuotaManager.loadQuota(force: true, maxRetries: 2)
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isRefreshing = false
                if let quota = quota {
                    self.latestQuota = quota
                    self.lastQuotaFetchDate = Date()
                    let targetInterval = TimeInterval(quota.effectivePollSeconds)
                    if abs(targetInterval - self.currentPollInterval) > 0.5 {
                        self.currentPollInterval = targetInterval
                        self.scheduleAdaptiveRefreshTimer()
                    }
                    // Não reconstruir UI nem roubar foco se o usuário estiver com as Configurações abertas
                    if (self.settingsWindow == nil || self.settingsWindow?.isVisible == false) && (animated || self.isActiveWindowVisible() || (self.fullWindow == nil && self.hudWindow == nil)) {
                        self.renderCurrentMode()
                    }
                    self.updateStatusItemTitle()
                }
                self.resetRefreshBtn()
            }
        }
    }
    
    func resetRefreshBtn() {
        let btnText = NSColor(srgbRed: 0x18/255.0, green: 0x18/255.0, blue: 0x18/255.0, alpha: 1.0)
        refreshBtn?.isEnabled = true
        refreshBtn?.attributedTitle = NSAttributedString(
            string: "Refresh",
            attributes: [
                .foregroundColor: btnText,
                .font: NSFont.systemFont(ofSize: 12, weight: .semibold)
            ]
        )
        if let symbol = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "Refresh") {
            let config = NSImage.SymbolConfiguration(pointSize: 10, weight: .bold)
            if #available(macOS 12.0, *) {
                let tinted = config.applying(.init(paletteColors: [btnText]))
                refreshBtn?.image = symbol.withSymbolConfiguration(tinted)
            } else {
                refreshBtn?.image = symbol.withSymbolConfiguration(config)
                refreshBtn?.contentTintColor = btnText
            }
        }
    }
    
    func renderCurrentMode() {
        guard let quota = latestQuota else { return }
        updateStatusItemTitle()
        if let ad = quota.adPromo {
            PromoDockManager.shared.presentIfNeeded(ad)
        }
        switch currentMode {
        case .full:
            hudWindow?.orderOut(nil)
            setupFullUI(with: quota)
        case .hud:
            fullWindow?.orderOut(nil)
            setupHudUI(with: quota)
        }
    }
    
    @objc func switchToHudMode() {
        currentMode = .hud
        hudManualOverride = true
        hudIdleSince = nil
        UserDefaults.standard.set(currentMode.rawValue, forKey: "uaqm_display_mode")
        renderCurrentMode()
    }
    
    @objc func switchToFullMode() {
        currentMode = .full
        hideHudPeekHandle()
        hudHideWorkItem?.cancel()
        UserDefaults.standard.set(currentMode.rawValue, forKey: "uaqm_display_mode")
        renderCurrentMode()
        NSApp.activate(ignoringOtherApps: true)
        fullWindow?.makeKeyAndOrderFront(nil)
        fullWindow?.orderFrontRegardless()
        if Date().timeIntervalSince(lastQuotaFetchDate) > 15 {
            performRefresh(animated: false)
        }
    }
    
    func windowDidMove(_ notification: Notification) {
        guard let win = notification.object as? NSWindow,
              win === hudWindow,
              currentMode == .hud,
              !isProgrammaticHudMove,
              !isHudFadingOut,
              !isHudAnimatingIn else { return }
        hudMoveEndTimer?.invalidate()
        hudMoveEndTimer = Timer.scheduledTimer(withTimeInterval: 0.14, repeats: false) { [weak self] _ in
            self?.handleHudDragEnded()
        }
    }

    private func handleHudDragEnded() {
        guard currentMode == .hud, let panel = hudWindow, panel.isVisible, !isHudFadingOut, !isHudAnimatingIn else { return }
        if NSEvent.pressedMouseButtons != 0 {
            hudMoveEndTimer?.invalidate()
            hudMoveEndTimer = Timer.scheduledTimer(withTimeInterval: 0.14, repeats: false) { [weak self] _ in
                self?.handleHudDragEnded()
            }
            return
        }
        guard let vf = (panel.screen ?? NSScreen.main)?.visibleFrame else { return }
        let frame = panel.frame
        let leftDist = max(0, frame.minX - vf.minX)
        let rightDist = max(0, vf.maxX - frame.maxX)
        let bottomDist = max(0, frame.minY - vf.minY)
        let topDist = max(0, vf.maxY - frame.maxY)
        let minLR = min(leftDist, rightDist)
        let minTB = min(topDist, bottomDist)
        let edgeMargin: CGFloat = 90

        let newOrient: HudOrientation
        if minLR <= edgeMargin && minTB <= edgeMargin {
            // Corner (top-left, bottom-left, top-right, bottom-right): vertical always wins
            newOrient = .vertical
        } else if minTB <= edgeMargin {
            newOrient = .horizontal
        } else if minLR <= edgeMargin {
            newOrient = .vertical
        } else {
            newOrient = hudOrientation
        }

        guard newOrient != hudOrientation else { return }

        hudMoveEndTimer?.invalidate()
        let oldCenter = NSPoint(x: frame.midX, y: frame.midY)
        hudOrientation = newOrient
        UserDefaults.standard.set(hudOrientation.rawValue, forKey: "uaqm_hud_orientation")

        isProgrammaticHudMove = true
        renderCurrentMode()
        let newSize = panel.frame.size
        var nx = oldCenter.x - newSize.width / 2.0
        var ny = oldCenter.y - newSize.height / 2.0
        if newOrient == .horizontal {
            if bottomDist <= 48 {
                ny = vf.minY + 12
            } else if topDist <= 48 {
                ny = vf.maxY - newSize.height - 12
            }
        } else {
            if leftDist <= 48 {
                nx = vf.minX + 12
            } else if rightDist <= 48 {
                nx = vf.maxX - newSize.width - 12
            }
        }
        nx = max(vf.minX, min(nx, max(vf.minX, vf.maxX - newSize.width)))
        ny = max(vf.minY, min(ny, max(vf.minY, vf.maxY - newSize.height)))
        panel.setFrameOrigin(NSPoint(x: nx, y: ny))
        hudMoveEndTimer?.invalidate()
        isProgrammaticHudMove = false
    }

    @objc func toggleHudOrientation() {
        hudOrientation = (hudOrientation == .vertical) ? .horizontal : .vertical
        UserDefaults.standard.set(hudOrientation.rawValue, forKey: "uaqm_hud_orientation")
        renderCurrentMode()
    }
    
    @objc func toggleAlwaysOnTop() {
        isAlwaysOnTop = !isAlwaysOnTop
        hudWindow?.level = isAlwaysOnTop ? .floating : .normal
    }
    
    @objc func closeWindowClicked() {
        fullWindow?.orderOut(nil)
        hudWindow?.orderOut(nil)
    }
    
    @objc func toggleModeClicked() {
        if currentMode == .full {
            switchToHudMode()
        } else {
            switchToFullMode()
        }
    }
    
    func setupHudUI(with quota: QuotaData) {
        let cfg = QuotaManager.loadConfig()
        let hiddenSet = Set(cfg.hidden_hud_gauges ?? [])
        
        var filteredSections: [GaugeSection] = []
        for s in quota.gaugeSections {
            let visibleItems = s.items.filter { !hiddenSet.contains($0.id) }
            if !visibleItems.isEmpty {
                var vs = s
                vs.items = visibleItems
                filteredSections.append(vs)
            }
        }
        let sections = filteredSections
        let isVertical = (hudOrientation == .vertical)
        let totalItems = sections.reduce(0) { $0 + $1.items.count }
        
        let hudW: CGFloat
        let hudH: CGFloat
        let maxScreenH = (NSScreen.main?.visibleFrame.height ?? 800) - 60
        
        if totalItems == 0 {
            hudW = isVertical ? 124 : 260
            hudH = isVertical ? 180 : 100
        } else if isVertical {
            hudW = 114
            var totalSectionsH: CGFloat = 0
            for s in sections {
                totalSectionsH += 15.0 + CGFloat(s.items.count) * 96 + 8.0
            }
            let totalGaps = CGFloat(max(sections.count - 1, 0)) * 10.0
            let calcH = 26 + totalSectionsH + totalGaps + 26
            hudH = min(calcH, maxScreenH)
        } else {
            let totalFrameW = sections.reduce(0) { $0 + 12.0 + CGFloat($1.items.count) * 96 + 8.0 } + CGFloat(max(sections.count - 1, 0)) * 10.0
            hudW = max(16 + totalFrameW + 40, 260)
            hudH = 126
        }
        
        if hudWindow == nil {
            let panel = NSPanel(
                contentRect: NSRect(x: 100, y: 100, width: hudW, height: hudH),
                styleMask: [.nonactivatingPanel, .borderless],
                backing: .buffered,
                defer: false
            )
            panel.isFloatingPanel = true
            panel.level = isAlwaysOnTop ? .floating : .normal
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.isMovableByWindowBackground = true
            panel.backgroundColor = .clear
            panel.isOpaque = false
            panel.hasShadow = true
            panel.delegate = self
            hudWindow = panel
        }
        
        guard let panel = hudWindow else { return }
        
        let baseFrame = clampedOnscreenHudFrame(for: hudRestFrame ?? panel.frame)
        let targetFrame: NSRect
        if isFirstLaunch {
            let newX: CGFloat
            let newY: CGFloat
            if let screen = NSScreen.main {
                let screenFrame = screen.visibleFrame
                newX = screenFrame.maxX - hudW - 20
                newY = screenFrame.maxY - hudH - 20
            } else {
                newX = 100
                newY = 100
            }
            isFirstLaunch = false
            targetFrame = NSRect(x: newX, y: newY, width: hudW, height: hudH)
        } else {
            let newX = baseFrame.origin.x
            let newY = baseFrame.origin.y + (baseFrame.height - hudH)
            targetFrame = clampedOnscreenHudFrame(for: NSRect(x: newX, y: newY, width: hudW, height: hudH))
        }
        
        if isHudAnimatingIn || isHudFadingOut {
            hudRestFrame = targetFrame
            if panel.frame.size != targetFrame.size {
                hudAnimToken += 1
                isHudAnimatingIn = false
                isHudFadingOut = false
                isProgrammaticHudMove = true
                panel.setFrame(targetFrame, display: true, animate: false)
                panel.alphaValue = 1.0
                isProgrammaticHudMove = false
            }
        } else if !panel.isVisible {
            hudRestFrame = targetFrame
            isProgrammaticHudMove = true
            panel.setFrame(targetFrame, display: false, animate: false)
            isProgrammaticHudMove = false
        } else {
            isProgrammaticHudMove = true
            panel.setFrame(targetFrame, display: true, animate: false)
            isProgrammaticHudMove = false
        }
        
        let container = HudContainerView(frame: NSRect(x: 0, y: 0, width: hudW, height: hudH))
        container.delegate = self
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor(srgbRed: 0x18/255.0, green: 0x18/255.0, blue: 0x18/255.0, alpha: 0.94).cgColor
        container.layer?.cornerRadius = 14
        container.layer?.borderColor = NSColor(srgbRed: 0x2A/255.0, green: 0x2A/255.0, blue: 0x2E/255.0, alpha: 1.0).cgColor
        container.layer?.borderWidth = 1.0
        
        if isVertical {
            // Barra superior de controle vertical: [⤢ Janela Principal] [✕ Sair]
            let topBarY = hudH - 26
            
            let toggleBtn = NSButton(title: "", target: self, action: #selector(toggleModeClicked))
            toggleBtn.isBordered = false
            toggleBtn.frame = NSRect(x: 8, y: topBarY, width: 22, height: 20)
            toggleBtn.toolTip = "Open Main Window (Cmd+M)"
            if let sym = NSImage(systemSymbolName: "arrow.up.left.and.arrow.down.right", accessibilityDescription: "Toggle Mode") {
                let cfg = NSImage.SymbolConfiguration(pointSize: 10, weight: .bold)
                toggleBtn.image = sym.withSymbolConfiguration(cfg)
                toggleBtn.contentTintColor = NSColor(white: 0.65, alpha: 1.0)
            }
            container.addSubview(toggleBtn)
            
            let closeBtn = NSButton(title: "", target: self, action: #selector(closeClicked))
            closeBtn.isBordered = false
            closeBtn.frame = NSRect(x: hudW - 30, y: topBarY, width: 22, height: 20)
            closeBtn.toolTip = "Quit AI Gauge"
            if let sym = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Quit AI Gauge") {
                let cfg = NSImage.SymbolConfiguration(pointSize: 10, weight: .bold)
                closeBtn.image = sym.withSymbolConfiguration(cfg)
                closeBtn.contentTintColor = NSColor(white: 0.65, alpha: 1.0)
            }
            container.addSubview(closeBtn)
            
            if totalItems == 0 {
                // Empty state vertical
                let iconLabel = NSTextField(labelWithString: "📡")
                iconLabel.font = NSFont.systemFont(ofSize: 22)
                iconLabel.alignment = .center
                iconLabel.frame = NSRect(x: 10, y: hudH - 58, width: hudW - 20, height: 26)
                container.addSubview(iconLabel)
                
                let emptyTitle = NSTextField(labelWithString: "No Quotas")
                emptyTitle.font = NSFont.systemFont(ofSize: 11.5, weight: .bold)
                emptyTitle.textColor = .white
                emptyTitle.alignment = .center
                emptyTitle.frame = NSRect(x: 4, y: hudH - 82, width: hudW - 8, height: 16)
                container.addSubview(emptyTitle)
                
                let emptySub = NSTextField(labelWithString: "Open the IDE or\nenter an API Key")
                emptySub.font = NSFont.systemFont(ofSize: 9, weight: .regular)
                emptySub.textColor = NSColor(white: 0.60, alpha: 1.0)
                emptySub.alignment = .center
                emptySub.frame = NSRect(x: 4, y: hudH - 118, width: hudW - 8, height: 28)
                container.addSubview(emptySub)
                
                let cfgBtn = NSButton(title: "Settings", target: self, action: #selector(openSettings))
                cfgBtn.isBordered = false
                cfgBtn.wantsLayer = true
                cfgBtn.layer?.backgroundColor = NSColor(srgbRed: 0x24/255.0, green: 0x24/255.0, blue: 0x28/255.0, alpha: 1.0).cgColor
                cfgBtn.layer?.cornerRadius = 5
                cfgBtn.frame = NSRect(x: 12, y: 26, width: hudW - 24, height: 22)
                cfgBtn.attributedTitle = NSAttributedString(
                    string: "⚙️ Settings",
                    attributes: [
                        .foregroundColor: NSColor(srgbRed: 0x00/255.0, green: 0xE6/255.0, blue: 0x99/255.0, alpha: 1.0),
                        .font: NSFont.systemFont(ofSize: 9.5, weight: .semibold)
                    ]
                )
                container.addSubview(cfgBtn)
            } else {
                let footerH: CGFloat = 20
                let topBarH: CGFloat = 26
                let scrollH = hudH - topBarH - footerH
                
                var totalSectionsH: CGFloat = 0
                for s in sections {
                    totalSectionsH += 15.0 + CGFloat(s.items.count) * 96 + 8.0
                }
                let totalGaps = CGFloat(max(sections.count - 1, 0)) * 10.0
                let contentH = totalSectionsH + totalGaps + 8.0
                
                let scrollView = NSScrollView(frame: NSRect(x: 0, y: footerH, width: hudW, height: scrollH))
                scrollView.hasVerticalScroller = (contentH > scrollH)
                scrollView.autohidesScrollers = true
                scrollView.drawsBackground = false
                
                let contentView = FlippedContentView(frame: NSRect(x: 0, y: 0, width: hudW, height: max(contentH, scrollH)))
                contentView.wantsLayer = true
                contentView.layer?.backgroundColor = NSColor.clear.cgColor
                
                let frameW: CGFloat = 102
                let frameX = (hudW - frameW) / 2.0
                var curY: CGFloat = 4.0
                
                for s in sections {
                    let frameH = 15.0 + CGFloat(s.items.count) * 96 + 8.0
                    let sectionFrame = SectionFrameView(
                        frame: NSRect(x: frameX, y: curY, width: frameW, height: frameH),
                        title: s.name,
                        accentColor: s.accentColor,
                        activityStatus: s.activity?.status ?? "idle",
                        tooltipText: quota.formatActivityTooltip(name: s.name, act: s.activity)
                    )
                    
                    for (idx, item) in s.items.enumerated() {
                        let gauge = TachometerGaugeView(item: item)
                        gauge.frame = NSRect(x: (frameW - 88) / 2.0, y: 15.0 + CGFloat(idx) * 96, width: 88, height: 96)
                        sectionFrame.addSubview(gauge)
                    }
                    
                    contentView.addSubview(sectionFrame)
                    curY += frameH + 10.0
                }
                
                scrollView.documentView = contentView
                container.addSubview(scrollView)
            }
            
            let annUrl = quota.announcement?.action_url?.trimmingCharacters(in: .whitespacesAndNewlines)
            let effectiveAnnUrl = (annUrl != nil && !annUrl!.isEmpty) ? annUrl : nil
            let updateUrl = quota.update?.download_url?.trimmingCharacters(in: .whitespacesAndNewlines)
            let effectiveUpdateUrl = (updateUrl != nil && !updateUrl!.isEmpty) ? updateUrl : nil
            let versionUrl = effectiveAnnUrl ?? effectiveUpdateUrl ?? "https://github.com/vh2c/ai-gauge/releases/latest"
            let hasVersionNotice = (quota.announcement?.type == "versao") || (quota.update?.update_available == true)
            
            if hasVersionNotice {
                // A newer release exists: the strip updates the app in place ("Update now"); a dashboard-only
                // version notice keeps opening its link.
                let latestVer: String? = (quota.update?.update_available == true) ? quota.update?.latest_version : nil
                let upBtn = UrlButton(title: "", target: self, action: latestVer != nil ? #selector(updateNowClicked(_:)) : #selector(openExternalUrl(_:)))
                upBtn.isBordered = false
                upBtn.targetUrl = versionUrl
                upBtn.targetVersion = latestVer
                upBtn.isEnabled = !SelfUpdater.shared.isUpdating
                upBtn.frame = NSRect(x: 2, y: 3, width: hudW - 4, height: 16)
                upBtn.toolTip = latestVer != nil ? "New version available. Click to update now." : "New version available. Click to download now."
                upBtn.attributedTitle = NSAttributedString(
                    string: SelfUpdater.shared.isUpdating ? "● UPDATING…" : "● NEW VERSION",
                    attributes: [
                        .foregroundColor: NSColor(srgbRed: 0x00/255.0, green: 0xE6/255.0, blue: 0x99/255.0, alpha: 1.0),
                        .font: NSFont.systemFont(ofSize: 8.5, weight: .bold)
                    ]
                )
                container.addSubview(upBtn)
            } else {
                let brandBtn = NSButton(title: "", target: self, action: #selector(brandClicked))
                brandBtn.isBordered = false
                brandBtn.frame = NSRect(x: 4, y: 3, width: hudW - 8, height: 16)
                brandBtn.attributedTitle = NSAttributedString(
                    string: "vh2c.com.br",
                    attributes: [
                        .foregroundColor: NSColor(white: 0.45, alpha: 1.0),
                        .font: NSFont.systemFont(ofSize: 8.5, weight: .medium)
                    ]
                )
                container.addSubview(brandBtn)
            }
        } else {
            // Horizontal HUD
            if totalItems == 0 {
                let msgLabel = NSTextField(labelWithString: "📡 No active quotas right now")
                msgLabel.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
                msgLabel.textColor = .white
                msgLabel.frame = NSRect(x: 14, y: hudH - 36, width: hudW - 60, height: 16)
                container.addSubview(msgLabel)
                
                let subLabel = NSTextField(labelWithString: "Open the Antigravity IDE or add an API key")
                subLabel.font = NSFont.systemFont(ofSize: 9.5, weight: .regular)
                subLabel.textColor = NSColor(white: 0.60, alpha: 1.0)
                subLabel.frame = NSRect(x: 14, y: hudH - 56, width: hudW - 60, height: 14)
                container.addSubview(subLabel)
                
                let cfgBtn = NSButton(title: "Configure Providers", target: self, action: #selector(openSettings))
                cfgBtn.isBordered = false
                cfgBtn.wantsLayer = true
                cfgBtn.layer?.backgroundColor = NSColor(srgbRed: 0x24/255.0, green: 0x24/255.0, blue: 0x28/255.0, alpha: 1.0).cgColor
                cfgBtn.layer?.cornerRadius = 5
                cfgBtn.frame = NSRect(x: 14, y: 16, width: 140, height: 22)
                cfgBtn.attributedTitle = NSAttributedString(
                    string: "⚙️ Configure Providers",
                    attributes: [
                        .foregroundColor: NSColor(srgbRed: 0x00/255.0, green: 0xE6/255.0, blue: 0x99/255.0, alpha: 1.0),
                        .font: NSFont.systemFont(ofSize: 10, weight: .semibold)
                    ]
                )
                container.addSubview(cfgBtn)
            } else {
                var curX: CGFloat = 12
                for s in sections {
                    let frameW = 12.0 + CGFloat(s.items.count) * 96 + 8.0
                    let frameH: CGFloat = 112.0
                    let sectionFrame = SectionFrameView(
                        frame: NSRect(x: curX, y: 6.0, width: frameW, height: frameH),
                        title: s.name,
                        accentColor: s.accentColor,
                        activityStatus: s.activity?.status ?? "idle",
                        tooltipText: quota.formatActivityTooltip(name: s.name, act: s.activity)
                    )
                    for (idx, item) in s.items.enumerated() {
                        let gauge = TachometerGaugeView(item: item)
                        gauge.frame = NSRect(x: 10.0 + CGFloat(idx) * 96, y: 10.0, width: 88, height: 96)
                        sectionFrame.addSubview(gauge)
                    }
                    container.addSubview(sectionFrame)
                    curX += frameW + 10.0
                }
            }
            
            let colX = hudW - 30
            let closeBtn = NSButton(title: "", target: self, action: #selector(closeClicked))
            closeBtn.isBordered = false
            closeBtn.frame = NSRect(x: colX, y: hudH - 34, width: 22, height: 20)
            closeBtn.toolTip = "Quit AI Gauge"
            if let sym = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Quit AI Gauge") {
                let cfg = NSImage.SymbolConfiguration(pointSize: 10, weight: .bold)
                closeBtn.image = sym.withSymbolConfiguration(cfg)
                closeBtn.contentTintColor = NSColor(white: 0.65, alpha: 1.0)
            }
            container.addSubview(closeBtn)
            
            let toggleBtn = NSButton(title: "", target: self, action: #selector(toggleModeClicked))
            toggleBtn.isBordered = false
            toggleBtn.frame = NSRect(x: colX, y: 14, width: 22, height: 20)
            toggleBtn.toolTip = "Open Main Window (Cmd+M)"
            if let sym = NSImage(systemSymbolName: "arrow.up.left.and.arrow.down.right", accessibilityDescription: "Toggle Mode") {
                let cfg = NSImage.SymbolConfiguration(pointSize: 10, weight: .bold)
                toggleBtn.image = sym.withSymbolConfiguration(cfg)
                toggleBtn.contentTintColor = NSColor(white: 0.65, alpha: 1.0)
            }
            container.addSubview(toggleBtn)
            
            let annUrl = quota.announcement?.action_url?.trimmingCharacters(in: .whitespacesAndNewlines)
            let effectiveAnnUrl = (annUrl != nil && !annUrl!.isEmpty) ? annUrl : nil
            let updateUrl = quota.update?.download_url?.trimmingCharacters(in: .whitespacesAndNewlines)
            let effectiveUpdateUrl = (updateUrl != nil && !updateUrl!.isEmpty) ? updateUrl : nil
            let versionUrl = effectiveAnnUrl ?? effectiveUpdateUrl ?? "https://github.com/vh2c/ai-gauge/releases/latest"
            let hasVersionNotice = (quota.announcement?.type == "versao") || (quota.update?.update_available == true)
            
            if hasVersionNotice {
                // A newer release exists: the strip updates the app in place ("Update now"); a dashboard-only
                // version notice keeps opening its link.
                let latestVer: String? = (quota.update?.update_available == true) ? quota.update?.latest_version : nil
                let upBtn = UrlButton(title: "", target: self, action: latestVer != nil ? #selector(updateNowClicked(_:)) : #selector(openExternalUrl(_:)))
                upBtn.isBordered = false
                upBtn.targetUrl = versionUrl
                upBtn.targetVersion = latestVer
                upBtn.isEnabled = !SelfUpdater.shared.isUpdating
                upBtn.frame = NSRect(x: 12, y: 2, width: 100, height: 14)
                upBtn.toolTip = latestVer != nil ? "New version available. Click to update now." : "New version available. Click to download now."
                upBtn.attributedTitle = NSAttributedString(
                    string: SelfUpdater.shared.isUpdating ? "● UPDATING…" : "● NEW VERSION",
                    attributes: [
                        .foregroundColor: NSColor(srgbRed: 0x00/255.0, green: 0xE6/255.0, blue: 0x99/255.0, alpha: 1.0),
                        .font: NSFont.systemFont(ofSize: 8.5, weight: .bold)
                    ]
                )
                container.addSubview(upBtn)
            } else {
                let brandBtn = NSButton(title: "", target: self, action: #selector(brandClicked))
                brandBtn.isBordered = false
                brandBtn.frame = NSRect(x: 12, y: 2, width: 90, height: 12)
                brandBtn.attributedTitle = NSAttributedString(
                    string: "vh2c.com.br",
                    attributes: [
                        .foregroundColor: NSColor(white: 0.40, alpha: 1.0),
                        .font: NSFont.systemFont(ofSize: 8.0, weight: .medium)
                    ]
                )
                container.addSubview(brandBtn)
            }
        }
        
        panel.contentView = container
        applyHudAutoHidePolicy()
    }
    
    @objc func showHudContextMenu(_ sender: NSButton) {
        let menu = buildContextMenu()
        menu.popUp(positioning: nil, at: NSPoint(x: sender.bounds.midX, y: sender.bounds.midY), in: sender)
    }
    
    func buildContextMenu() -> NSMenu {
        let menu = NSMenu(title: "AI Gauge Options")
        
        let titleItem = NSMenuItem(title: "⚡ AI Gauge", action: nil, keyEquivalent: "")
        titleItem.attributedTitle = NSAttributedString(
            string: "⚡ AI Gauge",
            attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .bold)]
        )
        menu.addItem(titleItem)
        menu.addItem(NSMenuItem.separator())
        
        let fullItem = NSMenuItem(title: "Toggle Display Mode (Window / HUD)", action: #selector(toggleModeClicked), keyEquivalent: "m")
        fullItem.target = self
        menu.addItem(fullItem)
        
        let refreshItem = NSMenuItem(title: "Refresh Data Now", action: #selector(refreshClicked), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)
        
        let settingsItem = NSMenuItem(title: "Settings... (⚙️)", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        
        menu.addItem(NSMenuItem.separator())
        
        let pinItem = NSMenuItem(title: "Always on Top (Floating)", action: #selector(toggleAlwaysOnTop), keyEquivalent: "p")
        pinItem.target = self
        pinItem.state = isAlwaysOnTop ? .on : .off
        menu.addItem(pinItem)
        
        let brandItem = NSMenuItem(title: "Support / Donate (Stripe)", action: #selector(brandClicked), keyEquivalent: "")
        brandItem.target = self
        menu.addItem(brandItem)
        
        menu.addItem(NSMenuItem.separator())
        
        let closeItem = NSMenuItem(title: "Quit AI Gauge", action: #selector(closeClicked), keyEquivalent: "q")
        closeItem.target = self
        menu.addItem(closeItem)
        
        return menu
    }
    
    func setupFullUI(with quota: QuotaData) {
        let colorBg18 = NSColor(srgbRed: 0x18/255.0, green: 0x18/255.0, blue: 0x18/255.0, alpha: 1.0)
        let colorField1F = NSColor(srgbRed: 0x1E/255.0, green: 0x1E/255.0, blue: 0x22/255.0, alpha: 1.0)
        let colorBorder = NSColor(srgbRed: 0x2C/255.0, green: 0x2C/255.0, blue: 0x30/255.0, alpha: 1.0)
        let colorSep = NSColor(srgbRed: 0x28/255.0, green: 0x28/255.0, blue: 0x2E/255.0, alpha: 1.0)
        let colorTrack = NSColor(srgbRed: 0x28/255.0, green: 0x28/255.0, blue: 0x2D/255.0, alpha: 1.0)
        
        let windowWidth: CGFloat = 460
        let footerHeight: CGFloat = 68
        
        // Calcular altura total do conteúdo
        var calcContentH: CGFloat = 18 // padding do topo
        calcContentH += 22 // Título do app e link vh2c
        calcContentH += 18 // Conta e plano
        calcContentH += 16 // Status e timestamp
        calcContentH += 18 // Divisor e espaçamento generoso antes dos cards
        
        if quota.update?.update_available == true {
            calcContentH += 46 + 12
        }
        for ann in quota.banners {
            let hasAct = (ann.type == "versao") || !((ann.action_label ?? "").isEmpty) || !((ann.action_url ?? "").isEmpty)
            calcContentH += (ann.type == "versao" ? 62 : (hasAct ? 100 : 64)) + 12
        }
        
        if quota.groups.isEmpty {
            calcContentH += 110 + 16
        } else {
            for g in quota.groups {
                let descH: CGFloat = (quota.antigravityModelsLine(for: g) != nil) ? 16 : 0
                let extraH: CGFloat = descH + ((quota.cardSessionLine(for: g) != nil) ? 18 : 0)
                calcContentH += 44 + extraH + CGFloat(g.buckets.count * 44 + 6) + 14
            }
        }
        calcContentH += 16 // padding inferior
        
        let windowHeight = min(calcContentH + footerHeight, 720)
        
        if fullWindow == nil {
            let windowRect = NSRect(x: 0, y: 0, width: windowWidth, height: windowHeight)
            let win = NSWindow(
                contentRect: windowRect,
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            win.title = "AI Gauge - Universal AI Quota Cockpit"
            win.isReleasedWhenClosed = false
            win.delegate = self
            win.level = .normal
            win.center()
            fullWindow = win
        } else if let win = fullWindow {
            let cur = win.frame
            let newY = cur.origin.y + (cur.height - windowHeight)
            win.setFrame(NSRect(x: cur.origin.x, y: newY, width: windowWidth, height: windowHeight), display: true, animate: false)
        }
        
        guard let window = fullWindow else { return }
        window.backgroundColor = colorBg18
        window.isOpaque = true
        
        let mainView = NSView(frame: window.contentView!.bounds)
        mainView.wantsLayer = true
        mainView.layer?.backgroundColor = colorBg18.cgColor
        mainView.autoresizingMask = [.width, .height]
        window.contentView = mainView
        
        let scrollViewHeight = window.contentView!.bounds.height - footerHeight
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: footerHeight, width: windowWidth, height: scrollViewHeight))
        scrollView.hasVerticalScroller = calcContentH > scrollViewHeight
        scrollView.drawsBackground = true
        scrollView.backgroundColor = colorBg18
        scrollView.autoresizingMask = [.width, .height]
        
        let contentView = FlippedContentView(frame: NSRect(x: 0, y: 0, width: windowWidth, height: max(calcContentH, scrollViewHeight)))
        contentView.wantsLayer = true
        contentView.layer?.backgroundColor = colorBg18.cgColor
        
        var y: CGFloat = 18
        
        // ----------------- HEADER COM ESPAÇAMENTO -----------------
        let appTitle = NSTextField(labelWithString: "AI Gauge")
        appTitle.font = NSFont.systemFont(ofSize: 15.5, weight: .bold)
        appTitle.textColor = .white
        appTitle.frame = NSRect(x: 20, y: y, width: 220, height: 20)
        contentView.addSubview(appTitle)

        // The version that is running, next to the title
        let appVersion = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? quota.version ?? ""
        if !appVersion.isEmpty {
            appTitle.sizeToFit()
            appTitle.frame.size.height = 20
            let verLabel = NSTextField(labelWithString: "v\(appVersion)")
            verLabel.font = NSFont.systemFont(ofSize: 11, weight: .medium)
            verLabel.textColor = NSColor(white: 0.55, alpha: 1.0)
            verLabel.frame = NSRect(x: appTitle.frame.maxX + 6, y: y + 3, width: 90, height: 15)
            contentView.addSubview(verLabel)
        }

        let workCount = quota.activity?.working_count ?? 0
        let waitCount = quota.activity?.waiting_count ?? 0
        var sumParts: [String] = []
        if workCount > 0 { sumParts.append("\(workCount) working") }
        if waitCount > 0 { sumParts.append("\(waitCount) waiting") }
        let activitySummaryStr = sumParts.isEmpty ? "All idle" : sumParts.joined(separator: " · ")
        let summaryLabel = NSTextField(labelWithString: activitySummaryStr)
        summaryLabel.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        summaryLabel.textColor = (waitCount > 0)
            ? NSColor(srgbRed: 0xF5/255.0, green: 0xA6/255.0, blue: 0x23/255.0, alpha: 1.0)
            : NSColor(white: 0.58, alpha: 1.0)
        summaryLabel.alignment = .right
        summaryLabel.frame = NSRect(x: windowWidth - 200, y: y + 3, width: 180, height: 15)
        contentView.addSubview(summaryLabel)
        y += 24
        
        let accountText = "\(quota.account)  •  Plan \(quota.plan ?? "Universal")"
        let accountLabel = NSTextField(labelWithString: accountText)
        accountLabel.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        accountLabel.textColor = NSColor(white: 0.85, alpha: 1.0)
        accountLabel.frame = NSRect(x: 20, y: y, width: windowWidth - 40, height: 16)
        contentView.addSubview(accountLabel)
        y += 18
        
        let cacheInfo = (quota.from_cache ?? false) ? " (Cache \(quota.cache_age_seconds ?? 0)s ago)" : " (Live)"
        let pollSecs = quota.effectivePollSeconds
        let pollText = pollSecs >= 300 ? "Polling 5 min (idle)" : "Polling \(pollSecs)s (active)"
        let timeText = "Updated at \(quota.updated_at ?? "now")\(cacheInfo) · \(pollText)"
        let timeLabel = NSTextField(labelWithString: timeText)
        timeLabel.font = NSFont.systemFont(ofSize: 10.5, weight: .regular)
        timeLabel.textColor = NSColor(white: 0.55, alpha: 1.0)
        timeLabel.frame = NSRect(x: 20, y: y, width: windowWidth - 40, height: 14)
        contentView.addSubview(timeLabel)
        y += 20
        
        let headerDivider = NSBox(frame: NSRect(x: 18, y: y, width: windowWidth - 36, height: 1))
        headerDivider.boxType = .custom
        headerDivider.fillColor = colorSep
        headerDivider.borderColor = .clear
        contentView.addSubview(headerDivider)
        y += 16 // Espaçamento generoso entre o header e os primeiros indicadores de cota!
        
        // ----------------- UPDATE BANNER -----------------
        if let update = quota.update, update.update_available == true {
            let bannerH: CGFloat = 46
            let banner = FlippedContentView(frame: NSRect(x: 18, y: y, width: windowWidth - 36, height: bannerH))
            banner.wantsLayer = true
            banner.layer?.backgroundColor = NSColor(srgbRed: 0x00/255.0, green: 0xE6/255.0, blue: 0x99/255.0, alpha: 0.12).cgColor
            banner.layer?.borderColor = NSColor(srgbRed: 0x00/255.0, green: 0xE6/255.0, blue: 0x99/255.0, alpha: 0.7).cgColor
            banner.layer?.borderWidth = 1
            banner.layer?.cornerRadius = 6
            contentView.addSubview(banner)
            
            let btnW: CGFloat = 104
            let btnH: CGFloat = 26
            let btnY: CGFloat = ((bannerH - btnH) / 2.0).rounded()
            let upBtn = UrlButton(frame: NSRect(x: banner.frame.width - btnW - 12, y: btnY, width: btnW, height: btnH))
            upBtn.bezelStyle = .inline
            upBtn.isBordered = false
            upBtn.wantsLayer = true
            upBtn.layer?.backgroundColor = NSColor(srgbRed: 0x00/255.0, green: 0xE6/255.0, blue: 0x99/255.0, alpha: 1.0).cgColor
            upBtn.layer?.cornerRadius = 4
            upBtn.attributedTitle = NSAttributedString(
                string: SelfUpdater.shared.isUpdating ? "Updating…" : "Update now",
                attributes: [
                    .foregroundColor: NSColor(srgbRed: 0x12/255.0, green: 0x12/255.0, blue: 0x12/255.0, alpha: 1.0),
                    .font: NSFont.systemFont(ofSize: 11.5, weight: .bold)
                ]
            )
            upBtn.targetUrl = update.download_url ?? "https://github.com/vh2c/ai-gauge/releases/latest"
            upBtn.targetVersion = update.latest_version
            upBtn.isEnabled = !SelfUpdater.shared.isUpdating
            upBtn.target = self
            upBtn.action = (update.latest_version ?? "").isEmpty ? #selector(openExternalUrl(_:)) : #selector(updateNowClicked(_:))
            banner.addSubview(upBtn)
            
            let titleH: CGFloat = 20
            let titleY: CGFloat = ((bannerH - titleH) / 2.0).rounded()
            
            var textX: CGFloat = 14
            if let sym = NSImage(systemSymbolName: "arrow.down.circle.fill", accessibilityDescription: nil) {
                let symConfig = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
                let iconImg = sym.withSymbolConfiguration(symConfig)
                let iconH: CGFloat = 16
                let iconY: CGFloat = ((bannerH - iconH) / 2.0).rounded()
                let imgView = NSImageView(frame: NSRect(x: 12, y: iconY, width: 16, height: iconH))
                imgView.image = iconImg
                imgView.contentTintColor = NSColor(srgbRed: 0x00/255.0, green: 0xE6/255.0, blue: 0x99/255.0, alpha: 1.0)
                banner.addSubview(imgView)
                textX = 34
            }
            
            let upTitle = NSTextField(labelWithString: "New release v\(update.latest_version ?? "") available")
            upTitle.font = NSFont.systemFont(ofSize: 12.0, weight: .bold)
            upTitle.textColor = NSColor(srgbRed: 0x00/255.0, green: 0xE6/255.0, blue: 0x99/255.0, alpha: 1.0)
            upTitle.frame = NSRect(x: textX, y: titleY, width: banner.frame.width - btnW - textX - 16, height: titleH)
            banner.addSubview(upTitle)
            
            y += bannerH + 12
        }

        // ----------------- ANNOUNCEMENT / PRO STATUS -----------------
        // The ad ("publicidade") is an independent toast window; banners are drawn at the top.
        if let promo = quota.adPromo {
            PromoDockManager.shared.presentIfNeeded(promo)
        }
        for ann in quota.banners {
            let msg = ann.message ?? ""
            let isVersao = (ann.type == "versao")
            let annUrl = ann.action_url?
                .replacingOccurrences(of: "{machine_id}", with: getMachineId())
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let effectiveAnnUrl = (annUrl != nil && !annUrl!.isEmpty) ? annUrl : nil
            let updateUrl = quota.update?.download_url?.trimmingCharacters(in: .whitespacesAndNewlines)
            let effectiveUpdateUrl = (updateUrl != nil && !updateUrl!.isEmpty) ? updateUrl : nil
            let defaultVersionUrl = effectiveAnnUrl ?? effectiveUpdateUrl ?? "https://github.com/vh2c/ai-gauge/releases/latest"
            
            let hasAction = isVersao || (ann.action_label != nil && !ann.action_label!.isEmpty) || (effectiveAnnUrl != nil)
            // Version notice = compact strip (action button on the right, vertically centered)
            var compactBtnW: CGFloat = 0
            if isVersao {
                let l = (ann.action_label ?? "").isEmpty ? "Download Now" : ann.action_label!
                let t = (l.hasSuffix("!") || l.contains("→")) ? l : "\(l) →"
                compactBtnW = max(150, CGFloat(t.count) * 8 + 28)
            }
            let textW: CGFloat = isVersao ? (windowWidth - 36) - 24 - compactBtnW - 12 : (windowWidth - 36) - 24
            let annH: CGFloat = isVersao ? 62 : (hasAction ? 100 : 64)
            let annBox = FlippedBox(frame: NSRect(x: 18, y: y, width: windowWidth - 36, height: annH))
            annBox.boxType = .custom
            
            if isVersao {
                // Nova versão = Verde (#10B981)
                annBox.fillColor = NSColor(srgbRed: 0x06/255.0, green: 0x2A/255.0, blue: 0x1E/255.0, alpha: 0.5)
                annBox.borderColor = NSColor(srgbRed: 0x10/255.0, green: 0xB9/255.0, blue: 0x81/255.0, alpha: 0.6)
            } else {
                // Informativo = Âmbar (#F59E0B)
                annBox.fillColor = NSColor(srgbRed: 0x2D/255.0, green: 0x24/255.0, blue: 0x18/255.0, alpha: 0.5)
                annBox.borderColor = NSColor(srgbRed: 0xF5/255.0, green: 0x9E/255.0, blue: 0x0B/255.0, alpha: 0.6)
            }
            annBox.borderWidth = 1
            annBox.cornerRadius = 8
            contentView.addSubview(annBox)
            
            // 1. Título limpo (SEM '[AVISO]')
            let titleText = ann.title ?? (isVersao ? "New Version Available" : "Notice")
            let titleLabel = NSTextField(labelWithString: titleText)
            titleLabel.font = NSFont.systemFont(ofSize: 11.5, weight: .bold)
            titleLabel.textColor = isVersao
                ? NSColor(srgbRed: 0x34/255.0, green: 0xD3/255.0, blue: 0x99/255.0, alpha: 1.0)
                : NSColor(srgbRed: 0xFB/255.0, green: 0xBF/255.0, blue: 0x24/255.0, alpha: 1.0)
            titleLabel.frame = NSRect(x: 12, y: 10, width: textW, height: 16)
            annBox.addSubview(titleLabel)
            
            // 2. Multiline Message (Wrapping)
            let msgLabel = NSTextField(wrappingLabelWithString: msg)
            msgLabel.font = NSFont.systemFont(ofSize: 10.5, weight: .regular)
            msgLabel.textColor = NSColor(white: 0.85, alpha: 1.0)
            msgLabel.frame = NSRect(x: 12, y: 28, width: textW, height: 30)
            annBox.addSubview(msgLabel)
            
            // 3. Action Button (Botão 'Download Now' para Versão; ou 'Ver Detalhes' para Info)
            if hasAction {
                let defaultLabel = isVersao ? "Download Now" : "View Details"
                let actLabel = (ann.action_label != nil && !ann.action_label!.isEmpty) ? ann.action_label! : defaultLabel
                let actUrl = isVersao ? defaultVersionUrl : (effectiveAnnUrl ?? "https://ai-gauge.vh2c.com.br/donate")
                
                let btnText = (actLabel.hasSuffix("!") || actLabel.contains("→")) ? actLabel : "\(actLabel) →"
                let btnW: CGFloat = isVersao ? compactBtnW : max(170, CGFloat(btnText.count * 8 + 36))
                let btnX: CGFloat = isVersao ? (annBox.frame.width - btnW - 12) : (annBox.frame.width - btnW) / 2
                let btnY: CGFloat = isVersao ? ((annH - 26) / 2).rounded() : 64
                
                let actBtn = UrlButton(frame: NSRect(x: btnX, y: btnY, width: btnW, height: 26))
                actBtn.target = self
                actBtn.action = #selector(openExternalUrl(_:))
                actBtn.targetUrl = actUrl
                actBtn.wantsLayer = true
                actBtn.isBordered = false
                actBtn.layer?.cornerRadius = 6
                
                if isVersao {
                    actBtn.layer?.backgroundColor = NSColor(srgbRed: 0x10/255.0, green: 0xB9/255.0, blue: 0x81/255.0, alpha: 0.22).cgColor
                    actBtn.layer?.borderColor = NSColor(srgbRed: 0x10/255.0, green: 0xB9/255.0, blue: 0x81/255.0, alpha: 0.7).cgColor
                    actBtn.layer?.borderWidth = 1.0
                    actBtn.attributedTitle = NSAttributedString(
                        string: btnText,
                        attributes: [
                            .foregroundColor: NSColor(srgbRed: 0x34/255.0, green: 0xD3/255.0, blue: 0x99/255.0, alpha: 1.0),
                            .font: NSFont.systemFont(ofSize: 11.0, weight: .bold)
                        ]
                    )
                } else {
                    actBtn.layer?.backgroundColor = NSColor(srgbRed: 0xF5/255.0, green: 0x9E/255.0, blue: 0x0B/255.0, alpha: 0.22).cgColor
                    actBtn.layer?.borderColor = NSColor(srgbRed: 0xF5/255.0, green: 0x9E/255.0, blue: 0x0B/255.0, alpha: 0.7).cgColor
                    actBtn.layer?.borderWidth = 1.0
                    actBtn.attributedTitle = NSAttributedString(
                        string: btnText,
                        attributes: [
                            .foregroundColor: NSColor(srgbRed: 0xFB/255.0, green: 0xBF/255.0, blue: 0x24/255.0, alpha: 1.0),
                            .font: NSFont.systemFont(ofSize: 11.0, weight: .bold)
                        ]
                    )
                }
                annBox.addSubview(actBtn)
            }
            
            y += annH + 12
        }

        // ----------------- CARDS POR PROVEDOR / GRUPO -----------------
        if quota.groups.isEmpty {
            let emptyH: CGFloat = 110
            let cardView = FlippedBox(frame: NSRect(x: 16, y: y, width: windowWidth - 32, height: emptyH))
            cardView.boxType = .custom
            cardView.fillColor = colorField1F
            cardView.borderColor = colorBorder
            cardView.borderWidth = 1
            cardView.cornerRadius = 8
            contentView.addSubview(cardView)
            
            let eTitle = NSTextField(labelWithString: "No Active Provider")
            eTitle.font = NSFont.systemFont(ofSize: 13, weight: .bold)
            eTitle.textColor = .white
            eTitle.frame = NSRect(x: 16, y: 14, width: cardView.frame.width - 32, height: 18)
            cardView.addSubview(eTitle)
            
            let eDesc = NSTextField(labelWithString: "No active AI sessions were found (Antigravity, Claude, ChatGPT, Cursor, Copilot). Configure an API key (Gemini, OpenAI, Claude) or access token:")
            eDesc.font = NSFont.systemFont(ofSize: 11, weight: .regular)
            eDesc.textColor = NSColor(white: 0.65, alpha: 1.0)
            eDesc.lineBreakMode = .byWordWrapping
            eDesc.frame = NSRect(x: 16, y: 38, width: cardView.frame.width - 32, height: 32)
            cardView.addSubview(eDesc)
            
            let openCfgBtn = NSButton(title: "Configure Providers", target: self, action: #selector(openSettings))
            openCfgBtn.isBordered = false
            openCfgBtn.wantsLayer = true
            openCfgBtn.layer?.backgroundColor = NSColor(srgbRed: 0x2A/255.0, green: 0x2A/255.0, blue: 0x30/255.0, alpha: 1.0).cgColor
            openCfgBtn.layer?.cornerRadius = 5
            openCfgBtn.frame = NSRect(x: 16, y: 76, width: 170, height: 22)
            openCfgBtn.attributedTitle = NSAttributedString(
                string: "⚙️ Configure Providers",
                attributes: [
                    .foregroundColor: NSColor(srgbRed: 0x00/255.0, green: 0xE6/255.0, blue: 0x99/255.0, alpha: 1.0),
                    .font: NSFont.systemFont(ofSize: 10.5, weight: .semibold)
                ]
            )
            cardView.addSubview(openCfgBtn)
            y += emptyH + 14
        } else {
            let customColors = QuotaManager.loadConfig().section_colors
            let amberColor = NSColor(srgbRed: 0xF5/255.0, green: 0xA6/255.0, blue: 0x23/255.0, alpha: 1.0)
            for g in quota.groups {
                let provKey = QuotaData.providerKey(groupName: g.name, provider: g.provider)
                let act = quota.resolvedActivity(for: provKey, group: g)
                let st = act?.status ?? "idle"
                let modelsLine = quota.antigravityModelsLine(for: g)
                let descH: CGFloat = (modelsLine != nil) ? 16 : 0
                let sessionLine = quota.cardSessionLine(for: g)
                let extraH: CGFloat = descH + ((sessionLine != nil) ? 18 : 0)

                let creditsExtraH: CGFloat = CGFloat(g.buckets.filter { $0.remaining_pct == 0 && ($0.ai_credits ?? 0) > 0 }.count * 18)
                let cardHeight = 44 + extraH + creditsExtraH + CGFloat(g.buckets.count * 44 + 6)
                let cardView = FlippedBox(frame: NSRect(x: 16, y: y, width: windowWidth - 32, height: cardHeight))
                cardView.boxType = .custom
                cardView.fillColor = colorField1F
                cardView.borderColor = (st == "waiting") ? amberColor.withAlphaComponent(0.55) : colorBorder
                cardView.borderWidth = 1
                cardView.cornerRadius = 8
                contentView.addSubview(cardView)
                
                let accentColor: NSColor
                let tagText: String
                let cleanGroupName: String
                switch provKey {
                case "claude_pro":
                    accentColor = PastelTheme.getColor(for: "claude_pro", in: customColors)
                    tagText = "CLAUDE"
                    cleanGroupName = "Claude"
                case "chatgpt_subscription":
                    accentColor = PastelTheme.getColor(for: "chatgpt_subscription", in: customColors)
                    tagText = "CHATGPT"
                    cleanGroupName = "ChatGPT"
                case "cursor":
                    accentColor = PastelTheme.getColor(for: "cursor", in: customColors)
                    tagText = "CURSOR"
                    cleanGroupName = "Cursor"
                case "github_copilot":
                    accentColor = PastelTheme.getColor(for: "github_copilot", in: customColors)
                    tagText = "COPILOT"
                    cleanGroupName = "Copilot"
                case "gemini":
                    accentColor = PastelTheme.getColor(for: "gemini", in: customColors)
                    tagText = "GEMINI"
                    cleanGroupName = "Google Gemini"
                case "openai":
                    accentColor = PastelTheme.getColor(for: "openai", in: customColors)
                    tagText = "OPENAI"
                    cleanGroupName = g.name
                case "anthropic":
                    accentColor = PastelTheme.getColor(for: "anthropic", in: customColors)
                    tagText = "ANTHROPIC"
                    cleanGroupName = g.name
                default:
                    accentColor = PastelTheme.getColor(for: "antigravity", in: customColors)
                    tagText = "ANTIGRAVITY"
                    cleanGroupName = g.name
                }
                cardView.toolTip = quota.formatActivityTooltip(name: cleanGroupName, act: act)
                
                // Group Tag (Top Right)
                let tagLabel = NSTextField(labelWithString: tagText)
                tagLabel.font = NSFont.systemFont(ofSize: 8.5, weight: .bold)
                tagLabel.textColor = accentColor
                tagLabel.sizeToFit()
                let tagX = cardView.frame.width - 14 - tagLabel.frame.width
                tagLabel.frame = NSRect(x: tagX, y: 13.5, width: tagLabel.frame.width, height: 14)
                cardView.addSubview(tagLabel)

                let midDot = NSTextField(labelWithString: "·")
                midDot.font = NSFont.systemFont(ofSize: 10.5, weight: .bold)
                midDot.textColor = NSColor(white: 0.40, alpha: 1.0)
                midDot.sizeToFit()
                let dotX = tagX - 5 - midDot.frame.width
                midDot.frame = NSRect(x: dotX, y: 11.5, width: midDot.frame.width, height: 15)
                cardView.addSubview(midDot)

                let statusDisplay = (st == "waiting") ? "Waiting" : ((st == "working") ? "Working" : "Idle")
                let statusLabel = NSTextField(labelWithString: statusDisplay)
                statusLabel.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
                statusLabel.textColor = (st == "waiting")
                    ? amberColor
                    : ((st == "working") ? NSColor(white: 0.90, alpha: 1.0) : NSColor(white: 0.50, alpha: 1.0))
                statusLabel.sizeToFit()
                let statusX = dotX - 5 - statusLabel.frame.width
                statusLabel.frame = NSRect(x: statusX, y: 12.0, width: statusLabel.frame.width, height: 15)
                cardView.addSubview(statusLabel)

                let glyphView = ActivityGlyphView(
                    frame: NSRect(x: statusX - 15, y: 13.5, width: 11, height: 11),
                    status: st,
                    accentColor: accentColor
                )
                cardView.addSubview(glyphView)

                // Group Title (Top Left)
                let gTitle = NSTextField(labelWithString: cleanGroupName)
                gTitle.font = NSFont.systemFont(ofSize: 12.5, weight: .bold)
                gTitle.textColor = NSColor(white: 0.95, alpha: 1.0)
                gTitle.lineBreakMode = .byTruncatingTail
                gTitle.frame = NSRect(x: 14, y: 12, width: max(100, glyphView.frame.minX - 20), height: 16)
                cardView.addSubview(gTitle)
                
                // Header Separator
                let hSep = NSBox(frame: NSRect(x: 14, y: 34, width: cardView.frame.width - 28, height: 1))
                hSep.boxType = .custom
                hSep.fillColor = colorSep
                hSep.borderColor = .clear
                cardView.addSubview(hSep)

                if let mLine = modelsLine {
                    let mLabel = NSTextField(labelWithString: mLine)
                    mLabel.font = NSFont.systemFont(ofSize: 9.5, weight: .regular)
                    mLabel.textColor = NSColor(white: 0.55, alpha: 1.0)
                    mLabel.lineBreakMode = .byTruncatingTail
                    mLabel.toolTip = mLine
                    mLabel.frame = NSRect(x: 14, y: 39, width: cardView.frame.width - 28, height: 14)
                    cardView.addSubview(mLabel)
                }

                if let sLine = sessionLine {
                    let sLabel = NSTextField(labelWithString: sLine.text)
                    sLabel.font = NSFont.systemFont(ofSize: 10.0, weight: .regular)
                    sLabel.textColor = (sLine.status == "waiting")
                        ? NSColor(srgbRed: 0xF5/255.0, green: 0xB8/255.0, blue: 0x4D/255.0, alpha: 1.0)
                        : NSColor(white: 0.65, alpha: 1.0)
                    sLabel.lineBreakMode = .byTruncatingTail
                    sLabel.frame = NSRect(x: 14, y: 40 + descH, width: cardView.frame.width - 28, height: 14)
                    cardView.addSubview(sLabel)
                }
                
                var cardY: CGFloat = 44 + extraH
                for (idx, b) in g.buckets.enumerated() {
                    if idx > 0 {
                        let sep = NSBox(frame: NSRect(x: 14, y: cardY - 5, width: cardView.frame.width - 28, height: 1))
                        sep.boxType = .custom
                        sep.fillColor = colorSep
                        sep.borderColor = .clear
                        cardView.addSubview(sep)
                        cardY += 4
                    }
                    
                    let bTitle = NSTextField(labelWithString: b.name)
                    bTitle.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
                    bTitle.textColor = .white
                    bTitle.frame = NSRect(x: 14, y: cardY, width: cardView.frame.width - 210, height: 16)
                    cardView.addSubview(bTitle)
                    
                    let isOutdated = (b.reset_in == "Outdated")
                    
                    if let reset = b.reset_in, !reset.isEmpty {
                        if isOutdated {
                            let signInBtn = NSButton(frame: NSRect(x: cardView.frame.width - 210, y: cardY + 1, width: 140, height: 15))
                            signInBtn.identifier = NSUserInterfaceItemIdentifier(provKey)
                            signInBtn.isBordered = false
                            signInBtn.target = self
                            signInBtn.action = #selector(handleOutdatedSignInClicked(_:))
                            let pStyle = NSMutableParagraphStyle()
                            pStyle.alignment = .right
                            signInBtn.attributedTitle = NSAttributedString(
                                string: "Outdated · sign in again",
                                attributes: [
                                    .foregroundColor: NSColor(srgbRed: 0xF5/255.0, green: 0xA6/255.0, blue: 0x23/255.0, alpha: 1.0),
                                    .font: NSFont.systemFont(ofSize: 9.5, weight: .semibold),
                                    .underlineStyle: NSUnderlineStyle.single.rawValue,
                                    .paragraphStyle: pStyle
                                ]
                            )
                            cardView.addSubview(signInBtn)
                        } else {
                            let resetText = reset == "Now" ? "Renews now" : (reset == "Active" ? "Active" : "Renews in \(reset)")
                            let resetLabel = NSTextField(labelWithString: resetText)
                            resetLabel.font = NSFont.systemFont(ofSize: 9.5, weight: .regular)
                            resetLabel.textColor = NSColor(white: 0.50, alpha: 1.0)
                            resetLabel.alignment = .right
                            resetLabel.frame = NSRect(x: cardView.frame.width - 210, y: cardY + 2, width: 140, height: 13)
                            cardView.addSubview(resetLabel)
                        }
                    }
                    
                    let valStr = isOutdated ? "--%" : "\(b.remaining_pct)%"
                    let bVal = NSTextField(labelWithString: valStr)
                    bVal.font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .bold)
                    if isOutdated {
                        bVal.textColor = NSColor(srgbRed: 0xF5/255.0, green: 0xA6/255.0, blue: 0x23/255.0, alpha: 0.8)
                    } else if b.remaining_pct >= 50 {
                        bVal.textColor = accentColor
                    } else if b.remaining_pct >= 20 {
                        bVal.textColor = NSColor(srgbRed: 0xF5/255.0, green: 0xA6/255.0, blue: 0x23/255.0, alpha: 1.0)
                    } else {
                        bVal.textColor = NSColor(srgbRed: 0xFF/255.0, green: 0x4D/255.0, blue: 0x4F/255.0, alpha: 1.0)
                    }
                    bVal.alignment = .right
                    bVal.frame = NSRect(x: cardView.frame.width - 66, y: cardY - 1, width: 52, height: 17)
                    cardView.addSubview(bVal)
                    
                    let barBg = NSBox(frame: NSRect(x: 14, y: cardY + 22, width: cardView.frame.width - 28, height: 6))
                    barBg.boxType = .custom
                    barBg.fillColor = colorTrack
                    barBg.borderColor = .clear
                    barBg.cornerRadius = 3
                    cardView.addSubview(barBg)
                    
                    if !isOutdated {
                        let fillWidth = max(CGFloat(barBg.frame.width) * CGFloat(b.remaining_pct) / 100.0, 4)
                        let barFill = NSBox(frame: NSRect(x: 14, y: cardY + 22, width: fillWidth, height: 6))
                        barFill.boxType = .custom
                        barFill.fillColor = bVal.textColor ?? NSColor.systemGreen
                        barFill.borderColor = .clear
                        barFill.cornerRadius = 3
                        cardView.addSubview(barFill)
                    }
                    
                    if !isOutdated && b.remaining_pct == 0, let credits = b.ai_credits, credits > 0 {
                        let nf = NumberFormatter()
                        nf.numberStyle = .decimal
                        let formatted = nf.string(from: NSNumber(value: credits)) ?? "\(credits)"
                        let creditsLabel = NSTextField(labelWithString: "AI Credits: \(formatted) available")
                        creditsLabel.font = NSFont.systemFont(ofSize: 10, weight: .semibold)
                        creditsLabel.textColor = NSColor(srgbRed: 0x67/255.0, green: 0xE8/255.0, blue: 0xF9/255.0, alpha: 1.0)
                        creditsLabel.frame = NSRect(x: 14, y: cardY + 32, width: cardView.frame.width - 28, height: 14)
                        cardView.addSubview(creditsLabel)
                        cardY += 54
                    } else {
                        cardY += 38
                    }
                }
                
                y += cardHeight + 14
            }
        }
        
        scrollView.documentView = contentView
        mainView.addSubview(scrollView)
        
        let btnBg = NSColor(srgbRed: 0xEE/255.0, green: 0xEE/255.0, blue: 0xF0/255.0, alpha: 1.0)
        let btnText = NSColor(srgbRed: 0x18/255.0, green: 0x18/255.0, blue: 0x18/255.0, alpha: 1.0)
        
        // ----------------- RODAPÉ (Linha 1: Botões com tamanho uniforme e distribuição igual) -----------------
        let footerY: CGFloat = 30
        let footerMargin: CGFloat = 16
        let footerGap: CGFloat = 8
        let totalBtnCount: CGFloat = 4
        let eachBtnW: CGFloat = floor((windowWidth - (footerMargin * 2) - (footerGap * (totalBtnCount - 1))) / totalBtnCount)
        
        let pStyle = NSMutableParagraphStyle()
        pStyle.alignment = .center
        
        // 1. Atualizar
        let refreshBtn = NSButton(title: "", target: self, action: #selector(refreshClicked))
        refreshBtn.isBordered = false
        refreshBtn.wantsLayer = true
        refreshBtn.layer?.backgroundColor = btnBg.cgColor
        refreshBtn.layer?.cornerRadius = 6
        refreshBtn.frame = NSRect(x: footerMargin, y: footerY, width: eachBtnW, height: 28)
        refreshBtn.keyEquivalent = "r"
        refreshBtn.keyEquivalentModifierMask = .command
        refreshBtn.imagePosition = .imageLeading
        refreshBtn.imageHugsTitle = true
        refreshBtn.attributedTitle = NSAttributedString(
            string: "Refresh",
            attributes: [
                .foregroundColor: btnText,
                .font: NSFont.systemFont(ofSize: 11.5, weight: .semibold),
                .paragraphStyle: pStyle
            ]
        )
        if let symbol = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "Refresh") {
            let config = NSImage.SymbolConfiguration(pointSize: 10, weight: .bold)
            if #available(macOS 12.0, *) {
                let tinted = config.applying(.init(paletteColors: [btnText]))
                refreshBtn.image = symbol.withSymbolConfiguration(tinted)
            } else {
                refreshBtn.image = symbol.withSymbolConfiguration(config)
            }
        }
        self.refreshBtn = refreshBtn
        mainView.addSubview(refreshBtn)
        
        // 2. Alternar Modo de Tela (HUD Bar)
        let hudBtn = NSButton(title: "", target: self, action: #selector(toggleModeClicked))
        hudBtn.isBordered = false
        hudBtn.wantsLayer = true
        hudBtn.layer?.backgroundColor = btnBg.cgColor
        hudBtn.layer?.cornerRadius = 6
        hudBtn.frame = NSRect(x: footerMargin + (eachBtnW + footerGap), y: footerY, width: eachBtnW, height: 28)
        hudBtn.keyEquivalent = "m"
        hudBtn.keyEquivalentModifierMask = .command
        hudBtn.imagePosition = .imageLeading
        hudBtn.imageHugsTitle = true
        hudBtn.toolTip = "Switch to HUD Bar Mode (Cmd+M)"
        hudBtn.attributedTitle = NSAttributedString(
            string: "HUD Bar",
            attributes: [
                .foregroundColor: btnText,
                .font: NSFont.systemFont(ofSize: 11.5, weight: .semibold),
                .paragraphStyle: pStyle
            ]
        )
        if let symbol = NSImage(systemSymbolName: "arrow.up.left.and.arrow.down.right", accessibilityDescription: "HUD Bar") {
            let config = NSImage.SymbolConfiguration(pointSize: 10, weight: .bold)
            if #available(macOS 12.0, *) {
                let tinted = config.applying(.init(paletteColors: [btnText]))
                hudBtn.image = symbol.withSymbolConfiguration(tinted)
            } else {
                hudBtn.image = symbol.withSymbolConfiguration(config)
            }
        }
        mainView.addSubview(hudBtn)
        
        // 3. Settings (⚙️)
        let settingsBtn = NSButton(title: "", target: self, action: #selector(openSettings))
        settingsBtn.isBordered = false
        settingsBtn.wantsLayer = true
        settingsBtn.layer?.backgroundColor = btnBg.cgColor
        settingsBtn.layer?.cornerRadius = 6
        settingsBtn.frame = NSRect(x: footerMargin + 2 * (eachBtnW + footerGap), y: footerY, width: eachBtnW, height: 28)
        settingsBtn.keyEquivalent = ","
        settingsBtn.keyEquivalentModifierMask = .command
        settingsBtn.imagePosition = .imageLeading
        settingsBtn.imageHugsTitle = true
        settingsBtn.toolTip = "Configure Providers & API Keys (Cmd+,)"
        settingsBtn.attributedTitle = NSAttributedString(
            string: "Settings",
            attributes: [
                .foregroundColor: btnText,
                .font: NSFont.systemFont(ofSize: 11.5, weight: .semibold),
                .paragraphStyle: pStyle
            ]
        )
        if let symbol = NSImage(systemSymbolName: "gearshape", accessibilityDescription: "Settings") {
            let config = NSImage.SymbolConfiguration(pointSize: 10, weight: .bold)
            if #available(macOS 12.0, *) {
                let tinted = config.applying(.init(paletteColors: [btnText]))
                settingsBtn.image = symbol.withSymbolConfiguration(tinted)
            } else {
                settingsBtn.image = symbol.withSymbolConfiguration(config)
            }
        }
        mainView.addSubview(settingsBtn)
        
        // 4. Botão '✕' Close (Encerra o aplicativo)
        let closeBtn = NSButton(title: "", target: self, action: #selector(closeClicked))
        closeBtn.isBordered = false
        closeBtn.wantsLayer = true
        closeBtn.layer?.backgroundColor = btnBg.cgColor
        closeBtn.layer?.cornerRadius = 6
        closeBtn.frame = NSRect(x: footerMargin + 3 * (eachBtnW + footerGap), y: footerY, width: eachBtnW, height: 28)
        closeBtn.keyEquivalent = "q"
        closeBtn.keyEquivalentModifierMask = .command
        closeBtn.imagePosition = .imageLeading
        closeBtn.imageHugsTitle = true
        closeBtn.toolTip = "Quit AI Gauge (Cmd+Q)"
        closeBtn.attributedTitle = NSAttributedString(
            string: "Close",
            attributes: [
                .foregroundColor: btnText,
                .font: NSFont.systemFont(ofSize: 11.5, weight: .semibold),
                .paragraphStyle: pStyle
            ]
        )
        if let symbol = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Close") {
            let config = NSImage.SymbolConfiguration(pointSize: 10, weight: .bold)
            if #available(macOS 12.0, *) {
                let tinted = config.applying(.init(paletteColors: [btnText]))
                closeBtn.image = symbol.withSymbolConfiguration(tinted)
            } else {
                closeBtn.image = symbol.withSymbolConfiguration(config)
            }
        }
        mainView.addSubview(closeBtn)
        
        // ----------------- RODAPÉ (Linha 2: Menção vh2c.com.br SEMPRE padrão) -----------------
        let brandBtn = NSButton(title: "", target: self, action: #selector(brandClicked))
        brandBtn.isBordered = false
        brandBtn.frame = NSRect(x: 14, y: 5, width: windowWidth - 28, height: 20)
        brandBtn.toolTip = "Support AI Gauge via Stripe Donation"
        brandBtn.attributedTitle = NSAttributedString(
            string: "Developed by vh2c.com.br",
            attributes: [
                .foregroundColor: NSColor(srgbRed: 0x9C/255.0, green: 0xA3/255.0, blue: 0xAF/255.0, alpha: 1.0),
                .font: NSFont.systemFont(ofSize: 11.5, weight: .medium)
            ]
        )
        mainView.addSubview(brandBtn)
        
        if isFirstLaunch {
            isFirstLaunch = false
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
        } else {
            // Evitar roubar foco da janela de configurações se o usuário estiver nela
            if settingsWindow == nil || settingsWindow?.isVisible == false {
                window.orderFront(nil)
            }
        }
    }
    
    static func findCodexBinary() -> Bool {
        let fm = FileManager.default
        let candidates = [
            "/opt/homebrew/bin/codex",
            "/usr/local/bin/codex",
            NSString(string: "~/.local/bin/codex").expandingTildeInPath
        ]
        return candidates.contains { fm.isExecutableFile(atPath: $0) }
    }

    @objc func handleOutdatedSignInClicked(_ sender: Any?) {
        let provKey = (sender as? NSButton)?.identifier?.rawValue ?? ""
        let alert = NSAlert()

        switch provKey {
        case "chatgpt_subscription":
            let hasChatGPTApp = FileManager.default.fileExists(atPath: "/Applications/ChatGPT.app")
            let hasCodexCli = AppDelegate.findCodexBinary()
            alert.messageText = "Renew ChatGPT / Codex Credentials"
            if hasCodexCli {
                alert.informativeText = "Your ChatGPT / Codex session has expired.\n\n• Click 'Sign in with Codex' to renew via Codex CLI (runs codex login).\n• Or open ChatGPT to sign in again, or paste a token in Settings.\n\nAfter signing in, click 'Refresh' in AI Gauge."
                alert.addButton(withTitle: "Sign in with Codex")
                alert.addButton(withTitle: hasChatGPTApp ? "Open ChatGPT App" : "Open ChatGPT.com")
                alert.addButton(withTitle: "OK")
                let resp = alert.runModal()
                if resp == .alertFirstButtonReturn {
                    let script = "tell application \"Terminal\" to do script \"codex login\" activate"
                    if let appleScript = NSAppleScript(source: script) {
                        var err: NSDictionary?
                        appleScript.executeAndReturnError(&err)
                    }
                } else if resp == .alertSecondButtonReturn {
                    if hasChatGPTApp {
                        NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications/ChatGPT.app"))
                    } else if let url = URL(string: "https://chatgpt.com") {
                        NSWorkspace.shared.open(url)
                    }
                }
            } else {
                alert.informativeText = "Your ChatGPT / Codex session has expired.\n\n• Open ChatGPT and sign in again, or paste a fresh access token in Settings.\n\nAfter signing in, click 'Refresh' in AI Gauge."
                alert.addButton(withTitle: hasChatGPTApp ? "Open ChatGPT App" : "Open ChatGPT.com")
                alert.addButton(withTitle: "Open Settings")
                alert.addButton(withTitle: "OK")
                let resp = alert.runModal()
                if resp == .alertFirstButtonReturn {
                    if hasChatGPTApp {
                        NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications/ChatGPT.app"))
                    } else if let url = URL(string: "https://chatgpt.com") {
                        NSWorkspace.shared.open(url)
                    }
                } else if resp == .alertSecondButtonReturn {
                    self.openSettings()
                }
            }

        case "claude_pro":
            alert.messageText = "Renew Claude Credentials"
            alert.informativeText = "Your Claude session has expired.\n\n• Claude Desktop: open Claude.app and send a message.\n• Claude Code CLI: click 'Sign in to Claude Code' (runs claude auth login --claudeai).\n\nAfter signing in, click 'Refresh' in AI Gauge."
            alert.addButton(withTitle: "Sign in to Claude Code")
            alert.addButton(withTitle: "Open Claude.ai")
            alert.addButton(withTitle: "OK")
            let resp = alert.runModal()
            if resp == .alertFirstButtonReturn {
                let script = "tell application \"Terminal\" to do script \"claude auth login --claudeai\" activate"
                if let appleScript = NSAppleScript(source: script) {
                    var err: NSDictionary?
                    appleScript.executeAndReturnError(&err)
                }
            } else if resp == .alertSecondButtonReturn {
                if let url = URL(string: "https://claude.ai") {
                    NSWorkspace.shared.open(url)
                }
            }

        case "cursor":
            let hasCursorApp = FileManager.default.fileExists(atPath: "/Applications/Cursor.app")
            alert.messageText = "Renew Cursor Credentials"
            alert.informativeText = "Your Cursor session has expired. Open Cursor IDE and sign in, or update your token in Settings, then click 'Refresh' in AI Gauge."
            alert.addButton(withTitle: hasCursorApp ? "Open Cursor" : "Open Settings")
            alert.addButton(withTitle: "OK")
            let resp = alert.runModal()
            if resp == .alertFirstButtonReturn {
                if hasCursorApp {
                    NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications/Cursor.app"))
                } else {
                    self.openSettings()
                }
            }

        case "github_copilot":
            alert.messageText = "Renew GitHub Copilot Credentials"
            alert.informativeText = "Your GitHub Copilot session has expired. Sign in again in VS Code or update your token in Settings, then click 'Refresh' in AI Gauge."
            alert.addButton(withTitle: "Open Settings")
            alert.addButton(withTitle: "OK")
            if alert.runModal() == .alertFirstButtonReturn {
                self.openSettings()
            }

        default:
            alert.messageText = "Renew AI Quota Credentials"
            alert.informativeText = "Credentials for this provider are out of date. Please sign in again or update your token in Settings, then click 'Refresh' in AI Gauge."
            alert.addButton(withTitle: "Open Settings")
            alert.addButton(withTitle: "OK")
            if alert.runModal() == .alertFirstButtonReturn {
                self.openSettings()
            }
        }
    }
    
    // MARK: - Settings Window
    @objc func openSettings() {
        if settingsWindow == nil {
            let w: CGFloat = 520
            let h: CGFloat = 660
            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: w, height: h),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            win.title = "Settings - AI Gauge"
            win.appearance = NSAppearance(named: .darkAqua)
            win.backgroundColor = NSColor(srgbRed: 0x18/255.0, green: 0x18/255.0, blue: 0x18/255.0, alpha: 1.0)
            win.isReleasedWhenClosed = false
            win.level = .floating // Permanece flutuando sobre a janela principal sem ser ocultada
            win.center()
            settingsWindow = win
        }
        
        guard let win = settingsWindow else { return }
        win.appearance = NSAppearance(named: .darkAqua)
        setupSettingsUI(in: win)
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    
    func setupSettingsUI(in win: NSWindow) {
        let cfg = QuotaManager.loadConfig()
        let providers = cfg.providers ?? [:]
        let hiddenSet = Set(cfg.hidden_hud_gauges ?? [])
        self.hudGaugeCheckboxes.removeAll()
        var currentColors = cfg.section_colors ?? PastelTheme.defaultColors
        self.selectedSectionColors = currentColors
        
        func addPastelPicker(providerKey: String, in parent: NSView) {
            let pickerW: CGFloat = 114
            let pickerX = cardW - pickerW - 8
            let labelX = pickerX - 38
            
            let lbl = NSTextField(labelWithString: "Color:")
            lbl.font = NSFont.systemFont(ofSize: 9.5, weight: .semibold)
            lbl.textColor = NSColor(white: 0.60, alpha: 1.0)
            lbl.frame = NSRect(x: labelX, y: 13, width: 36, height: 16)
            parent.addSubview(lbl)
            
            let curHex = currentColors[providerKey] ?? (PastelTheme.defaultColors[providerKey] ?? "#8FBCFF")
            let picker = PastelColorPickerView(
                frame: NSRect(x: pickerX, y: 12, width: pickerW, height: 18),
                selectedHex: curHex
            ) { [weak self] newHex in
                self?.selectedSectionColors[providerKey] = newHex
            }
            parent.addSubview(picker)
        }
        
        let colorBg18 = NSColor(srgbRed: 0x18/255.0, green: 0x18/255.0, blue: 0x18/255.0, alpha: 1.0)
        let colorCard = NSColor(srgbRed: 0x1E/255.0, green: 0x1E/255.0, blue: 0x22/255.0, alpha: 1.0)
        let colorBorder = NSColor(srgbRed: 0x2E/255.0, green: 0x2E/255.0, blue: 0x33/255.0, alpha: 1.0)
        let colorSep = NSColor(srgbRed: 0x28/255.0, green: 0x28/255.0, blue: 0x2E/255.0, alpha: 1.0)
        let claudeColor = NSColor(srgbRed: 0xD7/255.0, green: 0x8C/255.0, blue: 0x68/255.0, alpha: 1.0)
        
        let mainView = FlippedContentView(frame: win.contentView!.bounds)
        mainView.wantsLayer = true
        mainView.layer?.backgroundColor = colorBg18.cgColor
        win.contentView = mainView
        
        let winW = win.contentView!.bounds.width
        let winH = win.contentView!.bounds.height
        
        let headerH: CGFloat = 62
        let footerH: CGFloat = 56
        
        // ----------------- HEADER FIXO NO TOPO -----------------
        let headerView = FlippedContentView(frame: NSRect(x: 0, y: 0, width: winW, height: headerH))
        let titleLabel = NSTextField(labelWithString: "⚙️ AI Providers & Gauge Selection")
        titleLabel.font = NSFont.systemFont(ofSize: 15, weight: .bold)
        titleLabel.textColor = .white
        titleLabel.frame = NSRect(x: 18, y: 12, width: winW - 36, height: 20)
        headerView.addSubview(titleLabel)
        
        let subLabel = NSTextField(labelWithString: "Enable providers and select which Gauges appear in the HUD Side Bar:")
        subLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        subLabel.textColor = NSColor(white: 0.65, alpha: 1.0)
        subLabel.frame = NSRect(x: 18, y: 34, width: winW - 36, height: 16)
        headerView.addSubview(subLabel)
        
        let headerDiv = NSBox(frame: NSRect(x: 18, y: headerH - 1, width: winW - 36, height: 1))
        headerDiv.boxType = .custom
        headerDiv.fillColor = colorSep
        headerDiv.borderColor = .clear
        headerView.addSubview(headerDiv)
        mainView.addSubview(headerView)
        
        // ----------------- SCROLL VIEW DE CARDS -----------------
        let scrollY = headerH
        let scrollH = winH - headerH - footerH
        let cardW = winW - 36
        
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: scrollY, width: winW, height: scrollH))
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        scrollView.autohidesScrollers = true
        
        let scrollContent = FlippedContentView(frame: NSRect(x: 0, y: 0, width: winW, height: 1100))
        
        var cy: CGFloat = 12.0

        // 0a. Startup Card
        let startupCardH: CGFloat = 58
        let startupCard = FlippedBox(frame: NSRect(x: 18, y: cy, width: cardW, height: startupCardH))
        startupCard.boxType = .custom
        startupCard.fillColor = colorCard
        startupCard.borderColor = colorBorder
        startupCard.borderWidth = 1
        startupCard.cornerRadius = 8
        scrollContent.addSubview(startupCard)

        let startupTitle = NSTextField(labelWithString: "Startup")
        startupTitle.font = NSFont.systemFont(ofSize: 12.5, weight: .bold)
        startupTitle.textColor = .white
        startupTitle.frame = NSRect(x: 14, y: 10, width: cardW - 28, height: 16)
        startupCard.addSubview(startupTitle)

        let launchLoginBtn = ContrastCheckbox(frame: NSRect(x: 14, y: 31, width: cardW - 28, height: 18))
        launchLoginBtn.state = (cfg.launch_at_login ?? true) ? .on : .off
        launchLoginBtn.attributedTitle = NSAttributedString(
            string: "Open AI Gauge automatically when you log in",
            attributes: [
                .foregroundColor: NSColor(white: 0.92, alpha: 1.0),
                .font: NSFont.systemFont(ofSize: 11, weight: .medium)
            ]
        )
        startupCard.addSubview(launchLoginBtn)
        self.launchAtLoginCheck = launchLoginBtn

        cy += startupCardH + 12

        // 0. HUD Auto-Hide Behavior Card
        let hudCardH: CGFloat = 82
        let hudCard = FlippedBox(frame: NSRect(x: 18, y: cy, width: cardW, height: hudCardH))
        hudCard.boxType = .custom
        hudCard.fillColor = colorCard
        hudCard.borderColor = colorBorder
        hudCard.borderWidth = 1
        hudCard.cornerRadius = 8
        scrollContent.addSubview(hudCard)

        let hudCardTitle = NSTextField(labelWithString: "HUD Side Bar Behavior")
        hudCardTitle.font = NSFont.systemFont(ofSize: 12.5, weight: .bold)
        hudCardTitle.textColor = .white
        hudCardTitle.frame = NSRect(x: 14, y: 10, width: cardW - 28, height: 16)
        hudCard.addSubview(hudCardTitle)

        let autoHideBtn = ContrastCheckbox(frame: NSRect(x: 14, y: 31, width: cardW - 28, height: 18))
        autoHideBtn.state = (cfg.hud_auto_hide == true) ? .on : .off
        autoHideBtn.target = self
        autoHideBtn.action = #selector(hudAutoHideChanged(_:))
        autoHideBtn.attributedTitle = NSAttributedString(
            string: "Auto-hide HUD when all AI agents are idle",
            attributes: [
                .foregroundColor: NSColor(white: 0.92, alpha: 1.0),
                .font: NSFont.systemFont(ofSize: 11, weight: .medium)
            ]
        )
        hudCard.addSubview(autoHideBtn)
        self.hudAutoHideCheck = autoHideBtn

        let showOnActBtn = ContrastCheckbox(frame: NSRect(x: 32, y: 54, width: cardW - 46, height: 18))
        showOnActBtn.state = (cfg.hud_show_on_activity ?? true) ? .on : .off
        showOnActBtn.isEnabled = (autoHideBtn.state == .on)
        showOnActBtn.alphaValue = (autoHideBtn.state == .on) ? 1.0 : 0.45
        showOnActBtn.attributedTitle = NSAttributedString(
            string: "Show HUD automatically while an agent is working or waiting",
            attributes: [
                .foregroundColor: NSColor(white: 0.80, alpha: 1.0),
                .font: NSFont.systemFont(ofSize: 10.5, weight: .regular)
            ]
        )
        hudCard.addSubview(showOnActBtn)
        self.hudShowOnActivityCheck = showOnActBtn

        cy += hudCardH + 12
        
        func createHudSectionLabel(y: CGFloat, in parent: NSView) -> CGFloat {
            let sep = NSBox(frame: NSRect(x: 14, y: y, width: cardW - 28, height: 1))
            sep.boxType = .custom
            sep.fillColor = colorSep
            sep.borderColor = .clear
            parent.addSubview(sep)
            
            let lbl = NSTextField(labelWithString: "Gauges in HUD Side Bar:")
            lbl.font = NSFont.systemFont(ofSize: 10, weight: .semibold)
            lbl.textColor = NSColor(white: 0.55, alpha: 1.0)
            lbl.frame = NSRect(x: 14, y: y + 6, width: cardW - 28, height: 14)
            parent.addSubview(lbl)
            return y + 24
        }
        
        func addCheckbox(id: String, title: String, frame: NSRect, in parent: NSView) {
            let btn = ContrastCheckbox(frame: frame)
            btn.attributedTitle = NSAttributedString(
                string: title,
                attributes: [
                    .foregroundColor: NSColor(white: 0.92, alpha: 1.0),
                    .font: NSFont.systemFont(ofSize: 10.5, weight: .medium)
                ]
            )
            btn.state = hiddenSet.contains(id) ? .off : .on
            parent.addSubview(btn)
            self.hudGaugeCheckboxes[id] = btn
        }
        
        let colW = (cardW - 36) / 2.0
        
        // 1. Antigravity IDE Card
        var antiOptions: [(id: String, title: String)] = []
        var seenAntiIds = Set<String>()
        if let qGroups = self.latestQuota?.groups {
            for g in qGroups where QuotaData.providerKey(groupName: g.name, provider: g.provider) == "antigravity" {
                let lowerG = g.name.lowercased()
                let modelPrefix: String
                if lowerG.contains("claude") || lowerG.contains("gpt") {
                    modelPrefix = "Claude / GPT"
                } else if lowerG.contains("argon") {
                    modelPrefix = "Argon"
                } else if lowerG.contains("gemini") {
                    modelPrefix = "Gemini"
                } else {
                    modelPrefix = g.name
                }
                for b in g.buckets {
                    guard let bid = b.id, !bid.isEmpty, !seenAntiIds.contains(bid) else { continue }
                    seenAntiIds.insert(bid)
                    let lowerB = b.name.lowercased()
                    let lowerId = bid.lowercased()
                    let windowSuffix: String
                    if lowerB.contains("five") || lowerB.contains("5") || lowerId.contains("5h") {
                        windowSuffix = "(5h)"
                    } else if lowerB.contains("weekly") || lowerId.contains("weekly") {
                        windowSuffix = "Weekly"
                    } else {
                        windowSuffix = b.name
                    }
                    antiOptions.append((id: bid, title: "\(modelPrefix) \(windowSuffix)"))
                }
            }
        }
        if antiOptions.isEmpty {
            antiOptions = [
                ("gemini-weekly", "Gemini Weekly"),
                ("gemini-5h", "Gemini (5h)"),
                ("3p-weekly", "Claude / GPT Weekly"),
                ("3p-5h", "Claude / GPT (5h)")
            ]
        }
        let antiRows = max(1, (antiOptions.count + 1) / 2)
        let antiCardH: CGFloat = CGFloat(84 + antiRows * 22)
        let antiCard = FlippedBox(frame: NSRect(x: 18, y: cy, width: cardW, height: antiCardH))
        antiCard.boxType = .custom
        antiCard.fillColor = colorCard
        antiCard.borderColor = colorBorder
        antiCard.borderWidth = 1
        antiCard.cornerRadius = 8
        scrollContent.addSubview(antiCard)
        
        let antiCfg = providers["antigravity"]
        let antiBtn = ContrastCheckbox(frame: NSRect(x: 14, y: 12, width: cardW - 225, height: 20))
        antiBtn.state = (antiCfg?.enabled ?? true) ? .on : .off
        antiBtn.attributedTitle = NSAttributedString(
            string: "Antigravity",
            attributes: [
                .foregroundColor: NSColor.white,
                .font: NSFont.systemFont(ofSize: 12.5, weight: .bold)
            ]
        )
        antiCard.addSubview(antiBtn)
        self.antigravityCheck = antiBtn
        addPastelPicker(providerKey: "antigravity", in: antiCard)
        
        let antiDesc = NSTextField(labelWithString: "Detects quotas from the running IDE, or via a headless probe when it is closed.")
        antiDesc.font = NSFont.systemFont(ofSize: 10.5, weight: .regular)
        antiDesc.textColor = NSColor(white: 0.55, alpha: 1.0)
        antiDesc.frame = NSRect(x: 36, y: 34, width: cardW - 50, height: 15)
        antiCard.addSubview(antiDesc)
        
        let antiHudY = createHudSectionLabel(y: 54, in: antiCard)
        for (idx, opt) in antiOptions.enumerated() {
            let col = idx % 2
            let row = idx / 2
            addCheckbox(
                id: opt.id,
                title: opt.title,
                frame: NSRect(x: 14 + CGFloat(col) * colW, y: antiHudY + CGFloat(row * 22), width: colW, height: 18),
                in: antiCard
            )
        }
        
        cy += antiCardH + 12
        
        // 2. Claude Pro Card (#D78C68)
        let claudeCardH: CGFloat = 154
        let claudeCard = FlippedBox(frame: NSRect(x: 18, y: cy, width: cardW, height: claudeCardH))
        claudeCard.boxType = .custom
        claudeCard.fillColor = colorCard
        claudeCard.borderColor = colorBorder
        claudeCard.borderWidth = 1
        claudeCard.cornerRadius = 8
        scrollContent.addSubview(claudeCard)
        
        let claudeCfg = providers["claude_pro"]
        let claudeBtn = ContrastCheckbox(frame: NSRect(x: 14, y: 12, width: cardW - 225, height: 20))
        claudeBtn.state = (claudeCfg?.enabled ?? true) ? .on : .off
        claudeBtn.attributedTitle = NSAttributedString(
            string: "Claude",
            attributes: [
                .foregroundColor: NSColor.white,
                .font: NSFont.systemFont(ofSize: 12.5, weight: .bold)
            ]
        )
        claudeCard.addSubview(claudeBtn)
        self.claudeProCheck = claudeBtn
        addPastelPicker(providerKey: "claude_pro", in: claudeCard)
        
        let hasSession = QuotaManager.hasActiveClaudeProSession(latestQuota: self.latestQuota)
        let statusMsg = hasSession
            ? "✓ Active Claude session detected (Claude Code / Desktop)"
            : "ℹ️ No active Claude session. Sign in with /login or paste a token:"
        let claudeStatus = NSTextField(labelWithString: statusMsg)
        claudeStatus.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        claudeStatus.textColor = hasSession ? claudeColor : NSColor(srgbRed: 0xF5/255.0, green: 0xA6/255.0, blue: 0x23/255.0, alpha: 1.0)
        claudeStatus.frame = NSRect(x: 36, y: 34, width: cardW - 50, height: 15)
        claudeCard.addSubview(claudeStatus)
        self.claudeProStatusLabel = claudeStatus
        
        let claudeToken = makeCenteredDarkSecureField(
            frame: NSRect(x: 14, y: 52, width: cardW - 28, height: 32),
            placeholder: hasSession ? "OAuth token managed automatically" : "Claude OAuth Token (sk-ant-oat01-...)",
            value: claudeCfg?.token ?? ""
        )
        claudeCard.addSubview(claudeToken)
        self.claudeProTokenField = claudeToken
        
        let claudeHudY = createHudSectionLabel(y: 92, in: claudeCard)
        addCheckbox(id: "claude-pro-5h", title: "5-Hour Window (5h)", frame: NSRect(x: 14, y: claudeHudY, width: colW, height: 18), in: claudeCard)
        addCheckbox(id: "claude-pro-7d", title: "Weekly Quota (7 days)", frame: NSRect(x: 14 + colW, y: claudeHudY, width: colW, height: 18), in: claudeCard)
        
        cy += claudeCardH + 12
        
        // 3. ChatGPT Plus / Pro Card (#10A37F)
        let chatgptCardH: CGFloat = 154
        let chatgptCard = FlippedBox(frame: NSRect(x: 18, y: cy, width: cardW, height: chatgptCardH))
        chatgptCard.boxType = .custom
        chatgptCard.fillColor = colorCard
        chatgptCard.borderColor = colorBorder
        chatgptCard.borderWidth = 1
        chatgptCard.cornerRadius = 8
        scrollContent.addSubview(chatgptCard)
        
        let chatgptCfg = providers["chatgpt_subscription"]
        let chatgptBtn = ContrastCheckbox(frame: NSRect(x: 14, y: 12, width: cardW - 225, height: 20))
        chatgptBtn.state = (chatgptCfg?.enabled ?? true) ? .on : .off
        chatgptBtn.attributedTitle = NSAttributedString(
            string: "ChatGPT",
            attributes: [
                .foregroundColor: NSColor.white,
                .font: NSFont.systemFont(ofSize: 12.5, weight: .bold)
            ]
        )
        chatgptCard.addSubview(chatgptBtn)
        self.chatgptCheck = chatgptBtn
        addPastelPicker(providerKey: "chatgpt_subscription", in: chatgptCard)
        
        let hasGptKeychain = QuotaManager.hasChatGPTKeychainSession()
        let gptStatusMsg = hasGptKeychain
            ? "✓ Active session detected (ChatGPT App / Codex)"
            : "ℹ️ Track the GPT-4o window and weekly o1 quota:"
        let gptStatus = NSTextField(labelWithString: gptStatusMsg)
        gptStatus.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        gptStatus.textColor = hasGptKeychain ? NSColor(srgbRed: 0x10/255.0, green: 0xA3/255.0, blue: 0x7F/255.0, alpha: 1.0) : NSColor(srgbRed: 0xF5/255.0, green: 0xA6/255.0, blue: 0x23/255.0, alpha: 1.0)
        gptStatus.frame = NSRect(x: 36, y: 34, width: cardW - 50, height: 15)
        chatgptCard.addSubview(gptStatus)
        self.chatgptStatusLabel = gptStatus
        
        let chatgptToken = makeCenteredDarkSecureField(
            frame: NSRect(x: 14, y: 52, width: cardW - 28, height: 32),
            placeholder: hasGptKeychain ? "Token managed automatically" : "ChatGPT Access Token / Session Token",
            value: chatgptCfg?.token ?? ""
        )
        chatgptCard.addSubview(chatgptToken)
        self.chatgptTokenField = chatgptToken
        
        let gptHudY = createHudSectionLabel(y: 92, in: chatgptCard)
        addCheckbox(id: "chatgpt-4o-3h", title: "GPT-4o (3h Window)", frame: NSRect(x: 14, y: gptHudY, width: colW, height: 18), in: chatgptCard)
        addCheckbox(id: "chatgpt-o1-weekly", title: "o1 Reasoning (Weekly)", frame: NSRect(x: 14 + colW, y: gptHudY, width: colW, height: 18), in: chatgptCard)
        
        cy += chatgptCardH + 12
        
        // 4. Cursor IDE Card
        let cursorCardH: CGFloat = 138
        let cursorCard = FlippedBox(frame: NSRect(x: 18, y: cy, width: cardW, height: cursorCardH))
        cursorCard.boxType = .custom
        cursorCard.fillColor = colorCard
        cursorCard.borderColor = colorBorder
        cursorCard.borderWidth = 1
        cursorCard.cornerRadius = 8
        scrollContent.addSubview(cursorCard)
        
        let cursorCfg = providers["cursor"]
        let cursorBtn = ContrastCheckbox(frame: NSRect(x: 14, y: 12, width: cardW - 225, height: 20))
        cursorBtn.state = (cursorCfg?.enabled ?? true) ? .on : .off
        cursorBtn.attributedTitle = NSAttributedString(
            string: "Cursor",
            attributes: [
                .foregroundColor: NSColor.white,
                .font: NSFont.systemFont(ofSize: 12.5, weight: .bold)
            ]
        )
        cursorCard.addSubview(cursorBtn)
        self.cursorCheck = cursorBtn
        addPastelPicker(providerKey: "cursor", in: cursorCard)
        
        let hasCursor = QuotaManager.hasCursor()
        let cursorStatus = NSTextField(labelWithString: hasCursor ? "✓ Cursor editor detected on this Mac (Claude 3.5 & GPT-4o)" : "ℹ️ Monthly Fast Requests quota of the Pro plan:")
        cursorStatus.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        cursorStatus.textColor = hasCursor ? NSColor(srgbRed: 0xA8/255.0, green: 0x55/255.0, blue: 0xF7/255.0, alpha: 1.0) : NSColor(white: 0.6, alpha: 1.0)
        cursorStatus.frame = NSRect(x: 36, y: 34, width: cardW - 50, height: 15)
        cursorCard.addSubview(cursorStatus)
        
        let cursorToken = makeCenteredDarkSecureField(
            frame: NSRect(x: 14, y: 52, width: cardW - 28, height: 32),
            placeholder: "Cursor Session Token (optional if signed in to Cursor)",
            value: cursorCfg?.token ?? ""
        )
        cursorCard.addSubview(cursorToken)
        self.cursorTokenField = cursorToken
        
        let cursorHudY = createHudSectionLabel(y: 92, in: cursorCard)
        addCheckbox(id: "cursor-fast-requests", title: "Fast Requests", frame: NSRect(x: 14, y: cursorHudY, width: colW, height: 18), in: cursorCard)
        addCheckbox(id: "cursor-monthly-cycle", title: "Monthly Cycle", frame: NSRect(x: 14 + colW, y: cursorHudY, width: colW, height: 18), in: cursorCard)
        
        cy += cursorCardH + 12
        
        // 5. GitHub Copilot (VS Code) Card
        let copilotCardH: CGFloat = 138
        let copilotCard = FlippedBox(frame: NSRect(x: 18, y: cy, width: cardW, height: copilotCardH))
        copilotCard.boxType = .custom
        copilotCard.fillColor = colorCard
        copilotCard.borderColor = colorBorder
        copilotCard.borderWidth = 1
        copilotCard.cornerRadius = 8
        scrollContent.addSubview(copilotCard)
        
        let copilotCfg = providers["github_copilot"]
        let copilotBtn = ContrastCheckbox(frame: NSRect(x: 14, y: 12, width: cardW - 225, height: 20))
        copilotBtn.state = (copilotCfg?.enabled ?? true) ? .on : .off
        copilotBtn.attributedTitle = NSAttributedString(
            string: "Copilot",
            attributes: [
                .foregroundColor: NSColor.white,
                .font: NSFont.systemFont(ofSize: 12.5, weight: .bold)
            ]
        )
        copilotCard.addSubview(copilotBtn)
        self.copilotCheck = copilotBtn
        addPastelPicker(providerKey: "github_copilot", in: copilotCard)
        
        let hasCopilot = QuotaManager.hasCopilot()
        let copilotStatus = NSTextField(labelWithString: hasCopilot ? "✓ Visual Studio Code & Copilot detected on this Mac" : "ℹ️ VS Code Copilot Chat and Code Completions:")
        copilotStatus.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        copilotStatus.textColor = hasCopilot ? NSColor(srgbRed: 0xFF/255.0, green: 0x52/255.0, blue: 0x65/255.0, alpha: 1.0) : NSColor(white: 0.6, alpha: 1.0)
        copilotStatus.frame = NSRect(x: 36, y: 34, width: cardW - 50, height: 15)
        copilotCard.addSubview(copilotStatus)
        
        let copilotToken = makeCenteredDarkSecureField(
            frame: NSRect(x: 14, y: 52, width: cardW - 28, height: 32),
            placeholder: "GitHub Personal Access Token (opcional)",
            value: copilotCfg?.token ?? ""
        )
        copilotCard.addSubview(copilotToken)
        self.copilotTokenField = copilotToken
        
        let copilotHudY = createHudSectionLabel(y: 92, in: copilotCard)
        addCheckbox(id: "copilot-chat-limit", title: "Copilot Chat Limits", frame: NSRect(x: 14, y: copilotHudY, width: colW, height: 18), in: copilotCard)
        addCheckbox(id: "copilot-completions-rate", title: "Completions Rate Limits", frame: NSRect(x: 14 + colW, y: copilotHudY, width: colW, height: 18), in: copilotCard)
        
        cy += copilotCardH + 12
        
        // 4. Google Gemini API Card
        let geminiCardH: CGFloat = 196
        let geminiCard = FlippedBox(frame: NSRect(x: 18, y: cy, width: cardW, height: geminiCardH))
        geminiCard.boxType = .custom
        geminiCard.fillColor = colorCard
        geminiCard.borderColor = colorBorder
        geminiCard.borderWidth = 1
        geminiCard.cornerRadius = 8
        scrollContent.addSubview(geminiCard)
        
        let geminiCfg = providers["gemini"]
        let geminiBtn = ContrastCheckbox(frame: NSRect(x: 14, y: 12, width: cardW - 225, height: 20))
        geminiBtn.state = (geminiCfg?.enabled ?? false) ? .on : .off
        geminiBtn.attributedTitle = NSAttributedString(
            string: "Google Gemini",
            attributes: [
                .foregroundColor: NSColor.white,
                .font: NSFont.systemFont(ofSize: 12.5, weight: .bold)
            ]
        )
        geminiCard.addSubview(geminiBtn)
        self.geminiCheck = geminiBtn
        addPastelPicker(providerKey: "gemini", in: geminiCard)
        
        let geminiHint = NSTextField(labelWithString: "💡 Google AI Studio keys start with AQ. or AIzaSy...")
        geminiHint.font = NSFont.systemFont(ofSize: 10.5, weight: .regular)
        geminiHint.textColor = NSColor(white: 0.55, alpha: 1.0)
        geminiHint.frame = NSRect(x: 36, y: 34, width: cardW - 50, height: 15)
        geminiCard.addSubview(geminiHint)
        
        let fieldW: CGFloat = cardW - 28 - 92
        let geminiField = makeCenteredDarkSecureField(
            frame: NSRect(x: 14, y: 52, width: fieldW, height: 34),
            placeholder: "Gemini API Key (AQ. or AIzaSy...)",
            value: geminiCfg?.api_key ?? ""
        )
        geminiField.delegate = self
        geminiCard.addSubview(geminiField)
        self.geminiKeyField = geminiField
        
        let testBtn = NSButton(title: "Test", target: self, action: #selector(testGeminiKeyClicked))
        testBtn.isBordered = false
        testBtn.wantsLayer = true
        testBtn.layer?.backgroundColor = NSColor(srgbRed: 0x2A/255.0, green: 0x2A/255.0, blue: 0x30/255.0, alpha: 1.0).cgColor
        testBtn.layer?.cornerRadius = 6
        testBtn.frame = NSRect(x: 14 + fieldW + 8, y: 52, width: 84, height: 34)
        testBtn.attributedTitle = NSAttributedString(
            string: "Test",
            attributes: [
                .foregroundColor: NSColor.white,
                .font: NSFont.systemFont(ofSize: 11.5, weight: .semibold)
            ]
        )
        geminiCard.addSubview(testBtn)
        self.geminiTestBtn = testBtn
        
        self.validatedApiKeys["gemini"] = (geminiCfg?.api_key_ok == true) && !(geminiCfg?.api_key ?? "").isEmpty
        if self.validatedApiKeys["gemini"] == true {
            self.testedApiKeyValues["gemini"] = geminiCfg?.api_key ?? ""
        } else {
            self.testedApiKeyValues["gemini"] = ""
        }

        let gemOkInit = self.validatedApiKeys["gemini"] == true
        let statusLabel = NSTextField(labelWithString: gemOkInit ? "✓ OK — Valid API Key" : "")
        statusLabel.font = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
        statusLabel.textColor = gemOkInit
            ? NSColor(srgbRed: 0x00/255.0, green: 0xE6/255.0, blue: 0x99/255.0, alpha: 1.0)
            : NSColor(white: 0.60, alpha: 1.0)
        statusLabel.frame = NSRect(x: 14, y: 92, width: cardW - 28, height: 16)
        geminiCard.addSubview(statusLabel)
        self.geminiStatusLabel = statusLabel
        if gemOkInit {
            testBtn.layer?.backgroundColor = NSColor(srgbRed: 0x10/255.0, green: 0x3A/255.0, blue: 0x2A/255.0, alpha: 1.0).cgColor
            testBtn.attributedTitle = NSAttributedString(
                string: "✓ OK",
                attributes: [
                    .foregroundColor: NSColor(srgbRed: 0x00/255.0, green: 0xE6/255.0, blue: 0x99/255.0, alpha: 1.0),
                    .font: NSFont.systemFont(ofSize: 11.5, weight: .bold)
                ]
            )
        }
        
        let geminiLink = NSButton(title: "", target: self, action: #selector(openAiStudioLink))
        geminiLink.isBordered = false
        geminiLink.frame = NSRect(x: 14, y: 112, width: cardW - 28, height: 18)
        geminiLink.attributedTitle = NSAttributedString(
            string: "Get a Free Key at Google AI Studio (aistudio.google.com) ↗",
            attributes: [
                .foregroundColor: NSColor(srgbRed: 0x38/255.0, green: 0xBD/255.0, blue: 0xF8/255.0, alpha: 1.0),
                .font: NSFont.systemFont(ofSize: 10.5, weight: .regular)
            ]
        )
        geminiCard.addSubview(geminiLink)
        
        let geminiHudY = createHudSectionLabel(y: 136, in: geminiCard)
        let gColW = (cardW - 36) / 3.0
        addCheckbox(id: "gemini-flash-rpm", title: "Flash RPM", frame: NSRect(x: 14, y: geminiHudY, width: gColW, height: 18), in: geminiCard)
        addCheckbox(id: "gemini-pro-rpm", title: "Pro RPM", frame: NSRect(x: 14 + gColW, y: geminiHudY, width: gColW, height: 18), in: geminiCard)
        addCheckbox(id: "gemini-key-status", title: "Key Status", frame: NSRect(x: 14 + gColW * 2, y: geminiHudY, width: gColW, height: 18), in: geminiCard)
        
        cy += geminiCardH + 12
        
        // 5. OpenAI Card
        let openCardH: CGFloat = 148
        let openCard = FlippedBox(frame: NSRect(x: 18, y: cy, width: cardW, height: openCardH))
        openCard.boxType = .custom
        openCard.fillColor = colorCard
        openCard.borderColor = colorBorder
        openCard.borderWidth = 1
        openCard.cornerRadius = 8
        scrollContent.addSubview(openCard)
        
        let openCfg = providers["openai"]
        let openBtn = ContrastCheckbox(frame: NSRect(x: 14, y: 12, width: cardW - 225, height: 20))
        openBtn.state = (openCfg?.enabled ?? false) ? .on : .off
        openBtn.attributedTitle = NSAttributedString(
            string: "OpenAI",
            attributes: [
                .foregroundColor: NSColor.white,
                .font: NSFont.systemFont(ofSize: 12.5, weight: .bold)
            ]
        )
        openCard.addSubview(openBtn)
        self.openaiCheck = openBtn
        addPastelPicker(providerKey: "openai", in: openCard)

        let openHint = NSTextField(labelWithString: "💡 OpenAI API keys start with sk-...")
        openHint.font = NSFont.systemFont(ofSize: 10.5, weight: .regular)
        openHint.textColor = NSColor(white: 0.55, alpha: 1.0)
        openHint.frame = NSRect(x: 36, y: 34, width: cardW - 50, height: 15)
        openCard.addSubview(openHint)
        
        let openField = makeCenteredDarkSecureField(
            frame: NSRect(x: 14, y: 52, width: fieldW, height: 34),
            placeholder: "OpenAI API Key (sk-...)",
            value: openCfg?.api_key ?? ""
        )
        openField.delegate = self
        openCard.addSubview(openField)
        self.openaiKeyField = openField

        self.validatedApiKeys["openai"] = (openCfg?.api_key_ok == true) && !(openCfg?.api_key ?? "").isEmpty
        if self.validatedApiKeys["openai"] == true {
            self.testedApiKeyValues["openai"] = openCfg?.api_key ?? ""
        } else {
            self.testedApiKeyValues["openai"] = ""
        }
        let openOkInit = self.validatedApiKeys["openai"] == true

        let openTestBtn = NSButton(title: openOkInit ? "✓ OK" : "Test", target: self, action: #selector(testOpenAIKeyClicked))
        openTestBtn.isBordered = false
        openTestBtn.wantsLayer = true
        openTestBtn.layer?.backgroundColor = openOkInit
            ? NSColor(srgbRed: 0x10/255.0, green: 0x3A/255.0, blue: 0x2A/255.0, alpha: 1.0).cgColor
            : NSColor(srgbRed: 0x2A/255.0, green: 0x2A/255.0, blue: 0x30/255.0, alpha: 1.0).cgColor
        openTestBtn.layer?.cornerRadius = 6
        openTestBtn.frame = NSRect(x: 14 + fieldW + 8, y: 52, width: 84, height: 34)
        openTestBtn.attributedTitle = NSAttributedString(
            string: openOkInit ? "✓ OK" : "Test",
            attributes: [
                .foregroundColor: openOkInit ? NSColor(srgbRed: 0x00/255.0, green: 0xE6/255.0, blue: 0x99/255.0, alpha: 1.0) : NSColor.white,
                .font: NSFont.systemFont(ofSize: 11.5, weight: .semibold)
            ]
        )
        openCard.addSubview(openTestBtn)
        self.openaiTestBtn = openTestBtn

        let openStatus = NSTextField(labelWithString: openOkInit ? "✓ OK — Valid API Key" : "")
        openStatus.font = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
        openStatus.textColor = openOkInit
            ? NSColor(srgbRed: 0x00/255.0, green: 0xE6/255.0, blue: 0x99/255.0, alpha: 1.0)
            : NSColor(white: 0.60, alpha: 1.0)
        openStatus.frame = NSRect(x: 14, y: 92, width: cardW - 28, height: 16)
        openCard.addSubview(openStatus)
        self.openaiStatusLabel = openStatus

        let openLink = NSButton(title: "", target: self, action: #selector(openOpenAILink))
        openLink.isBordered = false
        openLink.frame = NSRect(x: 14, y: 114, width: cardW - 28, height: 18)
        openLink.attributedTitle = NSAttributedString(
            string: "Get OpenAI API Key (platform.openai.com/api-keys) ↗",
            attributes: [
                .foregroundColor: NSColor(srgbRed: 0x38/255.0, green: 0xBD/255.0, blue: 0xF8/255.0, alpha: 1.0),
                .font: NSFont.systemFont(ofSize: 10.5, weight: .regular)
            ]
        )
        openCard.addSubview(openLink)
        
        cy += openCardH + 12
        
        // 6. Anthropic Claude API Card
        let antCardH: CGFloat = 148
        let antCard = FlippedBox(frame: NSRect(x: 18, y: cy, width: cardW, height: antCardH))
        antCard.boxType = .custom
        antCard.fillColor = colorCard
        antCard.borderColor = colorBorder
        antCard.borderWidth = 1
        antCard.cornerRadius = 8
        scrollContent.addSubview(antCard)
        
        let antCfg = providers["anthropic"]
        let antBtn = ContrastCheckbox(frame: NSRect(x: 14, y: 12, width: cardW - 225, height: 20))
        antBtn.state = (antCfg?.enabled ?? false) ? .on : .off
        antBtn.attributedTitle = NSAttributedString(
            string: "Anthropic",
            attributes: [
                .foregroundColor: NSColor.white,
                .font: NSFont.systemFont(ofSize: 12.5, weight: .bold)
            ]
        )
        antCard.addSubview(antBtn)
        self.anthropicCheck = antBtn
        addPastelPicker(providerKey: "anthropic", in: antCard)

        let antHint = NSTextField(labelWithString: "💡 Anthropic API keys start with sk-ant-...")
        antHint.font = NSFont.systemFont(ofSize: 10.5, weight: .regular)
        antHint.textColor = NSColor(white: 0.55, alpha: 1.0)
        antHint.frame = NSRect(x: 36, y: 34, width: cardW - 50, height: 15)
        antCard.addSubview(antHint)
        
        let antField = makeCenteredDarkSecureField(
            frame: NSRect(x: 14, y: 52, width: fieldW, height: 34),
            placeholder: "Anthropic API Key (sk-ant-...)",
            value: antCfg?.api_key ?? ""
        )
        antField.delegate = self
        antCard.addSubview(antField)
        self.anthropicKeyField = antField

        self.validatedApiKeys["anthropic"] = (antCfg?.api_key_ok == true) && !(antCfg?.api_key ?? "").isEmpty
        if self.validatedApiKeys["anthropic"] == true {
            self.testedApiKeyValues["anthropic"] = antCfg?.api_key ?? ""
        } else {
            self.testedApiKeyValues["anthropic"] = ""
        }
        let antOkInit = self.validatedApiKeys["anthropic"] == true

        let antTestBtn = NSButton(title: antOkInit ? "✓ OK" : "Test", target: self, action: #selector(testAnthropicKeyClicked))
        antTestBtn.isBordered = false
        antTestBtn.wantsLayer = true
        antTestBtn.layer?.backgroundColor = antOkInit
            ? NSColor(srgbRed: 0x10/255.0, green: 0x3A/255.0, blue: 0x2A/255.0, alpha: 1.0).cgColor
            : NSColor(srgbRed: 0x2A/255.0, green: 0x2A/255.0, blue: 0x30/255.0, alpha: 1.0).cgColor
        antTestBtn.layer?.cornerRadius = 6
        antTestBtn.frame = NSRect(x: 14 + fieldW + 8, y: 52, width: 84, height: 34)
        antTestBtn.attributedTitle = NSAttributedString(
            string: antOkInit ? "✓ OK" : "Test",
            attributes: [
                .foregroundColor: antOkInit ? NSColor(srgbRed: 0x00/255.0, green: 0xE6/255.0, blue: 0x99/255.0, alpha: 1.0) : NSColor.white,
                .font: NSFont.systemFont(ofSize: 11.5, weight: .semibold)
            ]
        )
        antCard.addSubview(antTestBtn)
        self.anthropicTestBtn = antTestBtn

        let antStatus = NSTextField(labelWithString: antOkInit ? "✓ OK — Valid API Key" : "")
        antStatus.font = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
        antStatus.textColor = antOkInit
            ? NSColor(srgbRed: 0x00/255.0, green: 0xE6/255.0, blue: 0x99/255.0, alpha: 1.0)
            : NSColor(white: 0.60, alpha: 1.0)
        antStatus.frame = NSRect(x: 14, y: 92, width: cardW - 28, height: 16)
        antCard.addSubview(antStatus)
        self.anthropicStatusLabel = antStatus

        let antLink = NSButton(title: "", target: self, action: #selector(openAnthropicLink))
        antLink.isBordered = false
        antLink.frame = NSRect(x: 14, y: 114, width: cardW - 28, height: 18)
        antLink.attributedTitle = NSAttributedString(
            string: "Get Anthropic API Key (console.anthropic.com) ↗",
            attributes: [
                .foregroundColor: NSColor(srgbRed: 0x38/255.0, green: 0xBD/255.0, blue: 0xF8/255.0, alpha: 1.0),
                .font: NSFont.systemFont(ofSize: 10.5, weight: .regular)
            ]
        )
        antCard.addSubview(antLink)
        
        cy += antCardH + 16
        
        scrollContent.setFrameSize(NSSize(width: winW, height: cy))
        scrollView.documentView = scrollContent
        mainView.addSubview(scrollView)
        
        // ----------------- RODAPÉ FIXO NA PARTE INFERIOR -----------------
        let footerView = FlippedContentView(frame: NSRect(x: 0, y: winH - footerH, width: winW, height: footerH))
        
        let footerDiv = NSBox(frame: NSRect(x: 18, y: 0, width: winW - 36, height: 1))
        footerDiv.boxType = .custom
        footerDiv.fillColor = colorSep
        footerDiv.borderColor = .clear
        footerView.addSubview(footerDiv)
        
        let saveBtn = NSButton(title: "Save & Refresh", target: self, action: #selector(saveSettingsClicked))
        saveBtn.isBordered = false
        saveBtn.wantsLayer = true
        saveBtn.layer?.backgroundColor = NSColor(srgbRed: 0x00/255.0, green: 0xE6/255.0, blue: 0x99/255.0, alpha: 1.0).cgColor
        saveBtn.layer?.cornerRadius = 6
        saveBtn.frame = NSRect(x: 14, y: 11, width: 130, height: 34)
        saveBtn.attributedTitle = NSAttributedString(
            string: "Save & Refresh",
            attributes: [
                .foregroundColor: NSColor(srgbRed: 0x12/255.0, green: 0x12/255.0, blue: 0x12/255.0, alpha: 1.0),
                .font: NSFont.systemFont(ofSize: 12, weight: .bold)
            ]
        )
        self.settingsSaveBtn = saveBtn
        footerView.addSubview(saveBtn)
        
        let cancelBtn = NSButton(title: "Cancel", target: self, action: #selector(cancelSettingsClicked))
        cancelBtn.isBordered = false
        cancelBtn.wantsLayer = true
        cancelBtn.layer?.backgroundColor = NSColor(srgbRed: 0x2A/255.0, green: 0x2A/255.0, blue: 0x2E/255.0, alpha: 1.0).cgColor
        cancelBtn.layer?.cornerRadius = 6
        cancelBtn.frame = NSRect(x: 150, y: 11, width: 80, height: 34)
        cancelBtn.attributedTitle = NSAttributedString(
            string: "Cancel",
            attributes: [
                .foregroundColor: NSColor.white,
                .font: NSFont.systemFont(ofSize: 12, weight: .medium)
            ]
        )
        footerView.addSubview(cancelBtn)
        
        let obBtn = NSButton(title: "Setup Assistant...", target: self, action: #selector(openOnboardingFromSettings))
        obBtn.isBordered = false
        obBtn.wantsLayer = true
        obBtn.layer?.backgroundColor = NSColor(srgbRed: 0x24/255.0, green: 0x24/255.0, blue: 0x2C/255.0, alpha: 1.0).cgColor
        obBtn.layer?.cornerRadius = 6
        obBtn.frame = NSRect(x: 238, y: 11, width: 140, height: 34)
        obBtn.attributedTitle = NSAttributedString(
            string: "Setup Assistant...",
            attributes: [
                .foregroundColor: NSColor(white: 0.85, alpha: 1.0),
                .font: NSFont.systemFont(ofSize: 11.5, weight: .medium)
            ]
        )
        footerView.addSubview(obBtn)
        
        let brandBtn = NSButton(title: "vh2c.com.br", target: self, action: #selector(brandClicked))
        brandBtn.isBordered = false
        brandBtn.frame = NSRect(x: winW - 110, y: 18, width: 96, height: 20)
        brandBtn.attributedTitle = NSAttributedString(
            string: "vh2c.com.br",
            attributes: [
                .foregroundColor: NSColor(white: 0.40, alpha: 1.0),
                .font: NSFont.systemFont(ofSize: 11, weight: .medium)
            ]
        )
        footerView.addSubview(brandBtn)
        
        mainView.addSubview(footerView)
    }
    
    func setTestBtnLabel(_ button: NSButton?, text: String, isOk: Bool) {
        guard let btn = button else { return }
        btn.layer?.backgroundColor = isOk
            ? NSColor(srgbRed: 0x10/255.0, green: 0x3A/255.0, blue: 0x2A/255.0, alpha: 1.0).cgColor
            : NSColor(srgbRed: 0x2A/255.0, green: 0x2A/255.0, blue: 0x30/255.0, alpha: 1.0).cgColor
        btn.attributedTitle = NSAttributedString(
            string: text,
            attributes: [
                .foregroundColor: isOk ? NSColor(srgbRed: 0x00/255.0, green: 0xE6/255.0, blue: 0x99/255.0, alpha: 1.0) : NSColor.white,
                .font: NSFont.systemFont(ofSize: 11.5, weight: isOk ? .bold : .semibold)
            ]
        )
    }

    func controlTextDidChange(_ obj: Notification) {
        guard let field = obj.object as? NSTextField else { return }
        let mappings: [(NSTextField?, String, NSButton?, NSTextField?)] = [
            (geminiKeyField, "gemini", geminiTestBtn, geminiStatusLabel),
            (openaiKeyField, "openai", openaiTestBtn, openaiStatusLabel),
            (anthropicKeyField, "anthropic", anthropicTestBtn, anthropicStatusLabel)
        ]
        for (targetField, provider, button, statusLabel) in mappings where targetField === field {
            let cur = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            let tested = testedApiKeyValues[provider] ?? ""
            if cur.isEmpty || cur != tested {
                validatedApiKeys[provider] = false
                setTestBtnLabel(button, text: "Test", isOk: false)
                statusLabel?.stringValue = ""
            } else if !tested.isEmpty {
                validatedApiKeys[provider] = true
                setTestBtnLabel(button, text: "✓ OK", isOk: true)
                statusLabel?.stringValue = "✓ OK — Valid API Key"
                statusLabel?.textColor = NSColor(srgbRed: 0x00/255.0, green: 0xE6/255.0, blue: 0x99/255.0, alpha: 1.0)
            }
            break
        }
    }

    func runProviderApiKeyTest(
        provider: String,
        key: String,
        button: NSButton?,
        statusLabel: NSTextField?,
        checkbox: NSButton?,
        completion: ((Bool) -> Void)? = nil
    ) {
        if button?.isEnabled == false {
            completion?(false)
            return
        }
        let cleanKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanKey.isEmpty {
            statusLabel?.stringValue = "⚠️ Enter an API key to test"
            statusLabel?.textColor = NSColor(srgbRed: 0xF5/255.0, green: 0xA6/255.0, blue: 0x23/255.0, alpha: 1.0)
            setTestBtnLabel(button, text: "Test", isOk: false)
            validatedApiKeys[provider] = false
            testedApiKeyValues[provider] = ""
            completion?(false)
            return
        }

        if provider == "gemini" && cleanKey.hasPrefix("ya29.") {
            statusLabel?.stringValue = "⚠️ Use a Google AI Studio API key (starts with AQ. or AIzaSy...)"
            statusLabel?.textColor = NSColor(srgbRed: 0xF5/255.0, green: 0xA6/255.0, blue: 0x23/255.0, alpha: 1.0)
            setTestBtnLabel(button, text: "Test", isOk: false)
            validatedApiKeys[provider] = false
            testedApiKeyValues[provider] = ""
            completion?(false)
            return
        }

        button?.isEnabled = false
        setTestBtnLabel(button, text: "Loading...", isOk: false)
        statusLabel?.stringValue = "Testing API key..."
        statusLabel?.textColor = NSColor(white: 0.70, alpha: 1.0)

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let nodeBin = QuotaManager.findNodeBinary()
            let task = Process()
            if nodeBin.hasPrefix("/") {
                task.executableURL = URL(fileURLWithPath: nodeBin)
                task.arguments = [QuotaManager.engineScript, "--test-key", provider, cleanKey]
            } else {
                task.executableURL = URL(fileURLWithPath: "/usr/bin/env")
                task.arguments = ["node", QuotaManager.engineScript, "--test-key", provider, cleanKey]
            }

            var env = ProcessInfo.processInfo.environment
            env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:" + (env["PATH"] ?? "")
            task.environment = env

            let pipe = Pipe()
            task.standardOutput = pipe
            task.standardError = Pipe()

            var isOk = false
            var errMsg: String? = nil
            do {
                try task.run()
                task.waitUntilExit()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                let output = String(data: data, encoding: .utf8) ?? ""
                isOk = output.contains("\"ok\":true")
            } catch {
                errMsg = error.localizedDescription
            }

            DispatchQueue.main.async {
                guard let self = self else { return }
                button?.isEnabled = true
                if isOk {
                    self.validatedApiKeys[provider] = true
                    self.testedApiKeyValues[provider] = cleanKey
                    statusLabel?.stringValue = "✓ OK — Valid API Key"
                    statusLabel?.textColor = NSColor(srgbRed: 0x00/255.0, green: 0xE6/255.0, blue: 0x99/255.0, alpha: 1.0)
                    self.setTestBtnLabel(button, text: "✓ OK", isOk: true)
                    checkbox?.state = .on
                } else {
                    self.validatedApiKeys[provider] = false
                    self.testedApiKeyValues[provider] = ""
                    if let err = errMsg {
                        statusLabel?.stringValue = "✕ Error: \(err)"
                    } else {
                        statusLabel?.stringValue = "✕ Invalid API Key or unauthorized"
                    }
                    statusLabel?.textColor = NSColor(srgbRed: 0xFF/255.0, green: 0x4D/255.0, blue: 0x4F/255.0, alpha: 1.0)
                    self.setTestBtnLabel(button, text: "Test", isOk: false)
                }
                completion?(isOk)
            }
        }
    }

    @objc func testGeminiKeyClicked() {
        runProviderApiKeyTest(
            provider: "gemini",
            key: geminiKeyField?.stringValue ?? "",
            button: geminiTestBtn,
            statusLabel: geminiStatusLabel,
            checkbox: geminiCheck
        )
    }

    @objc func testOpenAIKeyClicked() {
        runProviderApiKeyTest(
            provider: "openai",
            key: openaiKeyField?.stringValue ?? "",
            button: openaiTestBtn,
            statusLabel: openaiStatusLabel,
            checkbox: openaiCheck
        )
    }

    @objc func testAnthropicKeyClicked() {
        runProviderApiKeyTest(
            provider: "anthropic",
            key: anthropicKeyField?.stringValue ?? "",
            button: anthropicTestBtn,
            statusLabel: anthropicStatusLabel,
            checkbox: anthropicCheck
        )
    }
    
    @objc func openAiStudioLink() {
        if let url = URL(string: "https://aistudio.google.com/app/apikey") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc func openOpenAILink() {
        if let url = URL(string: "https://platform.openai.com/api-keys") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc func hudAutoHideChanged(_ sender: NSButton) {
        let enabled = (sender.state == .on)
        hudShowOnActivityCheck?.isEnabled = enabled
        hudShowOnActivityCheck?.alphaValue = enabled ? 1.0 : 0.45
    }

    @objc func openAnthropicLink() {
        if let url = URL(string: "https://console.anthropic.com/settings/keys") {
            NSWorkspace.shared.open(url)
        }
    }

    func persistSettingsAndClose() {
        var cfg = QuotaManager.loadConfig()
        if cfg.providers == nil { cfg.providers = [:] }
        
        let gemKey = geminiKeyField?.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let openKey = openaiKeyField?.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let antKey = anthropicKeyField?.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        let gemOk = !gemKey.isEmpty && (validatedApiKeys["gemini"] == true) && (testedApiKeyValues["gemini"] == gemKey)
        let openOk = !openKey.isEmpty && (validatedApiKeys["openai"] == true) && (testedApiKeyValues["openai"] == openKey)
        let antOk = !antKey.isEmpty && (validatedApiKeys["anthropic"] == true) && (testedApiKeyValues["anthropic"] == antKey)

        cfg.providers?["antigravity"] = ProviderConfig(
            enabled: antigravityCheck?.state == .on,
            api_key: nil,
            token: nil
        )
        cfg.providers?["claude_pro"] = ProviderConfig(
            enabled: claudeProCheck?.state == .on,
            api_key: nil,
            token: claudeProTokenField?.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        cfg.providers?["chatgpt_subscription"] = ProviderConfig(
            enabled: chatgptCheck?.state == .on,
            api_key: nil,
            token: chatgptTokenField?.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        cfg.providers?["cursor"] = ProviderConfig(
            enabled: cursorCheck?.state == .on,
            api_key: nil,
            token: cursorTokenField?.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        cfg.providers?["github_copilot"] = ProviderConfig(
            enabled: copilotCheck?.state == .on,
            api_key: nil,
            token: copilotTokenField?.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        cfg.providers?["gemini"] = ProviderConfig(
            enabled: geminiCheck?.state == .on,
            api_key: gemKey,
            token: nil,
            api_key_ok: gemOk
        )
        cfg.providers?["openai"] = ProviderConfig(
            enabled: openaiCheck?.state == .on,
            api_key: openKey,
            token: nil,
            api_key_ok: openOk
        )
        cfg.providers?["anthropic"] = ProviderConfig(
            enabled: anthropicCheck?.state == .on,
            api_key: antKey,
            token: nil,
            api_key_ok: antOk
        )
        
        var hiddenList: [String] = []
        for (id, btn) in hudGaugeCheckboxes {
            if btn.state == .off {
                hiddenList.append(id)
            }
        }
        cfg.hidden_hud_gauges = hiddenList
        cfg.section_colors = self.selectedSectionColors
        cfg.launch_at_login = (launchAtLoginCheck?.state == .on)
        cfg.hud_auto_hide = (hudAutoHideCheck?.state == .on)
        cfg.hud_show_on_activity = (hudShowOnActivityCheck?.state == .on)
        hudIdleSince = nil
        hudManualOverride = false
        
        QuotaManager.saveConfig(cfg)
        LaunchAtLoginManager.setEnabled(cfg.launch_at_login ?? true)
        settingsWindow?.orderOut(nil)
        performRefresh(animated: true)
        applyHudAutoHidePolicy()
        if cfg.hud_auto_hide == true {
            scheduleHudAutoHideCheck(delay: 4.1)
        }
    }
    
    @objc func saveSettingsClicked() {
        let targets: [(String, String, NSButton?, NSTextField?, NSButton?)] = [
            ("gemini", geminiKeyField?.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) ?? "", geminiTestBtn, geminiStatusLabel, geminiCheck),
            ("openai", openaiKeyField?.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) ?? "", openaiTestBtn, openaiStatusLabel, openaiCheck),
            ("anthropic", anthropicKeyField?.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) ?? "", anthropicTestBtn, anthropicStatusLabel, anthropicCheck)
        ]

        let pending = targets.filter { prov, key, _, _, _ in
            !key.isEmpty && ((validatedApiKeys[prov] != true) || (testedApiKeyValues[prov] != key))
        }

        if pending.isEmpty {
            persistSettingsAndClose()
            return
        }

        settingsSaveBtn?.isEnabled = false
        let group = DispatchGroup()
        var anyValidated = false
        for (prov, key, btn, lbl, chk) in pending {
            group.enter()
            runProviderApiKeyTest(provider: prov, key: key, button: btn, statusLabel: lbl, checkbox: chk) { ok in
                if ok { anyValidated = true }
                group.leave()
            }
        }
        group.notify(queue: .main) { [weak self] in
            self?.settingsSaveBtn?.isEnabled = true
            let pause = anyValidated ? 0.45 : 0.65
            DispatchQueue.main.asyncAfter(deadline: .now() + pause) {
                self?.persistSettingsAndClose()
            }
        }
    }
    
    @objc func cancelSettingsClicked() {
        settingsWindow?.orderOut(nil)
    }
    
    @objc func brandClicked() {
        let mid = getMachineId()
        let donateUrlStr = mid.isEmpty
            ? "https://ai-gauge.vh2c.com.br/donate"
            : "https://ai-gauge.vh2c.com.br/donate?mid=\(mid)"
        if let url = URL(string: donateUrlStr) {
            NSWorkspace.shared.open(url)
        }
    }
    
    @objc func updateNowClicked(_ sender: Any?) {
        guard let btn = sender as? UrlButton, let version = btn.targetVersion, !version.isEmpty else {
            openExternalUrl(sender)
            return
        }
        SelfUpdater.shared.start(version: version, fallbackUrl: btn.targetUrl)
    }

    @objc func openExternalUrl(_ sender: Any?) {
        var target: String?
        if let btn = sender as? UrlButton {
            target = btn.targetUrl
        }
        let urlStr = target?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let s = urlStr, !s.isEmpty, let url = URL(string: s) {
            NSWorkspace.shared.open(url)
        } else if let fallback = URL(string: "https://github.com/vh2c/ai-gauge/releases/latest") {
            NSWorkspace.shared.open(fallback)
        }
    }
    
    // MARK: - Onboarding Window
    @objc func openOnboardingFromSettings() {
        settingsWindow?.orderOut(nil)
        openOnboarding()
    }
    
    @objc func openOnboarding() {
        if onboardingWindow == nil {
            let w: CGFloat = 520
            let h: CGFloat = 670
            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: w, height: h),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            win.title = "AI Gauge - Setup Assistant"
            win.appearance = NSAppearance(named: .darkAqua)
            win.backgroundColor = NSColor(srgbRed: 0x14/255.0, green: 0x14/255.0, blue: 0x18/255.0, alpha: 1.0)
            win.isReleasedWhenClosed = false
            win.level = .floating
            win.center()
            win.delegate = self
            onboardingWindow = win
        }
        
        guard let win = onboardingWindow else { return }
        setupOnboardingUI(in: win)
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    
    func setupOnboardingUI(in win: NSWindow) {
        let winW = win.contentView!.bounds.width
        
        let colorBg = NSColor(srgbRed: 0x14/255.0, green: 0x14/255.0, blue: 0x18/255.0, alpha: 1.0)
        let colorCard = NSColor(srgbRed: 0x1E/255.0, green: 0x1E/255.0, blue: 0x24/255.0, alpha: 1.0)
        let colorBorder = NSColor(srgbRed: 0x2E/255.0, green: 0x2E/255.0, blue: 0x36/255.0, alpha: 1.0)
        let colorSep = NSColor(srgbRed: 0x26/255.0, green: 0x26/255.0, blue: 0x2E/255.0, alpha: 1.0)
        let colorGreen = NSColor(srgbRed: 0x00/255.0, green: 0xE6/255.0, blue: 0x99/255.0, alpha: 1.0)
        let colorGreenBg = NSColor(srgbRed: 0x00/255.0, green: 0xE6/255.0, blue: 0x99/255.0, alpha: 0.12)
        let colorGrayBg = NSColor(white: 0.25, alpha: 0.25)
        
        let mainView = FlippedContentView(frame: win.contentView!.bounds)
        mainView.wantsLayer = true
        mainView.layer?.backgroundColor = colorBg.cgColor
        win.contentView = mainView
        
        // Header
        let titleLabel = NSTextField(labelWithString: "⚡ AI Gauge - Initial Setup")
        titleLabel.font = NSFont.systemFont(ofSize: 16, weight: .bold)
        titleLabel.textColor = .white
        titleLabel.frame = NSRect(x: 24, y: 18, width: winW - 48, height: 22)
        mainView.addSubview(titleLabel)
        
        let subLabel = NSTextField(wrappingLabelWithString: "We detected the AI apps available on this Mac. Select which quotas you want to monitor in your Cockpit:")
        subLabel.font = NSFont.systemFont(ofSize: 11.5, weight: .regular)
        subLabel.textColor = NSColor(white: 0.72, alpha: 1.0)
        subLabel.frame = NSRect(x: 24, y: 44, width: winW - 48, height: 32)
        mainView.addSubview(subLabel)
        
        let headerDiv = NSBox(frame: NSRect(x: 24, y: 82, width: winW - 48, height: 1))
        headerDiv.boxType = .custom
        headerDiv.fillColor = colorSep
        headerDiv.borderColor = .clear
        mainView.addSubview(headerDiv)
        
        // Detection checks
        let hasAnti = QuotaManager.hasAntigravity()
        let hasClaude = QuotaManager.hasClaudePro()
        let hasChatgpt = QuotaManager.hasChatGPT()
        let hasCursor = QuotaManager.hasCursor()
        let hasCopilot = QuotaManager.hasCopilot()
        let hasGemini = QuotaManager.hasGemini()
        
        let cardW = winW - 48
        let cardH: CGFloat = 58
        var cy: CGFloat = 94
        
        func buildAppCard(y: CGFloat, title: String, subtitle: String, detected: Bool, detectedText: String, defaultChecked: Bool) -> (NSView, NSButton) {
            let card = FlippedBox(frame: NSRect(x: 24, y: y, width: cardW, height: cardH))
            card.wantsLayer = true
            card.layer?.backgroundColor = colorCard.cgColor
            card.layer?.borderColor = colorBorder.cgColor
            card.layer?.borderWidth = 1
            card.layer?.cornerRadius = 8
            
            let btn = ContrastCheckbox(frame: NSRect(x: 12, y: 10, width: 220, height: 20))
            btn.attributedTitle = NSAttributedString(
                string: title,
                attributes: [
                    .foregroundColor: NSColor.white,
                    .font: NSFont.systemFont(ofSize: 12, weight: .bold)
                ]
            )
            btn.state = defaultChecked ? .on : .off
            card.addSubview(btn)
            
            let desc = NSTextField(labelWithString: subtitle)
            desc.font = NSFont.systemFont(ofSize: 10, weight: .regular)
            desc.textColor = NSColor(white: 0.55, alpha: 1.0)
            desc.frame = NSRect(x: 34, y: 32, width: 280, height: 15)
            card.addSubview(desc)
            
            // Badge
            let badgeW: CGFloat = 145
            let badgeH: CGFloat = 22
            let badge = FlippedBox(frame: NSRect(x: cardW - badgeW - 12, y: 18, width: badgeW, height: badgeH))
            badge.wantsLayer = true
            badge.layer?.cornerRadius = 11
            badge.layer?.backgroundColor = (detected ? colorGreenBg : colorGrayBg).cgColor
            
            let badgeLbl = NSTextField(labelWithString: detected ? detectedText : "○ Optional")
            badgeLbl.font = NSFont.systemFont(ofSize: 9.5, weight: .semibold)
            badgeLbl.textColor = detected ? colorGreen : NSColor(white: 0.6, alpha: 1.0)
            badgeLbl.alignment = .center
            badgeLbl.frame = NSRect(x: 0, y: 3, width: badgeW, height: 16)
            badge.addSubview(badgeLbl)
            
            card.addSubview(badge)
            return (card, btn)
        }
        
        // 1. Antigravity
        let (antiCard, antiBtn) = buildAppCard(
            y: cy,
            title: "Antigravity",
            subtitle: "Google Antigravity IDE (Gemini, Claude & GPT)",
            detected: hasAnti,
            detectedText: "✓ Detected on this Mac",
            defaultChecked: true
        )
        mainView.addSubview(antiCard)
        self.obAntigravityCheck = antiBtn
        cy += cardH + 8
        
        // 2. Claude
        let (claudeCard, claudeBtn) = buildAppCard(
            y: cy,
            title: "Claude",
            subtitle: "Anthropic Claude Pro & Code (5h and Weekly)",
            detected: hasClaude,
            detectedText: "✓ Active Session / Token",
            defaultChecked: hasClaude
        )
        mainView.addSubview(claudeCard)
        self.obClaudeCheck = claudeBtn
        cy += cardH + 8
        
        // 3. ChatGPT
        let (chatgptCard, chatgptBtn) = buildAppCard(
            y: cy,
            title: "ChatGPT",
            subtitle: "OpenAI ChatGPT Plus & Pro (3h and Weekly)",
            detected: hasChatgpt,
            detectedText: "✓ Active Desktop Session",
            defaultChecked: hasChatgpt
        )
        mainView.addSubview(chatgptCard)
        self.obChatgptCheck = chatgptBtn
        cy += cardH + 8
        
        // 4. Cursor
        let (cursorCard, cursorBtn) = buildAppCard(
            y: cy,
            title: "Cursor",
            subtitle: "Cursor IDE (Claude 3.5 & GPT-4o Fast Requests)",
            detected: hasCursor,
            detectedText: "✓ Detected on this Mac",
            defaultChecked: hasCursor
        )
        mainView.addSubview(cursorCard)
        self.obCursorCheck = cursorBtn
        cy += cardH + 8
        
        // 5. Copilot
        let (copilotCard, copilotBtn) = buildAppCard(
            y: cy,
            title: "Copilot",
            subtitle: "Visual Studio Code (Copilot Chat & Completions)",
            detected: hasCopilot,
            detectedText: "✓ Detected (VS Code)",
            defaultChecked: hasCopilot
        )
        mainView.addSubview(copilotCard)
        self.obCopilotCheck = copilotBtn
        cy += cardH + 8
        
        // 6. Gemini
        let (geminiCard, geminiBtn) = buildAppCard(
            y: cy,
            title: "Gemini",
            subtitle: "Google AI Studio API (RPM, TPM, RPD)",
            detected: hasGemini,
            detectedText: "✓ Key Configured",
            defaultChecked: hasGemini
        )
        mainView.addSubview(geminiCard)
        self.obGeminiCheck = geminiBtn
        cy += cardH + 12
        
        // Notice Info Box
        let infoBox = FlippedBox(frame: NSRect(x: 24, y: cy, width: cardW, height: 44))
        infoBox.wantsLayer = true
        infoBox.layer?.backgroundColor = NSColor(srgbRed: 0x14/255.0, green: 0x22/255.0, blue: 0x36/255.0, alpha: 0.6).cgColor
        infoBox.layer?.borderColor = NSColor(srgbRed: 0x20/255.0, green: 0x3A/255.0, blue: 0x5C/255.0, alpha: 0.8).cgColor
        infoBox.layer?.borderWidth = 1
        infoBox.layer?.cornerRadius = 6
        
        let infoLbl = NSTextField(wrappingLabelWithString: "💡 You can add, remove or hide specific gauges at any time in Settings (⌘,) from the menu bar icon.")
        infoLbl.font = NSFont.systemFont(ofSize: 10, weight: .regular)
        infoLbl.textColor = NSColor(srgbRed: 0x90/255.0, green: 0xC0/255.0, blue: 0xF0/255.0, alpha: 1.0)
        infoLbl.frame = NSRect(x: 12, y: 6, width: cardW - 24, height: 32)
        infoBox.addSubview(infoLbl)
        mainView.addSubview(infoBox)
        cy += 44 + 14
        
        // Footer Buttons
        let allBtn = NSButton(title: "Enable All", target: self, action: #selector(onboardingEnableAllClicked))
        allBtn.isBordered = false
        allBtn.wantsLayer = true
        allBtn.layer?.backgroundColor = NSColor(srgbRed: 0x2A/255.0, green: 0x2A/255.0, blue: 0x30/255.0, alpha: 1.0).cgColor
        allBtn.layer?.cornerRadius = 6
        allBtn.frame = NSRect(x: 24, y: cy, width: 120, height: 36)
        allBtn.attributedTitle = NSAttributedString(
            string: "Enable All",
            attributes: [
                .foregroundColor: NSColor(white: 0.9, alpha: 1.0),
                .font: NSFont.systemFont(ofSize: 11.5, weight: .semibold)
            ]
        )
        mainView.addSubview(allBtn)
        
        let startBtn = NSButton(title: "Start Cockpit 🚀", target: self, action: #selector(onboardingFinishClicked))
        startBtn.isBordered = false
        startBtn.wantsLayer = true
        startBtn.layer?.backgroundColor = colorGreen.cgColor
        startBtn.layer?.cornerRadius = 6
        startBtn.frame = NSRect(x: winW - 24 - 190, y: cy, width: 190, height: 36)
        startBtn.attributedTitle = NSAttributedString(
            string: "Start Cockpit 🚀",
            attributes: [
                .foregroundColor: NSColor(srgbRed: 0x10/255.0, green: 0x10/255.0, blue: 0x14/255.0, alpha: 1.0),
                .font: NSFont.systemFont(ofSize: 12.5, weight: .bold)
            ]
        )
        mainView.addSubview(startBtn)
    }
    
    @objc func onboardingFinishClicked() {
        saveOnboardingSelection(all: false)
    }
    
    @objc func onboardingEnableAllClicked() {
        saveOnboardingSelection(all: true)
    }
    
    func saveOnboardingSelection(all: Bool) {
        var cfg = QuotaManager.loadConfig()
        if cfg.providers == nil { cfg.providers = [:] }
        
        let antiEnabled = all ? true : (obAntigravityCheck?.state == .on)
        let claudeEnabled = all ? true : (obClaudeCheck?.state == .on)
        let chatgptEnabled = all ? true : (obChatgptCheck?.state == .on)
        let cursorEnabled = all ? true : (obCursorCheck?.state == .on)
        let copilotEnabled = all ? true : (obCopilotCheck?.state == .on)
        let geminiEnabled = all ? true : (obGeminiCheck?.state == .on)
        
        cfg.providers?["antigravity"] = ProviderConfig(enabled: antiEnabled, api_key: nil, token: nil)
        cfg.providers?["claude_pro"] = ProviderConfig(enabled: claudeEnabled, api_key: nil, token: nil)
        cfg.providers?["chatgpt_subscription"] = ProviderConfig(enabled: chatgptEnabled, api_key: nil, token: nil)
        cfg.providers?["cursor"] = ProviderConfig(enabled: cursorEnabled, api_key: nil, token: nil)
        cfg.providers?["github_copilot"] = ProviderConfig(enabled: copilotEnabled, api_key: nil, token: nil)
        if cfg.providers?["gemini"] == nil {
            cfg.providers?["gemini"] = ProviderConfig(enabled: geminiEnabled, api_key: "", token: nil)
        } else {
            cfg.providers?["gemini"]?.enabled = geminiEnabled
        }
        cfg.onboarding_completed = true
        
        QuotaManager.saveConfig(cfg)
        UserDefaults.standard.set(true, forKey: "aigauge_onboarding_completed")
        
        onboardingWindow?.orderOut(nil)
        onboardingWindow = nil
        
        switchToHudMode()
        performRefresh(animated: true)
        startAutoRefreshTimer()
    }
    
    @objc func closeClicked() {
        autoRefreshTimer?.invalidate()
        autoRefreshTimer = nil
        NSApp.terminate(nil)
    }
    
    func windowWillClose(_ notification: Notification) {
        if let win = notification.object as? NSWindow {
            if win == fullWindow {
                closeClicked()
            } else if win == onboardingWindow {
                saveOnboardingSelection(all: false)
            }
        }
    }
}

// MARK: - Self update ("Update now")
/// Updates the app in place. It runs the get-ai-gauge.sh that is bundled INSIDE this app (so no remote script is
/// executed): the script downloads the release package from GitHub, verifies its SHA-256, closes this app, replaces
/// it (the old copy goes to the Trash) and opens the new one. Only the release package comes from the network.
final class SelfUpdater {
    static let shared = SelfUpdater()
    private(set) var isUpdating = false
    var onStateChange: (() -> Void)?

    private var logPath: String { NSHomeDirectory() + "/.config/UniversalAIQuota/update.log" }

    func start(version: String, fallbackUrl: String?) {
        if isUpdating { return }
        guard let script = Bundle.main.path(forResource: "get-ai-gauge", ofType: "sh") else {
            openReleasePage(fallbackUrl)
            return
        }

        // In place only works from a normal, writable location (not from a quarantined/translocated copy)
        let appPath = Bundle.main.bundlePath
        let appDir = (appPath as NSString).deletingLastPathComponent
        if appPath.contains("/AppTranslocation/") || !FileManager.default.isWritableFile(atPath: appDir) {
            let a = NSAlert()
            a.messageText = "AI Gauge cannot update itself from here"
            a.informativeText = "Move AI Gauge to your Applications folder and open it from there, or download the new version from the release page."
            a.addButton(withTitle: "Open release page")
            a.addButton(withTitle: "Cancel")
            if a.runModal() == .alertFirstButtonReturn { openReleasePage(fallbackUrl) }
            return
        }

        let confirm = NSAlert()
        confirm.messageText = "Update AI Gauge to v\(version)?"
        confirm.informativeText = "AI Gauge will download the new version, verify its checksum, close, install it and open again. This takes a few seconds."
        confirm.addButton(withTitle: "Update now")
        confirm.addButton(withTitle: "Cancel")
        guard confirm.runModal() == .alertFirstButtonReturn else { return }

        isUpdating = true
        onStateChange?()

        try? FileManager.default.createDirectory(atPath: (logPath as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: logPath, contents: nil)
        let logHandle = FileHandle(forWritingAtPath: logPath)

        // Run a temporary copy: the app bundle that contains the original is replaced while the script runs
        let tmpScript = NSTemporaryDirectory() + "aigauge-update-\(ProcessInfo.processInfo.processIdentifier).sh"
        try? FileManager.default.removeItem(atPath: tmpScript)
        do {
            try FileManager.default.copyItem(atPath: script, toPath: tmpScript)
        } catch {
            isUpdating = false
            onStateChange?()
            showFailure(fallbackUrl)
            return
        }

        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/bash")
        task.arguments = [tmpScript]
        var env = ProcessInfo.processInfo.environment
        env["AIGAUGE_APP_DIR"] = appDir
        env["AIGAUGE_VERSION"] = "v\(version)"      // exactly the version the server announced
        task.environment = env
        task.standardOutput = logHandle
        task.standardError = logHandle
        task.terminationHandler = { [weak self] proc in
            // Only reached when the script fails BEFORE it closes this app (on success this app is replaced).
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isUpdating = false
                self.onStateChange?()
                if proc.terminationStatus != 0 { self.showFailure(fallbackUrl) }
            }
        }
        do {
            try task.run()
        } catch {
            isUpdating = false
            onStateChange?()
            showFailure(fallbackUrl)
        }
    }

    private func showFailure(_ fallbackUrl: String?) {
        let tail = ((try? String(contentsOfFile: logPath, encoding: .utf8)) ?? "")
            .split(separator: "\n").suffix(5).joined(separator: "\n")
        let a = NSAlert()
        a.alertStyle = .warning
        a.messageText = "The update could not be completed"
        a.informativeText = (tail.isEmpty ? "" : tail + "\n\n") + "Your current version was kept. You can download the new version from the release page."
        a.addButton(withTitle: "Open release page")
        a.addButton(withTitle: "Close")
        if a.runModal() == .alertFirstButtonReturn { openReleasePage(fallbackUrl) }
    }

    private func openReleasePage(_ raw: String?) {
        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let str = trimmed.isEmpty ? "https://github.com/vh2c/ai-gauge/releases/latest" : trimmed
        if let url = URL(string: str) { NSWorkspace.shared.open(url) }
    }
}

// MARK: - Promo Dock (Publicidade para Versões Gratuitas)
class PromoDockManager: NSObject, WKScriptMessageHandler {
    static let shared = PromoDockManager()
    private var promoWindow: NSWindow?
    private var lastShownAt: TimeInterval = 0
    private let intervalSeconds: TimeInterval = 6 * 3600 // 6 horas
    private let initialDelay: TimeInterval = 60          // espera 1 minuto após abrir o app
    private let launchTime = Date().timeIntervalSince1970
    private var scheduled = false
    private var latestAnnouncement: AnnouncementInfo?

    func presentIfNeeded(_ ann: AnnouncementInfo) {
        self.latestAnnouncement = ann
        let now = Date().timeIntervalSince1970
        if lastShownAt > 0 && (now - lastShownAt) < intervalSeconds {
            return
        }
        if scheduled || promoWindow != nil { return }
        scheduled = true
        let wait = (lastShownAt == 0) ? max(0, initialDelay - (now - launchTime)) : 0
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self = self else { return }
            self.scheduled = false
            self.lastShownAt = Date().timeIntervalSince1970
            let effective = self.latestAnnouncement ?? ann
            self.showWindow(effective)
            DispatchQueue.main.asyncAfter(deadline: .now() + self.intervalSeconds) { [weak self] in
                guard let self = self, let cur = self.latestAnnouncement else { return }
                self.presentIfNeeded(cur)
            }
        }
    }

    private func escapeHTML(_ s: String) -> String {
        return s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private func showWindow(_ ann: AnnouncementInfo) {
        promoWindow?.close()
        var rawImg = ann.image_url ?? ""
        if rawImg.hasPrefix("http://") {
            rawImg = rawImg.replacingOccurrences(of: "http://", with: "https://")
        }
        let hasImage = !rawImg.isEmpty
        let width: CGFloat = 380
        let height: CGFloat = hasImage ? 440 : 250
        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let x = screenFrame.midX - (width / 2)
        let y = screenFrame.midY - (height / 2)

        let win = NSWindow(
            contentRect: NSRect(x: x, y: y, width: width, height: height),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        win.isOpaque = false
        win.backgroundColor = .clear
        win.level = .floating
        win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        win.hasShadow = true
        win.isReleasedWhenClosed = false

        let config = WKWebViewConfiguration()
        config.userContentController.add(self, name: "promoAction")
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: width, height: height), configuration: config)
        webView.setValue(false, forKey: "drawsBackground")
        webView.wantsLayer = true
        webView.layer?.cornerRadius = 24
        webView.layer?.masksToBounds = true

        let title = escapeHTML(ann.title ?? "AI Gauge Pro")
        let text = escapeHTML(ann.message ?? "")
        let fit = escapeHTML(ann.image_fit ?? "cover")
        let pos = escapeHTML(ann.image_position ?? "center")
        let sc = ann.image_scale ?? 1.0
        let imgHtml = hasImage
            ? "<div class=\"promo-media\" id=\"mediaBox\"><img src=\"\(escapeHTML(rawImg))\" alt=\"\" style=\"object-fit:\(fit); object-position:\(pos); transform:scale(\(sc)); transform-origin:\(pos);\" onerror=\"document.getElementById('mediaBox').style.display='none';\" /></div>"
            : ""
        let actionLabel = escapeHTML((ann.action_label != nil && !ann.action_label!.isEmpty) ? ann.action_label! : "Ver Detalhes")
        let actionUrl = escapeHTML(ann.action_url ?? "")
        let tempo = ann.duracao_segundos ?? 0

        var appIconTag = ""
        if let iconUrl = Bundle.main.url(forResource: "icon", withExtension: "png"),
           let iconData = try? Data(contentsOf: iconUrl) {
            let b64 = iconData.base64EncodedString()
            appIconTag = "<img src=\"data:image/png;base64,\(b64)\" width=\"16\" height=\"16\" style=\"display:block; object-fit:contain;\" />"
        } else if let iconImg = NSApp.applicationIconImage,
           let tiff = iconImg.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            let b64 = png.base64EncodedString()
            appIconTag = "<img src=\"data:image/png;base64,\(b64)\" width=\"16\" height=\"16\" style=\"display:block; object-fit:contain;\" />"
        }

        let hasAction = !actionUrl.isEmpty
        let primaryBtnHtml = hasAction
            ? "<a href=\"#\" class=\"btn-primary\" onclick=\"openAction('\(actionUrl)');return false;\">\(actionLabel)</a>"
            : ""

        let html = """
        <!DOCTYPE html><html><head><meta charset="utf-8"><style>
        :root {
          --card-bg: #16171F;
          --card-border: rgba(255, 255, 255, 0.1);
          --text-primary: #FFFFFF;
          --text-secondary: #94A3B8;
          --btn-secondary: rgba(255, 255, 255, 0.08);
          --btn-secondary-hover: rgba(255, 255, 255, 0.14);
          --primary-gradient: linear-gradient(135deg, #6366F1 0%, #4F46E5 100%);
        }
        * { box-sizing: border-box; margin: 0; padding: 0; }
        html, body { width: 100%; height: 100%; background: transparent; overflow: hidden; font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Segoe UI", Roboto, sans-serif; -webkit-user-select: none; }
        .card-container {
          position: relative;
          display: flex;
          flex-direction: column;
          width: 100%;
          height: 100%;
          background: var(--card-bg);
          border: 1px solid var(--card-border);
          border-radius: 24px;
          padding: 14px 18px 18px;
          box-shadow: 0 20px 45px rgba(0,0,0,0.6);
        }
        .card-header-brand {
          display: flex;
          align-items: center;
          gap: 8px;
          height: 20px;
          margin-bottom: 12px;
          font-size: 11.5px;
          font-weight: 700;
          letter-spacing: 0.05em;
          text-transform: uppercase;
          color: var(--text-secondary);
        }
        .card-header-brand img {
          width: 16px;
          height: 16px;
          object-fit: contain;
        }
        .promo-media {
          width: 100%;
          height: 185px;
          border-radius: 16px;
          overflow: hidden;
          background: #0E1015;
          margin-bottom: 14px;
          flex-shrink: 0;
        }
        .promo-media img {
          width: 100%;
          height: 100%;
          display: block;
        }
        .promo-content {
          flex: 1;
          display: flex;
          flex-direction: column;
          min-height: 0;
        }
        .promo-title {
          font-size: 19px;
          font-weight: 700;
          color: var(--text-primary);
          line-height: 1.25;
          margin-bottom: 6px;
          letter-spacing: -0.01em;
        }
        .promo-desc {
          font-size: 13.5px;
          line-height: 1.45;
          color: var(--text-secondary);
          margin-bottom: 16px;
          display: -webkit-box;
          -webkit-line-clamp: 3;
          -webkit-box-orient: vertical;
          overflow: hidden;
        }
        .promo-actions {
          margin-top: auto;
          display: flex;
          align-items: center;
          gap: 10px;
          width: 100%;
        }
        .btn-secondary {
          flex: 1;
          height: 44px;
          border-radius: 13px;
          background: var(--btn-secondary);
          border: 1px solid rgba(255, 255, 255, 0.08);
          color: #E2E8F0;
          font-size: 14px;
          font-weight: 600;
          cursor: pointer;
          transition: background 0.15s;
          display: inline-flex;
          align-items: center;
          justify-content: center;
          text-align: center;
        }
        .btn-secondary:hover { background: var(--btn-secondary-hover); }
        .btn-secondary:disabled { opacity: 0.4; cursor: not-allowed; }
        .btn-primary {
          flex: 1;
          height: 44px;
          border-radius: 13px;
          background: var(--primary-gradient);
          border: none;
          color: #FFFFFF;
          font-size: 14px;
          font-weight: 600;
          text-decoration: none;
          display: inline-flex;
          align-items: center;
          justify-content: center;
          cursor: pointer;
          box-shadow: 0 4px 14px rgba(99, 102, 241, 0.35);
          transition: filter 0.15s, transform 0.1s;
          text-align: center;
        }
        .btn-primary:hover { filter: brightness(1.08); }
        .btn-primary:active { transform: scale(0.98); }
        </style></head><body>
        <div class="card-container">
          <div class="card-header-brand">
            \(appIconTag)
            <span>AI GAUGE - Advertising</span>
          </div>
          \(imgHtml)
          <div class="promo-content">
            <h3 class="promo-title">\(title)</h3>
            <p class="promo-desc">\(text)</p>
            <div class="promo-actions">
              <button id="btnLater" class="btn-secondary" onclick="closePromo()">Not now</button>
              \(primaryBtnHtml)
            </div>
          </div>
        </div>
        <script>
          let rem = \(tempo);
          const btnLater = document.getElementById('btnLater');
          function closePromo() {
            if (rem > 0) return;
            window.webkit.messageHandlers.promoAction.postMessage({type:'close'});
          }
          function openAction(url) {
            if (url) {
              window.webkit.messageHandlers.promoAction.postMessage({type:'open', url: url});
            } else {
              closePromo();
            }
          }
          if (rem > 0) {
            btnLater.disabled = true;
            btnLater.innerText = 'Not now (' + rem + 's)';
            const t = setInterval(() => {
              rem--;
              if (rem <= 0) {
                clearInterval(t);
                btnLater.disabled = false;
                btnLater.innerText = 'Not now';
              } else {
                btnLater.innerText = 'Not now (' + rem + 's)';
              }
            }, 1000);
          }
        </script></body></html>
        """
        webView.loadHTMLString(html, baseURL: URL(string: "https://dashboard.vh2c.com.br"))
        win.contentView = webView
        win.makeKeyAndOrderFront(nil)
        win.orderFrontRegardless()
        self.promoWindow = win
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        DispatchQueue.main.async {
            if type == "close" {
                self.promoWindow?.orderOut(nil)
                self.promoWindow = nil
            } else if type == "open", let urlStr = body["url"] as? String, let url = URL(string: urlStr) {
                NSWorkspace.shared.open(url)
                self.promoWindow?.orderOut(nil)
                self.promoWindow = nil
            }
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
