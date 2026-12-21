import SwiftUI

/// 1:1 复刻 Sharkode `RadioControl`（64pt 漆黑对讲胶囊 + 对称声波柱 + 裂变发送 + RecordingHalo 呼吸光晕）
struct RadioControl: View {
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
        ZStack(alignment: .bottom) {
            // 底部三色呼吸光晕 RecordingHalo
            if voice.isListening {
                RadialGradient(
                    colors: canceling
                        ? [Station.cancelRed.opacity(0.45), .clear]
                        : [Color.cyan.opacity(0.28), Color.indigo.opacity(0.18), .clear],
                    center: UnitPoint(x: 0.5, y: 1.15),
                    startRadius: 10,
                    endRadius: 210
                )
                .frame(height: 180)
                .allowsHitTesting(false)
                .transition(.opacity)
            }

            VStack(spacing: 10) {
                if hasDraft {
                    TranscriptBalloon(
                        text: model.draftText,
                        onTap: onEditDraft,
                        onClear: {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            model.recordHistory(model.draftText, kind: .draft)
                            withAnimation(.spring(duration: 0.44, bounce: 0.08)) {
                                model.updateDraft("")
                            }
                        }
                    )
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                HStack(spacing: hasDraft ? 14 : 0) {
                    // 左侧主体漆黑胶囊（有草稿时右侧露出铅笔编辑键）
                    HStack(spacing: 0) {
                        HStack(spacing: 10) {
                            WaveBars(level: voice.isListening ? voice.audioLevel : 0, active: voice.isListening)
                            Text(canceling ? "松开取消" : (voice.isListening ? "正在听写…" : "按住说话"))
                                .font(.system(size: 19, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white)
                            WaveBars(level: voice.isListening ? voice.audioLevel : 0, active: voice.isListening, mirrored: true)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    if !pressing {
                                        pressing = true
                                        canceling = false
                                        pressStart = Date()
                                        draftBeforeVoice = model.draftText.trimmingCharacters(in: .whitespacesAndNewlines)
                                        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
                                        voice.start { recognized in
                                            guard !canceling else { return }
                                            let merged = draftBeforeVoice.isEmpty ? recognized : "\(draftBeforeVoice) \(recognized)"
                                            model.updateDraft(merged)
                                        }
                                    }
                                    let shouldCancel = value.translation.height < -44
                                    if shouldCancel != canceling {
                                        UISelectionFeedbackGenerator().selectionChanged()
                                        withAnimation(.easeOut(duration: 0.14)) {
                                            canceling = shouldCancel
                                        }
                                    }
                                }
                                .onEnded { _ in
                                    let held = Date().timeIntervalSince(pressStart ?? Date())
                                    pressing = false
                                    pressStart = nil
                                    if held < 0.28 && draftBeforeVoice.isEmpty && !canceling {
                                        voice.cancel()
                                        model.updateDraft("")
                                        onEditDraft()
                                        return
                                    }
                                    if canceling {
                                        canceling = false
                                        voice.cancel()
                                        model.updateDraft(draftBeforeVoice)
                                        return
                                    }
                                    voice.stop()
                                    let final = model.draftText.trimmingCharacters(in: .whitespacesAndNewlines)
                                    if !final.isEmpty {
                                        model.recordHistory(final, kind: .voice)
                                    }
                                }
                        )

                        if hasDraft {
                            Rectangle()
                                .fill(Color.white.opacity(0.22))
                                .frame(width: 1, height: 24)
                            Button(action: onEditDraft) {
                                Image(systemName: "pencil")
                                    .font(.system(size: 19, weight: .medium))
                                    .foregroundStyle(.white)
                                    .frame(width: 60, height: 64)
                            }
                        }
                    }
                    .frame(height: 64)
                    .background(canceling ? Station.cancelRed : Station.lacquer, in: Capsule())
                    .overlay(
                        Capsule()
                            .stroke(
                                LinearGradient(
                                    colors: [.white.opacity(0.55), .white.opacity(0.28)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 1.3
                            )
                    )
                    .shadow(color: .black.opacity(0.16), radius: 12, y: 5)

                    if hasDraft {
                        Button(action: onSendDraft) {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 84, height: 64)
                                .background(Station.lacquer, in: Capsule())
                                .overlay(
                                    Capsule()
                                        .stroke(
                                            LinearGradient(
                                                colors: [.white.opacity(0.55), .white.opacity(0.28)],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            ),
                                            lineWidth: 1.3
                                        )
                                )
                                .shadow(color: .black.opacity(0.16), radius: 12, y: 5)
                        }
                        .transition(.scale(scale: 0.85).combined(with: .opacity))
                    }
                }
                .animation(.spring(duration: 0.44, bounce: 0.08), value: hasDraft)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
        }
    }
}

private struct WaveBars: View {
    let level: Double
    let active: Bool
    var mirrored = false

    private let base: [CGFloat] = [5, 9, 14, 18, 13, 8, 5]

    var body: some View {
        HStack(spacing: 2) {
            let weights = mirrored ? base.reversed() : base
            ForEach(Array(weights.enumerated()), id: \.offset) { idx, h in
                let boost = active ? CGFloat(level) * (idx % 2 == 0 ? 14 : 9) : 0
                Capsule()
                    .fill(Color.white.opacity(active ? 0.92 : 0.42))
                    .frame(width: 2, height: min(26, h + boost))
                    .animation(.easeOut(duration: 0.1), value: level)
            }
        }
    }
}

/// 1:1 复刻 Sharkode `TranscriptBalloon`：带底边 45% 处 7pt 尖尾的毛玻璃草稿气泡
struct TranscriptBalloon: View {
    let text: String
    let onTap: () -> Void
    let onClear: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                ScrollView {
                    Text(text)
                        .font(.system(size: 16))
                        .foregroundStyle(Station.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 155)
                .contentShape(Rectangle())
                .onTapGesture(perform: onTap)

                Button(action: onClear) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Station.ink.opacity(0.65))
                        .frame(width: 23, height: 23)
                        .background(Color.black.opacity(0.07), in: Circle())
                        .frame(width: 36, height: 36)
                }
            }
            .padding(.leading, 16)
            .padding(.trailing, 6)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 21, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 21, style: .continuous)
                    .stroke(Station.ink.opacity(0.22), lineWidth: 0.7)
            )
            .shadow(color: .black.opacity(0.08), radius: 7, y: 3)

            // 7pt 尖尾（使用 GeometryReader 百分比定位，移除已弃用的 UIScreen.main.bounds）
            GeometryReader { geo in
                HStack(spacing: 0) {
                    Spacer().frame(width: max(20, geo.size.width * 0.36))
                    BalloonTail()
                        .fill(.regularMaterial)
                        .overlay(BalloonTail().stroke(Station.ink.opacity(0.22), lineWidth: 0.7))
                        .frame(width: 14, height: 7)
                    Spacer(minLength: 0)
                }
            }
            .frame(height: 7)
        }
    }
}

