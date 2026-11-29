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
