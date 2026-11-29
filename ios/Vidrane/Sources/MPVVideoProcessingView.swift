import SwiftUI

struct MPVVideoProcessingView: View {
    @ObservedObject var session: VidraneMPVSession
    @Environment(\.dismiss) private var dismiss
    @State private var profiles: [VideoProfileSlot: VideoColorProfile] = [:]
    @State private var replacingSlot: VideoProfileSlot?
    @State private var confirmReplace = false

    private func metric(_ value: Double?, format: String) -> String {
        value.map { String(format: format, $0) } ?? "Не сообщается"
    }

    private func refreshProfiles() {
        profiles = Dictionary(uniqueKeysWithValues: VideoProfileSlot.allCases.compactMap { slot in
            VideoColorProfileStore.load(slot).map { (slot, $0) }
        })
    }

    private func save(_ slot: VideoProfileSlot) {
        if VideoColorProfileStore.save(VideoColorProfile(adjustments: session.adjustments), to: slot) {
            refreshProfiles()
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Цветокоррекция libmpv") {
                    ForEach(VideoAdjustment.allCases) { adjustment in
                        if let value = session.adjustments[adjustment] {
                            VStack(alignment: .leading) {
                                LabeledContent(adjustment.title, value: String(format: "%+.0f", value))
                                Slider(value: Binding(
                                    get: { session.adjustments[adjustment] ?? value },
                                    set: { session.setAdjustment(adjustment, value: $0) }
                                ), in: -100...100, step: 1)
                            }
                        } else {
                            LabeledContent(adjustment.title, value: "Недоступно")
                        }
                    }
                    Button("Сбросить цветокоррекцию") { session.resetAdjustments() }
                        .disabled(session.adjustments.isEmpty)
                }
                Section("Сохранённые цветовые профили") {
                    ForEach(VideoProfileSlot.allCases) { slot in
                        Menu {
                            Button("Применить") {
                                if let profile = profiles[slot] { session.applyColorProfile(profile) }
                            }.disabled(profiles[slot] == nil)
                            Button("Сохранить текущие параметры") {
                                if profiles[slot] != nil {
                                    replacingSlot = slot
                                    confirmReplace = true
                                } else { save(slot) }
                            }.disabled(session.adjustments.isEmpty)
                            Button("Удалить профиль", role: .destructive) {
                                VideoColorProfileStore.remove(slot)
                                refreshProfiles()
                            }.disabled(profiles[slot] == nil)
                        } label: {
                            LabeledContent(slot.title, value: profiles[slot] == nil ? "Пусто" : "Сохранён")
                        }
                    }
                    Text("Профили сохраняются на устройстве. Применяются вручную к текущему файлу.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("Цветовой вывод и HDR") {
                    if let current = session.toneMapping {
                        Picker("Tone mapping", selection: Binding(
                            get: { session.toneMapping ?? current },
                            set: { if let mode = VideoToneMapping(rawValue: $0) { session.setToneMapping(mode) } }
                        )) {
                            if VideoToneMapping(rawValue: current) == nil { Text(current).tag(current) }
                            ForEach(VideoToneMapping.allCases) { mode in Text(mode.title).tag(mode.rawValue) }
                        }
                    } else { LabeledContent("Tone mapping", value: "Недоступно") }
                    if let current = session.targetPrimaries {
                        Picker("Целевые primaries", selection: Binding(
                            get: { session.targetPrimaries ?? current },
                            set: { if let mode = VideoTargetPrimaries(rawValue: $0) { session.setTargetPrimaries(mode) } }
                        )) {
                            if VideoTargetPrimaries(rawValue: current) == nil { Text(current).tag(current) }
                            ForEach(VideoTargetPrimaries.allCases) { mode in Text(mode.title).tag(mode.rawValue) }
                        }
                    } else { LabeledContent("Целевые primaries", value: "Недоступно") }
                    Text("Это параметры преобразования вывода, а не исправление исходных тегов. Принятие параметра не подтверждает HDR на экране. При сомнениях оставьте автоматический режим.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("Постобработка") {
                    if let enabled = session.deinterlace {
                        Toggle("Деинтерлейсинг", isOn: Binding(
                            get: { session.deinterlace ?? enabled },
                            set: { session.setDeinterlace($0) }
                        ))
                    } else {
                        LabeledContent("Деинтерлейсинг", value: "Недоступно")
                    }
                    Text("Изменения действуют в текущем сеансе libmpv. Движок может ограничивать обработку в зависимости от видеовыхода.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if let error = session.processingError {
                    Section { Text(error).foregroundStyle(.red) }
                }
                Section("Рендерер") {
                    LabeledContent("Выбранный режим", value: session.rendererPreference.title)
                    LabeledContent("Активный вывод", value: session.renderer?.title ?? "Не определён")
                    if let renderer = session.renderer, renderer != .openGL {
                        Text("CPU-вывод ограничен размером поверхности и частотой обновлений. HDR и часть GPU-фильтров могут не поддерживаться.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section("Производительность libmpv") {
                    LabeledContent("FPS контейнера", value: metric(session.performance.sourceFPS, format: "%.2f"))
                    LabeledContent("Оценка FPS видеофильтров", value: metric(session.performance.estimatedFPS, format: "%.2f"))
                    LabeledContent("Пропуски видеовыхода", value: metric(session.performance.droppedOutputFrames, format: "%.0f"))
                    LabeledContent("Пропуски декодера", value: metric(session.performance.droppedDecoderFrames, format: "%.0f"))
                    LabeledContent("Рассинхронизация A/V (с)", value: metric(session.performance.avSyncSeconds, format: "%+.3f"))
                    Text("Счётчики сообщает libmpv; это не измерение FPS поверхности Metal или дисплея.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("Статистика поверхности") {
                    if let stats = session.renderMetrics {
                        LabeledContent("Подготовлено кадров", value: String(stats.prepared))
                        LabeledContent("Принято выводом", value: String(stats.submitted))
                        LabeledContent("Пропущено попыток", value: String(stats.skipped))
                        LabeledContent("Ошибки вывода", value: String(stats.failed))
                        LabeledContent("Темп передачи (кадр/с)", value: metric(stats.submissionFPS, format: "%.2f"))
                        LabeledContent("Средняя подготовка (мс)", value: metric(stats.meanPreparationMS, format: "%.2f"))
                        LabeledContent("Средняя доставка (мс)", value: metric(stats.meanDeliveryMS, format: "%.2f"))
                    } else { Text("Ожидание данных рендерера") }
                    Text("Принятый кадр не равнозначен кадру, физически показанному дисплеем. Пропуски — попытки при занятости буфера или поверхности, включая повторные попытки. Средние значения накоплены за жизнь текущего контекста.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                VideoDiagnosticsView(diagnostics: session.diagnostics)
            }
            .navigationTitle("Изображение")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово") { dismiss() } } }
        }
        .onAppear { session.refreshVideoProcessing(); refreshProfiles() }
        .alert("Перезаписать профиль?", isPresented: $confirmReplace) {
            Button("Перезаписать", role: .destructive) {
                if let replacingSlot { save(replacingSlot) }
                replacingSlot = nil
            }
            Button("Отмена", role: .cancel) { replacingSlot = nil }
        }
    }
}
