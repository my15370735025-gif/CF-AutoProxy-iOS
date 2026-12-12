import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var vpn: VPNManager
    @State private var showNodePool = false
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    statusCard
                    directLineCard
                    routingModeCard
                    nodePoolCard
                    logCard
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .background(Color(red: 0.06, green: 0.08, blue: 0.12).ignoresSafeArea())
            .navigationTitle("CF-AutoProxy v6 · iOS")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape.fill")
                            .foregroundColor(.blue)
                    }
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsSheet(profile: $vpn.profile) {
                    vpn.saveProfile()
                    vpn.appendAppLog("服务端配置已保存")
                }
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
                Text("iOS 16 · sing-box")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            VStack(alignment: .leading, spacing: 4) {
                infoRow("当前节点", vpn.profile.activeDisplayName)
                infoRow("区域 / 分流", "\(vpn.profile.activeRegion) | \(vpn.profile.routingMode.displayName)")
                infoRow("候选节点池", "共 \(vpn.profile.nodes.count) 个 CF 节点")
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
            Text("🚀 不经 CF 直连专线 (7950X · SJC)")
                .font(.subheadline.weight(.semibold))

            HStack(spacing: 12) {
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

            if showNodePool {
                Divider()
                ForEach(vpn.profile.nodes.prefix(40)) { node in
                    Button {
                        Task { await vpn.switchNode(node.ip) }
                    } label: {
                        HStack {
                            Text(node.ip)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundColor(vpn.profile.activeIP == node.ip ? .green : .primary)
                            Text(node.region)
                                .font(.caption2)
                                .foregroundColor(.secondary)
                            Spacer()
                            if let ms = node.latencyMs {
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
                .frame(width: 86, alignment: .leading)
            Text(value)
                .foregroundColor(.primary)
                .lineLimit(1)
        }
    }
}

private struct SettingsSheet: View {
    @Binding var profile: ServerProfile
    let onSave: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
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

                Section("当前选中节点 IP") {
                    TextField("Active IP", text: $profile.activeIP)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            }
            .navigationTitle("服务端配置")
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
