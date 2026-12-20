import Foundation

public enum AppGroupConfig {
    public static let suiteID = "group.com.thvse.cfautoproxy"
    public static let profileFileName = "profile.json"
    public static let tunnelLogFileName = "tunnel.log"
    public static let rulesFolderName = "Rules"

    public static var containerURL: URL {
        if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: suiteID) {
            return url
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
    }

    public static var profileURL: URL {
        containerURL.appendingPathComponent(profileFileName)
    }

    public static var tunnelLogURL: URL {
        containerURL.appendingPathComponent(tunnelLogFileName)
    }

    public static var rulesDirectoryURL: URL {
        containerURL.appendingPathComponent(rulesFolderName, isDirectory: true)
    }

    public static var workingDirectoryURL: URL {
        containerURL.appendingPathComponent("Working", isDirectory: true)
    }

    public static var tempDirectoryURL: URL {
        containerURL.appendingPathComponent("Temp", isDirectory: true)
    }

    public static func appendTunnelLog(_ line: String) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let df = DateFormatter()
        df.dateFormat = "HH:mm:ss"
        let entry = "[\(df.string(from: Date()))] \(trimmed)\n"
        guard let data = entry.data(using: .utf8) else { return }
        let url = tunnelLogURL
        if FileManager.default.fileExists(atPath: url.path) {
            if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
               let size = attrs[.size] as? UInt64, size > 128 * 1024 {
                try? "".data(using: .utf8)?.write(to: url, options: .atomic)
            }
            if let handle = try? FileHandle(forWritingTo: url) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
                return
            }
        }
        try? data.write(to: url, options: .atomic)
    }

    public static func readTunnelLogs(maxLines: Int = 80) -> [String] {
        guard let content = try? String(contentsOf: tunnelLogURL, encoding: .utf8) else {
            return []
        }
        let lines = content.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        if lines.count <= maxLines {
            return lines
        }
        return Array(lines.suffix(maxLines))
    }

    public static func clearTunnelLog() {
        try? "".data(using: .utf8)?.write(to: tunnelLogURL, options: .atomic)
    }
}

public enum RoutingMode: String, Codable, CaseIterable, Identifiable {
    case bypassCN = "BypassCn"
    case blacklist = "Blacklist"
    case global = "Global"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .bypassCN: return "绕过大陆"
        case .blacklist: return "黑名单模式"
        case .global: return "全局代理"
        }
    }

    public var subtitle: String {
        switch self {
        case .bypassCN: return "国内 App 与白名单域名本地直连（不走 FakeIP），海外站点自动走代理（推荐）"
        case .blacklist: return "仅代理清单与海外常见站点走代理，其余全部直连"
        case .global: return "除局域网与节点本身外，所有流量全部走代理"
        }
    }
}

public struct AppWhitelistPreset: Identifiable, Hashable {
    public let id: String
    public let name: String
    public let icon: String
    public let domains: [String]

    public init(id: String, name: String, icon: String, domains: [String]) {
        self.id = id
        self.name = name
        self.icon = icon
        self.domains = domains
    }

