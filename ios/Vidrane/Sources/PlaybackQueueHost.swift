import SwiftUI
import UIKit
import Combine

/// Owns the presentation lifetime independently of a particular decoder
/// or item. Old callbacks cannot advance a replacement request.
@MainActor
final class PlaybackQueueController: ObservableObject {
    @Published private(set) var current: PlaybackRequest
    @Published private(set) var order: PlaybackQueueOrder?
    @Published var errorMessage: String?
    @Published private(set) var skippedCount = 0
    @Published var videoOrientation = VideoOrientation()
    @Published var viewport = VideoViewportState()
    @Published var segment = PlaybackSegment()
    @Published var sleepTimer = PlaybackSleepTimer()
    @Published var screenOrientation: PlayerScreenOrientation = .automatic

    func scheduleSleep(_ minutes: Int) {
        _ = sleepTimer.schedule(minutes: minutes, now: ProcessInfo.processInfo.systemUptime)
    }

    func pollSleep() {
        var next = sleepTimer
        if next.poll(now: ProcessInfo.processInfo.systemUptime) { sleepTimer = next }
    }

    func acknowledgeSleep() {
        if sleepTimer.expired { sleepTimer.cancel() }
    }
    private let items: [LocalMedia]

    init(request: PlaybackRequest) {
        current = request
        items = request.queueFiles
        if let index = request.queueFiles.firstIndex(where: { $0.url == request.url }) {
            order = PlaybackQueueOrder(count: request.queueFiles.count, start: index)
        }
    }

    func isCurrent(_ id: UUID) -> Bool { current.id == id }

    func move(_ step: PlaybackQueueStep, from id: UUID, library: MediaLibrary) {
        pollSleep()
        guard isCurrent(id), var updated = order,
              step != .ended || !sleepTimer.expired else { return }
        let candidates = updated.candidates(step)
        guard !candidates.isEmpty else { return }
        var skipped = 0
        for index in candidates {
            do {
                let next = try library.localPlaybackRequest(items[index])
                guard updated.select(index) else { return }
                skippedCount += skipped
                order = updated
                videoOrientation = VideoOrientation()
                viewport = VideoViewportState()
                segment.clear()
                current.remoteRelay?.stop()
                current = next
                return
            } catch {
                skipped += 1
            }
        }
        skippedCount += skipped
        errorMessage = "Нет доступных файлов в этом направлении."
    }

    func setRepeat(_ mode: PlaybackRepeat, from id: UUID) {
        guard isCurrent(id) else { return }
        order?.repeatMode = mode
    }

    func toggleShuffle(from id: UUID) {
        guard isCurrent(id), var updated = order else { return }
        _ = updated.setShuffle(!updated.shuffled, permutation: Array(0..<updated.count).shuffled())
        order = updated
    }
}

struct PlaybackQueueHost: View {
    @StateObject private var queue: PlaybackQueueController
    @AppStorage("keepScreenOn") private var keepScreenOn = true
    @Environment(\.scenePhase) private var scenePhase
    private let sleepTicker = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

    init(request: PlaybackRequest) {
        _queue = StateObject(wrappedValue: PlaybackQueueController(request: request))
    }

    var body: some View {
        Group {
            PlaybackHostView(request: queue.current, queue: queue)
                .id(queue.current.id)
        }
            .onAppear { UIApplication.shared.isIdleTimerDisabled = keepScreenOn }
            .onReceive(sleepTicker) { _ in queue.pollSleep() }
            .onChange(of: scenePhase) { phase in
                queue.pollSleep()
                if phase == .active && queue.screenOrientation != .automatic {
                    VidraneOrientationDelegate.apply(queue.screenOrientation)
                }
            }
            .onChange(of: queue.screenOrientation) { mode in
                VidraneOrientationDelegate.apply(mode) {
                    if queue.screenOrientation == mode {
                        queue.errorMessage = "iOS не разрешила выбранную ориентацию экрана."
                    }
                }
            }
            .onDisappear {
                queue.current.remoteRelay?.stop()
                UIApplication.shared.isIdleTimerDisabled = false
                VidraneOrientationDelegate.apply(.automatic)
            }
            .alert("Очередь воспроизведения", isPresented: Binding(
                get: { queue.errorMessage != nil },
                set: { if !$0 { queue.errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { queue.errorMessage = nil }
            } message: { Text(queue.errorMessage ?? "") }
    }
}

struct PlaybackQueueControls: View {
    @ObservedObject var queue: PlaybackQueueController
    @EnvironmentObject private var library: MediaLibrary
    let requestID: UUID
    let beforeMove: () -> Void

    var body: some View {
        if let order = queue.order {
            Menu {
                Section("Очередь: \(order.cursor + 1) из \(order.count)") {
                    Button {
                        beforeMove()
                        queue.move(.previous, from: requestID, library: library)
                    } label: { Label("Предыдущий файл", systemImage: "backward.end.fill") }
                    .disabled(order.destination(.previous) == nil)
                    Button {
                        beforeMove()
                        queue.move(.next, from: requestID, library: library)
                    } label: { Label("Следующий файл", systemImage: "forward.end.fill") }
                    .disabled(order.destination(.next) == nil)
                }
                if queue.skippedCount > 0 {
                    Text("Пропущено недоступных файлов: \(queue.skippedCount)")
                }
                Section("Порядок") {
                    ForEach(PlaybackRepeat.allCases, id: \.self) { mode in
                        Button {
                            queue.setRepeat(mode, from: requestID)
                        } label: {
                            if mode == order.repeatMode { Label(mode.title, systemImage: "checkmark") }
                            else { Text(mode.title) }
                        }
                    }
                    Button {
                        queue.toggleShuffle(from: requestID)
                    } label: {
                        Label(order.shuffled ? "Выключить перемешивание" : "Перемешать",
                              systemImage: order.shuffled ? "checkmark" : "shuffle")
                    }
                    .disabled(order.count < 2)
                }
            } label: {
                Label("\(order.cursor + 1)/\(order.count)", systemImage: "list.bullet")
                    .font(.caption)
            }
            .accessibilityLabel("Очередь воспроизведения")
        }
    }
}
