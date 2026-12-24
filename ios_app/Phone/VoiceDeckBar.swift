import SwiftUI

/// Sunbeam 极简悬浮语音指令台（超椭圆石墨控制台 + 极简无尖尾草稿卡片）
struct VoiceDeckBar: View {
    @ObservedObject var model: SunbeamModel
    @ObservedObject var voice: VoiceEngine
    let onEditDraft: () -> Void
    let onSendDraft: () -> Void

    @State private var pressing = false
    @State private var canceling = false
    @State private var pressStart: Date?
    @State private var draftBeforeVoice = ""

    private var hasDraft: Bool {
        !model.draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: 10) {
            if hasDraft {
                DraftPreviewCard(
                    text: model.draftText,
                    onTap: onEditDraft,
                    onClear: {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        model.recordHistory(model.draftText, kind: .draft)
                        withAnimation(.spring(duration: 0.36, bounce: 0.06)) {
                            model.updateDraft("")
                        }
                    }
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            HStack(spacing: 8) {
                let activeRecording = pressing || voice.isListening
                // 主语音控制键（超椭圆圆角矩形 18pt，高 56pt；按触瞬时响应零阻尼）
                HStack(spacing: 12) {
                    Image(systemName: canceling ? "xmark.circle.fill" : (activeRecording ? "waveform" : "mic.fill"))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white.opacity(activeRecording ? 1.0 : 0.85))
                        .frame(width: 22)

                    Text(canceling ? "松开取消" : (activeRecording ? "松开完成" : (voice.isFinalizing ? "收尾识别…" : "按住说话")))
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)

                    Spacer(minLength: 4)

                    SignalMeter(level: activeRecording ? voice.audioLevel : 0, active: activeRecording)
                }
                .padding(.horizontal, 18)
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .background(
                    canceling ? SunbeamTheme.cancelSurface : SunbeamTheme.graphite,
                    in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(activeRecording ? 0.30 : 0.20),
                                    Color.white.opacity(0.03),
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.7
                        )
                )
                .shadow(color: .black.opacity(activeRecording ? 0.22 : 0.10), radius: activeRecording ? 14 : 8, y: 4)
                .scaleEffect(pressing ? 0.985 : 1.0)
                .animation(.easeOut(duration: 0.09), value: pressing)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if !pressing {
                                pressing = true
                                canceling = false
                                pressStart = Date()
                                draftBeforeVoice = model.draftText.trimmingCharacters(in: .whitespacesAndNewlines)
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                voice.start { recognized in
                                    guard !canceling else { return }
                                    let merged = draftBeforeVoice.isEmpty ? recognized : "\(draftBeforeVoice) \(recognized)"
                                    model.updateDraft(merged)
                                }
                            }
                            let shouldCancel = value.translation.height < -44
                            if shouldCancel != canceling {
                                UISelectionFeedbackGenerator().selectionChanged()
                                withAnimation(.easeOut(duration: 0.12)) {
                                    canceling = shouldCancel
                                }
                            }
                        }
                        .onEnded { _ in
                            let held = Date().timeIntervalSince(pressStart ?? Date())
                            let baseDraft = draftBeforeVoice
                            let hasPartial = !voice.partialText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            pressing = false
                            pressStart = nil

                            // 仅在极短轻点（<0.20s）且未产生任何识别文本时进入编辑页，避免吞掉短句
                            if held < 0.20 && baseDraft.isEmpty && !hasPartial && !canceling {
                                voice.cancel()
                                model.updateDraft("")
                                onEditDraft()
                                return
                            }
                            if canceling {
                                canceling = false
                                voice.cancel()
                                model.updateDraft(baseDraft)
                                return
                            }
                            voice.stop { finalPartial in
                                let trimmedPartial = finalPartial.trimmingCharacters(in: .whitespacesAndNewlines)
                                if !trimmedPartial.isEmpty {
                                    let merged = baseDraft.isEmpty ? trimmedPartial : "\(baseDraft) \(trimmedPartial)"
                                    model.updateDraft(merged)
                                    model.recordHistory(merged, kind: .voice)
                                } else {
                                    let current = model.draftText.trimmingCharacters(in: .whitespacesAndNewlines)
                                    if !current.isEmpty {
                                        model.recordHistory(current, kind: .voice)
                                    }
                                }
                            }
                        }
                )

                if hasDraft {
                    Button(action: onEditDraft) {
                        Image(systemName: "pencil")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(SunbeamTheme.ink)
                            .frame(width: 50, height: 56)
                            .background(SunbeamTheme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .stroke(SunbeamTheme.hairline, lineWidth: 0.6)
                            )
                    }
                    .transition(.scale(scale: 0.88).combined(with: .opacity))

                    Button(action: onSendDraft) {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 56, height: 56)
                            .background(SunbeamTheme.graphite, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
                    }
                    .transition(.scale(scale: 0.88).combined(with: .opacity))
                }
            }
            .animation(.spring(duration: 0.36, bounce: 0.06), value: hasDraft)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }
}