    public static let allPresets: [AppWhitelistPreset] = [
        AppWhitelistPreset(
            id: "youdu",
            name: "有度(公司)",
            icon: "building.2.fill",
            domains: [
                "maxvision.eicp.net", "eicp.net", "oray.com", "oray.net",
                "youdu.cn", "youdu.im", "youdu.net", "xindai.cn"
            ]
        ),
        AppWhitelistPreset(
            id: "wechat",
            name: "微信",
            icon: "message.fill",
            domains: [
                "qq.com", "weixin.qq.com", "wechat.com", "weixin.com", "wx.qq.com",
                "qpic.cn", "qlogo.cn", "gtimg.cn", "gtimg.com", "tenpay.com",
                "servicewechat.com", "weixinbridge.com", "tencent.com",
                "tencent-cloud.net", "myqcloud.com", "wechatpay.cn"
            ]
        ),
        AppWhitelistPreset(
            id: "douyin",
            name: "抖音",
            icon: "play.rectangle.fill",
            domains: [
                "douyin.com", "douyincdn.com", "douyinpic.com", "douyinvod.com",
                "douyinstatic.com", "douyinliving.com", "iesdouyin.com", "amemv.com",
                "snssdk.com", "bytedance.com", "bytedance.net", "byteimg.com",
                "bytetos.com", "bytegecko.com", "bytegoofy.com", "bytescm.com",
                "bytecdn.cn", "pstatp.com", "zjcdn.com", "zijieapi.com",
                "toutiao.com", "toutiaoapi.com", "volccdn.com"
            ]
        ),
        AppWhitelistPreset(
            id: "alipay",
            name: "支付宝",
            icon: "creditcard.fill",
            domains: [
                "alipay.com", "alipayobjects.com", "alipaydns.com",
                "antgroup.com", "antfin.com", "alicdn.com", "aliyun.com",
                "aliyuncs.com", "taobao.com", "tmall.com", "amap.com"
            ]
        ),
        AppWhitelistPreset(
            id: "unionpay",
            name: "云闪付",
            icon: "wave.3.right.circle.fill",
            domains: [
                "95516.com", "unionpay.com", "unionpaysecure.com",
                "unionpayintl.com", "cup.com.cn"
            ]
        ),
        AppWhitelistPreset(
            id: "huabao",
            name: "华宝智投",
            icon: "chart.line.uptrend.xyaxis",
            domains: [
                "touker.com", "hbzq.com", "hwabao.cn",
                "cnhbstock.com", "hbsec.com.cn"
            ]
        ),
        AppWhitelistPreset(
            id: "chelaile",
            name: "车来了",
            icon: "bus.fill",
            domains: [
                "chelaile.net.cn", "chelaile.com", "chelaile.cn",
                "yuangongbao.com", "metabus.cn"
            ]
        ),
        AppWhitelistPreset(
            id: "pinduoduo",
            name: "拼多多",
            icon: "bag.fill",
            domains: [
                "pinduoduo.com", "yangkeduo.com", "pddpic.com", "pddstat.com",
                "pddcdn.com", "pddugc.com", "pinduoduo.net", "pdd.com",
                "hutaojie.com", "duoduocdn.com", "pddstatic.com"
            ]
        ),
        AppWhitelistPreset(
            id: "wzry",
            name: "王者荣耀",
            icon: "gamecontroller.fill",
            domains: [
                "smoba.qq.com", "pvp.qq.com", "wzry.qq.com", "game.qq.com",
                "msdk.qq.com", "igamecj.com", "gcloudsdk.com", "ieganquan.com",
                "tgp.qq.com", "wegame.com.cn", "midasbuy.com", "qq.com",
                "gtimg.com", "gtimg.cn", "qpic.cn", "qlogo.cn",
                "tencent.com", "tencent-cloud.net", "myqcloud.com", "qcloud.com",
                "qcloudcdn.com", "tdnsv5.com", "tdnsv6.com", "tdnsv8.com",
                "dnspod.cn", "dnspod.com"
            ]
        ),
        AppWhitelistPreset(
            id: "yangji",
            name: "养基宝",
            icon: "chart.pie.fill",
            domains: [
                "yangjibao.com", "xiaobeiyangji.com", "betasmart.tech",
                "betasmart.cn", "xiaoduotou.com", "xiaoduotou.cn"
            ]
        ),
        AppWhitelistPreset(
            id: "doushengsheng",
            name: "抖省省",
            icon: "tag.fill",
            domains: [
                "doushengsheng.com", "douyin.com", "douyinpay.com", "douyincdn.com",
                "douyinpic.com", "douyinvod.com", "douyinstatic.com", "douyinliving.com",
                "iesdouyin.com", "amemv.com", "snssdk.com", "bytedance.com",
                "bytedance.net", "bytedns.net", "bytedns3.com", "byteimg.com",
                "bytetos.com", "bytegecko.com", "bytegoofy.com", "bytescm.com",
                "bytecdn.cn", "pstatp.com", "zjcdn.com", "zijieapi.com",
                "toutiao.com", "toutiaoapi.com", "volccdn.com", "volces.com",
                "ixigua.com"
            ]
        ),
        AppWhitelistPreset(
            id: "doubao",
            name: "豆包",
            icon: "sparkles",
            domains: [
                "doubao.com", "doubao.cn", "doubaoapps.com", "doubaocdn.com",
                "coze.cn", "volces.com", "volcengine.com", "volcengine.cn",
                "volcengineapi.com", "volccdn.com", "byteair.cn", "bytedance.com",
                "bytedance.net", "bytedns.net", "bytedns3.com", "byteimg.com",
                "byteimgc.com", "bytecimg.com", "bytetos.com", "bytegecko.com",
                "bytegoofy.com", "bytescm.com", "bytecdn.cn", "bytecdn.com",
                "bytecdn.net", "zijieapi.com", "snssdk.com"
            ]
        ),
        AppWhitelistPreset(
            id: "rail12306",
            name: "铁路12306",
            icon: "tram.fill",
            domains: [
                "12306.cn", "12306.com", "rails.cn", "railway.com.cn",
                "china-railway.com.cn", "95306.cn", "cr-travel.com"
            ]
        ),
        AppWhitelistPreset(
            id: "banks",
            name: "国内银行",
            icon: "banknote.fill",
            domains: [
                "abchina.com", "abchina.com.cn", "95599.cn",
                "ccb.com", "ccb.cn", "ccbids.cn", "ccb-life.com.cn", "95533.com",
                "cmbchina.com", "cmbchina.cn", "cmbimg.com", "cmburl.cn", "95555.com",
                "icbc.com.cn", "icbc.com", "boc.cn", "bankofchina.com",
                "bankcomm.com", "95559.com.cn", "psbc.com", "citicbank.com", "ecitic.com",
                "pingan.com", "pingan.com.cn", "spdb.com.cn", "cmbc.com.cn",
                "cib.com.cn", "cebbank.com", "hxb.com.cn", "cgbchina.com.cn",
                "bankofbeijing.com.cn", "bosc.cn", "nbcb.com.cn", "hzbank.com.cn",
                "picc.com", "picc.com.cn", "epicc.com.cn", "95518.com",
                "nucc.com", "cfca.com.cn", "pbccrc.org.cn"
            ]
        ),
        AppWhitelistPreset(
            id: "trading",
            name: "证券交易",
            icon: "chart.bar.fill",
            domains: [
                "eastmoney.com", "1234567.com.cn", "emsec.cn", "dfcfw.com",
                "10jqka.com.cn", "ths123.com", "hexin.cn", "citics.com", "gtja.com",
                "htsec.com", "htsc.com.cn", "zhangle.com", "cmschina.com", "gf.com.cn",
                "guosen.com.cn", "cicc.com", "csc108.com", "chinastock.com.cn",
                "swhysc.com", "ebscn.com", "xyzq.com.cn", "cjsc.com", "foundersec.com",
                "essence.com.cn", "hx168.com.cn", "xueqiu.com", "imedao.com",
                "sse.com.cn", "szse.cn", "bse.cn", "chinaclear.cn", "csrc.gov.cn",
                "amac.org.cn", "sac.net.cn", "cfmmc.com", "shfe.com.cn", "dce.com.cn",
                "czce.com.cn", "cffex.com.cn", "ine.cn"
            ]
        ),
        AppWhitelistPreset(
            id: "transit_gov",
            name: "一卡通政务",
            icon: "building.columns.fill",
            domains: [
                "bmac.com.cn", "bmac.cn", "yikatong.com.cn", "ebmac.cn",
                "bjykt.com", "bjykt.cn", "bjsubway.com", "122.gov.cn", "tmri.cn",
                "gab.gov.cn", "mps.gov.cn", "nhsa.gov.cn", "hsa.gov.cn", "gov.cn",
                "chinatax.gov.cn", "mohrss.gov.cn", "gjzwfw.gov.cn", "beijing.gov.cn",
                "189.cn", "chinatelecom.com.cn", "chinatelecom-h.com", "ct10000.com",
                "id6.me", "cmpassport.com", "10086.cn", "wo.cn", "10010.com"
            ]
        ),
        AppWhitelistPreset(
            id: "ecommerce",
            name: "淘宝京东美团",
            icon: "cart.fill",
            domains: [
                "taobao.com", "tmall.com", "tbcdn.cn", "taobaocdn.com", "alicdn.com",
                "mmstat.com", "goofish.com", "freshhema.com", "hmxs.cn", "damai.cn",
                "cainiao.com", "1688.com", "jd.com", "360buy.com", "360buyimg.com",
                "jdcloud.com", "jcloudcs.com", "jdpay.com", "jingdong.com", "3.cn",
                "meituan.com", "meituan.net", "sankuai.com", "dianping.com",
                "dpfile.com", "maoyan.com", "ddxq.mobi", "100.me", "dewu.com",
                "poizon.com", "shihuo.cn", "hupu.com", "zhuanzhuan.com", "58.com",
                "58cdn.com.cn", "anjuke.com", "sf-express.com", "sf-express.cn"
            ]
        ),
        AppWhitelistPreset(
            id: "social_media",
            name: "小红书B站快手",
            icon: "play.tv.fill",
            domains: [
                "xiaohongshu.com", "xhscdn.com", "xingin.com", "bilibili.com",
                "bilivideo.com", "bilivideo.cn", "hdslb.com", "biliapi.net",
                "biliapi.com", "acg.tv", "b23.tv", "kuaishou.com", "gifshow.com",
                "ksapisrv.com", "yximgs.com", "kwimgs.com", "kwaicdn.com", "kwai.net",
                "moonshot.cn", "kimi.com", "meeting.qq.com", "capcut.cn",
                "ulikecam.com", "jianying.com", "retouch.cn", "fanqienovel.com",
                "changdunovel.com", "hongguoduanju.com", "netease.com", "163.com",
                "126.com", "uu.163.com", "ezvizlife.com", "ys7.com"
            ]
        ),
        AppWhitelistPreset(
            id: "travel_life",
            name: "出行地图招聘",
            icon: "map.fill",
            domains: [
                "amap.com", "autonavi.com", "hellobike.com", "helloglobal.com",
                "qunar.com", "qunarzz.com", "suanya.cn", "ctrip.com", "c-ctrip.com",
                "chebada.com", "tongcheng.com", "ly.com", "zhipin.com",
                "bosszhipin.com", "zhaopin.com", "zhaopin.cn", "51job.com",
                "51jobcdn.com", "leoao.com", "giant.com.cn", "giantchina.com",
                "niimbot.com", "jc-ai.com", "suofang.com"
            ]
        ),
        AppWhitelistPreset(
            id: "cn_auth_sdk",
            name: "风控实名SDK",
            icon: "checkmark.shield.fill",
            domains: [
                "geetest.com", "dun.163.com", "dingxiang-inc.com", "shumei.com",
                "fengkongcloud.com", "captcha.qq.com", "verify.qq.com", "faceid.qq.com",
                "jpush.cn", "jiguang.cn", "getui.com", "igexin.com", "umeng.com",
                "umengcloud.com", "bugly.qq.com", "dns.alidns.com", "doh.pub", "dns.pub"
            ]
        )
    ]

