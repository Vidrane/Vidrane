import Foundation

@main
struct SeekPreviewSmoke {
    static func main() {
        precondition(SeekPreviewPolicy.key(position: 2.9, duration: 10) == 2)
        precondition(SeekPreviewPolicy.key(position: 10, duration: 10) == 9)
        precondition(SeekPreviewPolicy.key(position: 0, duration: 0.1) == 0)
        precondition(SeekPreviewPolicy.key(position: -1, duration: 10) == nil)
        precondition(SeekPreviewPolicy.key(position: 12, duration: 10) == nil)
        precondition(SeekPreviewPolicy.key(position: .nan, duration: 10) == nil)
        precondition(SeekPreviewPolicy.key(position: 1, duration: .infinity) == nil)
        precondition(SeekPreviewPolicy.cacheLimit == 24)
        print("Seek preview bucket, EOF and cache limits passed")
    }
}
