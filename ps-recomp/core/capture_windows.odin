package core

import "core:os"
import win "core:sys/windows"

// Windows hands every inheritable handle to a new process, and both ends of
// a pipe are inheritable. The ffmpeg of a capture would get the write end of
// its own stdin: with that copy open inside it, closing ours never ends its
// read, so it waits forever, the video is never finished and the port hangs
// waiting for it. Keeping our end private before starting ffmpeg is what
// makes the close at the end of the run reach it.
@(private)
pipe_keep_private :: proc(f: ^os.File) {
	win.SetHandleInformation(win.HANDLE(os.fd(f)), win.HANDLE_FLAG_INHERIT, 0)
}
