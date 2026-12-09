import Foundation

/// In quale sessione di contrattazione si trova un titolo *adesso*.
///
/// Fino alla 1.x lo stato di mercato era solo il campo `marketState` dell'ultima
/// risposta di Yahoo. Ma `StockService.quotes` vive in RAM e sopravvive al
/// background: riaprendo l'app in after-hours si ridisegnava la quote della
/// sessione regolare — prezzo di chiusura, nessun badge "Post" — finché non
/// atterrava il refresh REST. Il mercato però ha un orario: la sessione la
/// decide l'orologio della borsa, il server serve solo a sapere ciò che
/// l'orologio non può sapere (festività e chiusure straordinarie).
public enum MarketSession: String, Codable, Sendable {
    case pre
    case regular
    case post
    case closed

    /// Il valore usato sul filo da Yahoo e da `StockQuote.marketState`.
    public var stateCode: String {
        switch self {
        case .pre: return "PRE"
        case .regular: return "REGULAR"
        case .post: return "POST"
        case .closed: return "CLOSED"
        }
    }

    public init(stateCode: String) {
        switch stateCode {
        case "PRE": self = .pre
        case "REGULAR": self = .regular
        case "POST": self = .post
        default: self = .closed   // PREPRE, POSTPOST, CLOSED, sconosciuti
        }
    }

    /// La sessione in cui cade `date` secondo l'orario della borsa.
    public static func at(_ date: Date, schedule: TradingSchedule) -> MarketSession {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = schedule.timeZone
        let parts = calendar.dateComponents([.weekday, .hour, .minute], from: date)
        guard let weekday = parts.weekday, let hour = parts.hour, let minute = parts.minute else {
            return .closed
        }
        guard weekday != 1, weekday != 7 else { return .closed }   // domenica, sabato

        let minutes = hour * 60 + minute
        if minutes >= schedule.regularStart && minutes < schedule.regularEnd { return .regular }
        if minutes >= schedule.preStart && minutes < schedule.regularStart { return .pre }
        if minutes >= schedule.regularEnd && minutes < schedule.postEnd { return .post }
        return .closed
    }
}

/// L'orario di una borsa, in minuti dalla mezzanotte locale.
///
/// Le sessioni estese esistono solo dove esistono davvero: per le borse europee
/// `preStart == regularStart` e `postEnd == regularEnd`, quindi le due finestre
/// sono vuote e si passa da `regular` a `closed`. Yahoo del resto non pubblica
/// pre/post per quei mercati.
public struct TradingSchedule: Sendable, Equatable {
    public let timeZone: TimeZone
    public let preStart: Int
    public let regularStart: Int
    public let regularEnd: Int
    public let postEnd: Int

    public init(timeZone: TimeZone, preStart: Int, regularStart: Int, regularEnd: Int, postEnd: Int) {
        self.timeZone = timeZone
        self.preStart = preStart
        self.regularStart = regularStart
        self.regularEnd = regularEnd
        self.postEnd = postEnd
    }

    /// L'orario della borsa il cui fuso è `timeZoneID` (`exchangeTimezoneName` di
    /// Yahoo), o `nil` se non lo conosciamo.
    ///
    /// `nil` non è un fallimento: è la risposta onesta per cripto (24/7, fuso
    /// "UTC"), indici e listini non mappati. In quel caso resta buono lo stato
    /// dichiarato dal server — indovinare un orario sbagliato sarebbe peggio.
    public static func known(timeZoneID: String?) -> TradingSchedule? {
        guard let id = timeZoneID, let tz = TimeZone(identifier: id) else { return nil }
        switch id {
        case "America/New_York":
            // 04:00 pre · 09:30–16:00 continuo · post fino alle 20:00
            return TradingSchedule(timeZone: tz, preStart: 4 * 60, regularStart: 9 * 60 + 30,
                                   regularEnd: 16 * 60, postEnd: 20 * 60)
        case "Europe/London":
            return TradingSchedule(timeZone: tz, preStart: 8 * 60, regularStart: 8 * 60,
                                   regularEnd: 16 * 60 + 30, postEnd: 16 * 60 + 30)
        case "Europe/Rome", "Europe/Paris", "Europe/Berlin", "Europe/Madrid",
             "Europe/Amsterdam", "Europe/Brussels", "Europe/Zurich", "Europe/Vienna":
            return TradingSchedule(timeZone: tz, preStart: 9 * 60, regularStart: 9 * 60,
                                   regularEnd: 17 * 60 + 30, postEnd: 17 * 60 + 30)
        default:
            return nil
        }
    }

    /// True se le due date cadono nello stesso giorno di calendario della borsa.
    public func sameDay(_ a: Date, _ b: Date) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.isDate(a, inSameDayAs: b)
    }
}
