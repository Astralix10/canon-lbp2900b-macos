import Foundation

// All weights and money are modelled values. Rates are per A4 with 5% coverage.
public struct Calibration: Codable, Equatable {
    // Optional for compatibility with the 1.0 journal and its historical refills.
    public static let cactus = "Cactus CS-Q2612X-MPSXL"
    public static let cactusYield = 8000.0
    public var cartridge: String?
    public var grams = 100.0
    public var yield = 2000.0
    public var refillPrice = 0.0
    public var packPrice = 0.0
    public var packCount = 500.0
    public var externalCoverage = 5.0
    public var economyDiscount = 0.0
    public var calibrated = false
    public init() {}
    public mutating func selectCartridge(_ name: String?) {
        cartridge = name
        if name == Self.cactus {
            yield = Self.cactusYield
            // Do not turn initial sample data into a manufacturer specification.
            if !calibrated { grams = 0 }
        }
    }
    public var hasMass: Bool { grams > 0 }
    public var valid: Bool {
        (grams == 0 || (0.1...5000).contains(grams)) && (1...1_000_000).contains(yield) &&
        (0...1_000_000).contains(refillPrice) && (0...1_000_000).contains(packPrice) &&
        (1...100_000).contains(packCount) && (0...100).contains(externalCoverage) &&
        (0...95).contains(economyDiscount)
    }
    public var priced: Bool { packPrice>0 || refillPrice>0 }
    public func calculate(pages: Int, coverage: Double? = nil, economy: Bool = false) -> Usage {
        let mean = coverage ?? externalCoverage
        let ratio = Double(pages) * mean / 5 * (economy ? 1 - economyDiscount/100 : 1)
        return Usage(pages: pages, units: ratio, weight: grams * ratio/yield,
                     toner: refillPrice * ratio/yield, paper: Double(pages)*packPrice/packCount)
    }
}
public struct Usage: Equatable {
    public var pages=0
    public var units=0.0
    public var sheets=0
    public var weight=0.0
    public var toner=0.0
    public var paper=0.0
    public var total: Double { toner+paper }
    public init(pages:Int=0,units:Double=0,weight:Double=0,toner:Double=0,paper:Double=0) {
        self.pages=pages; self.sheets=pages; self.units=units; self.weight=weight; self.toner=toner; self.paper=paper
    }
    public static func + (_ l: Usage,_ r: Usage) -> Usage {
        var result=Usage(pages:l.pages+r.pages,units:l.units+r.units,weight:l.weight+r.weight,toner:l.toner+r.toner,paper:l.paper+r.paper)
        result.sheets=l.sheets+r.sheets
        return result
    }
}
public struct Refill: Codable, Identifiable {
    public var id=UUID()
    public var date: Date
    public var percent: Double
    public var rate: Calibration
    public var correction: Bool
    public init(date: Date, percent: Double, rate: Calibration, correction: Bool) {
        self.date=date; self.percent=percent; self.rate=rate; self.correction=correction
    }
}
public struct Ticket: Identifiable, Codable, Equatable {
    public var meter: MeterReport?
    public var number: Int
    public var created: Date
    public var time: Date
    public var state: Int
    public var pages: Int
    public var eco: Bool
    public var id: String { "\(number)-\(Int(created.timeIntervalSince1970))" }
    public var completed: Bool { state == 9 }
    public var active: Bool { (3...6).contains(state) }
    public init(number:Int,created:Date,time:Date,state:Int,pages:Int,eco:Bool=false) {
        self.number=number; self.created=created; self.time=time; self.state=state; self.pages=pages; self.eco=eco
    }
}
public struct Receipt: Codable {
    public let number:Int
    public let sent:Date
    public let coverage:Double
    public let eco:Bool
    public var reversePass:Bool?
    public let expected:Int
    public let test:Bool
    public init(number:Int,sent:Date,coverage:Double,eco:Bool,expected:Int,test:Bool) {
        self.number=number; self.sent=sent; self.coverage=coverage; self.eco=eco; self.expected=expected; self.test=test
    }
}
public struct Entry: Identifiable, Codable {
    public var job:Ticket
    public var receipt:Receipt?
    public var manual:Double?
    public var id:String { job.id }
    public var coverage:Double? { manual ?? job.meter?.coverage ?? receipt?.coverage }
    public var eco:Bool { job.meter?.eco ?? receipt?.eco ?? job.eco }
    public var label:String {
        if let receipt { return receipt.test ? "Пробный лист" : "Canon Print Manager" }
        return job.meter == nil ? "Системная печать" : "Драйвер USB"
    }
}

public struct Ledger: Codable {
    public var rate=Calibration()
    public var paper: PaperStock?
    public var refills=[Refill]()
    public var entries=[Entry]()
    public var receipts=[Receipt]()
    public var profiles=Profile.presets
    public var selected:UUID?
    public init() {}
    public mutating func record(_ receipt:Receipt) { receipts.append(receipt) }
    @discardableResult public mutating func importJobs(_ tickets:[Ticket]) -> Bool {
        var changed=false
        var lookup=Dictionary(uniqueKeysWithValues:entries.enumerated().map {($0.element.id,$0.offset)})
        for var job in tickets where job.completed {
            let r=receipts.last { $0.number==job.number && abs($0.sent.timeIntervalSince(job.created))<180 }
            if let i=lookup[job.id] {
                // Keep imported measurements after a cache slot has been reused.
                if job.meter == nil, let saved=entries[i].job.meter,
                   job.pages==0 || job.pages==saved.pages {
                    job.meter=saved
                    if job.pages==0 { job.pages=saved.pages }
                }
                if entries[i].job != job { entries[i].job=job; changed=true }
                if entries[i].receipt==nil, let r { entries[i].receipt=r; changed=true }
            } else {
                lookup[job.id]=entries.count
                entries.append(Entry(job:job,receipt:r))
                changed=true
            }
        }
        if changed { entries.sort { $0.job.time > $1.job.time } }
        return changed
    }
    public func usage(_ e:Entry) -> Usage {
        var u = rate.calculate(pages:e.job.pages,coverage:e.coverage,economy:e.eco)
        if e.receipt?.reversePass == true { u.paper=0; u.sheets=0 }
        return u
    }
    public var all:Usage { entries.reduce(Usage()){ $0 + usage($1) } }
    public var current:Usage {
        guard let last=refills.last else { return all }
        return entries.filter { $0.job.time >= last.date }.reduce(Usage()){ $0 + usage($1) }
    }
    public var left:Double? {
        guard let last=refills.last else { return nil }
        return max(0, last.percent - current.units * 100 / rate.yield)
    }
    public var standardPagesLeft: Int? {
        left.map { Int(floor($0 * rate.yield / 100 + 1e-8)) }
    }
    public var pagesLeft:Int? {
        guard let left else { return nil }
        let u=current
        let intensity = u.pages>0 ? u.units/Double(u.pages) : rate.externalCoverage/5
        guard intensity>0 else { return nil }
        return Int(min(1e9, floor(left*rate.yield/100/intensity)))
    }
    public func predictedDate(now:Date) -> Date? {
        guard let start=refills.last?.date, let left=pagesLeft, current.pages>0 else { return nil }
        let seconds=now.timeIntervalSince(start)
        guard seconds>=86400 else { return nil }
        let wait=Double(left)*seconds/Double(current.pages)
        guard wait<86400*3650 else { return nil }
        return now.addingTimeInterval(wait)
    }
}
