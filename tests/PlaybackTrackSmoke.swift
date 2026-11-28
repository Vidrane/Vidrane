import Foundation

@main
struct PlaybackTrackSmoke {
    static func main() {
        let audio = PlaybackTrack(kind: .audio, backendID: "1", name: " ", language: "jpn",
                                  codec: "aac", selected: true)
        let subtitle = PlaybackTrack(kind: .subtitle, backendID: "1", name: "English", language: "eng",
                                     codec: nil, selected: false)
        precondition(audio.id != subtitle.id)
        precondition(audio.title == "jpn · aac" && audio.selected)
        precondition(subtitle.title == "English" && !subtitle.selected)
        let empty = PlaybackTrack(kind: .video, backendID: "7", name: nil, language: nil,
                                  codec: nil, selected: false)
        precondition(empty.title == "Видео 7")
        print("Shared track identity, metadata and selection checks passed")
    }
}
