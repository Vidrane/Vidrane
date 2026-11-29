import SwiftUI

struct VideoOrientationMenu: View {
    @Binding var orientation: VideoOrientation

    var body: some View {
        Section("Ориентация изображения") {
            Button { orientation.rotate(1) } label: {
                Label("Повернуть вправо на 90°", systemImage: "rotate.right")
            }
            Button { orientation.rotate(-1) } label: {
                Label("Повернуть влево на 90°", systemImage: "rotate.left")
            }
            Toggle("Отразить по горизонтали", isOn: $orientation.mirroredHorizontally)
            Toggle("Отразить по вертикали", isOn: $orientation.mirroredVertically)
            Button { orientation = VideoOrientation() } label: {
                Label("Сбросить ориентацию", systemImage: "arrow.counterclockwise")
            }
        }
    }
}
