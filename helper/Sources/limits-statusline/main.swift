// limits-statusline is the Claude Code statusLine tee. Claude Code runs it to
// draw its status line: it caches rate_limits for the Limits helper, then runs
// the user's original status line command with the same stdin and passes its
// output on, or prints a short usage line. See StatusLineTee in LimitsCore.

import Darwin
import Foundation
import LimitsCore

// Claude Code may close the pipe early; that must not kill the tee mid-write.
signal(SIGPIPE, SIG_IGN)

let input = FileHandle.standardInput.readDataToEndOfFile()
let result = StatusLineTee.run(input: input)
try? FileHandle.standardOutput.write(contentsOf: result.stdout)
exit(result.exitCode)
