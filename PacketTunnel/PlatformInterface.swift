import Darwin
import Foundation
import Libbox
import Network
import NetworkExtension

private func runBlocking<T>(_ block: @escaping () async throws -> T) throws -> T {
    let semaphore = DispatchSemaphore(value: 0)
    var result: Result<T, Error>!
    Task.detached {
        do {
            let value = try await block()
            result = .success(value)
        } catch {
            result = .failure(error)
        }
        semaphore.signal()
    }
    semaphore.wait()
    return try result.get()
}

private final class NetworkInterfaceArray: NSObject, LibboxNetworkInterfaceIteratorProtocol {
    private var iterator: IndexingIterator<[LibboxNetworkInterface]>
    private var nextValue: LibboxNetworkInterface?

    init(_ array: [LibboxNetworkInterface]) {
        self.iterator = array.makeIterator()
        super.init()
    }

    func hasNext() -> Bool {
        nextValue = iterator.next()
        return nextValue != nil
    }

    func next() -> LibboxNetworkInterface? {
        nextValue
    }
}

final class PlatformInterface: NSObject, LibboxPlatformInterfaceProtocol {
    private unowned let tunnel: PacketTunnelProvider
    private var networkSettings: NEPacketTunnelNetworkSettings?
    private var nwMonitor: NWPathMonitor?
    private let monitorQueue = DispatchQueue(label: "com.thvse.cfautoproxy.nwmonitor")
    private var lastDefaultKey: String = ""

    init(tunnel: PacketTunnelProvider) {
        self.tunnel = tunnel
        super.init()
    }

    func usePlatformAutoDetectControl() -> Bool {
        false
    }

    func autoDetectControl(_ fd: Int32) throws {}

    func openTun(_ options: (any LibboxTunOptionsProtocol)?, ret0_: UnsafeMutablePointer<Int32>?) throws {
        guard let options else {
            throw NSError(domain: "PlatformInterface", code: 1, userInfo: [NSLocalizedDescriptionKey: "Nil LibboxTunOptions"])
        }
        guard let ret0_ else {
            throw NSError(domain: "PlatformInterface", code: 2, userInfo: [NSLocalizedDescriptionKey: "Nil return fd pointer"])
        }

        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "127.0.0.1")
        if options.getAutoRoute() {
            settings.mtu = NSNumber(value: options.getMTU())

            let dnsBox = try options.getDNSServerAddress()
            let dnsServer = dnsBox.value
            if !dnsServer.isEmpty {
                let dnsSettings = NEDNSSettings(servers: [dnsServer])
                dnsSettings.matchDomains = [""]
                dnsSettings.matchDomainsNoSearch = true
                settings.dnsSettings = dnsSettings
            }

            var ipv4Addresses: [String] = []
            var ipv4Masks: [String] = []
            if let addrIter = options.getInet4Address() {
                while addrIter.hasNext() {
                    if let prefix = addrIter.next() {
                        ipv4Addresses.append(prefix.address())
                        ipv4Masks.append(prefix.mask())
                    }
                }
            }

            let ipv4Settings = NEIPv4Settings(addresses: ipv4Addresses, subnetMasks: ipv4Masks)
            var includedRoutes: [NEIPv4Route] = []
            var excludedRoutes: [NEIPv4Route] = []

            if let routeIter = options.getInet4RouteAddress() {
                while routeIter.hasNext() {
                    if let prefix = routeIter.next() {
                        let addr = prefix.address()
                        if !Self.isLoopbackIPv4(addr) {
                            includedRoutes.append(NEIPv4Route(destinationAddress: addr, subnetMask: prefix.mask()))
                        }
                    }
                }
            }
            if includedRoutes.isEmpty {
                includedRoutes.append(NEIPv4Route.default())
            }
            for (idx, addr) in ipv4Addresses.enumerated() where !Self.isLoopbackIPv4(addr) {
                includedRoutes.append(NEIPv4Route(destinationAddress: addr, subnetMask: ipv4Masks[idx]))
            }

            if let excludeIter = options.getInet4RouteExcludeAddress() {
                while excludeIter.hasNext() {
                    if let prefix = excludeIter.next() {
                        let addr = prefix.address()
                        if !Self.isLoopbackIPv4(addr) {
                            excludedRoutes.append(NEIPv4Route(destinationAddress: addr, subnetMask: prefix.mask()))
                        }
                    }
                }
            }

            ipv4Settings.includedRoutes = includedRoutes
            if !excludedRoutes.isEmpty {
                ipv4Settings.excludedRoutes = excludedRoutes
            }
            settings.ipv4Settings = ipv4Settings

            var ipv6Addresses: [String] = []
            var ipv6Prefixes: [NSNumber] = []
            if let addr6Iter = options.getInet6Address() {
                while addr6Iter.hasNext() {
                    if let prefix = addr6Iter.next() {
                        ipv6Addresses.append(prefix.address())
                        ipv6Prefixes.append(NSNumber(value: prefix.prefix()))
                    }
                }
            }
            if !ipv6Addresses.isEmpty {
                let ipv6Settings = NEIPv6Settings(addresses: ipv6Addresses, networkPrefixLengths: ipv6Prefixes)
                var ipv6Routes: [NEIPv6Route] = []
                if let route6Iter = options.getInet6RouteAddress() {
                    while route6Iter.hasNext() {
                        if let prefix = route6Iter.next() {
                            let addr = prefix.address()
                            if addr != "::1" {
                                ipv6Routes.append(NEIPv6Route(destinationAddress: addr, networkPrefixLength: NSNumber(value: prefix.prefix())))
                            }
                        }
                    }
                }
                if ipv6Routes.isEmpty {
                    ipv6Routes.append(NEIPv6Route.default())
                }
                ipv6Settings.includedRoutes = ipv6Routes
                settings.ipv6Settings = ipv6Settings
            }
        }