    public static let defaultEnabledIDs: [String] = allPresets.map(\.id)
}

public struct CFNode: Codable, Identifiable, Equatable {
    public var id: String { ip }
    public var ip: String
    public var region: String
    public var latencyMs: Int?
    public var failCount: Int

    public init(ip: String, region: String = "CF", latencyMs: Int? = nil, failCount: Int = 0) {
        self.ip = ip
        self.region = region
        self.latencyMs = latencyMs
        self.failCount = failCount
    }
}

public struct DirectLineConfig: Codable, Equatable {
    public var host: String
    public var realityPort: Int
    public var realityUUID: String
    public var realityPublicKey: String
    public var realitySNI: String
    public var hy2Port: Int
    public var hy2Auth: String
    public var hy2SNI: String

    public init(
        host: String,
        realityPort: Int,
        realityUUID: String,
        realityPublicKey: String,
        realitySNI: String,
        hy2Port: Int,
        hy2Auth: String,
        hy2SNI: String = "tls"
    ) {
        self.host = host
        self.realityPort = realityPort
        self.realityUUID = realityUUID
        self.realityPublicKey = realityPublicKey
        self.realitySNI = realitySNI
        self.hy2Port = hy2Port
        self.hy2Auth = hy2Auth
        self.hy2SNI = hy2SNI
    }

