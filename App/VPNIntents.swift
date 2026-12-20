import AppIntents
import Foundation
import NetworkExtension

private let cfProxyTunnelBundleID = "com.thvse.cfautoproxy.PacketTunnel"

private func loadCFProxyManager() async throws -> NETunnelProviderManager {
    let managers = try await NETunnelProviderManager.loadAllFromPreferences()
    if let existing = managers.first(where: {
        ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == cfProxyTunnelBundleID
    }) {
        return existing
    }
    throw NSError(
        domain: "CFAutoProxyIntents",
        code: 1,
        userInfo: [NSLocalizedDescriptionKey: "未找到 CF-AutoProxy VPN 配置，请先打开 App 连接一次"]
    )
}

@available(iOS 16.0, *)
struct DisconnectCFProxyIntent: AppIntent {
    static var title: LocalizedStringResource = "断开 CF-AutoProxy VPN"
    static var description = IntentDescription("后台断开 CF-AutoProxy 代理隧道（适用于北京一卡通、银行等检测 VPN 接口的应用）。")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        let mgr = try await loadCFProxyManager()
        mgr.connection.stopVPNTunnel()
        return .result()
    }
}

@available(iOS 16.0, *)
struct ConnectCFProxyIntent: AppIntent {
    static var title: LocalizedStringResource = "连接 CF-AutoProxy VPN"
    static var description = IntentDescription("后台启动 CF-AutoProxy 代理隧道。")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        let mgr = try await loadCFProxyManager()
        mgr.isEnabled = true
        try await mgr.saveToPreferences()
        try await mgr.loadFromPreferences()
        try mgr.connection.startVPNTunnel()
        return .result()
    }
}

@available(iOS 16.0, *)
struct ToggleCFProxyIntent: AppIntent {
    static var title: LocalizedStringResource = "切换 CF-AutoProxy VPN"
    static var description = IntentDescription("已连接时断开，未连接时启动 CF-AutoProxy 代理隧道。")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        let mgr = try await loadCFProxyManager()
        let status = mgr.connection.status
        if status == .connected || status == .connecting || status == .reasserting {
            mgr.connection.stopVPNTunnel()
        } else {
            mgr.isEnabled = true
            try await mgr.saveToPreferences()
            try await mgr.loadFromPreferences()
            try mgr.connection.startVPNTunnel()
        }
        return .result()
    }
}