/// 克制的 5 柱极细实时电平指示器
private struct SignalMeter: View {
    let level: Double
    let active: Bool

    private let baseHeights: [CGFloat] = [4, 7, 10, 7, 4]

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(baseHeights.enumerated()), id: \.offset) { idx, base in
                let boost = active ? CGFloat(level) * (idx == 2 ? 12 : (idx == 1 || idx == 3 ? 9 : 5)) : 0
                Capsule()
                    .fill(Color.white.opacity(active ? 0.90 : 0.32))
                    .frame(width: 2.2, height: min(20, base + boost))
                    .animation(.easeOut(duration: 0.06), value: level)
            }
        }
    }
}

/// 无尖尾极简纯白草稿预览卡片
struct DraftPreviewCard: View {
    let text: String
    let onTap: () -> Void
    let onClear: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("草稿 · 轻点编辑")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(SunbeamTheme.secondary)
                Spacer()
                Button(action: onClear) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(SunbeamTheme.secondary)
                        .frame(width: 22, height: 22)
                        .background(SunbeamTheme.subtleFill, in: Circle())
                }
                .buttonStyle(.plain)
            }

            ScrollView {
                Text(text)
                    .font(.system(size: 15.5))
                    .foregroundStyle(SunbeamTheme.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 140)
            .contentShape(Rectangle())
            .onTapGesture(perform: onTap)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(SunbeamTheme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(SunbeamTheme.hairline, lineWidth: 0.6)
        )
        .shadow(color: .black.opacity(0.06), radius: 10, y: 3)
    }
}

/// 全屏冷白草稿编辑 Sheet
struct PromptEditorSheet: View {
    @ObservedObject var model: SunbeamModel
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                TextEditor(text: Binding(
                    get: { model.draftText },
                    set: { model.updateDraft($0) }
                ))
                .font(.title3)
                .foregroundStyle(SunbeamTheme.ink)
                .scrollContentBackground(.hidden)
                .padding(16)
                .background(SunbeamTheme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(SunbeamTheme.hairline, lineWidth: 0.6)
                )
                .padding(16)
                .focused($focused)
            }
            .background(SunbeamTheme.canvas)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button {
                            model.submitEnter = true
                        } label: {
                            Label("输入并回车", systemImage: model.submitEnter ? "checkmark" : "")
                        }
                        Button {
                            model.submitEnter = false
                        } label: {
                            Label("仅输入文字", systemImage: !model.submitEnter ? "checkmark" : "")
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: model.submitEnter ? "return" : "text.cursor")
                            Text(model.submitEnter ? "输入并回车" : "仅输入")
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(SunbeamTheme.ink)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        focused = false
                        dismiss()
                    }
                    .font(.headline)
                    .foregroundStyle(SunbeamTheme.ink)
                }
            }
        }
        .preferredColorScheme(.light)
        .onAppear { focused = true }
    }
}

/// 贴键盘极简快速输入栏
struct QuickInputBar: View {
    @Binding var text: String
    let submitEnter: Bool
    let onSend: (String) -> Void
    let onOpenImageUpload: () -> Void
    let onDismiss: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Button {
                focused = false
                onDismiss()
            } label: {
                Image(systemName: "keyboard.chevron.compact.down")
                    .font(.system(size: 19))
                    .foregroundStyle(SunbeamTheme.ink)
                    .frame(width: 38, height: 42)
            }

            Button {
                focused = false
                onOpenImageUpload()
            } label: {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 17))
                    .foregroundStyle(SunbeamTheme.ink)
                    .frame(width: 34, height: 42)
            }

            TextField("输入指令…", text: $text)
                .focused($focused)
                .submitLabel(.send)
                .onSubmit(submitNow)
                .padding(.horizontal, 13)
                .frame(height: 38)
                .background(SunbeamTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(SunbeamTheme.hairline, lineWidth: 0.6)
                )

            Button(action: submitNow) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(SunbeamTheme.graphite, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 12)
        .frame(height: 54)
        .background(SunbeamTheme.canvas)
        .overlay(alignment: .top) {
            Rectangle().fill(SunbeamTheme.hairline).frame(height: 0.5)
        }
        .onAppear { focused = true }
    }

    private func submitNow() {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        onSend(trimmed)
        text = ""
    }
}
