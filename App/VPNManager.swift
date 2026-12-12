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
    @Published var errorBanner: String = ""

    private var manager: NETunnelProviderManager?
    private var statusObserver: NSObjectProtocol?
    private var logTimer: Timer?

    init() {
        appendAppLog("CF-AutoProxy v6 (sing-box Libbox 内核) 已就绪")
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
            let combined = tLogs
            if combined.last != logs.last {
                for line in combined.suffix(12) where !logs.contains(line) {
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

            appendAppLog("正在连接: \(profile.activeDisplayName) [\(profile.routingMode.displayName)]")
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
        guard url.scheme?.lowercased() == "cfautoproxy",
              let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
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
        do {
            let imported = try JSONDecoder().decode(ServerProfile.self, from: raw)
            self.profile = imported
            try imported.save()
            errorBanner = ""
            appendAppLog("✅ 已成功导入配置（\(imported.nodes.count) 个 CF 节点，默认模式: \(imported.routingMode.displayName)）")
        } catch {
            errorBanner = "导入配置 JSON 解析失败: \(error.localizedDescription)"
            appendAppLog(errorBanner)
        }
    }

    func benchmarkCFNodes() async {
        guard !isBenchmarking else { return }
        isBenchmarking = true
        benchmarkProgress = "正在测速 \(profile.nodes.count) 个 CF 节点..."
        appendAppLog("开始并发优选 \(profile.nodes.count) 个 CF 节点 (TCP:\(profile.port))...")

        let candidates = profile.nodes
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
            let la = a.latencyMs ?? 99999
            let lb = b.latencyMs ?? 99999
            return la < lb
        }

        profile.nodes = results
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
            let queue = DispatchQueue(label: "cf.probe.\(ip)")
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

    func runRealSplitTest() async {
        guard !isTestingSplit else { return }
        isTestingSplit = true
        splitTestResult = "正在通过系统隧道实测国内直连 + 海外代理..."
        appendAppLog("🩺 开始真实链路分流测试 (走系统 TUN，不走本地回环)...")

        async let cnRes = Self.probeURL("https://www.baidu.com", timeout: 6)
        async let googleRes = Self.probeURL("https://www.google.com/generate_204", timeout: 8)
        async let xRes = Self.probeURL("https://x.com", timeout: 8)

        let (cn, gg, xx) = await (cnRes, googleRes, xRes)
        let summary = "国内百度: \(cn) | Google: \(gg) | X: \(xx)"
        splitTestResult = summary
        appendAppLog("🩺 实测结果 — \(summary)")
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