    enum CodingKeys: String, CodingKey {
        case host, realityPort, realityUUID, realityPublicKey, realitySNI, hy2Port, hy2Auth, hy2SNI
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.host = try c.decodeIfPresent(String.self, forKey: .host) ?? ""
        self.realityPort = try c.decodeIfPresent(Int.self, forKey: .realityPort) ?? 0
        self.realityUUID = try c.decodeIfPresent(String.self, forKey: .realityUUID) ?? ""
        self.realityPublicKey = try c.decodeIfPresent(String.self, forKey: .realityPublicKey) ?? ""
        self.realitySNI = try c.decodeIfPresent(String.self, forKey: .realitySNI) ?? "www.cloudflare.com"
        self.hy2Port = try c.decodeIfPresent(Int.self, forKey: .hy2Port) ?? 0
        self.hy2Auth = try c.decodeIfPresent(String.self, forKey: .hy2Auth) ?? ""
        self.hy2SNI = try c.decodeIfPresent(String.self, forKey: .hy2SNI) ?? "tls"
    }

    public var hasReality: Bool {
        !host.isEmpty && realityPort > 0 && !realityUUID.isEmpty && !realityPublicKey.isEmpty
    }

    public var hasHy2: Bool {
        !host.isEmpty && hy2Port > 0 && !hy2Auth.isEmpty
    }

    public static let empty = DirectLineConfig(
        host: "",
        realityPort: 0,
        realityUUID: "",
        realityPublicKey: "",
        realitySNI: "www.cloudflare.com",
        hy2Port: 0,
        hy2Auth: "",
        hy2SNI: "tls"
    )
}

public struct ServerProfile: Codable, Equatable {
    public static let directRealityID = "direct:7950x-reality"
    public static let directHy2ID = "direct:7950x-hy2"
    public static let currentWhitelistVersion = 3

    public static let coreDirectDomains: [String] = [
        "cn", "apple.com", "icloud.com", "cdn-apple.com",
        "thvsefr.com", "feishu.cn", "feishu.com",
        "alipan.com", "aliyundrive.com", "bing.com",
        "baidu.com", "jd.com", "bilibili.com", "12306.cn"
    ]

    public var uuid: String
    public var host: String
    public var sni: String
    public var port: Int
    public var path: String
    public var fingerprint: String
    public var activeIP: String
    public var routingMode: RoutingMode
    public var nodes: [CFNode]
    public var proxyDomains: [String]
    public var directDomains: [String]
    public var directLine: DirectLineConfig?
    public var enabledWhitelistApps: [String]
    public var whitelistVersion: Int
    public var lockCurrentNode: Bool
    public var autoFailover: Bool
    public var bannedIPs: [String]

    public init(
        uuid: String,
        host: String,
        sni: String,
        port: Int,
        path: String,
        fingerprint: String,
        activeIP: String,
        routingMode: RoutingMode,
        nodes: [CFNode],
        proxyDomains: [String],
        directDomains: [String],
        directLine: DirectLineConfig?,
        enabledWhitelistApps: [String] = AppWhitelistPreset.defaultEnabledIDs,
        whitelistVersion: Int = ServerProfile.currentWhitelistVersion,
        lockCurrentNode: Bool = false,
        autoFailover: Bool = true,
        bannedIPs: [String] = []
    ) {
        self.uuid = uuid
        self.host = host
        self.sni = sni
        self.port = port
        self.path = path
        self.fingerprint = fingerprint
        self.activeIP = activeIP
        self.routingMode = routingMode
        self.nodes = nodes
        self.proxyDomains = proxyDomains
        self.directDomains = directDomains
        self.directLine = directLine
        self.enabledWhitelistApps = enabledWhitelistApps
        self.whitelistVersion = whitelistVersion
        self.lockCurrentNode = lockCurrentNode
        self.autoFailover = autoFailover
        self.bannedIPs = bannedIPs
    }

