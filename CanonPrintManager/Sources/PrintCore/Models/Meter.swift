import Foundation

/// A filter record is only evidence for a completed job owned by this CUPS user.
/// The slot alone never identifies a job. CUPS numbers can be reused.
public struct MeterReport: Codable, Equatable {
    public let pages: Int
    public let dots: UInt64
    public let area: UInt64
    public let eco: Bool
    public var coverage: Double { 100 * Double(dots) / Double(area) }

    public static var directory: URL {
        URL(fileURLWithPath: "/Library/Application Support/CanonPrintMeter/\(getuid())", isDirectory: true)
    }
    public static func parse(_ line: String, for job: Ticket) -> MeterReport? {
        let v = line.split(whereSeparator: \.isWhitespace)
        guard job.completed, job.number > 0, v.count == 8, v[0] == "CPM1", Int(v[1]) == job.number,
            let start = Int64(v[2]), let end = Int64(v[3]), end >= start,
            Double(start) >= job.created.timeIntervalSince1970 - 3,
            Double(end) <= job.time.timeIntervalSince1970 + 5,
            job.time.timeIntervalSince1970 - Double(end) < 180,
            let pages = Int(v[4]), (1...1_000_000).contains(pages),
            pages == job.pages || job.pages == 0,
            let dots = UInt64(v[5]), let area = UInt64(v[6]),
            area > 0, dots <= area, area <= UInt64(pages) * 5100 * 8400,
            v[7] == "1" || v[7] == "0"
        else { return nil }
        return MeterReport(pages: pages, dots: dots, area: area, eco: v[7] == "1")
    }
    static func read(for job: Ticket) -> MeterReport? {
        let path = directory.appendingPathComponent("\(job.number % 1024).cpm").path
        let fd = open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var st = stat()
        guard fstat(fd, &st) == 0, st.st_mode & S_IFMT == S_IFREG,
            st.st_size > 0, st.st_size < 256
        else { return nil }
        var data = [UInt8](repeating: 0, count: Int(st.st_size))
        guard Darwin.read(fd, &data, Int(st.st_size)) == Int(st.st_size),
            let line = String(bytes: data, encoding: .ascii)
        else { return nil }
        return parse(line, for: job)
    }
}

extension Spool {
    public var deviceMessages: [String] {
        let meanings = [
            (1, "Нет бумаги"), (2, "Замятие бумаги"), (4, "Открыта крышка"),
            (8, "Проверьте картридж"), (16, "Мало тонера"), (32, "Нет связи с принтером"),
            (64, "Ошибка службы печати"),
        ]
        return meanings.compactMap { faults & $0.0 != 0 ? $0.1 : nil }
    }
    public var stalled: Bool {
        guard let checked else { return false }
        return pending.contains {
            $0.state == 6 || ($0.state == 3 && checked.timeIntervalSince($0.created) > 300)
        }
    }
}

public struct PaperStock: Codable {
    public let start: Date
    public let sheets: Int
    public init(start: Date = Date(), sheets: Int) {
        self.start = start
        self.sheets = max(0, min(sheets, 1_000_000))
    }
}
public struct Cycle: Identifiable {
    public let refill: Refill
    public let end: Date?
    public let usage: Usage
    public var id: UUID { refill.id }
    public var candidate: Double? {
        guard !refill.correction, end != nil, usage.units >= 1 else { return nil }
        return min(1_000_000, usage.units.rounded())
    }
}
extension Ledger {
    public var paperLeft: Int? {
        guard let paper else { return nil }
        return max(
            0, paper.sheets - entries.filter { $0.job.time >= paper.start }.reduce(0) { $0 + usage($1).sheets })
    }
    public func used(in range: DateInterval) -> Usage {
        entries.filter { $0.job.time >= range.start && $0.job.time < range.end }.reduce(Usage()) {
            $0 + usage($1)
        }
    }
    public var cycles: [Cycle] {
        refills.indices.map { index in
            let refill = refills[index]
            let end = refills.indices.contains(index + 1) ? refills[index + 1].date : nil
            let period = DateInterval(start: refill.date, end: max(refill.date, end ?? .distantFuture))
            return Cycle(refill: refill, end: end, usage: used(in: period))
        }
    }

    /// Semicolon-delimited UTF-8 for Russian spreadsheet applications.
    public func csv(in range: DateInterval) -> Data {
        let formatter = ISO8601DateFormatter()
        func number(_ d: Double) -> String {
            String(format: "%.4f", d).replacingOccurrences(of: ".", with: ",")
        }
        var rows = [
            "\u{feff}Дата;Задание;Источник;Сторон;Листов;Заполнение (%);Страниц при 5%;Ресурс (%);Бумага (руб.);Тонер (руб.)"
        ]
        for e in entries.reversed() where e.job.time >= range.start && e.job.time < range.end {
            let u = usage(e)
            let fields = [
                formatter.string(from: e.job.time), String(e.job.number), e.method,
                String(u.pages), String(u.sheets), number(e.coverage ?? rate.externalCoverage),
                number(u.units), number(u.units * 100 / rate.yield),
                rate.packPrice > 0 ? number(u.paper) : "", rate.refillPrice > 0 ? number(u.toner) : "",
            ]
            rows.append(fields.joined(separator: ";"))
        }
        return Data((rows.joined(separator: "\r\n") + "\r\n").utf8)
    }
}
extension Entry {
    public var method: String {
        if manual != nil { return "Вручную" }
        if job.meter != nil { return "Растр USB" }
        if receipt != nil { return "Предпросмотр" }
        return "Среднее"
    }
}
