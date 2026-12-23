import Foundation

/// An explicit Quick Note selection. Nil means follow the menu bar destination.
struct QuickNoteDestination: Codable {
    let applicationID: String
    let name: String
    let path: String?
    private let documentID: String?

    init(_ destination: KeynoteCapture.Destination) {
        applicationID = destination.applicationID
        name = destination.name
        path = destination.path
        documentID = destination.documentID
    }

    private init(applicationID: String, name: String, path: String) {
        self.applicationID = applicationID
        self.name = name
        self.path = path
        documentID = nil
    }

    var savedReference: Self? {
        guard let path else { return nil }
        return Self(applicationID: applicationID, name: name, path: path)
    }

    func resolve(in open: [KeynoteCapture.Destination]) -> KeynoteCapture.Destination? {
        let candidates = open.filter { $0.applicationID == applicationID }
        if let documentID, let live = candidates.first(where: { $0.documentID == documentID }) { return live }
        guard let path else { return nil }
        // A saved presentation can get a new ID when reopened. Never match by title.
        let matches = candidates.filter { $0.path == path }
        return matches.count == 1 ? matches.first : nil
    }
}

struct QuickNoteDestinationPreference {
    private static let key = "quickNoteDestination"
    private let defaults: UserDefaults
    private(set) var remembered: QuickNoteDestination?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        remembered = defaults.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode(QuickNoteDestination.self, from: $0) }?.savedReference
    }

    mutating func remember(_ destination: QuickNoteDestination?) {
        remembered = destination
        if let saved = destination?.savedReference, let data = try? JSONEncoder().encode(saved) {
            defaults.set(data, forKey: Self.key)
        } else {
            defaults.removeObject(forKey: Self.key)
        }
    }
}
