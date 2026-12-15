import Foundation

/// 识别历史落盘：Documents/subtitle-history-YYYY-MM-DD.jsonl
///
/// 每识别出一句字幕写一行 JSON；按天切文件；异步串行写，不阻塞主线程。
/// 关闭方式：Settings 之外可直接改 UserDefaults 的 `history.enabled`（默认 true）。
final class HistoryLog {
    static let shared = HistoryLog()

    private let queue = DispatchQueue(label: "gtavi.history", qos: .utility)
    private var handle: FileHandle?
    private var currentDay = ""
    /// 去重键：pack|track|start(0.1s)，防止同一句被反复记
    private var seen = Set<String>()

    private static let dayFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        return f
    }()

    private static let isoFmt: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private var directory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    private var enabled: Bool {
        UserDefaults.standard.object(forKey: "history.enabled") as? Bool ?? true
    }

    /// 记录一条已显示的字幕
    func append(pack: String, track: Int, cue: Cue) {
        guard enabled else { return }
        let body = cue.zh.isEmpty ? cue.src : cue.zh
        guard !body.isEmpty else { return }

        let key = "\(pack)|\(track)|\(Int(cue.start * 10))"
        let now = Date()
        let day = Self.dayFmt.string(from: now)
        let line: [String: Any] = [
            "ts": Self.isoFmt.string(from: now),
            "pack": pack,
            "track": track,
            "start": cue.start,
            "end": cue.end,
            "speaker": cue.speaker,
            "zh": cue.zh,
            "src": cue.src,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: line, options: [.sortedKeys]) else { return }

        queue.async { [weak self] in
            guard let self else { return }
            if self.seen.contains(key) { return }
            self.seen.insert(key)
            if self.seen.count > 4000 { self.seen.removeAll(keepingCapacity: true) }
            self.write(data, day: day)
        }
    }

    private func write(_ json: Data, day: String) {
        if day != currentDay {
            handle?.closeFile()
            handle = nil
            currentDay = day
            let url = directory.appendingPathComponent("subtitle-history-\(day).jsonl")
            if !FileManager.default.fileExists(atPath: url.path) {
                FileManager.default.createFile(atPath: url.path, contents: nil)
            }
            handle = try? FileHandle(forWritingTo: url)
            try? handle?.seekToEnd()
        }
        guard let h = handle else { return }
        var data = json
        data.append(0x0A)
        try? h.write(contentsOf: data)
    }
}