    enum CodingKeys: String, CodingKey {
        case uuid, host, sni, port, path, fingerprint, activeIP, routingMode
        case nodes, proxyDomains, directDomains, directLine
        case enabledWhitelistApps, whitelistVersion, lockCurrentNode, autoFailover, bannedIPs
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.uuid = try c.decodeIfPresent(String.self, forKey: .uuid) ?? ""
        self.host = try c.decodeIfPresent(String.self, forKey: .host) ?? ""
        self.sni = try c.decodeIfPresent(String.self, forKey: .sni) ?? ""
        self.port = try c.decodeIfPresent(Int.self, forKey: .port) ?? 8443
        self.path = try c.decodeIfPresent(String.self, forKey: .path) ?? "/ws"
        self.fingerprint = try c.decodeIfPresent(String.self, forKey: .fingerprint) ?? "chrome"
        self.activeIP = try c.decodeIfPresent(String.self, forKey: .activeIP) ?? ""
        self.routingMode = try c.decodeIfPresent(RoutingMode.self, forKey: .routingMode) ?? .bypassCN
        self.nodes = try c.decodeIfPresent([CFNode].self, forKey: .nodes) ?? []
        self.proxyDomains = try c.decodeIfPresent([String].self, forKey: .proxyDomains) ?? []
        self.directDomains = try c.decodeIfPresent([String].self, forKey: .directDomains) ?? []
        self.directLine = try c.decodeIfPresent(DirectLineConfig.self, forKey: .directLine)
        var apps = try c.decodeIfPresent([String].self, forKey: .enabledWhitelistApps) ?? AppWhitelistPreset.defaultEnabledIDs
        let ver = try c.decodeIfPresent(Int.self, forKey: .whitelistVersion) ?? 1
        if ver < 2 {
            let v2AddedIDs = ["pinduoduo", "wzry", "yangji", "doushengsheng", "doubao", "rail12306"]
            for id in v2AddedIDs where !apps.contains(id) {
                apps.append(id)
            }
        }
        if ver < 3 {
            let v3AddedIDs = ["banks", "trading", "transit_gov", "ecommerce", "social_media", "travel_life", "cn_auth_sdk"]
            for id in v3AddedIDs where !apps.contains(id) {
                apps.append(id)
            }
        }
        self.enabledWhitelistApps = apps
        self.whitelistVersion = Self.currentWhitelistVersion
        self.lockCurrentNode = try c.decodeIfPresent(Bool.self, forKey: .lockCurrentNode) ?? false
        self.autoFailover = try c.decodeIfPresent(Bool.self, forKey: .autoFailover) ?? true
        self.bannedIPs = try c.decodeIfPresent([String].self, forKey: .bannedIPs) ?? []
    }

    public var effectiveDirectDomains: [String] {
        var combined: [String] = directDomains + Self.coreDirectDomains
        let enabledSet = Set(enabledWhitelistApps)
        for preset in AppWhitelistPreset.allPresets where enabledSet.contains(preset.id) {
            combined.append(contentsOf: preset.domains)
        }
        return SingBoxConfigBuilder.cleanDomains(combined)
    }

    public var isConfigured: Bool {
        if activeIP == Self.directRealityID {
            return directLine?.hasReality == true
        }
        if activeIP == Self.directHy2ID {
            return directLine?.hasHy2 == true
        }
        return !uuid.isEmpty && uuid != "00000000-0000-0000-0000-000000000000" && !host.isEmpty && host != "example.com"
    }

    public var activeDisplayName: String {
        switch activeIP {
        case Self.directRealityID: return "直连 · 7950X-Reality"
        case Self.directHy2ID: return "直连 · 7950X-Hysteria2"
        default: return activeIP
        }
    }

    public var activeRegion: String {
        switch activeIP {
        case Self.directRealityID: return "SJC-TCP直连"
        case Self.directHy2ID: return "SJC-UDP直连"
        default:
            return nodes.first(where: { $0.ip == activeIP })?.region ?? "CF"
        }
    }

    public static func placeholder() -> ServerProfile {
        ServerProfile(
            uuid: "00000000-0000-0000-0000-000000000000",
            host: "example.com",
            sni: "example.com",
            port: 8443,
            path: "/ws",
            fingerprint: "chrome",
            activeIP: "104.16.132.229",
            routingMode: .bypassCN,
            nodes: [
                CFNode(ip: "104.16.132.229", region: "CF"),
                CFNode(ip: "172.64.229.185", region: "CF"),
                CFNode(ip: "104.17.55.175", region: "CF")
            ],
            proxyDomains: [
                "google.com", "googleapis.com", "gstatic.com", "googlevideo.com",
                "youtube.com", "ytimg.com", "x.com", "twitter.com", "twimg.com", "t.co",
                "github.com", "githubusercontent.com", "openai.com", "chatgpt.com",
                "anthropic.com", "claude.ai", "telegram.org", "discord.com",
                "groq.com", "sambanova.ai", "huggingface.co"
            ],
            directDomains: [
                "feishu.cn", "feishu.com", "alipan.com", "aliyundrive.com",
                "longcat.chat", "a6api.vip", "bing.com", "steamcontent.com",
                "masuit.org"
            ],
            directLine: .empty,
            enabledWhitelistApps: AppWhitelistPreset.defaultEnabledIDs,
            whitelistVersion: Self.currentWhitelistVersion,
            lockCurrentNode: false,
            autoFailover: true,
            bannedIPs: []
        )
    }

