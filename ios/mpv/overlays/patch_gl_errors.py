"""Apply a narrowly scoped, idempotent overlay to the pinned MPVGLView."""
import pathlib
import sys

path = pathlib.Path(sys.argv[1])
source = path.read_text()
if "onVidraneRenderError" not in source:
    anchor = "    public var onPictureInPictureFrame: ((CMSampleBuffer) -> Void)?"
    replacement = anchor + """
    // Vidrane: only report the first terminal rendering error per context.
    public var onVidraneRenderError: ((Int32) -> Void)?
    private var vidraneRenderErrorReported = false
"""
    failure = """        if result < 0 {
            return
        }

        glBindRenderbuffer"""
    updated = """        if result < 0 {
            if !vidraneRenderErrorReported {
                vidraneRenderErrorReported = true
                DispatchQueue.main.async { [weak self] in
                    self?.onVidraneRenderError?(result)
                }
            }
            return
        }

        glBindRenderbuffer"""
    if source.count(anchor) != 1 or source.count(failure) != 1:
        raise SystemExit("Pinned MPVGLView error overlay anchors changed")
    path.write_text(source.replace(anchor, replacement).replace(failure, updated))

# Independent patch marker allows upgrades of previously prepared worktrees.
source = path.read_text()
if "vidraneMetrics = MPVRenderMetrics()" not in source:
    pairs = [
        ("    public var onVidraneRenderError: ((Int32) -> Void)?",
         "    public let vidraneMetrics = MPVRenderMetrics()\n    public var onVidraneRenderError: ((Int32) -> Void)?"),
        ("        let result = withUnsafeMutablePointer(to: &fbo)",
         "        let began = ProcessInfo.processInfo.systemUptime\n        let result = withUnsafeMutablePointer(to: &fbo)"),
        ("        if result < 0 {\n            if !vidraneRenderErrorReported",
         "        if result < 0 {\n            vidraneMetrics.record(.failed)\n            if !vidraneRenderErrorReported"),
        ("        glBindRenderbuffer(GLenum(GL_RENDERBUFFER), colorRenderbuffer)\n        eaglContext.presentRenderbuffer(Int(GL_RENDERBUFFER))",
         """        let preparedAt = ProcessInfo.processInfo.systemUptime
        vidraneMetrics.recordPreparation(seconds: preparedAt - began)
        glBindRenderbuffer(GLenum(GL_RENDERBUFFER), colorRenderbuffer)
        let presented = eaglContext.presentRenderbuffer(Int(GL_RENDERBUFFER))
        vidraneMetrics.record(presented ? .submitted : .failed,
            deliverySeconds: ProcessInfo.processInfo.systemUptime - preparedAt)"""),
    ]
    for before, after in pairs:
        if source.count(before) != 1:
            raise SystemExit("Pinned MPVGLView metrics overlay anchor changed")
        source = source.replace(before, after)
    path.write_text(source)
