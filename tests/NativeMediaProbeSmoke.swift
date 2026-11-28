import Foundation

@main
struct NativeMediaProbeSmoke {
    static func main() async {
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let playable = await NativeMediaProbe.inspectLocal(root.appendingPathComponent("native.wav"))
        precondition(playable == .playable)
        let corrupt = await NativeMediaProbe.inspectLocal(root.appendingPathComponent("corrupt.mp4"))
        precondition(corrupt == .unsupported)
        let renamed = await NativeMediaProbe.inspectLocal(root.appendingPathComponent("misleading.mp4"))
        precondition(renamed == .unsupported)
        let remote = await NativeMediaProbe.inspectLocal(URL(string: "https://fixture.invalid/movie.mp4")!)
        precondition(remote == .unknown)
        print("AVFoundation native asset probe checks passed")
    }
}
