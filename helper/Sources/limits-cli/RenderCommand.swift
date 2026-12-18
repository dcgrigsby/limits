import Foundation
import LimitsCore

/// `render --out FILE.png [--size WxH] [--rotation N] [--all-stale]`: draws
/// the stored snapshots of the enabled providers, writes the logical image as
/// a PNG and the packed MONO frame (native panel order) as FILE.bin.
/// `--all-stale` draws the screen Limits pushes before sleep and quit.
struct RenderCommand {
    var output: URL
    var size: (width: Int, height: Int)?
    var rotation: PanelRotation?
    var allStale = false

    /// The size and rotation used when neither the options nor a paired
    /// display give one: the 4.2" panel.
    static let defaultSize = (width: DashboardLayout.baseWidth, height: DashboardLayout.baseHeight)

    init(arguments: [String]) throws {
        let options = try ParsedOptions(arguments, valued: ["--out", "--size", "--rotation"], flags: ["--all-stale"])
        guard let out = options["--out"], !out.isEmpty else { throw UsageError("render needs --out FILE.png") }
        output = URL(fileURLWithPath: (out as NSString).expandingTildeInPath)
        size = try options["--size"].map(Self.parseSize)
        rotation = try options["--rotation"].map(Self.parseRotation)
        allStale = options.flags.contains("--all-stale")
    }

    static func parseSize(_ text: String) throws -> (width: Int, height: Int) {
        let parts = text.lowercased().split(separator: "x", omittingEmptySubsequences: false)
        guard parts.count == 2, let width = Int(parts[0]), let height = Int(parts[1]),
              (1...4096).contains(width), (1...4096).contains(height) else {
            throw UsageError("--size must be WxH with each side 1-4096, such as 400x300")
        }
        return (width, height)
    }

    /// 0-3 are quarter turns; any other multiple of 90 is degrees.
    static func parseRotation(_ text: String) throws -> PanelRotation {
        guard let value = Int(text) else { throw UsageError("--rotation must be 0, 90, 180 or 270") }
        if (0...3).contains(value) { return PanelRotation(quarterTurns: value) }
        guard let rotation = PanelRotation(degrees: value) else {
            throw UsageError("--rotation must be 0, 90, 180 or 270")
        }
        return rotation
    }

    /// FILE.png becomes FILE.bin; a name without .png gets .bin appended.
    var frameURL: URL {
        output.pathExtension.lowercased() == "png"
            ? output.deletingPathExtension().appendingPathExtension("bin")
            : output.appendingPathExtension("bin")
    }

    func run(files: ClaudeStatusLineFiles) throws {
        let settings = try LimitsSettings.loadForCLI(files: files)
        let store = SnapshotStore(root: files.directory)
        let snapshots: [String: ProviderSnapshot]
        do {
            snapshots = try store.load()
        } catch {
            throw CommandError("cannot read \(store.fileURL.path): \(error)")
        }

        let paired = settings.pairedDevice?.displayConfig
        let native = size ?? paired.map { ($0.pixelWidth, $0.pixelHeight) } ?? Self.defaultSize
        let rotation = self.rotation ?? paired.flatMap { PanelRotation(degrees: $0.rotation) } ?? .r0
        let logical = rotation.logicalSize(nativeWidth: native.width, nativeHeight: native.height)

        let state = DisplayState(
            providers: settings.enabledProviderIDs.map {
                DisplayState.Provider(id: $0, name: providerName($0), snapshot: snapshots[$0])
            },
            now: Date(),
            allStale: allStale
        )
        let rendered = DashboardRenderer.render(state, width: logical.width, height: logical.height)
        let frame = rendered.frame(rotation: rotation)
        let png: Data
        do {
            png = try rendered.bitmap.pngData()
        } catch {
            throw CommandError("cannot encode the PNG: \(error)")
        }

        let directory = output.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try png.write(to: output, options: .atomic)
            try frame.write(to: frameURL, options: .atomic)
        } catch {
            throw CommandError("cannot write \(output.path) or \(frameURL.path): \(error)")
        }

        print("Wrote \(output.path) (\(logical.width)x\(logical.height))")
        print("Wrote \(frameURL.path) (\(frame.count) bytes, \(native.width)x\(native.height) at \(rotation.degrees)°)")
        print("Content hash \(rendered.contentHash)")
    }
}
