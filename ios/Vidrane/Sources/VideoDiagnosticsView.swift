import SwiftUI

struct VideoDiagnosticsView: View {
    let diagnostics: VideoDiagnostics
    var body: some View {
        Section("Видеосигнал и декодер") {
            LabeledContent("Кодек", value: diagnostics.codec ?? "Не определён")
            LabeledContent("Формат пикселей", value: diagnostics.pixelFormat ?? "Не определён")
            LabeledContent("Матрица", value: diagnostics.matrix ?? "Не определена")
            LabeledContent("Цветовые primaries", value: diagnostics.primaries ?? "Не определены")
            LabeledContent("Передаточная функция", value: diagnostics.transfer ?? "Не определена")
            LabeledContent("Тип сигнала", value: diagnostics.signal.rawValue)
            LabeledContent("Запрошенный декодер", value: diagnostics.decoderRequested ?? "Системный")
            LabeledContent("Активное hwdec", value: diagnostics.hardwareDecoder ?? "Не сообщается движком")
            Text("HDR входного сигнала не подтверждает HDR-вывод на экран. Аппаратная поддержка зависит от устройства, кодека и профиля.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}
