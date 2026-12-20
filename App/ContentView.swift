import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject private var vpn: VPNManager
    @State private var showNodePool = false
    @State private var showSettings = false
    @State private var showFileImporter = false
    @State private var customDomainInput = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    statusCard
                    directLineCard
                    whitelistCard
                    routingModeCard
                    nodePoolCard
                    logCard
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .background(Color(red: 0.06, green: 0.08, blue: 0.12).ignoresSafeArea())
            .navigationTitle("CF-AutoProxy v6.3 · iOS")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showFileImporter = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "doc.badge.plus")
                            Text("导入")
                                .font(.caption.weight(.medium))
                        }
                        .foregroundColor(.cyan)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape.fill")
                            .foregroundColor(.blue)
                    }
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.json, .plainText],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    Task { await vpn.importFromFileURL(url) }
                } else if case .failure(let err) = result {
                    vpn.errorBanner = "打开文件选择器失败: \(err.localizedDescription)"
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsSheet(
                    profile: $vpn.profile,
                    onSave: {
                        vpn.saveProfile()
                        vpn.appendAppLog("服务端配置已保存")
                        if vpn.isConnected {
                            Task { await vpn.reloadTunnel() }
                        }
                    },
                    onImportFile: {
                        showSettings = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            showFileImporter = true
                        }
                    }
                )
            }
        }
        .preferredColorScheme(.dark)
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Circle()
                    .fill(vpn.isConnected ? Color.green : (vpn.isConnecting ? Color.yellow : Color.gray))
                    .frame(width: 10, height: 10)
                Text(vpn.statusText)
                    .font(.headline)
                Spacer()
                Text("v6.3 · sing-box")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            VStack(alignment: .leading, spacing: 4) {
                infoRow("当前节点", vpn.profile.activeDisplayName)
                infoRow("区域 / 分流", "\(vpn.profile.activeRegion) | \(vpn.profile.routingMode.displayName)")
                infoRow("直连 / 节点池", "白名单 \(vpn.profile.effectiveDirectDomains.count) 域名 | \(vpn.profile.nodes.count) CF")
            }
            .font(.subheadline)

            if !vpn.errorBanner.isEmpty {
                Text(vpn.errorBanner)
                    .font(.caption)
                    .foregroundColor(.red)
            }

            if !vpn.benchmarkProgress.isEmpty {
                Text(vpn.benchmarkProgress)
                    .font(.caption)
                    .foregroundColor(.cyan)
            }

            if !vpn.directCompareResult.isEmpty {
                Text(vpn.directCompareResult)
                    .font(.caption)
                    .foregroundColor(.yellow)
            }

            if !vpn.splitTestResult.isEmpty {
                Text(vpn.splitTestResult)
                    .font(.caption)
                    .foregroundColor(.green)
            }

            Button {
                Task {
                    if vpn.isConnected || vpn.isConnecting {
                        vpn.disconnect()
                    } else {
                        await vpn.connect()
                    }
                }
            } label: {
                Text(vpn.isConnected || vpn.isConnecting ? "断开连接" : "⚡ 一键连接 (\(vpn.profile.activeDisplayName))")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .tint(vpn.isConnected || vpn.isConnecting ? .red : .blue)

            HStack(spacing: 10) {
                Button {
                    Task { await vpn.benchmarkCFNodes() }
                } label: {
                    Text(vpn.isBenchmarking ? "测速中..." : "🔍 筛选最快 CF")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
                .disabled(vpn.isBenchmarking)

                Button {
                    Task { await vpn.runRealSplitTest() }
                } label: {
                    Text(vpn.isTestingSplit ? "实测中..." : "🩺 实测分流")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
                .disabled(vpn.isTestingSplit)
            }
        }
        .padding(14)
        .background(Color(red: 0.11, green: 0.14, blue: 0.20))
        .cornerRadius(14)
    }

    private var directLineCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("🚀 直连专线与节点切换 (v6)")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button {
                    vpn.toggleLockCurrentNode()
                } label: {
                    Text(vpn.profile.lockCurrentNode ? "🔒 已锁定" : "🔓 未锁定")
                        .font(.caption.weight(.medium))
                        .foregroundColor(vpn.profile.lockCurrentNode ? .orange : .secondary)
                }
            }

            HStack(spacing: 10) {
                Button {
                    Task { await vpn.switchNode(ServerProfile.directRealityID) }
                } label: {
                    Text(vpn.profile.activeIP == ServerProfile.directRealityID && vpn.isConnected ? "● Reality 使用中" : "⚡ 7950X-Reality")
                        .font(.subheadline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
                .disabled(vpn.profile.directLine?.hasReality != true)

                Button {
                    Task { await vpn.switchNode(ServerProfile.directHy2ID) }
                } label: {
                    Text(vpn.profile.activeIP == ServerProfile.directHy2ID && vpn.isConnected ? "● Hy2 使用中" : "🚀 Hysteria2")
                        .font(.subheadline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
                .disabled(vpn.profile.directLine?.hasHy2 != true)
            }

            HStack(spacing: 10) {
                Button {
                    Task { await vpn.compareDirectLines() }
                } label: {
                    Text(vpn.isComparingDirect ? "对比中..." : "⚡ 对比测速")
                        .font(.caption.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                }
                .buttonStyle(.bordered)
                .disabled(vpn.isComparingDirect)

                Button {
                    Task { await vpn.smartSwitchNext() }
                } label: {
                    Text("⏭ 切换下一节点")
                        .font(.caption.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                }
                .buttonStyle(.bordered)

                Button {
                    Task { await vpn.banCurrentNode() }
                } label: {
                    Text("🚫 拉黑CF")
                        .font(.caption.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                }
                .buttonStyle(.bordered)
                .disabled(vpn.profile.activeIP.hasPrefix("direct:"))
            }
        }
        .padding(14)
        .background(Color(red: 0.11, green: 0.14, blue: 0.20))
        .cornerRadius(14)
    }

    private var whitelistCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("🛡 国内应用白名单（直连不减速）")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("已启 \(vpn.profile.enabledWhitelistApps.count)/\(AppWhitelistPreset.allPresets.count)")
                    .font(.caption)
                    .foregroundColor(.green)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], spacing: 8) {
                ForEach(AppWhitelistPreset.allPresets) { preset in
                    let isOn = vpn.profile.enabledWhitelistApps.contains(preset.id)
                    Button {
                        Task { await vpn.toggleWhitelistPreset(preset.id) }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                                .font(.caption2)
                            Text(preset.name)
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .padding(.horizontal, 6)
                        .background(isOn ? Color.green.opacity(0.22) : Color.white.opacity(0.06))
                        .foregroundColor(isOn ? .green : .secondary)
                        .cornerRadius(8)
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 8) {
                TextField("添加自定义直连域名 (如 company.com)", text: $customDomainInput)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("添加") {
                    let val = customDomainInput
                    customDomainInput = ""
                    Task { await vpn.addCustomDirectDomain(val) }
                }
                .font(.caption.weight(.semibold))
                .buttonStyle(.bordered)
                .disabled(customDomainInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if !vpn.profile.directDomains.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(vpn.profile.directDomains, id: \.self) { dom in
                            HStack(spacing: 4) {
                                Text(dom)
                                    .font(.system(size: 11, design: .monospaced))
                                Button {
                                    Task { await vpn.removeCustomDirectDomain(dom) }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 11))
                                        .foregroundColor(.secondary)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.08))
                            .cornerRadius(6)
                        }
                    }
                }
            }
        }
        .padding(14)
        .background(Color(red: 0.11, green: 0.14, blue: 0.20))
        .cornerRadius(14)
    }

    private var routingModeCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("分流模式", selection: Binding(
                get: { vpn.profile.routingMode },
                set: { newMode in
                    Task { await vpn.updateRoutingMode(newMode) }
                }
            )) {
                ForEach(RoutingMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            Text(vpn.profile.routingMode.subtitle)
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(14)
        .background(Color(red: 0.11, green: 0.14, blue: 0.20))
        .cornerRadius(14)
    }

    private var nodePoolCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button {
                    withAnimation { showNodePool.toggle() }
                } label: {
                    HStack {
                        Text("📊 CF 节点池 (\(vpn.profile.nodes.count) 个)")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(showNodePool ? "▲ 收起" : "▼ 展开")
                            .font(.caption)
                    }
                }
                if !vpn.profile.bannedIPs.isEmpty {
                    Button("清空拉黑(\(vpn.profile.bannedIPs.count))") {
                        vpn.clearBannedNodes()
                    }
                    .font(.caption2)
                    .foregroundColor(.orange)
                }
            }

            if showNodePool {
                Divider()
                ForEach(vpn.profile.nodes.prefix(40)) { node in
                    let isBanned = vpn.profile.bannedIPs.contains(node.ip)
                    Button {
                        Task { await vpn.switchNode(node.ip) }
                    } label: {
                        HStack {
                            Text(node.ip)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundColor(vpn.profile.activeIP == node.ip ? .green : (isBanned ? .red : .primary))
                            Text(node.region)
                                .font(.caption2)
                                .foregroundColor(.secondary)
                            Spacer()
                            if isBanned {
                                Text("已拉黑")
                                    .font(.caption2)
                                    .foregroundColor(.red)
                            } else if let ms = node.latencyMs {
                                Text("\(ms)ms")
                                    .font(.caption2)
                                    .foregroundColor(ms < 300 ? .green : .orange)
                            } else {
                                Text("未测")
                                    .font(.caption2)
                                    .foregroundColor(.gray)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
        }
        .padding(14)
        .background(Color(red: 0.11, green: 0.14, blue: 0.20))
        .cornerRadius(14)
    }

    private var logCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("运行日志")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button("刷新") {
                    vpn.refreshTunnelLogs()
                }
                .font(.caption)
            }

            ForEach(Array(vpn.logs.suffix(20).enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(14)
        .background(Color(red: 0.11, green: 0.14, blue: 0.20))
        .cornerRadius(14)
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label + ":")
                .foregroundColor(.secondary)
                .frame(width: 96, alignment: .leading)
            Text(value)
                .foregroundColor(.primary)
                .lineLimit(1)
        }
    }
}