    public static func decodeFlexible(from data: Data) throws -> ServerProfile {
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let cfg = json["cfg"] as? [String: Any] {
            return fromPCProfileJSON(root: json, cfg: cfg)
        }
        var decoded = try JSONDecoder().decode(ServerProfile.self, from: data)
        if decoded.enabledWhitelistApps.isEmpty && !AppWhitelistPreset.defaultEnabledIDs.isEmpty {
            decoded.enabledWhitelistApps = AppWhitelistPreset.defaultEnabledIDs
        }
        return decoded
    }

    private static func fromPCProfileJSON(root: [String: Any], cfg: [String: Any]) -> ServerProfile {
        let uuid = cfg["uuid"] as? String ?? ""
        let host = cfg["host"] as? String ?? ""
        let sni = cfg["sni"] as? String ?? host
        let port = (cfg["port"] as? NSNumber)?.intValue ?? 8443
        let path = cfg["path"] as? String ?? "/"
        let fingerprint = cfg["fingerprint"] as? String ?? "chrome"
        let routingRaw = cfg["routing_mode"] as? String ?? RoutingMode.bypassCN.rawValue
        let routingMode = RoutingMode(rawValue: routingRaw) ?? .bypassCN
        let lockCurrent = cfg["lock_current_node"] as? Bool ?? false

        var nodes: [CFNode] = []
        if let pool = root["pool"] as? [String: Any],
           let candidates = pool["candidates"] as? [[String: Any]] {
            for item in candidates {
                guard let ip = item["ip"] as? String, !ip.isEmpty else { continue }
                let region = item["region"] as? String ?? "CF"
                let ms = (item["probe_ms"] as? NSNumber)?.intValue ?? (item["latency_ms"] as? NSNumber)?.intValue
                let failCount = (item["fail_count"] as? NSNumber)?.intValue ?? 0
                nodes.append(CFNode(ip: ip, region: region, latencyMs: ms, failCount: failCount))
            }
        }

        let directCfg: DirectLineConfig?
        if let d = cfg["direct"] as? [String: Any] {
            directCfg = DirectLineConfig(
                host: d["host"] as? String ?? "",
                realityPort: (d["reality_port"] as? NSNumber)?.intValue ?? 0,
                realityUUID: d["uuid"] as? String ?? "",
                realityPublicKey: d["public_key"] as? String ?? "",
                realitySNI: d["sni"] as? String ?? "www.cloudflare.com",
                hy2Port: (d["hy_port"] as? NSNumber)?.intValue ?? 0,
                hy2Auth: d["auth"] as? String ?? "",
                hy2SNI: "tls"
            )
        } else {
            directCfg = nil
        }

        var activeIP = cfg["last_active_node"] as? String ?? ""
        if activeIP.isEmpty {
            activeIP = cfg["last_verified_cf_ip"] as? String ?? ""
        }
        if activeIP.isEmpty {
            if directCfg?.hasReality == true {
                activeIP = Self.directRealityID
            } else if let first = nodes.first {
                activeIP = first.ip
            }
        }

        let proxyList = (root["proxy"] as? [String]) ?? placeholder().proxyDomains
        let directList = (root["direct"] as? [String]) ?? []
        let bannedList = (root["banned"] as? [String]) ?? []

        return ServerProfile(
            uuid: uuid,
            host: host,
            sni: sni,
            port: port,
            path: path,
            fingerprint: fingerprint,
            activeIP: activeIP,
            routingMode: routingMode,
            nodes: nodes,
            proxyDomains: proxyList,
            directDomains: directList,
            directLine: directCfg,
            enabledWhitelistApps: AppWhitelistPreset.defaultEnabledIDs,
            whitelistVersion: Self.currentWhitelistVersion,
            lockCurrentNode: lockCurrent,
            autoFailover: true,
            bannedIPs: bannedList
        )
    }

    public static func load() -> ServerProfile {
        let url = AppGroupConfig.profileURL
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(ServerProfile.self, from: data) else {
            return .placeholder()
        }
        return decoded
    }

    public func save() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)
        try data.write(to: AppGroupConfig.profileURL, options: .atomic)
    }
}

