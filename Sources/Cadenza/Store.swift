import CadenzaCore
import Foundation

/// The one file Cadenza keeps, readable only by you.
enum Store {
    static let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Cadenza/record.json")

    static func load() -> Record {
        guard let data = try? Data(contentsOf: file) else { return Record() }
        if let record = try? JSONDecoder().decode(Record.self, from: data) { return record }
        // Never overwrite a history that can't be read: set it aside.
        let aside = file.deletingLastPathComponent()
            .appendingPathComponent("record-unreadable-\(Int(Date().timeIntervalSince1970)).json")
        try? FileManager.default.moveItem(at: file, to: aside)
        return Record()
    }

    static func save(_ record: Record) {
        do {
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
            try JSONEncoder().encode(record).write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        } catch {
            NSLog("Cadenza could not save: \(error.localizedDescription)")
        }
    }
}
