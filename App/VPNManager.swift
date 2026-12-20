import Foundation
import Network
import NetworkExtension
import SwiftUI

@MainActor
final class VPNManager: ObservableObject {
    @Published var profile: ServerProfile = ServerProfile.load()
    @Published var vpnStatus: NEVPNStatus = .disconnected
    @Published var logs: [String] = []
    @Published var isBenchmarking: Bool = false
    @Published var benchmarkProgress: String = ""
    @Published var isTestingSplit: Bool = false
    @Published var splitTestResult: String = ""
    @Published var isComparingDirect: Bool = false
    @Published var directCompareResult: String = ""
    @Published var errorBanner: String = ""

    private var manager: NETunnelProviderManager?
    private var statusObserver: NSObjectProtocol?
    private var logTimer: Timer?

    init() {
        appendAppLog("CF-AutoProxy v6.3 (sing-box Libbox 内核) 已就绪")
        Task {
            await loadManager()
        }
        startLogPolling()
    }

    deinit {
        if let obs = statusObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        logTimer?.invalidate()
    }

    var isConnected: Bool {
        vpnStatus == .connected
    }

    var isConnecting: Bool {
        vpnStatus == .connecting || vpnStatus == .reasserting
    }

    var statusText: String {
        switch vpnStatus {
        case .connected: return "已连接"
        case .connecting: return "连接中..."
        case .reasserting: return "重连中..."
        case .disconnecting: return "断开中..."
        case .disconnected: return "未连接"
        case .invalid: return "未配置"
        @unknown default: return "未知"
        }
    }

    func appendAppLog(_ text: String) {
        let df = DateFormatter()
        df.dateFormat = "HH:mm:ss"
        logs.append("[\(df.string(from: Date()))] \(text)")
        if logs.count > 120 {
            logs.removeFirst(logs.count - 120)
        }
    }

    func loadManager() async {
        do {
            let managers = try await NETunnelProviderManager.loadAllFromPreferences()
            if let existing = managers.first(where: {
                ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == "com.thvse.cfautoproxy.PacketTunnel"
            }) {
                self.manager = existing
            } else {
                self.manager = createDefaultManager()
            }
            observeStatus()
            vpnStatus = manager?.connection.status ?? .disconnected
        } catch {
            errorBanner = "读取 VPN 配置失败: \(error.localizedDescription)"
            appendAppLog(errorBanner)
        }
    }

    private func createDefaultManager() -> NETunnelProviderManager {
        let mgr = NETunnelProviderManager()
        let proto = NETunnelProviderProtocol()
        proto.providerBundleIdentifier = "com.thvse.cfautoproxy.PacketTunnel"
        proto.serverAddress = "CF-AutoProxy"
        mgr.protocolConfiguration = proto
        mgr.localizedDescription = "CF-AutoProxy"
        mgr.isEnabled = true
        return mgr
    }

