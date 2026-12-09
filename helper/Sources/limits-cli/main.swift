// limits-cli is the developer and QA command line for the helper. The collect
// and render commands come with the core-cli work, and devices and push with the
// BLE transport. Until then it knows only --version and --help.

import Foundation
import LimitsCore

let usage = """
    usage: limits-cli --version
           limits-cli --help
    (collect, render, devices and push are not implemented yet)
    """

switch CommandLine.arguments.dropFirst().first {
case "--version":
    print("limits-cli \(LimitsInfo.version)")
case "--help", "-h":
    print(usage)
default:
    FileHandle.standardError.write(Data((usage + "\n").utf8))
    exit(64)  // EX_USAGE
}
