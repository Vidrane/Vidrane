import SwiftUI

struct VideoUnlockButton: View {
    let unlock: () -> Void

    var body: some View {
        Button(action: unlock) {
            Label("Разблокировать", systemImage: "lock.fill")
                .font(.callout.weight(.medium))
                .padding(12)
                .background(.ultraThinMaterial, in: Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .accessibilityLabel("Разблокировать управление плеером")
        .padding(14)
    }
}
