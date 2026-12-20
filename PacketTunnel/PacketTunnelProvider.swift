import Foundation
import Libbox
import NetworkExtension

final class PacketTunnelProvider: NEPacketTunnelProvider {
    private var boxService: LibboxBoxService?
    private var platformInterface: PlatformInterface?

    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        AppGroupConfig.clearTunnelLog()
        AppGroupConfig.appendTunnelLog("正在启动 sing-box 内核...")

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else {
                completionHandler(NSError(domain: "PacketTunnel", code: -1, userInfo: [NSLocalizedDescriptionKey: "Provider deallocated"]))
                return
            }
            do {
                try self.prepareDirectoriesAndRules()
                try self.setupLibbox()
                try self.startSingBoxService()
                AppGroupConfig.appendTunnelLog("VPN 隧道启动成功 (gVisor + FakeIP)")
                completionHandler(nil)
            } catch {
                AppGroupConfig.appendTunnelLog("启动失败: \(error.localizedDescription)")
                completionHandler(error)
            }
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        AppGroupConfig.appendTunnelLog("正在停止隧道 (reason=\(reason.rawValue))")
        stopSingBoxService()
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) {
            completionHandler()
        }
    }

    override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)?) {
        let cmd = String(data: messageData, encoding: .utf8) ?? ""
        if cmd == "reload" {
            DispatchQueue.global().async { [weak self] in
                guard let self else {
                    completionHandler?(nil)
                    return
                }
                do {
                    self.reasserting = true
                    self.stopSingBoxService()
                    try self.startSingBoxService()
                    self.reasserting = false
                    AppGroupConfig.appendTunnelLog("配置已热重载生效")
                    completionHandler?("ok".data(using: .utf8))
                } catch {
                    self.reasserting = false
                    AppGroupConfig.appendTunnelLog("热重载失败: \(error.localizedDescription)")
                    completionHandler?("err:\(error.localizedDescription)".data(using: .utf8))
                }
            }
            return
        }
        completionHandler?("alive".data(using: .utf8))
    }

    override func sleep(completionHandler: @escaping () -> Void) {
        boxService?.pause()
        completionHandler()
    }

    override func wake() {
        boxService?.wake()
    }

    private func prepareDirectoriesAndRules() throws {
        let fm = FileManager.default
        for dir in [AppGroupConfig.containerURL, AppGroupConfig.workingDirectoryURL, AppGroupConfig.tempDirectoryURL, AppGroupConfig.rulesDirectoryURL] {
            if !fm.fileExists(atPath: dir.path) {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            }
        }

        let ruleFiles = ["geosite-cn.srs", "geoip-cn.srs", "geosite-geolocation-!cn.srs"]
        let bundleRulesDir = Bundle.main.resourceURL?.appendingPathComponent("Rules", isDirectory: true)
        for file in ruleFiles {
            let dest = AppGroupConfig.rulesDirectoryURL.appendingPathComponent(file)
            if let src = bundleRulesDir?.appendingPathComponent(file), fm.fileExists(atPath: src.path) {
                if fm.fileExists(atPath: dest.path) {
                    try? fm.removeItem(at: dest)
                }
                try fm.copyItem(at: src, to: dest)
            } else if let direct = Bundle.main.url(forResource: file, withExtension: nil), fm.fileExists(atPath: direct.path) {
                if fm.fileExists(atPath: dest.path) {
                    try? fm.removeItem(at: dest)
                }
                try fm.copyItem(at: direct, to: dest)
            }
        }
    }

    private func setupLibbox() throws {
        let setupOptions = LibboxSetupOptions()
        setupOptions.basePath = AppGroupConfig.containerURL.path
        setupOptions.workingPath = AppGroupConfig.workingDirectoryURL.path
        setupOptions.tempPath = AppGroupConfig.tempDirectoryURL.path
        setupOptions.fixAndroidStack = false

        var setupError: NSError?
        LibboxSetup(setupOptions, &setupError)
        if let setupError {
            throw setupError
        }
        LibboxSetMemoryLimit(true)
    }

    private func startSingBoxService() throws {
        let profile = ServerProfile.load()
        guard profile.isConfigured else {
            throw NSError(domain: "PacketTunnel", code: 10, userInfo: [NSLocalizedDescriptionKey: "请先导入或填写服务端 UUID 与域名配置"])
        }

        let jsonConfig = try SingBoxConfigBuilder.buildJSON(profile: profile, rulesDir: AppGroupConfig.rulesDirectoryURL)
        AppGroupConfig.appendTunnelLog("节点: \(profile.activeDisplayName) 模式: \(profile.routingMode.displayName) 白名单: \(profile.effectiveDirectDomains.count) 域名")

        let pInterface = PlatformInterface(tunnel: self)
        self.platformInterface = pInterface

        var newError: NSError?
        guard let service = LibboxNewService(jsonConfig, pInterface, &newError) else {
            throw newError ?? NSError(domain: "PacketTunnel", code: 11, userInfo: [NSLocalizedDescriptionKey: "LibboxNewService returned nil"])
        }
        try service.start()
        self.boxService = service
    }

    private func stopSingBoxService() {
        try? boxService?.close()
        boxService = nil
        platformInterface?.reset()
        platformInterface = nil
    }
}
