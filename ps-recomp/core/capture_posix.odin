#+build !windows
package core

import "core:os"

// Only Windows hands a child every inheritable handle; a pipe end here is
// not inherited unless it is one of the child's three standard files.
@(private)
pipe_keep_private :: proc(f: ^os.File) {}
