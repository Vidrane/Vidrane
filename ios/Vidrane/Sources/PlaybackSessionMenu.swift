import SwiftUI

struct PlaybackSessionMenu: View {
    @ObservedObject var queue: PlaybackQueueController
    var body: some View {
        Menu {
            Section("Таймер сна") {
                if let remaining = queue.sleepTimer.remaining(now: ProcessInfo.processInfo.systemUptime) {
                    Text("Осталось: \(remaining / 60) мин \(remaining % 60) с")
                }
                ForEach(PlaybackSleepTimer.minutes, id: \.self) { minutes in
                    Button("\(minutes) мин") { queue.scheduleSleep(minutes) }
                }
                Button(queue.sleepTimer.expired ? "Снять паузу таймера" : "Выключить таймер") {
                    queue.sleepTimer.cancel()
                }
                .disabled(queue.sleepTimer.deadline == nil && !queue.sleepTimer.expired)
            }
            Section("Ориентация экрана") {
                ForEach(PlayerScreenOrientation.allCases) { mode in
                    Button { queue.screenOrientation = mode } label: {
                        if mode == queue.screenOrientation {
                            Label(mode.title, systemImage: "checkmark")
                        } else { Text(mode.title) }
                    }
                }
            }
        } label: {
            Image(systemName: queue.sleepTimer.deadline == nil ? "ellipsis.circle" : "timer")
        }
        .accessibilityLabel("Таймер сна и ориентация экрана")
    }
}