private struct SettingsSheet: View {
    @Binding var profile: ServerProfile
    let onSave: () -> Void
    let onImportFile: () -> Void
    @Environment(\.dismiss) private var dismiss

    private var directHostBinding: Binding<String> {
        Binding(
            get: { profile.directLine?.host ?? "" },
            set: { val in
                if profile.directLine == nil { profile.directLine = .empty }
                profile.directLine?.host = val
            }
        )
    }

    private var realityPortBinding: Binding<Int> {
        Binding(
            get: { profile.directLine?.realityPort ?? 0 },
            set: { val in
                if profile.directLine == nil { profile.directLine = .empty }
                profile.directLine?.realityPort = val
            }
        )
    }

    private var realitySNIBinding: Binding<String> {
        Binding(
            get: { profile.directLine?.realitySNI ?? "www.cloudflare.com" },
            set: { val in
                if profile.directLine == nil { profile.directLine = .empty }
                profile.directLine?.realitySNI = val
            }
        )
    }

    private var hy2PortBinding: Binding<Int> {
        Binding(
            get: { profile.directLine?.hy2Port ?? 0 },
            set: { val in
                if profile.directLine == nil { profile.directLine = .empty }
                profile.directLine?.hy2Port = val
            }
        )
    }

    private var hy2SNIBinding: Binding<String> {
        Binding(
            get: { profile.directLine?.hy2SNI ?? "tls" },
            set: { val in
                if profile.directLine == nil { profile.directLine = .empty }
                profile.directLine?.hy2SNI = val
            }
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("一键同步电脑 v6 配置") {
                    Button {
                        onImportFile()
                    } label: {
                        Label("📂 导入电脑 v6 配置 (JSON)", systemImage: "folder.badge.plus")
                    }
                }

                Section("CF VLESS + WS 服务端") {
                    TextField("UUID", text: $profile.uuid)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Host / 域名", text: $profile.host)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("SNI", text: $profile.sni)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("WS Path", text: $profile.path)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("端口", value: $profile.port, format: .number)
                        .keyboardType(.numberPad)
                }

                Section("直连专线 (7950X · Reality / Hy2)") {
                    TextField("Host / IP", text: directHostBinding)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Reality 端口", value: realityPortBinding, format: .number)
                        .keyboardType(.numberPad)
                    TextField("Reality SNI", text: realitySNIBinding)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Hy2 端口", value: hy2PortBinding, format: .number)
                        .keyboardType(.numberPad)
                    TextField("Hy2 SNI", text: hy2SNIBinding)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                Section("当前选中节点") {
                    TextField("Active IP / Node ID", text: $profile.activeIP)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            }
            .navigationTitle("配置与同步")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        onSave()
                        dismiss()
                    }
                }
            }
        }
    }
}
