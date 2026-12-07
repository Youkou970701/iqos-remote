//  Views.swift

import SwiftUI

@main
struct IQOSRemoteApp: App {
    @State private var manager = IQOSManager()
    var body: some Scene {
        WindowGroup {
            RootView().environment(manager)
        }
    }
}

struct RootView: View {
    @Environment(IQOSManager.self) private var m
    var body: some View {
        TabView {
            DeviceView().tabItem { Label("设备", systemImage: "dot.radiowaves.left.and.right") }
            SettingsView().tabItem { Label("控制", systemImage: "slider.horizontal.3") }
            DebugView().tabItem { Label("调试", systemImage: "terminal") }
        }
        .tint(.teal)
    }
}

// MARK: - Device tab

struct DeviceView: View {
    @Environment(IQOSManager.self) private var m

    var body: some View {
        NavigationStack {
            List {
                Section { StatusHeader() }

                if m.state == .ready {
                    Section("电量与统计") {
                        StatRow(icon: "battery.75percent", title: "充电盒电量", value: m.chargerBattery.map { "\($0)%" })
                        if m.model.hasHolder {
                            StatRow(icon: "battery.100percent", title: "烟杆电量", value: m.holderBattery.map { "\($0)%" })
                        }
                        StatRow(icon: "bolt", title: "充电盒电压", value: m.chargerVoltage.map { String(format: "%.3f V", $0) })
                        StatRow(icon: "number", title: "累计根数", value: m.puffCount.map { "\($0) 根" })
                    }

                    Section {
                        ForEach(Array(m.counters.enumerated()), id: \.offset) { _, c in
                            StatRow(icon: "tag", title: String(format: "计数器 0x%02X", c.tag), value: "\(c.value)")
                        }
                    } header: { Text("原始计数器（实验）") }
                      footer: { Text("0x8E = 累计根数（每加热一根 +1，含未抽完的）。其余含义未确认。下拉刷新可重新读取") }

                    Section("快捷操作") {
                        Button {
                            m.vibrating ? m.stopFind() : m.findDevice()
                        } label: {
                            Label(m.vibrating ? "停止震动" : "震动寻机 (10 秒)",
                                  systemImage: m.vibrating ? "stop.circle.fill" : "iphone.radiowaves.left.and.right")
                        }
                        HStack {
                            Button { m.setLocked(true) } label: { Label("上锁", systemImage: "lock.fill") }
                                .buttonStyle(.bordered)
                            Button { m.setLocked(false) } label: { Label("解锁", systemImage: "lock.open.fill") }
                                .buttonStyle(.bordered)
                            Spacer()
                            Text(m.locked.map { $0 ? "已上锁" : "已解锁" } ?? "")
                                .foregroundStyle(.secondary).font(.footnote)
                        }
                    }

                    Section("设备信息") {
                        InfoRow("型号", m.model.rawValue)
                        InfoRow("Model No.", m.modelNumber)
                        InfoRow("序列号", m.serialNumber)
                        InfoRow("烟杆固件", m.stickFirmware)
                        InfoRow("烟杆产品号", m.stickProduct)
                        if m.model.hasHolder {
                            InfoRow("充电盒固件", m.holderFirmware)
                            InfoRow("充电盒产品号", m.holderProduct)
                        }
                        InfoRow("软件版本", m.softwareRevision)
                    }
                }

                if m.state == .scanning || !m.found.isEmpty, m.state != .ready {
                    Section("附近设备") {
                        if m.found.isEmpty {
                            HStack { ProgressView(); Text("搜索中… 请开盖唤醒 IQOS").foregroundStyle(.secondary) }
                        }
                        ForEach(m.found) { d in
                            Button { m.connect(d.peripheral) } label: {
                                HStack {
                                    Text(d.name)
                                    Spacer()
                                    Text("\(d.rssi) dBm").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("IQOS Remote")
            .refreshable { if m.state == .ready { await m.refreshAll() } }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    if m.busy { ProgressView() }
                }
            }
        }
    }
}

struct StatusHeader: View {
    @Environment(IQOSManager.self) private var m

    var statusText: String {
        switch m.state {
        case .bluetoothOff: "蓝牙未开启"
        case .idle: m.savedID != nil && m.autoReconnect ? "等待已保存设备…" : "未连接"
        case .scanning: "正在搜索…"
        case .connecting: "正在连接 \(m.deviceName ?? "")…"
        case .discovering: "正在读取服务…"
        case .ready: "已连接"
        }
    }

    var color: Color {
        switch m.state {
        case .ready: .green
        case .connecting, .discovering, .scanning: .orange
        default: .gray
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Circle().fill(color).frame(width: 10, height: 10)
                VStack(alignment: .leading) {
                    Text(m.deviceName ?? "IQOS").font(.headline)
                    Text(statusText).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                if let b = m.chargerBattery, m.state == .ready {
                    Text("\(b)%").font(.title2.monospacedDigit().bold())
                }
            }
            HStack {
                switch m.state {
                case .ready, .connecting, .discovering:
                    Button("断开", role: .destructive) { m.disconnect() }.buttonStyle(.bordered)
                    if m.state == .ready {
                        Button("刷新") { Task { await m.refreshAll() } }.buttonStyle(.bordered)
                    }
                case .scanning:
                    Button("停止搜索") { m.stopScan() }.buttonStyle(.bordered)
                default:
                    Button("搜索 IQOS") { m.startScan() }.buttonStyle(.borderedProminent)
                        .disabled(m.state == .bluetoothOff)
                }
                Spacer()
                if m.savedID != nil, m.state != .ready {
                    Button("忘记设备") { m.forget() }.font(.footnote)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

struct StatRow: View {
    let icon: String, title: String, value: String?
    var body: some View {
        HStack {
            Label(title, systemImage: icon)
            Spacer()
            Text(value ?? "--").monospacedDigit().foregroundStyle(.secondary)
        }
    }
}

struct InfoRow: View {
    let title: String, value: String?
    init(_ t: String, _ v: String?) { title = t; value = v }
    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Text(value?.isEmpty == false ? value! : "--").foregroundStyle(.secondary).textSelection(.enabled)
        }
    }
}

// MARK: - Settings tab

struct SettingsView: View {
    @Environment(IQOSManager.self) private var m

    private func binding(_ get: @escaping () -> Bool?, _ set: @escaping (Bool) -> Void) -> Binding<Bool> {
        Binding(get: { get() ?? false }, set: set)
    }

    var body: some View {
        @Bindable var mb = m
        NavigationStack {
            Form {
                if m.state != .ready {
                    Section { Text("请先在「设备」页连接 IQOS").foregroundStyle(.secondary) }
                } else {
                    Section {
                        Picker("LED 亮度", selection: binding({ m.brightnessHigh }) { m.setBrightness(high: $0) }) {
                            Text("高亮").tag(true)
                            Text("柔光").tag(false)
                        }
                        .pickerStyle(.segmented)
                    } header: { Text("LED 亮度") }

                    if m.model.supportsFlex {
                        Section {
                            Picker("FlexBattery", selection: binding({ m.flexBatteryEco }) { m.setFlexBattery(eco: $0) }) {
                                Text("性能").tag(false)
                                Text("ECO").tag(true)
                            }
                            .pickerStyle(.segmented)
                            Toggle("Pause Mode 暂停模式", isOn: binding({ m.pauseMode }) { m.setPauseMode($0) })
                            Toggle("FlexPuff 智能延长口数", isOn: binding({ m.flexPuff }) { m.setFlexPuff($0) })
                        } header: { Text("FlexBattery / FlexPuff") }
                          footer: { Text("性能模式可连续使用；ECO 延长电池寿命") }
                    }

                    Section {
                        if m.model.supportsAutoStart {
                            Toggle("AutoStart 插入自动加热", isOn: binding({ m.autoStart }) { m.setAutoStart($0) })
                        }
                        if m.model.supportsSmartGesture {
                            Toggle("SmartGesture 抬手唤醒", isOn: binding({ m.smartGesture }) { m.setSmartGesture($0) })
                        }
                    } header: { Text("功能") }
                      footer: { Text("SmartGesture 无法从设备读回，开关显示的是本 App 上次写入的值") }

                    VibrationSection()
                }

                Section("连接") {
                    Toggle("自动连接 / 断线重连", isOn: $mb.autoReconnect)
                }
            }
            .navigationTitle("控制")
        }
    }
}

struct VibrationSection: View {
    @Environment(IQOSManager.self) private var m

    private func toggle(_ title: String, _ kp: WritableKeyPath<VibrationSettings, Bool>) -> some View {
        Toggle(title, isOn: Binding(
            get: { m.vibration?[keyPath: kp] ?? false },
            set: { new in
                var v = m.vibration ?? VibrationSettings()
                v[keyPath: kp] = new
                m.setVibration(v)
            }))
    }

    var body: some View {
        Section {
            if m.vibration == nil {
                Text("未读取到震动设置").foregroundStyle(.secondary)
            }
            toggle("加热开始", \.heatingStart)
            toggle("可以开始使用", \.startingToUse)
            toggle("即将结束", \.puffEnd)
            toggle("手动结束", \.manuallyTerminated)
            if m.model.supportsChargeStartVibration {
                Toggle("开始充电", isOn: Binding(
                    get: { m.vibration?.chargeStart ?? false },
                    set: { new in
                        var v = m.vibration ?? VibrationSettings()
                        v.chargeStart = new
                        m.setVibration(v)
                    }))
            }
        } header: { Text("震动提醒") }
          footer: { Text("写入后自动回读确认") }
    }
}

// MARK: - Debug tab

struct DebugView: View {
    @Environment(IQOSManager.self) private var m
    @State private var hex = ""

    var body: some View {
        @Bindable var mb = m
        NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    List(m.log) { l in
                        Text(l.text)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(color(l.kind))
                            .listRowInsets(EdgeInsets(top: 2, leading: 12, bottom: 2, trailing: 12))
                            .id(l.id)
                    }
                    .listStyle(.plain)
                    .onChange(of: m.log.count) {
                        if let last = m.log.last { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
                Divider()
                HStack {
                    TextField("十六进制，如 00 C0 02 23 C3", text: $hex)
                        .font(.system(.body, design: .monospaced))
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    Button("发送") { m.sendRaw(hex) }
                        .buttonStyle(.borderedProminent)
                        .disabled(m.state != .ready || hex.isEmpty)
                }
                .padding()
            }
            .navigationTitle("调试")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Toggle("全部设备", isOn: $mb.showAllDevices).toggleStyle(.button).font(.footnote)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    ShareLink(item: m.logText) { Image(systemName: "square.and.arrow.up") }
                    Button { m.log.removeAll() } label: { Image(systemName: "trash") }
                }
            }
        }
    }

    func color(_ k: LogLine.Kind) -> Color {
        switch k {
        case .tx: .blue
        case .rx: .green
        case .info: .secondary
        case .error: .red
        }
    }
}
