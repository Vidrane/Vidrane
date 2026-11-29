import SwiftUI

struct SettingsView: View {
    @AppStorage("showExtensions") private var showExtensions = true
    @AppStorage("keepScreenOn") private var keepScreenOn = true
    @AppStorage("playbackRate") private var playbackRate = 1.0
    @AppStorage("backgroundAudio") private var backgroundAudio = true
    @AppStorage("gestureSeek") private var gestureSeek = true
    @AppStorage("gestureVerticalLeft") private var verticalLeft = VerticalGestureBinding.brightness.rawValue
    @AppStorage("gestureVerticalRight") private var verticalRight = VerticalGestureBinding.volume.rawValue
    @AppStorage("gestureDoubleLeft") private var doubleLeft = DoubleTapBinding.backward.rawValue
    @AppStorage("gestureDoubleRight") private var doubleRight = DoubleTapBinding.forward.rawValue
    @AppStorage("gestureSeekSpan") private var seekSpan = 120.0
    @AppStorage("seekFramePreview") private var seekFramePreview = true
    @AppStorage("controlsAutoHideSeconds") private var autoHideSeconds = 0.0
    @AppStorage("gestureZoom") private var gestureZoom = true
    @AppStorage("gestureHoldBoost") private var gestureHoldBoost = true
    @AppStorage("gestureBoostRate") private var gestureBoostRate = 2.0
    @AppStorage("gestureBrightness") private var gestureBrightness = true
    @AppStorage("gestureVolume") private var gestureVolume = true
    @AppStorage("gestureDoubleTapSeconds") private var gestureDoubleTapSeconds = 10.0
    @AppStorage("playerPresentation") private var playerPresentation = PlayerPresentation.vidrane.rawValue
    @AppStorage("resumePlayback") private var resumePlayback = true
    @AppStorage("resumeMode") private var storedResumeMode = ""
    @AppStorage("videoScaling") private var videoScaling = VideoScaling.fit.rawValue
    @AppStorage("decoderPreference") private var decoderPreference = DecoderPreference.automatic.rawValue
    @AppStorage("mpvHardwareDecode") private var mpvHardwareDecode = "videotoolbox"
    @AppStorage("mpvRenderer") private var mpvRenderer = MPVRendererPreference.automatic.rawValue
    @AppStorage("subtitleFontSize") private var subtitleFontSize = 24.0
    @AppStorage("subtitleDelay") private var subtitleDelay = 0.0
    @AppStorage("subtitleBackground") private var subtitleBackground = true
    @State private var confirmingClearHistory = false

    private var signingProfile: String {
        (Bundle.main.object(forInfoDictionaryKey: "VidraneSigningProfile") as? String) ?? "Unknown"
    }

    private var selection: PlayerPresentation {
        PlayerPresentation(rawValue: playerPresentation) ?? .vidrane
    }

