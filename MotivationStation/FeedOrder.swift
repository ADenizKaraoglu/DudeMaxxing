import Foundation

enum FeedOrder {
    /// Random order that leans toward clips seen least often; unseen clips (new ones) come up most.
    static func shuffled(
        _ clips: [VideoClip],
        avoiding lastPlayedFile: String,
        views: [String: Int] = [:],
        round: Int = 0
    ) -> [VideoClip] {
        var order = clips
            .map { clip -> (VideoClip, Double) in
                let weight = 1 / Double(1 + 2 * views[clip.file, default: 0])
                return (clip, pow(Double.random(in: Double.ulpOfOne..<1), 1 / weight))
            }
            .sorted { $0.1 > $1.1 }
            .map { clip, _ in VideoClip(file: clip.file, modifiedAt: clip.modifiedAt, round: round) }
        if order.count > 1, order[0].file == lastPlayedFile {
            order.swapAt(0, Int.random(in: 1..<order.count))
        }
        return order
    }

    /// Next pass of the endless feed, appended when the viewer nears the end.
    static func extended(_ current: [VideoClip], views: [String: Int] = [:]) -> [VideoClip] {
        guard let last = current.last else { return current }
        var seen = Set<String>()
        let files = current.reversed().filter { seen.insert($0.file).inserted }
        let next = shuffled(files, avoiding: last.file, views: views, round: (current.map(\.round).max() ?? 0) + 1)
        return current + next
    }

    static func refreshed(_ current: [VideoClip], available: [VideoClip], views: [String: Int] = [:]) -> [VideoClip] {
        let byFile = Dictionary(uniqueKeysWithValues: available.map { ($0.file, $0) })
        let currentFiles = Set(current.map(\.file))
        let kept = current.compactMap { clip in
            byFile[clip.file].map { VideoClip(file: $0.file, modifiedAt: $0.modifiedAt, round: clip.round) }
        }
        let round = kept.last?.round ?? 0
        let added = shuffled(available.filter { !currentFiles.contains($0.file) }, avoiding: "", views: views, round: round)
        return kept + added
    }

    static func playbackWindow(in clips: [VideoClip], around id: String) -> [VideoClip] {
        guard let index = clips.firstIndex(where: { $0.id == id }) else { return [] }
        return [0, 1, -1, 2, 3].compactMap { offset in
            let neighbor = index + offset
            return clips.indices.contains(neighbor) ? clips[neighbor] : nil
        }
    }

    static func nextAvailable(
        in clips: [VideoClip], after id: String, skipping unavailable: Set<String>, backward: Bool = false
    ) -> VideoClip? {
        guard let index = clips.firstIndex(where: { $0.id == id }) else { return nil }
        let later = clips.dropFirst(index + 1).first { !unavailable.contains($0.id) }
        let earlier = clips.prefix(index).reversed().first { !unavailable.contains($0.id) }
        return backward ? earlier ?? later : later ?? earlier
    }
}

/// How many times each file has been watched, used to weight the shuffle.
enum ClipViews {
    static let mainKey = "clipViewCounts"

    static var all: [String: Int] { counts(key: mainKey) }

    static func counts(key: String) -> [String: Int] {
        UserDefaults.standard.dictionary(forKey: key) as? [String: Int] ?? [:]
    }

    static func record(_ file: String, key: String = mainKey) {
        var counts = counts(key: key)
        counts[file, default: 0] += 1
        UserDefaults.standard.set(counts, forKey: key)
    }
}