    private func observeStatus() {
        if let obs = statusObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        guard let conn = manager?.connection else { return }
        statusObserver = NotificationCenter.default.addObserver(
            forName: .NEVPNStatusDidChange,
            object: conn,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.vpnStatus = self.manager?.connection.status ?? .disconnected
                self.refreshTunnelLogs()
            }
        }
    }

    private func startLogPolling() {
        logTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshTunnelLogs()
            }
        }
    }

    func refreshTunnelLogs() {
        let tLogs = AppGroupConfig.readTunnelLogs(maxLines: 60)
        if !tLogs.isEmpty {
            if tLogs.last != logs.last {
                for line in tLogs.suffix(12) where !logs.contains(line) {
                    logs.append(line)
                }
                if logs.count > 120 {
                    logs.removeFirst(logs.count - 120)
                }
            }
        }
    }

    func saveProfile() {
        do {
            try profile.save()
        } catch {
            errorBanner = "保存配置失败: \(error.localizedDescription)"
            appendAppLog(errorBanner)
        }
    }

    func connect() async {
        errorBanner = ""
        guard profile.isConfigured else {
            errorBanner = "请先导入或配置服务端参数"
            appendAppLog(errorBanner)
            return
        }
        saveProfile()
        do {
            if manager == nil {
                await loadManager()
            }
            let mgr = manager ?? createDefaultManager()
            let proto = (mgr.protocolConfiguration as? NETunnelProviderProtocol) ?? NETunnelProviderProtocol()
            proto.providerBundleIdentifier = "com.thvse.cfautoproxy.PacketTunnel"
            proto.serverAddress = "CF-AutoProxy (\(profile.activeDisplayName))"
            mgr.protocolConfiguration = proto
            mgr.localizedDescription = "CF-AutoProxy"
            mgr.isEnabled = true

            try await mgr.saveToPreferences()
            try await mgr.loadFromPreferences()
            self.manager = mgr
            observeStatus()

            appendAppLog("正在连接: \(profile.activeDisplayName) [\(profile.routingMode.displayName), 直连白名单 \(profile.effectiveDirectDomains.count) 项]")
            try mgr.connection.startVPNTunnel()
        } catch {
            errorBanner = "启动 VPN 失败: \(error.localizedDescription)"
            appendAppLog(errorBanner)
        }
    }

    func disconnect() {
        manager?.connection.stopVPNTunnel()
        appendAppLog("已请求断开 VPN 连接")
    }

    func switchNode(_ nodeID: String) async {
        profile.activeIP = nodeID
        saveProfile()
        appendAppLog("切换节点: \(profile.activeDisplayName)")
        if isConnected {
            await reloadTunnel()
        } else {
            await connect()
        }
    }

    func smartSwitchNext() async {
        let banned = Set(profile.bannedIPs)
        var order: [String] = []
        if profile.directLine?.hasReality == true {
            order.append(ServerProfile.directRealityID)
        }
        if profile.directLine?.hasHy2 == true {
            order.append(ServerProfile.directHy2ID)
        }
        let cfSorted = profile.nodes
            .filter { !banned.contains($0.ip) }
            .sorted { ($0.latencyMs ?? 99999) < ($1.latencyMs ?? 99999) }
            .map(\.ip)
        order.append(contentsOf: cfSorted)

        guard !order.isEmpty else {
            errorBanner = "没有可切换的可用节点"
            return
        }
        let next: String
        if let idx = order.firstIndex(of: profile.activeIP) {
            next = order[(idx + 1) % order.count]
        } else {
            next = order[0]
        }
        await switchNode(next)
    }

    func toggleLockCurrentNode() {
        profile.lockCurrentNode.toggle()
        saveProfile()
        appendAppLog(profile.lockCurrentNode ? "🔒 已锁定当前节点: \(profile.activeDisplayName)" : "🔓 已解锁节点自动切换")
    }

    func banCurrentNode() async {
        let cur = profile.activeIP
        guard cur != ServerProfile.directRealityID && cur != ServerProfile.directHy2ID else {
            appendAppLog("直连专线不支持拉黑，可直接切换其他节点")
            return
        }
        if !profile.bannedIPs.contains(cur) {
            profile.bannedIPs.append(cur)
            saveProfile()
            appendAppLog("已拉黑 CF 节点: \(cur)")
        }
        await smartSwitchNext()
    }

    func clearBannedNodes() {
        profile.bannedIPs.removeAll()
        saveProfile()
        appendAppLog("已清空 CF 拉黑列表")
    }

    func toggleWhitelistPreset(_ presetID: String) async {
        if let idx = profile.enabledWhitelistApps.firstIndex(of: presetID) {
            profile.enabledWhitelistApps.remove(at: idx)
        } else {
            profile.enabledWhitelistApps.append(presetID)
        }
        saveProfile()
        let name = AppWhitelistPreset.allPresets.first(where: { $0.id == presetID })?.name ?? presetID
        let enabled = profile.enabledWhitelistApps.contains(presetID)
        appendAppLog("\(enabled ? "✅ 已启用" : "⚪ 已关闭")白名单: \(name)")
        if isConnected {
            await reloadTunnel()
        }
    }

    func addCustomDirectDomain(_ raw: String) async {
        let cleaned = SingBoxConfigBuilder.cleanDomains([raw])
        guard let domain = cleaned.first else { return }
        if !profile.directDomains.contains(domain) {
            profile.directDomains.append(domain)
            saveProfile()
            appendAppLog("✅ 已添加自定义直连域名: \(domain)")
            if isConnected {
                await reloadTunnel()
            }
        }
    }

    func removeCustomDirectDomain(_ domain: String) async {
        profile.directDomains.removeAll { $0.lowercased() == domain.lowercased() }
        saveProfile()
        appendAppLog("已移除自定义直连域名: \(domain)")
        if isConnected {
            await reloadTunnel()
        }
    }

    func updateRoutingMode(_ mode: RoutingMode) async {
        guard profile.routingMode != mode else { return }
        profile.routingMode = mode
        saveProfile()
        appendAppLog("切换分流模式: \(mode.displayName)")
        if isConnected {
            await reloadTunnel()
        }
    }

    func reloadTunnel() async {
        guard let session = manager?.connection as? NETunnelProviderSession else {
            await connect()
            return
        }
        guard let data = "reload".data(using: .utf8) else { return }
        do {
            try session.sendProviderMessage(data) { [weak self] resp in
                let msg = resp.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                Task { @MainActor in
                    if msg == "ok" {
                        self?.appendAppLog("✅ 隧道配置已热重载")
                    } else if !msg.isEmpty {
                        self?.appendAppLog("热重载返回: \(msg)")
                    }
                }
            }
        } catch {
            appendAppLog("热重载失败，正在重新连接...")
            disconnect()
            try? await Task.sleep(nanoseconds: 500_000_000)
            await connect()
        }
    }

    func importFromURL(_ url: URL) {
        if url.isFileURL {
            Task { await importFromFileURL(url) }
            return
        }
        guard url.scheme?.lowercased() == "cfautoproxy" else { return }
        let hostCmd = (url.host ?? "").lowercased()
        switch hostCmd {
        case "disconnect", "stop", "off":
            disconnect()
            return
        case "connect", "start", "on":
            Task { await connect() }
            return
        case "toggle":
            if isConnected || isConnecting {
                disconnect()
            } else {
                Task { await connect() }
            }
            return
        default:
            break
        }
        guard let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let dataParam = comps.queryItems?.first(where: { $0.name == "data" })?.value else {
            return
        }
        var b64 = dataParam
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let rem = b64.count % 4
        if rem > 0 {
            b64 += String(repeating: "=", count: 4 - rem)
        }
        guard let raw = Data(base64Encoded: b64) else {
            errorBanner = "导入配置 Base64 解码失败"
            appendAppLog(errorBanner)
            return
        }
        applyImportedData(raw, sourceLabel: "URL Scheme")
    }

    func importFromFileURL(_ url: URL) async {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                url.stopAccessingSecurityScopedResource()
            }
        }
        do {
            let data = try Data(contentsOf: url)
            applyImportedData(data, sourceLabel: url.lastPathComponent)
            if isConnected {
                await reloadTunnel()
            }
        } catch {
            errorBanner = "读取配置文件失败: \(error.localizedDescription)"
            appendAppLog(errorBanner)
        }
    }

    private func applyImportedData(_ raw: Data, sourceLabel: String) {
        do {
            let imported = try ServerProfile.decodeFlexible(from: raw)
            self.profile = imported
            try imported.save()
            errorBanner = ""
            let rText = imported.directLine?.hasReality == true ? "含 Reality" : "无 Reality"
            let hText = imported.directLine?.hasHy2 == true ? "含 Hy2" : "无 Hy2"
            appendAppLog("✅ 已导入 [\(sourceLabel)]：\(imported.nodes.count) 个 CF 节点 | \(rText) / \(hText) | 白名单 \(imported.enabledWhitelistApps.count) 个应用")
        } catch {
            errorBanner = "导入配置 JSON 解析失败: \(error.localizedDescription)"
            appendAppLog(errorBanner)
        }
    }

    func compareDirectLines() async {
        guard !isComparingDirect else { return }
        isComparingDirect = true
        directCompareResult = "正在对比测速专线与 CF 节点..."
        appendAppLog("⚡ 开始对比测速 7950X-Reality / 7950X-Hy2 / CF 节点...")

        let dl = profile.directLine
        let port = UInt16(profile.port)
        let cfTarget = (!profile.activeIP.hasPrefix("direct:") && !profile.activeIP.isEmpty)
            ? profile.activeIP
            : (profile.nodes.first?.ip ?? "")

        var parts: [String] = []
        if let dl, dl.hasReality {
            let ms = await Self.probeTCP(ip: dl.host, port: UInt16(dl.realityPort), timeoutSec: 2.5)
            parts.append("Reality: \(ms.map { "\($0)ms" } ?? "超时")")
        }
        if let dl, dl.hasHy2 {
            let ok = await Self.probeUDP(ip: dl.host, port: UInt16(dl.hy2Port), timeoutSec: 1.5)
            parts.append("Hy2(UDP): \(ok ? "可达" : "受限/无响应")")
        }
        if !cfTarget.isEmpty {
            let ms = await Self.probeTCP(ip: cfTarget, port: port, timeoutSec: 2.5)
            parts.append("CF(\(cfTarget)): \(ms.map { "\($0)ms" } ?? "超时")")
        }

        let summary = parts.isEmpty ? "无可测节点" : parts.joined(separator: " | ")
        directCompareResult = summary
        appendAppLog("⚡ 对比结果 — \(summary)")
        isComparingDirect = false
    }

    func benchmarkCFNodes() async {
        guard !isBenchmarking else { return }
        isBenchmarking = true
        let banned = Set(profile.bannedIPs)
        let candidates = profile.nodes.filter { !banned.contains($0.ip) }
        benchmarkProgress = "正在测速 \(candidates.count) 个 CF 节点..."
        appendAppLog("开始并发优选 \(candidates.count) 个 CF 节点 (TCP:\(profile.port))...")

        let port = UInt16(profile.port)
        var results: [CFNode] = []

        await withTaskGroup(of: CFNode.self) { group in
            var idx = 0
            let maxConcurrent = 10

            while idx < min(maxConcurrent, candidates.count) {
                let node = candidates[idx]
                idx += 1
                group.addTask {
                    let ms = await Self.probeTCP(ip: node.ip, port: port, timeoutSec: 2.0)
                    var updated = node
                    updated.latencyMs = ms
                    if ms == nil { updated.failCount += 1 } else { updated.failCount = 0 }
                    return updated
                }
            }

            for await res in group {
                results.append(res)
                benchmarkProgress = "已测速 \(results.count) / \(candidates.count)"
                if idx < candidates.count {
                    let node = candidates[idx]
                    idx += 1
                    group.addTask {
                        let ms = await Self.probeTCP(ip: node.ip, port: port, timeoutSec: 2.0)
                        var updated = node
                        updated.latencyMs = ms
                        if ms == nil { updated.failCount += 1 } else { updated.failCount = 0 }
                        return updated
                    }
                }
            }
        }

        results.sort { a, b in
            (a.latencyMs ?? 99999) < (b.latencyMs ?? 99999)
        }

        let bannedNodes = profile.nodes.filter { banned.contains($0.ip) }
        profile.nodes = results + bannedNodes
        if let best = results.first, let ms = best.latencyMs {
            profile.activeIP = best.ip
            saveProfile()
            appendAppLog("✅ 优选完成，最快节点: \(best.ip) (\(best.region), \(ms)ms)")
            benchmarkProgress = "最快: \(best.ip) (\(ms)ms)"
            if isConnected {
                await reloadTunnel()
            } else {
                await connect()
            }
        } else {
            saveProfile()
            appendAppLog("❌ 本轮未发现可用 CF 节点，可切换 7950X-Reality 专线")
            benchmarkProgress = "未找到可用节点"
        }

        isBenchmarking = false
    }

    private static func probeTCP(ip: String, port: UInt16, timeoutSec: Double) async -> Int? {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return nil }
        return await withCheckedContinuation { continuation in
            let start = CFAbsoluteTimeGetCurrent()
            let conn = NWConnection(host: NWEndpoint.Host(ip), port: nwPort, using: .tcp)
            let queue = DispatchQueue(label: "cf.probe.\(ip).\(port)")
            let lock = NSLock()
            var finished = false

            func finish(_ value: Int?) {
                lock.lock()
                if finished {
                    lock.unlock()
                    return
                }
                finished = true
                lock.unlock()
                conn.cancel()
                continuation.resume(returning: value)
            }

            conn.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    let ms = Int((CFAbsoluteTimeGetCurrent() - start) * 1000)
                    finish(max(1, ms))
                case .failed, .cancelled:
                    finish(nil)
                default:
                    break
                }
            }
            conn.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeoutSec) {
                finish(nil)
            }
        }
    }

    private static func probeUDP(ip: String, port: UInt16, timeoutSec: Double) async -> Bool {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return false }
        return await withCheckedContinuation { continuation in
            let conn = NWConnection(host: NWEndpoint.Host(ip), port: nwPort, using: .udp)
            let queue = DispatchQueue(label: "cf.udp.\(ip).\(port)")
            let lock = NSLock()
            var finished = false

            func finish(_ ok: Bool) {
                lock.lock()
                if finished {
                    lock.unlock()
                    return
                }
                finished = true
                lock.unlock()
                conn.cancel()
                continuation.resume(returning: ok)
            }

            conn.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    finish(true)
                case .failed, .cancelled:
                    finish(false)
                default:
                    break
                }
            }
            conn.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeoutSec) {
                finish(false)
            }
        }
    }

    func runRealSplitTest() async {
        guard !isTestingSplit else { return }
        isTestingSplit = true
        splitTestResult = "正在通过系统隧道实测 有度 / 百度 (直连) + Google / X (代理)..."
        appendAppLog("🩺 开始真实链路分流测试 (走系统 TUN)...")

        async let youduApiRes = Self.probeURL("https://api.youdu.net", timeout: 6)
        async let youduCorpRes = Self.probeURL("http://maxvision.eicp.net:7080", timeout: 6)
        async let cnRes = Self.probeURL("https://www.baidu.com", timeout: 6)
        async let googleRes = Self.probeURL("https://www.google.com/generate_204", timeout: 8)
        async let xRes = Self.probeURL("https://x.com", timeout: 8)

        let (ydApi, ydCorp, cn, gg, xx) = await (youduApiRes, youduCorpRes, cnRes, googleRes, xRes)
        let summary = "有度API: \(ydApi) | 公司有度: \(ydCorp)\n百度: \(cn) | Google: \(gg) | X: \(xx)"
        splitTestResult = summary
        appendAppLog("🩺 实测结果 — \(summary.replacingOccurrences(of: "\n", with: " | "))")
        isTestingSplit = false
    }

    private static func probeURL(_ urlStr: String, timeout: TimeInterval) async -> String {
        guard let url = URL(string: urlStr) else { return "URL无效" }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
        req.httpMethod = "HEAD"
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = timeout
        cfg.timeoutIntervalForResource = timeout
        let session = URLSession(configuration: cfg)
        let start = CFAbsoluteTimeGetCurrent()
        do {
            let (_, resp) = try await session.data(for: req)
            let ms = Int((CFAbsoluteTimeGetCurrent() - start) * 1000)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            return "✅ \(code) (\(ms)ms)"
        } catch {
            return "❌ 失败"
        }
    }
}
