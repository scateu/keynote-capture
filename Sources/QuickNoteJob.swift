import Foundation

enum QuickNoteJob {
    static let workerArgument = "--quick-note-worker"

    struct Request: Codable {
        let text: String
        let selection: QuickNoteDestination?
        let menuBarPin: KeynoteCapture.Destination?
        let timestamp: Date?
    }

    enum Outcome: Codable {
        case saved(KeynoteCapture.Receipt, selection: QuickNoteDestination?)
        case failed(String)
    }

    static func submit(_ request: Request, completion: @escaping (Outcome) -> Void) {
        let executable = Bundle.main.executableURL
        DispatchQueue.global(qos: .userInitiated).async {
            let outcome: Outcome
            do {
                guard let executable else { throw CaptureFailure.automation("The Quick Note worker could not be started.") }
                outcome = try run(request, executable: executable)
            } catch {
                outcome = .failed(error.localizedDescription)
            }
            DispatchQueue.main.async { completion(outcome) }
        }
    }

    // NSAppleScript stays on the main thread of the same signed executable in
    // worker mode. The menu bar app doesn't wait on an Apple event on its UI thread.
    static func run(_ request: Request, executable: URL) throws -> Outcome {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("keynote-quick-note-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("request.json")
        try JSONEncoder().encode(request).write(to: file)
        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        // Pass the open file to the child as stdin; don't leave note text on disk or in arguments.
        try FileManager.default.removeItem(at: file)

        let reply = Pipe()
        let process = Process()
        process.executableURL = executable
        process.arguments = [workerArgument]
        process.standardInput = input
        process.standardOutput = reply
        try process.run()
        let data = reply.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0, let outcome = try? JSONDecoder().decode(Outcome.self, from: data) else {
            return .failed("Keynote didn’t confirm the capture. Check the last slide before retrying.")
        }
        return outcome
    }

    static func runWorker() throws {
        let data = FileHandle.standardInput.readDataToEndOfFile()
        let request = try JSONDecoder().decode(Request.self, from: data)
        let keynoter = KeynoteCapture()
        let outcome: Outcome
        do {
            let selected: KeynoteCapture.Destination?
            if let selection = request.selection {
                guard let deck = selection.resolve(in: try keynoter.destinations()) else {
                    throw CaptureFailure.pinnedPresentationUnavailable(selection.name)
                }
                selected = deck
            } else {
                selected = nil
            }
            let receipt = try keynoter.append(.text(request.text), timestamp: request.timestamp, destination: selected ?? request.menuBarPin)
            outcome = .saved(receipt, selection: selected.map(QuickNoteDestination.init))
        } catch {
            outcome = .failed(error.localizedDescription)
        }
        try FileHandle.standardOutput.write(contentsOf: JSONEncoder().encode(outcome))
    }
}