        if options.isHTTPProxyEnabled() {
            let proxySettings = NEProxySettings()
            let proxyServer = NEProxyServer(address: options.getHTTPProxyServer(), port: Int(options.getHTTPProxyServerPort()))
            proxySettings.httpServer = proxyServer
            proxySettings.httpsServer = proxyServer
            proxySettings.httpEnabled = true
            proxySettings.httpsEnabled = true
            settings.proxySettings = proxySettings
        }

        networkSettings = settings
        let sem = DispatchSemaphore(value: 0)
        var settingsError: Error?
        tunnel.setTunnelNetworkSettings(settings) { err in
            settingsError = err
            sem.signal()
        }
        if sem.wait(timeout: .now() + 8.0) == .timedOut {
            throw NSError(domain: "PlatformInterface", code: 4, userInfo: [NSLocalizedDescriptionKey: "setTunnelNetworkSettings timed out"])
        }
        if let settingsError {
            throw settingsError
        }

        if let tunFd = tunnel.packetFlow.value(forKeyPath: "socket.fileDescriptor") as? Int32, tunFd >= 0 {
            ret0_.pointee = tunFd
            AppGroupConfig.appendTunnelLog("TUN 就绪 (socket.fileDescriptor=\(tunFd))")
            return
        }

        let tunFdFromLoop = LibboxGetTunnelFileDescriptor()
        if tunFdFromLoop != -1 {
            ret0_.pointee = tunFdFromLoop
            AppGroupConfig.appendTunnelLog("TUN 就绪 (GetTunnelFileDescriptor=\(tunFdFromLoop))")
        } else {
            throw NSError(domain: "PlatformInterface", code: 3, userInfo: [NSLocalizedDescriptionKey: "Missing utun file descriptor"])
        }
    }

    private static func isLoopbackIPv4(_ address: String) -> Bool {
        address == "127.0.0.1" || address.hasPrefix("127.")
    }

    func writeLog(_ message: String?) {
        guard let message, !message.isEmpty else { return }
        AppGroupConfig.appendTunnelLog(message)
    }

    func useProcFS() -> Bool {
        false
    }

    func findConnectionOwner(
        _ ipProtocol: Int32,
        sourceAddress: String?,
        sourcePort: Int32,
        destinationAddress: String?,
        destinationPort: Int32,
        ret0_: UnsafeMutablePointer<Int32>?
    ) throws {
        throw NSError(domain: "PlatformInterface", code: 0, userInfo: [NSLocalizedDescriptionKey: "Not implemented on iOS"])
    }

    func packageName(byUid uid: Int32, error: NSErrorPointer) -> String {
        ""
    }

    func uid(byPackageName packageName: String?, ret0_: UnsafeMutablePointer<Int32>?) throws {
        throw NSError(domain: "PlatformInterface", code: 0, userInfo: [NSLocalizedDescriptionKey: "Not implemented on iOS"])
    }

    func startDefaultInterfaceMonitor(_ listener: (any LibboxInterfaceUpdateListenerProtocol)?) throws {
        guard let listener else { return }
        let monitor = NWPathMonitor()
        nwMonitor = monitor
        let semaphore = DispatchSemaphore(value: 0)
        var signaled = false

        monitor.pathUpdateHandler = { [weak self] path in
            self?.handlePathUpdate(listener: listener, path: path)
            if !signaled {
                signaled = true
                semaphore.signal()
            }
        }
        monitor.start(queue: monitorQueue)
        _ = semaphore.wait(timeout: .now() + 2.0)
    }

    private func handlePathUpdate(listener: any LibboxInterfaceUpdateListenerProtocol, path: Network.NWPath) {
        let physical = path.availableInterfaces.first { !$0.name.hasPrefix("utun") }
        guard path.status != .unsatisfied, let iface = physical else {
            if lastDefaultKey != "none" {
                lastDefaultKey = "none"
                listener.updateDefaultInterface("", interfaceIndex: -1, isExpensive: false, isConstrained: false)
            }
            return
        }
        let key = "\(iface.name)#\(iface.index)#\(path.isExpensive)#\(path.isConstrained)"
        if key != lastDefaultKey {
            lastDefaultKey = key
            listener.updateDefaultInterface(iface.name, interfaceIndex: Int32(iface.index), isExpensive: path.isExpensive, isConstrained: path.isConstrained)
        }
    }

    func closeDefaultInterfaceMonitor(_ listener: (any LibboxInterfaceUpdateListenerProtocol)?) throws {
        nwMonitor?.cancel()
        nwMonitor = nil
        lastDefaultKey = ""
    }

    func getInterfaces() throws -> any LibboxNetworkInterfaceIteratorProtocol {
        guard let monitor = nwMonitor else {
            return NetworkInterfaceArray([])
        }
        let path = monitor.currentPath
        if path.status == .unsatisfied {
            return NetworkInterfaceArray([])
        }
        var items: [LibboxNetworkInterface] = []
        for it in path.availableInterfaces where !it.name.hasPrefix("utun") {
            let obj = LibboxNetworkInterface()
            obj.name = it.name
            obj.index = Int32(it.index)
            obj.mtu = 1500
            obj.flags = Int32(IFF_UP | IFF_RUNNING)
            switch it.type {
            case .wifi:
                obj.type = LibboxInterfaceTypeWIFI
            case .cellular:
                obj.type = LibboxInterfaceTypeCellular
            case .wiredEthernet:
                obj.type = LibboxInterfaceTypeEthernet
            default:
                obj.type = LibboxInterfaceTypeOther
            }
            items.append(obj)
        }
        return NetworkInterfaceArray(items)
    }

    func underNetworkExtension() -> Bool {
        true
    }

    func includeAllNetworks() -> Bool {
        false
    }

    func readWIFIState() -> LibboxWIFIState? {
        nil
    }

    func clearDNSCache() {
        guard let networkSettings else { return }
        tunnel.reasserting = true
        defer { tunnel.reasserting = false }
        let sem1 = DispatchSemaphore(value: 0)
        tunnel.setTunnelNetworkSettings(nil) { _ in sem1.signal() }
        _ = sem1.wait(timeout: .now() + 2.0)
        let sem2 = DispatchSemaphore(value: 0)
        tunnel.setTunnelNetworkSettings(networkSettings) { _ in sem2.signal() }
        _ = sem2.wait(timeout: .now() + 2.0)
    }

    func send(_ notification: LibboxNotification?) throws {}

    func reset() {
        networkSettings = nil
        nwMonitor?.cancel()
        nwMonitor = nil
        lastDefaultKey = ""
    }
}
