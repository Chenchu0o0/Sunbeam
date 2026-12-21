import SwiftUI

// MARK: - Premium 小标签徽章
struct ProBadge: View {
    var body: some View {
        Text("PRO")
            .font(.system(size: 9.5, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(Station.lacquer, in: Capsule())
    }
}

// MARK: - Sunbeam Premium 权益与解锁弹窗 PaywallSheet
struct PaywallSheet: View {
    @ObservedObject var entitlement: EntitlementManager
    @Environment(\.dismiss) private var dismiss

    @State private var licenseInput = ""
    @State private var feedback: String?
    @State private var feedbackIsError = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            SunbeamBrandMark(size: 38)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text("Sunbeam Premium")
                                        .font(.title3.weight(.bold))
                                        .foregroundStyle(Station.ink)
                                    if entitlement.isPremium {
                                        Image(systemName: "checkmark.seal.fill")
                                            .foregroundStyle(Station.online)
                                    }
                                }
                                Text(entitlement.isPremium ? (entitlement.licenseLabel ?? "已解锁全部进阶能力") : "普通版全部基础功能永久免费")
                                    .font(.caption)
                                    .foregroundStyle(Station.ink.opacity(0.6))
                            }
                        }
                        Text("在当前完整免费版本之上，Premium 额外提供专为远程效率与隐私设计的 4 项进阶能力。")
                            .font(.footnote)
                            .foregroundStyle(Station.ink.opacity(0.72))
                    }
                    .padding(.vertical, 6)
                }

                Section("Premium 专属进阶功能") {
                    ForEach(PremiumFeature.allCases) { feature in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: feature.icon)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 34, height: 34)
                                .background(Station.lacquer, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(feature.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Station.ink)
                                Text(feature.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(Station.ink.opacity(0.58))
                            }
                        }
                        .padding(.vertical, 3)
                    }
                }

                Section("离线激活码") {
                    TextField("粘贴 SBPRO-... 激活码", text: $licenseInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.footnote, design: .monospaced))

                    Button("验证并激活") {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        switch entitlement.activateLicense(licenseInput) {
                        case .success(let msg):
                            feedback = msg
                            feedbackIsError = false
                            licenseInput = ""
                        case .failure(let err):
                            feedback = err
                            feedbackIsError = true
                        }
                    }
                    .foregroundStyle(Station.ink)
                    .disabled(licenseInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if let feedback {
                        Text(feedback)
                            .font(.caption)
                            .foregroundStyle(feedbackIsError ? Station.danger : Station.online)
                    }
                }

                Section {
                    Button {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        entitlement.enableLocalPreview(!entitlement.isPremium)
                        if entitlement.isPremium {
                            dismiss()
                        }
                    } label: {
                        HStack {
                            Spacer()
                            Text(entitlement.isPremium ? "切换回普通版（关闭体验）" : "开启 Premium 体验（当前自签版）")
                                .font(.headline)
                            Spacer()
                        }
                    }
                    .buttonStyle(StationKey(primary: !entitlement.isPremium))
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                } footer: {
                    Text("当前为无内购自签版本，可随时在「普通版」与「Premium」之间自由切换体验。未来上架 App Store 后将无缝接入 StoreKit 2。")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Station.paper)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Premium")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        UISelectionFeedbackGenerator().selectionChanged()
                        dismiss()
                    }
                    .foregroundStyle(Station.ink)
                }
            }
        }
        .preferredColorScheme(.light)
    }
}

// MARK: - AI 编程快捷宏 & 指令板 MacroBoardSheet
struct MacroBoardSheet: View {
    @ObservedObject var model: SunbeamModel
    @ObservedObject var entitlement: EntitlementManager
    @Environment(\.dismiss) private var dismiss

    @State private var addingText = false
    @State private var newTitle = ""
    @State private var newPrompt = ""
    @State private var newSubmitEnter = true

    private var hotkeys: [MacroItem] { entitlement.macros.filter { $0.kind == .hotkey } }
    private var templates: [MacroItem] { entitlement.macros.filter { $0.kind == .text } }

