import Foundation
import LimitsBLE
import LimitsCore

/// `push [--device ID] (--image FILE.png | --render) [--no-compress]`: one
/// full-refresh upload to an OpenDisplay, through the same `ODUploader` the
/// app uses. Without `--device` it pushes to the paired display.
struct PushCommand {
    enum Source {
        /// A PNG at the display's logical size (as `render --out` writes it).
        case image(URL)
        /// The stored snapshots, rendered at the display's size and rotation.
        case render
    }

    var device: String?
    var source: Source
    var allowCompression: Bool

    init(arguments: [String]) throws {
        let options = try ParsedOptions(arguments, valued: ["--device", "--image"], flags: ["--render", "--no-compress"])
        device = options["--device"]
        if device?.isEmpty == true { throw UsageError("--device needs an identifier") }
        switch (options["--image"], options.flags.contains("--render")) {
        case (let path?, false):
            guard !path.isEmpty else { throw UsageError("--image needs a file") }
            source = .image(URL(fileURLWithPath: (path as NSString).expandingTildeInPath))
        case (nil, true):
            source = .render
        case (_?, true):
            throw UsageError("push takes --image or --render, not both")
        case (nil, false):
            throw UsageError("push needs --image FILE.png or --render")
        }
        allowCompression = !options.flags.contains("--no-compress")
    }

    func run(files: ClaudeStatusLineFiles) async throws {
        let settings = try LimitsSettings.loadForCLI(files: files)
        let makeBitmap = try bitmapSource(settings: settings, files: files)
        let central = ODBLECentral()
        do {
            try await central.waitUntilPoweredOn()
        } catch let error as ODBLEError {
            throw CommandError(error.description)
        }
        let (identifier, name) = try await resolveDevice(settings: settings, central: central)

        // The uploader retries a failed connection; a display that is not
        // advertising at all is reported once, after one search.
        do {
            try await central.locate(identifier)
        } catch let error as ODBLEError {
            throw CommandError("Display not in range: " + error.description)
        }
        print("Pushing to \(name) (\(identifier.uuidString))...")
        let uploader = ODUploader(transport: central.transport(for: identifier), deviceID: identifier.uuidString)
        let allowCompression = self.allowCompression
        let started = ContinuousClock.now
        let result: ODUploadResult
        do {
            result = try await uploader.send { config, chunkSize in
                try ODFrameEncoder.upload(
                    for: try makeBitmap(config.display), display: config.display,
                    allowCompression: allowCompression, chunkSize: chunkSize, refresh: .full)
            }
        } catch {
            throw CommandError(Self.explain(error))
        }
        let elapsed = ContinuousClock.now - started
        let display = result.config.display
        let upload = result.upload
        let sent = upload.chunks.reduce(0) { total, chunk in
            if case .directWriteData(let data) = chunk { return total + data.count }
            return total
        }
        print("Display \(display.pixelWidth)x\(display.pixelHeight) at \(display.rotation.degrees)°.")
        print(
            "Sent a \(upload.frameByteCount)-byte frame"
                + (upload.isCompressed ? " as zlib" : "")
                + " in \(upload.chunks.count) DATA chunks (\(sent) bytes after START)"
                + (result.busyRetries > 0 ? " after one panel-busy retry" : "")
                + (result.autoEnded ? "; the display ended the upload itself" : "") + ".")
        print("Refresh finished in \(elapsed.formatted(.units(allowed: [.seconds], fractionalPart: .show(length: 1)))).")
    }

    // MARK: Steps

    typealias BitmapSource = @Sendable (ODDisplayConfig) throws -> MonoBitmap

    /// Reads the image (or the snapshots) now, so a bad file fails before
    /// Bluetooth starts, and returns how to draw for a given display.
    private func bitmapSource(settings: LimitsSettings, files: ClaudeStatusLineFiles) throws -> BitmapSource {
        switch source {
        case .image(let url):
            let bitmap: MonoBitmap
            do {
                bitmap = try MonoBitmap(png: Data(contentsOf: url))
            } catch {
                throw CommandError("cannot read \(url.path) as an image: \(error.localizedDescription)")
            }
            return { _ in bitmap }
        case .render:
            let store = SnapshotStore(root: files.directory)
            let snapshots: [String: ProviderSnapshot]
            do {
                snapshots = try store.load()
            } catch {
                throw CommandError("cannot read \(store.fileURL.path): \(error)")
            }
            let state = DisplayState(
                providers: settings.enabledProviderIDs.map {
                    DisplayState.Provider(id: $0, name: providerName($0), snapshot: snapshots[$0])
                },
                now: Date())
            return { display in
                let size = display.logicalSize
                return DashboardRenderer.render(state, width: size.width, height: size.height).bitmap
            }
        }
    }

    /// The device to push to: `--device` as an identifier, or as a name or
    /// identifier prefix from a short scan; else the paired display.
    private func resolveDevice(settings: LimitsSettings, central: ODBLECentral) async throws -> (UUID, String) {
        guard let device else {
            guard let paired = settings.pairedDevice else {
                throw UsageError("no display is paired: pass --device ID (see limits-cli devices)")
            }
            return (paired.identifier, paired.name)
        }
        if let uuid = UUID(uuidString: device) {
            let name = settings.pairedDevice?.identifier == uuid ? settings.pairedDevice?.name : nil
            return (uuid, name ?? "OpenDisplay")
        }
        do {
            _ = try await central.scan(for: .seconds(5))
            let found = try central.resolve(device)
            return (found.identifier, found.displayName)
        } catch let error as ODBLEError {
            throw CommandError(error.description)
        } catch ODDeviceRegistry.ResolveError.notFound {
            throw CommandError("no OpenDisplay named or starting with \"\(device)\" was found (see limits-cli devices)")
        } catch ODDeviceRegistry.ResolveError.ambiguous(_, let matches) {
            throw CommandError(
                "\"\(device)\" matches several displays: "
                    + matches.map(\.uuidString).joined(separator: ", ") + ". Pass the full identifier.")
        }
    }

    /// A sentence for a failed upload, with a hint where the CLI can give one.
    static func explain(_ error: any Error) -> String {
        guard let error = error as? ODUploadError else { return String(describing: error) }
        if case .encode(.sizeMismatch(let expected, let got)) = error, expected.count == 2, got.count == 2 {
            return "the image is \(got[0])x\(got[1]) but this display takes \(expected[0])x\(expected[1]) "
                + "(make one with limits-cli render --size and --rotation, or use --render)"
        }
        return error.message
    }
}
