import Foundation

struct ProjectSnapshot: Codable, Equatable, Sendable {
    var tracks: [Track]
    var headSeconds: Int
    var tailSeconds: Int
    var smartBlend: Bool

    static let empty = ProjectSnapshot(tracks: [], headSeconds: 0, tailSeconds: 0, smartBlend: false)
}

final class ProjectStore: @unchecked Sendable {
    let projectDirectory: URL
    let audioDirectory: URL
    private let indexURL: URL

    init(baseDirectory: URL? = nil) {
        let root: URL
        if let baseDirectory {
            root = baseDirectory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            root = appSupport.appendingPathComponent("AudioWorkbench/project", isDirectory: true)
        }
        self.projectDirectory = root
        self.audioDirectory = root.appendingPathComponent("audio", isDirectory: true)
        self.indexURL = root.appendingPathComponent("tracks.json")
    }

    func ensureDirectories() throws {
        try FileManager.default.createDirectory(at: audioDirectory, withIntermediateDirectories: true)
    }

    func audioFileURL(for id: UUID) -> URL {
        audioDirectory.appendingPathComponent("\(id.uuidString).pcm")
    }

    func load() throws -> ProjectSnapshot {
        guard FileManager.default.fileExists(atPath: indexURL.path) else {
            return .empty
        }
        let data = try Data(contentsOf: indexURL)
        let decoded = try JSONDecoder().decode(ProjectSnapshot.self, from: data)
        let validTracks = decoded.tracks.filter { track in
            let url = audioFileURL(for: track.id)
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
                  let size = (attrs[.size] as? NSNumber)?.int64Value else {
                return false
            }
            return track.sourceFrames > 0 && size == track.sourceFrames * Int64(Track.frameBytes)
        }
        let hasTracks = !validTracks.isEmpty
        return ProjectSnapshot(
            tracks: validTracks,
            headSeconds: hasTracks ? max(0, decoded.headSeconds) : 0,
            tailSeconds: hasTracks ? max(0, decoded.tailSeconds) : 0,
            smartBlend: hasTracks && decoded.smartBlend
        )
    }

    func save(_ snapshot: ProjectSnapshot) throws {
        try ensureDirectories()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(snapshot)
        try data.write(to: indexURL, options: [.atomic])
    }

    func removeAudioFile(for id: UUID) {
        try? FileManager.default.removeItem(at: audioFileURL(for: id))
    }

    func pruneOrphanAudioFiles(keeping validIDs: Set<UUID>) {
        guard let files = try? FileManager.default.contentsOfDirectory(at: audioDirectory, includingPropertiesForKeys: nil) else {
            return
        }
        for url in files {
            let ext = url.pathExtension.lowercased()
            guard ext == "pcm" || ext == "part" else { continue }
            let stem = url.deletingPathExtension().lastPathComponent
            if let uuid = UUID(uuidString: stem), validIDs.contains(uuid), ext == "pcm" {
                continue
            }
            try? FileManager.default.removeItem(at: url)
        }
    }
}