    var body: some View {
        NavigationStack {
            List {
                Section("快捷组合键") {
                    if hotkeys.isEmpty {
                        Text("暂无组合键宏").foregroundStyle(Station.ink.opacity(0.45))
                    } else {
                        ForEach(hotkeys) { item in
                            Button {
                                fire(item)
                            } label: {
                                HStack {
                                    Image(systemName: "command")
                                        .foregroundStyle(Station.ink.opacity(0.75))
                                        .frame(width: 24)
                                    Text(item.title)
                                        .foregroundStyle(Station.ink)
                                    Spacer()
                                    Image(systemName: "bolt.fill")
                                        .font(.caption)
                                        .foregroundStyle(Station.ink.opacity(0.4))
                                }
                            }
                            .swipeActions {
                                Button(role: .destructive) {
                                    entitlement.deleteMacro(id: item.id)
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                        }
                    }
                }

                Section("AI 编程 Prompt 模板") {
                    if templates.isEmpty {
                        Text("暂无文本模板，点击下方新建").foregroundStyle(Station.ink.opacity(0.45))
                    } else {
                        ForEach(templates) { item in
                            Button {
                                fire(item)
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.title)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(Station.ink)
                                    if let t = item.text {
                                        Text(t)
                                            .font(.caption)
                                            .foregroundStyle(Station.ink.opacity(0.55))
                                            .lineLimit(2)
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                            .swipeActions {
                                Button(role: .destructive) {
                                    entitlement.deleteMacro(id: item.id)
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                        }
                    }
                }

                if addingText {
                    Section("新建 Prompt 模板") {
                        TextField("宏标题（如：写单元测试）", text: $newTitle)
                        TextField("要发送给电脑的内容…", text: $newPrompt)
                        Toggle("发送后自动回车", isOn: $newSubmitEnter)
                            .tint(Station.online)
                            .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.8), trigger: newSubmitEnter)
                        HStack(spacing: 10) {
                            Button("保存") {
                                let t = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                                let p = newPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !t.isEmpty, !p.isEmpty else { return }
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                entitlement.addMacro(
                                    MacroItem(
                                        id: UUID().uuidString,
                                        title: t,
                                        kind: .text,
                                        text: p,
                                        submitEnter: newSubmitEnter,
                                        vk: nil,
                                        modifiers: []
                                    )
                                )
                                newTitle = ""
                                newPrompt = ""
                                addingText = false
                            }
                            .buttonStyle(StationKey(primary: true, compact: true))

                            Button("取消") {
                                addingText = false
                            }
                            .buttonStyle(StationKey(primary: false, compact: true))
                        }
                    }
                } else {
                    Section {
                        Button {
                            withAnimation { addingText = true }
                        } label: {
                            Label("新建 Prompt 指令模板", systemImage: "plus.circle.fill")
                                .foregroundStyle(Station.ink)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Station.paper)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("快捷宏")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        UISelectionFeedbackGenerator().selectionChanged()
                        dismiss()
                    }
                    .foregroundStyle(Station.ink)
                }
            }
        }
        .preferredColorScheme(.light)
    }

    private func fire(_ item: MacroItem) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        switch item.kind {
        case .hotkey:
            if let vk = item.vk {
                model.sendKey(vk: vk, modifiers: item.modifiers)
                model.showNotice("已触发：\(item.title)", duration: 2.0)
            }
        case .text:
            if let text = item.text, !text.isEmpty {
                model.recordHistory(text, kind: .sent)
                model.sendText(text, submitEnter: item.submitEnter)
                model.showNotice("已发送模板：\(item.title)", duration: 2.0)
            }
        }
        dismiss()
    }
}

// MARK: - Face ID 隐私应用锁遮罩
struct BiometricLockOverlay: View {
    @ObservedObject var entitlement: EntitlementManager

    var body: some View {
        ZStack {
            Station.paper.ignoresSafeArea()
            VStack(spacing: 18) {
                SunbeamBrandMark(size: 58)
                Text("Sunbeam 已锁定")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Station.ink)
                Text("验证 Face ID 或系统密码以继续操控电脑")
                    .font(.footnote)
                    .foregroundStyle(Station.ink.opacity(0.6))
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    Task { await entitlement.authenticateBiometric() }
                } label: {
                    Label("解锁 Sunbeam", systemImage: "faceid")
                        .font(.headline)
                        .padding(.horizontal, 12)
                }
                .buttonStyle(StationKey(primary: true))
                .padding(.horizontal, 48)
                .padding(.top, 8)
            }
        }
        .task {
            await entitlement.authenticateBiometric()
        }
    }
}
