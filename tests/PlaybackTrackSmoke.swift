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
        let japanese = PlaybackTrack(kind: .audio, backendID: "42", name: "Japanese", language: "ja-JP", codec: nil, selected: false)
        let english = PlaybackTrack(kind: .audio, backendID: "17", name: "English", language: "en", codec: nil, selected: false)
        precondition(PlaybackTrackMatcher.match(PlaybackTrackChoice(track: audio), kind: .audio, in: [english, japanese]) == japanese)
        let ambiguous = PlaybackTrack(kind: .audio, backendID: "43", name: "Commentary", language: "ja", codec: nil, selected: false)
        precondition(PlaybackTrackMatcher.match(PlaybackTrackChoice(track: audio), kind: .audio, in: [japanese, ambiguous]) == nil)
        precondition(PlaybackTrackMatcher.match(.metadata(name: "Japanese", language: "jpn"), kind: .audio, in: [japanese, ambiguous]) == japanese)
        precondition(PlaybackTrackMatcher.match(.off, kind: .subtitle, in: [subtitle]) == nil)
        precondition(PlaybackTrackMatcher.match(.metadata(name: nil, language: "und"), kind: .audio, in: [japanese]) == nil)
        print("Shared track identity, metadata, conservative handoff and ambiguity checks passed")
    }
}
