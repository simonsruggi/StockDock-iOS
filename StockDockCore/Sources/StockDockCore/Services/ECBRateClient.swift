import Foundation

/// ECB reference rates via frankfurter.dev (free, no key). Used where Yahoo
/// answers 429: a whole home network gets rate limited, and a missing rate
/// would otherwise value foreign shares at 1:1.
public enum ECBRateClient {
    public static func url(from: String, to: String, day: String?) -> URL? {
        URL(string: "https://api.frankfurter.dev/v1/\(day ?? "latest")?base=\(from)&symbols=\(to)")
    }

    /// Rate and the business day it belongs to ("yyyy-MM-dd").
    public static func parse(_ data: Data, to: String) -> (rate: Double, day: String)? {
        struct Answer: Decodable { let date: String; let rates: [String: Double] }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data),
              let rate = answer.rates[to], rate > 0 else { return nil }
        return (rate, answer.date)
    }

    public static func rate(from: String, to: String, day: String? = nil, session: URLSession = .shared) async -> (rate: Double, day: String)? {
        guard from != to, let url = url(from: from, to: to, day: day),
              let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return parse(data, to: to)
    }
}