private struct BalloonTail: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: 0))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX, y: 0))
        p.closeSubpath()
        return p
    }
}

/// 1:1 复刻 Sharkode `DraftEditor` 全屏暖纸草稿编辑 Sheet
struct DraftEditorSheet: View {
    @ObservedObject var model: SunbeamModel
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            TextEditor(text: Binding(
                get: { model.draftText },
                set: { model.updateDraft($0) }
            ))
            .font(.title3)
            .foregroundStyle(Station.ink)
            .scrollContentBackground(.hidden)
            .padding(16)
            .background(Station.paper)
            .focused($focused)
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
                        .foregroundStyle(Station.ink)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        focused = false
                        dismiss()
                    }
                    .font(.headline)
                    .foregroundStyle(Station.ink)
                }
            }
        }
        .preferredColorScheme(.light)
        .onAppear { focused = true }
    }
}

/// 1:1 复刻 Sharkode 贴键盘 `PhoneInputBar`（左侧自带收起键盘按钮，绝不卡死键盘）
struct PhoneInputBar: View {
    @Binding var text: String
    let submitEnter: Bool
    let onSend: (String) -> Void
    let onOpenImageUpload: () -> Void
    let onDismiss: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Button {
                focused = false
                onDismiss()
            } label: {
                Image(systemName: "keyboard.chevron.compact.down")
                    .font(.system(size: 20))
                    .foregroundStyle(Station.ink)
                    .frame(width: 40, height: 44)
            }

            Button {
                focused = false
                onOpenImageUpload()
            } label: {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 18))
                    .foregroundStyle(Station.ink)
                    .frame(width: 36, height: 44)
            }

            TextField("输入指令…", text: $text)
                .focused($focused)
                .submitLabel(.send)
                .onSubmit(submitNow)
                .padding(.horizontal, 14)
                .frame(height: 40)
                .background(.thinMaterial, in: Capsule())
                .overlay(Capsule().stroke(Station.ink.opacity(0.18), lineWidth: 0.75))

            Button(action: submitNow) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Station.lacquer, in: Circle())
            }
            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 10)
        .frame(height: 54)
        .background(Station.paper)
        .overlay(alignment: .top) {
            Divider().opacity(0.4)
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
