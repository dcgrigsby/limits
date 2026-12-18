// limits-cli is the developer and QA command line for the helper:
//
//   collect --once   run the enabled providers once, merge the results into
//                    snapshots.json and print a summary line per provider;
//   render           draw the stored snapshots to a PNG and write the packed
//                    1-bit frame next to it;
//   devices          scan for OpenDisplay devices over Bluetooth and list them;
//   push             upload an image, or a fresh render, to one display.
//
// Every file lives in ~/Library/Application Support/Limits/, or in
// LIMITS_SUPPORT_DIR when that is set, so QA runs can use a scratch folder.

import Foundation
import LimitsCore

let usage = """
    usage: limits-cli collect --once [--codex PATH]
           limits-cli render --out FILE.png [--size WxH] [--rotation N] [--all-stale]
           limits-cli devices [--scan SECONDS]
           limits-cli push [--device ID] (--image FILE.png | --render) [--no-compress]
           limits-cli --version
           limits-cli --help

    collect --once   Run the enabled providers once, merge the results into
                     snapshots.json and print one summary line per provider.
                     --codex PATH runs that codex instead of searching for one.

    render           Render the stored snapshots to FILE.png and write the
                     packed 1-bit frame to FILE.bin next to it.
                     --size WxH is the panel's native size (default: the paired
                     display's, else 400x300). --rotation N is 0, 90, 180 or 270
                     degrees, or 0-3 quarter turns (default: the paired
                     display's, else 0). For 90 and 270 the PNG is drawn
                     transposed, as the panel shows it; the frame is always in
                     native order. --all-stale draws every dial stale, the
                     screen Limits pushes before sleep and quit.

    devices          Scan for OpenDisplay devices (default 5 s) and list each
                     one's identifier, name, signal, battery and flags.

    push             Send one full-refresh image to a display: --image FILE.png
                     at the display's logical size (as render writes it), or
                     --render to draw the stored snapshots at the size and
                     rotation the display reports. --device takes an identifier
                     from devices, or a name or identifier prefix seen in a 5 s
                     scan; without it, the paired display is used.
                     --no-compress sends the frame without zlib.

    Files are read from and written to LIMITS_SUPPORT_DIR when it is set, else
    ~/Library/Application Support/Limits/. devices and push need Bluetooth
    access for the app running limits-cli (System Settings > Privacy &
    Security > Bluetooth).
    """

/// A usage mistake: the message goes to stderr with the usage, exit 64.
struct UsageError: Error {
    var message: String
    init(_ message: String) { self.message = message }
}

/// A failure after the arguments were accepted: the message goes to stderr, exit 1.
struct CommandError: Error {
    var message: String
    init(_ message: String) { self.message = message }
}

func printError(_ message: String) {
    FileHandle.standardError.write(Data((message + "\n").utf8))
}

/// The folder holding settings.json, snapshots.json and the status-line cache.
let supportFiles = ClaudeStatusLineFiles.standard()

var arguments = Array(CommandLine.arguments.dropFirst())
let command = arguments.isEmpty ? nil : arguments.removeFirst()

do {
    switch command {
    case "--version":
        print("limits-cli \(LimitsInfo.version)")
    case "--help", "-h", "help":
        print(usage)
    case "collect":
        try await CollectCommand(arguments: arguments).run(files: supportFiles)
    case "render":
        try RenderCommand(arguments: arguments).run(files: supportFiles)
    case "devices":
        try await DevicesCommand(arguments: arguments).run(files: supportFiles)
    case "push":
        try await PushCommand(arguments: arguments).run(files: supportFiles)
    default:
        throw UsageError(command.map { "unknown command: \($0)" } ?? "missing command")
    }
} catch let error as UsageError {
    printError("limits-cli: \(error.message)")
    printError(usage)
    exit(64)  // EX_USAGE
} catch let error as CommandError {
    printError("limits-cli: \(error.message)")
    exit(1)
} catch {
    printError("limits-cli: \(error)")
    exit(1)
}
