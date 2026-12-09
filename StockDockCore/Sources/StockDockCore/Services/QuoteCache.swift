import Foundation

/// Le ultime quotazioni viste, su disco.
///
/// `StockService.quotes` viveva solo in RAM: a ogni avvio da zero l'app non
/// sapeva nulla, e il primo numero a comparire era quello della prima risposta
/// REST — il prezzo regolare, cioè la chiusura, anche quando il titolo aveva
/// scambiato per ore in after-hours. Il prezzo esteso "non si salvava" nel senso
/// letterale: non lo salvavamo.
///
/// Sta in `Caches/` di proposito. È un dato interamente rigenerabile da rete, e
/// Apple rifiuta le app che riempiono il backup iCloud di roba riscaricabile —
/// `Documents/` e `Application Support/` finiscono nel backup, `Caches/` no.
/// Se il sistema lo cancella sotto pressione di spazio non si perde niente: al
/// massimo si torna allo spinner di un tempo, per un secondo.
public enum QuoteCache {

    /// Quante quotazioni al massimo si conservano, per non far crescere il file
    /// oltre il ragionevole se la watchlist viene svuotata e ricostruita.
    static let limit = 500

    static var fileURL: URL? {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }
        return caches.appendingPathComponent("quotes.json")
    }

    public static func save(_ quotes: [String: StockQuote]) {
        guard let url = fileURL, !quotes.isEmpty else { return }
        // Le più recenti per prime, se mai si dovesse tagliare.
        let kept = quotes.values
            .sorted { $0.asOf > $1.asOf }
            .prefix(limit)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(Array(kept)) else { return }
        try? data.write(to: url, options: .atomic)
    }

    public static func load() -> [String: StockQuote] {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return [:] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let quotes = try? decoder.decode([StockQuote].self, from: data) else {
            // Formato vecchio o file troncato: non è un errore da mostrare, si
            // riparte da rete come si è sempre fatto.
            try? FileManager.default.removeItem(at: url)
            return [:]
        }
        return Dictionary(quotes.map { ($0.symbol, $0) }, uniquingKeysWith: { a, b in
            a.asOf >= b.asOf ? a : b
        })
    }

    public static func clear() {
        guard let url = fileURL else { return }
        try? FileManager.default.removeItem(at: url)
    }
}
