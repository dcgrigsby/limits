// limits-statusline is the Claude Code statusLine tee. It will read Claude
// Code's JSON on stdin, cache rate_limits for the helper, and pass the input on
// to the user's original status line command. Until then it prints a line.

import LimitsCore

print("Limits \(LimitsInfo.version)")