public enum SingBoxConfigBuilder {
    public static func buildJSON(profile: ServerProfile, rulesDir: URL) throws -> String {
        let host = profile.host.trimmingCharacters(in: .whitespacesAndNewlines)

        let geositeCN = rulesDir.appendingPathComponent("geosite-cn.srs").path
        let geoipCN = rulesDir.appendingPathComponent("geoip-cn.srs").path
        let geositeNonCN = rulesDir.appendingPathComponent("geosite-geolocation-!cn.srs").path

        let hasGeositeCN = FileManager.default.fileExists(atPath: geositeCN)
        let hasGeoipCN = FileManager.default.fileExists(atPath: geoipCN)
        let hasGeositeNonCN = FileManager.default.fileExists(atPath: geositeNonCN)

        var ruleSets: [[String: Any]] = []
        if hasGeositeCN {
            ruleSets.append(["tag": "geosite-cn", "type": "local", "format": "binary", "path": geositeCN])
        }
        if hasGeoipCN {
            ruleSets.append(["tag": "geoip-cn", "type": "local", "format": "binary", "path": geoipCN])
        }
        if hasGeositeNonCN {
            ruleSets.append(["tag": "geosite-geolocation-!cn", "type": "local", "format": "binary", "path": geositeNonCN])
        }

        let proxyDomains = cleanDomains(profile.proxyDomains)
        let directDomains = cleanDomains(profile.effectiveDirectDomains + (host.isEmpty || host == "example.com" ? [] : [host]))

        var dnsRules: [[String: Any]] = [
            ["outbound": "any", "server": "dns_local"]
        ]
        var dnsFinal = "dns_local"

        switch profile.routingMode {
        case .bypassCN:
            if !directDomains.isEmpty {
                dnsRules.append(["domain_suffix": directDomains, "server": "dns_local"])
            }
            if hasGeositeCN {
                dnsRules.append(["rule_set": "geosite-cn", "server": "dns_local"])
            }
            if !proxyDomains.isEmpty {
                dnsRules.append(["domain_suffix": proxyDomains, "query_type": ["A", "AAAA"], "server": "dns_fakeip"])
            }
            if hasGeositeNonCN {
                dnsRules.append(["rule_set": "geosite-geolocation-!cn", "query_type": ["A", "AAAA"], "server": "dns_fakeip"])
            }
            // Default to real local DNS so unlisted domestic/company domains resolve to CN IPs and match geoip-cn!
            dnsFinal = "dns_local"

        case .blacklist:
            if !directDomains.isEmpty {
                dnsRules.append(["domain_suffix": directDomains, "server": "dns_local"])
            }
            if !proxyDomains.isEmpty {
                dnsRules.append(["domain_suffix": proxyDomains, "query_type": ["A", "AAAA"], "server": "dns_fakeip"])
            }
            if hasGeositeNonCN {
                dnsRules.append(["rule_set": "geosite-geolocation-!cn", "query_type": ["A", "AAAA"], "server": "dns_fakeip"])
            }
            dnsFinal = "dns_local"

        case .global:
            dnsRules.append(["query_type": ["A", "AAAA"], "server": "dns_fakeip"])
            dnsFinal = "dns_remote"
        }

        var routeRules: [[String: Any]] = [
            ["port": 53, "action": "hijack-dns"],
            ["ip_is_private": true, "outbound": "direct"]
        ]
        if profile.routingMode == .bypassCN && hasGeoipCN {
            // Fast-path: real CN IPs (e.g. Honor of Kings game UDP/TCP, WeChat, CN CDNs) bypass sniff (0ms delay).
            // Safe because proxy/non-CN domains receive FakeIP 198.18.0.0/15, which never matches geoip-cn.
            routeRules.append(["rule_set": ["geoip-cn"], "outbound": "direct"])
        }
        routeRules.append(["action": "sniff", "timeout": "100ms"])
        routeRules.append(["protocol": "dns", "action": "hijack-dns"])
        var routeFinal = "proxy"

        switch profile.routingMode {
        case .bypassCN:
            // Domestic whitelist FIRST — keeps QUIC intact and avoids overseas round-trip
            if !directDomains.isEmpty {
                routeRules.append(["domain_suffix": directDomains, "outbound": "direct"])
            }
            if !proxyDomains.isEmpty {
                routeRules.append(["network": "udp", "port": 443, "domain_suffix": proxyDomains, "action": "reject"])
                routeRules.append(["domain_suffix": proxyDomains, "outbound": "proxy"])
            }
            let cnRuleSets = [hasGeositeCN ? "geosite-cn" : nil, hasGeoipCN ? "geoip-cn" : nil].compactMap { $0 }
            if !cnRuleSets.isEmpty {
                routeRules.append(["rule_set": cnRuleSets, "outbound": "direct"])
            }
            routeRules.append(["network": "udp", "port": 443, "action": "reject"])
            routeFinal = "proxy"

        case .blacklist:
            if !directDomains.isEmpty {
                routeRules.append(["domain_suffix": directDomains, "outbound": "direct"])
            }
            if !proxyDomains.isEmpty {
                routeRules.append(["network": "udp", "port": 443, "domain_suffix": proxyDomains, "action": "reject"])
                routeRules.append(["domain_suffix": proxyDomains, "outbound": "proxy"])
            }
            if hasGeositeNonCN {
                routeRules.append(["network": "udp", "port": 443, "rule_set": ["geosite-geolocation-!cn"], "action": "reject"])
                routeRules.append(["rule_set": ["geosite-geolocation-!cn"], "outbound": "proxy"])
            }
            routeFinal = "direct"

        case .global:
            routeRules.append(["network": "udp", "port": 443, "action": "reject"])
            routeFinal = "proxy"
        }

        let proxyOutbound = try buildProxyOutbound(profile: profile)

        let config: [String: Any] = [
            "log": [
                "level": "info",
                "timestamp": true
            ],
            "dns": [
                "servers": [
                    [
                        "tag": "dns_local",
                        "address": "223.5.5.5",
                        "detour": "direct"
                    ],
                    [
                        "tag": "dns_remote",
                        "address": "https://1.1.1.1/dns-query",
                        "address_resolver": "dns_local",
                        "detour": "proxy"
                    ],
                    [
                        "tag": "dns_fakeip",
                        "address": "fakeip"
                    ]
                ],
                "rules": dnsRules,
                "fakeip": [
                    "enabled": true,
                    "inet4_range": "198.18.0.0/15"
                ],
                "final": dnsFinal,
                "strategy": "ipv4_only",
                "independent_cache": true
            ],
            "inbounds": [
                [
                    "type": "tun",
                    "tag": "tun-in",
                    "address": ["172.19.0.1/30"],
                    "mtu": 9000,
                    "auto_route": true,
                    "strict_route": false,
                    "route_exclude_address": [
                        "10.0.0.0/8",
                        "172.16.0.0/12",
                        "192.168.0.0/16",
                        "127.0.0.0/8"
                    ],
                    "stack": "gvisor"
                ],
                [
                    "type": "mixed",
                    "tag": "mixed-in",
                    "listen": "127.0.0.1",
                    "listen_port": 10809
                ]
            ],
            "outbounds": [
                proxyOutbound,
                [
                    "type": "direct",
                    "tag": "direct"
                ]
            ],
            "route": [
                "auto_detect_interface": true,
                "rule_set": ruleSets,
                "rules": routeRules,
                "final": routeFinal
            ],
            "experimental": [
                "cache_file": [
                    "enabled": true,
                    "store_fakeip": true
                ]
            ]
        ]

        let data = try JSONSerialization.data(withJSONObject: config, options: [.prettyPrinted, .sortedKeys])
        guard let str = String(data: data, encoding: .utf8) else {
            throw NSError(domain: "SingBoxConfigBuilder", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to serialize sing-box JSON"])
        }
        return str
    }

    private static func buildProxyOutbound(profile: ServerProfile) throws -> [String: Any] {
        let active = profile.activeIP.trimmingCharacters(in: .whitespacesAndNewlines)

        if active == ServerProfile.directRealityID {
            guard let dl = profile.directLine, dl.hasReality else {
                throw NSError(domain: "SingBoxConfigBuilder", code: 2, userInfo: [NSLocalizedDescriptionKey: "未配置 7950X-Reality 专线参数"])
            }
            return [
                "type": "vless",
                "tag": "proxy",
                "server": dl.host,
                "server_port": dl.realityPort,
                "uuid": dl.realityUUID,
                "flow": "xtls-rprx-vision",
                "tls": [
                    "enabled": true,
                    "server_name": dl.realitySNI.isEmpty ? "www.cloudflare.com" : dl.realitySNI,
                    "utls": [
                        "enabled": true,
                        "fingerprint": "chrome"
                    ],
                    "reality": [
                        "enabled": true,
                        "public_key": dl.realityPublicKey,
                        "short_id": ""
                    ]
                ]
            ]
        }

        if active == ServerProfile.directHy2ID {
            guard let dl = profile.directLine, dl.hasHy2 else {
                throw NSError(domain: "SingBoxConfigBuilder", code: 3, userInfo: [NSLocalizedDescriptionKey: "未配置 7950X-Hysteria2 专线参数"])
            }
            return [
                "type": "hysteria2",
                "tag": "proxy",
                "server": dl.host,
                "server_port": dl.hy2Port,
                "password": dl.hy2Auth,
                "tls": [
                    "enabled": true,
                    "server_name": dl.hy2SNI.isEmpty ? "tls" : dl.hy2SNI,
                    "alpn": ["h3"],
                    "insecure": true
                ]
            ]
        }

        let host = profile.host.trimmingCharacters(in: .whitespacesAndNewlines)
        let sni = profile.sni.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? host : profile.sni.trimmingCharacters(in: .whitespacesAndNewlines)
        let path = profile.path.isEmpty ? "/" : profile.path

        return [
            "type": "vless",
            "tag": "proxy",
            "server": active,
            "server_port": profile.port,
            "uuid": profile.uuid,
            "tls": [
                "enabled": true,
                "server_name": sni,
                "alpn": ["http/1.1"],
                "utls": [
                    "enabled": true,
                    "fingerprint": profile.fingerprint.isEmpty ? "chrome" : profile.fingerprint
                ]
            ],
            "transport": [
                "type": "ws",
                "path": path,
                "headers": [
                    "Host": host
                ]
            ]
        ]
    }

    public static func cleanDomains(_ raw: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for item in raw {
            var d = item.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if d.hasPrefix("geosite:") || d.hasPrefix("geoip:") { continue }
            if d.hasPrefix("domain:") { d = String(d.dropFirst("domain:".count)) }
            if d.hasPrefix("full:") { d = String(d.dropFirst("full:".count)) }
            if d.hasPrefix(".") { d = String(d.dropFirst()) }
            if d.isEmpty || seen.contains(d) { continue }
            if d.allSatisfy({ $0.isNumber || $0 == "." }) { continue }
            seen.insert(d)
            result.append(d)
        }
        return result
    }
}