    var body: some View {
        Form {
            Section("Файлы") {
                Toggle("Показывать расширения", isOn: $showExtensions)
            }

            Section {
                Picker("Плеер по умолчанию", selection: $playerPresentation) {
                    ForEach(PlayerPresentation.allCases) { option in
                        Text(option.title).tag(option.rawValue)
                    }
                }
                .pickerStyle(.navigationLink)
                LabeledContent("Текущий режим", value: selection.title)
                Text(selection.detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Picker("Продолжение просмотра", selection: Binding(
                    get: { ResumeMode.resolved(storedResumeMode, legacyEnabled: resumePlayback) },
                    set: { storedResumeMode = $0.rawValue }
                )) {
                    ForEach(ResumeMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                Picker("Пропорции видео в Vidrane", selection: $videoScaling) {
                    ForEach(VideoScaling.allCases) { scaling in
                        Text(scaling.title).tag(scaling.rawValue)
                    }
                }
                Button(role: .destructive) {
                    confirmingClearHistory = true
                } label: {
                    Label("Очистить историю просмотра", systemImage: "trash")
                }
                Toggle("Не выключать экран во время просмотра", isOn: $keepScreenOn)
                Toggle("Фоновое аудио", isOn: $backgroundAudio)
                Picker("Автоскрытие кнопок плеера", selection: $autoHideSeconds) {
                    Text("Выкл.").tag(0.0)
                    ForEach([3.0, 5.0, 10.0, 15.0], id: \.self) { seconds in
                        Text("\(Int(seconds)) с").tag(seconds)
                    }
                }
                Picker("Начальная скорость", selection: $playbackRate) {
                    ForEach(PlaybackRatePolicy.choices, id: \.self) { rate in
                        Text(String(format: "%g×", rate)).tag(rate)
                    }
                }
                Text("Скорости до 4× зависят от движка и файла. Фоновое видео libmpv приостанавливается; фоновое аудио зависит от возможностей iOS.")
                    .font(.footnote).foregroundStyle(.secondary)
            } header: {
                Text("Воспроизведение")
            } footer: {
                Text("По умолчанию используется Vidrane Player. Здесь можно выбрать Apple Player для следующих воспроизведений. Переключение через меню «Плеер» во время просмотра действует только для текущего сеанса. Оба интерфейса используют AVFoundation, а системный PiP доступен в режиме Apple на совместимых устройствах.")
            }

            Section {
                Picker("Медиадвижок", selection: $decoderPreference) {
                    Text(DecoderPreference.automatic.title)
                        .tag(DecoderPreference.automatic.rawValue)
                    Text(DecoderPreference.avFoundation.title)
                        .tag(DecoderPreference.avFoundation.rawValue)
                    if PlaybackDecoderAvailability.hasLibmpv {
                        Text(DecoderPreference.libmpv.title)
                            .tag(DecoderPreference.libmpv.rawValue)
                    }
                }
                LabeledContent("VideoToolbox H.264", value: HardwareVideoCapabilities.h264 ? "Поддерживается" : "Не заявлено")
                LabeledContent("VideoToolbox HEVC", value: HardwareVideoCapabilities.hevc ? "Поддерживается" : "Не заявлено")
                LabeledContent("VideoToolbox MPEG-4", value: HardwareVideoCapabilities.mpeg4 ? "Поддерживается" : "Не заявлено")
                Text("Проверка семейства кодеков не подтверждает конкретный профиль, High 10, разрешение или активное аппаратное декодирование.")
                    .font(.footnote).foregroundStyle(.secondary)
                LabeledContent(
                    "libmpv установлен",
                    value: PlaybackDecoderAvailability.hasLibmpv ? "Да" : "Нет"
                )
                if PlaybackDecoderAvailability.hasLibmpv {
                    Picker("libmpv: рендерер", selection: $mpvRenderer) {
                        ForEach(MPVRendererPreference.allCases) { renderer in
                            Text(renderer.title).tag(renderer.rawValue)
                        }
                    }
                    Text("Авто: OpenGL ES, затем CPU при ошибке создания контекста. Software, Metal и AVSampleBuffer используют CPU-кадры до 1280×720 (или 720×1280), до 30 обновлений/с и программное декодирование. Metal — GPU-вывод CPU-кадров, AVSampleBuffer — системная поверхность без PiP. Изменения применяются к следующему файлу.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Picker("libmpv: декодирование", selection: $mpvHardwareDecode) {
                        Text("VideoToolbox (аппаратное)").tag("videotoolbox")
                        Text("Программное").tag("software")
                    }
                }
            } header: {
                Text("Декодер видео и аудио")
            } footer: {
                Text("В обеих основных IPA доступен libmpv. Автоматический режим проверяет совместимость локального файла с AVFoundation и при необходимости выбирает libmpv. Для сетевых источников учитываются возможности конкретного подключения. Проверка не гарантирует декодирование всех кадров. Принудительный libmpv показывает собственные элементы управления Vidrane, поскольку системный Apple Player не работает с libmpv. Изменение аппаратного декодирования применяется к следующему видео. Активный декодер и параметры сигнала доступны в меню изображения; цветокоррекция пока реализована только для libmpv.")
            }

            Section {
                Toggle("Предпросмотр кадров при перемотке локального видео", isOn: $seekFramePreview)
                Toggle("Разрешить жесты перемотки", isOn: $gestureSeek)
                Picker("Дистанция перемотки за ширину экрана", selection: $seekSpan) {
                    ForEach([15.0, 30.0, 60.0, 120.0, 300.0, 600.0], id: \.self) { seconds in
                        Text("\(Int(seconds)) с").tag(seconds)
                    }
                }
                .disabled(!gestureSeek)
                Picker("Двойное касание слева", selection: $doubleLeft) {
                    ForEach(DoubleTapBinding.allCases) { action in
                        Text(action.title).tag(action.rawValue)
                    }
                }
                Picker("Двойное касание справа", selection: $doubleRight) {
                    ForEach(DoubleTapBinding.allCases) { action in
                        Text(action.title).tag(action.rawValue)
                    }
                }
                Toggle("Масштабирование двумя пальцами", isOn: $gestureZoom)
                Toggle("Ускорение при удержании", isOn: $gestureHoldBoost)
                Picker("Скорость при удержании", selection: $gestureBoostRate) {
                    ForEach([1.5, 2.0, 2.5, 3.0, 4.0], id: \.self) { rate in
                        Text(String(format: "%g×", rate)).tag(rate)
                    }
                }
                .disabled(!gestureHoldBoost)
                Toggle("Разрешить жест яркости", isOn: $gestureBrightness)
                Toggle("Разрешить жест громкости", isOn: $gestureVolume)
                Picker("Вертикальный жест слева", selection: $verticalLeft) {
                    ForEach(VerticalGestureBinding.allCases) { action in
                        Text(action.title).tag(action.rawValue)
                    }
                }
                Picker("Вертикальный жест справа", selection: $verticalRight) {
                    ForEach(VerticalGestureBinding.allCases) { action in
                        Text(action.title).tag(action.rawValue)
                    }
                }
                Picker("Шаг двойного касания", selection: $gestureDoubleTapSeconds) {
                    ForEach([5.0, 10.0, 15.0, 30.0, 60.0], id: \.self) { seconds in
                        Text("\(Int(seconds)) с").tag(seconds)
                    }
                }
            } header: { Text("Жесты Vidrane") } footer: {
                Text("Жесты работают в собственном интерфейсе Vidrane. Громкость относится к медиадвижку, а не к системе. Для коротких файлов дистанция свайпа ограничена четвертью длительности. Одиночное касание всегда показывает или скрывает управление.")
            }

            Section("Внешние субтитры") {
                Picker("Размер шрифта", selection: $subtitleFontSize) {
                    Text("18 pt").tag(18.0)
                    Text("22 pt").tag(22.0)
                    Text("24 pt").tag(24.0)
                    Text("28 pt").tag(28.0)
                    Text("32 pt").tag(32.0)
                }
                Toggle("Затемнять фон текста", isOn: $subtitleBackground)
                Stepper(
                    "Задержка: \(String(format: "%+.1f", subtitleDelay)) с",
                    value: $subtitleDelay,
                    in: -10.0...10.0,
                    step: 0.5
                )
                Button("Сбросить задержку") { subtitleDelay = 0 }
                Text("Поддерживаются внешние UTF-8 SRT и WebVTT. Файл рядом с видео подхватывается автоматически, если совпадает основное имя. Внешние субтитры выводятся поверх видео, но не передаются в системный PiP.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent("Профиль сборки", value: signingProfile.capitalized)
                LabeledContent("Rust ABI", value: String(vidrane_api_version()))
                LabeledContent("AVFoundation", value: "Системный")
                LabeledContent(
                    "libmpv / FFmpeg",
                    value: PlaybackDecoderAvailability.hasLibmpv ? "Включён в сборку" : "Не включён"
                )
                LabeledContent("PiP", value: "Apple и Vidrane / при поддержке iOS")
            } header: {
                Text("Системные возможности")
            } footer: {
                Text("Personal и Developer — способы подписи IPA, а не уровни доступа. iCloud, APNs и App Groups потребуют отдельных entitlement'ов и настройки профиля. Все реализованные функции Vidrane бесплатны.")
            }

            Section("О проекте") {
                Link("Исходный код GitHub", destination: URL(string: "https://github.com/Vidrane/Vidrane")!)
                LabeledContent("Версия", value: "0.1.0-dev")
                Text("Независимый открытый мультимедийный плеер. Новые протоколы и кодеки будут добавляться поэтапно.")
                    .foregroundStyle(.secondary)
                    .font(.footnote)
            }
        }
        .navigationTitle("Настройки")
        .confirmationDialog(
            "Удалить все сохранённые позиции воспроизведения?",
            isPresented: $confirmingClearHistory
        ) {
            Button("Удалить историю", role: .destructive) {
                WatchHistory.shared.clearAll()
            }
        }
    }
}
