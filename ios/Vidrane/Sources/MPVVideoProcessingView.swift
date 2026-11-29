import SwiftUI

struct MPVVideoProcessingView: View {
    @ObservedObject var session: VidraneMPVSession
    @Environment(\.dismiss) private var dismiss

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
                VideoDiagnosticsView(diagnostics: session.diagnostics)
            }
            .navigationTitle("Изображение")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово") { dismiss() } } }
        }
        .onAppear { session.refreshVideoProcessing() }
    }
}
