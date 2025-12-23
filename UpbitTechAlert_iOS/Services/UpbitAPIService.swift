//
//  UpbitAPIService.swift
//  UpbitTechAlert
//
//  업비트 API 통신 서비스
//

import Foundation

enum APIError: Error {
    case invalidURL
    case networkError(Error)
    case decodingError(Error)
    case invalidResponse
    case rateLimitExceeded
}

extension APIError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "잘못된 URL입니다."
        case .networkError(let error):
            return "네트워크 오류: \(error.localizedDescription)"
        case .decodingError(let error):
            return "데이터 파싱 오류: \(error.localizedDescription)"
        case .invalidResponse:
            return "서버 응답이 올바르지 않습니다."
        case .rateLimitExceeded:
            return "API 호출 제한을 초과했습니다. 잠시 후 다시 시도해주세요."
        }
    }
}

class UpbitAPIService {
    static let shared = UpbitAPIService()
    private init() {}

    private let baseURL = "https://api.upbit.com/v1"
    private let session = URLSession.shared

    /// 캔들 데이터 조회 (Rate Limit 시 자동 재시도)
    /// - Parameters:
    ///   - market: 마켓 코드 (예: "KRW-BTC")
    ///   - timeframe: 시간대
    ///   - count: 조회할 캔들 개수 (최대 200)
    ///   - to: 마지막 캔들 시각 (이 시각 이전 캔들 조회, 백테스트용)
    /// - Returns: 캔들 배열 (오래된 순)
    func fetchCandles(market: String, timeframe: Timeframe, count: Int = 30, to: Date? = nil) async throws -> [Candle] {
        let maxRetries = 3
        var lastError: Error = APIError.rateLimitExceeded

        for attempt in 1...maxRetries {
            do {
                return try await fetchCandlesInternal(market: market, timeframe: timeframe, count: count, to: to)
            } catch APIError.rateLimitExceeded {
                lastError = APIError.rateLimitExceeded
                if attempt < maxRetries {
                    // 지수 백오프: 1초, 2초, 4초
                    let delay = UInt64(pow(2.0, Double(attempt - 1))) * 1_000_000_000
                    try await Task.sleep(nanoseconds: delay)
                }
            } catch {
                throw error
            }
        }

        throw lastError
    }

    /// 캔들 데이터 조회 (내부 구현)
    private func fetchCandlesInternal(market: String, timeframe: Timeframe, count: Int, to: Date?) async throws -> [Candle] {
        // 일봉은 별도 API 엔드포인트 사용
        let endpoint = timeframe.isDaily
            ? "/candles/days"
            : "/candles/minutes/\(timeframe.apiParameter)"
        var components = URLComponents(string: baseURL + endpoint)
        var queryItems = [
            URLQueryItem(name: "market", value: market),
            URLQueryItem(name: "count", value: "\(min(count, 200))")
        ]

        // to 파라미터 추가 (ISO8601 형식)
        if let toDate = to {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withFullDate, .withTime, .withDashSeparatorInDate, .withColonSeparatorInTime]
            formatter.timeZone = TimeZone(identifier: "UTC")
            let dateString = formatter.string(from: toDate)
            queryItems.append(URLQueryItem(name: "to", value: dateString))
        }

        components?.queryItems = queryItems

        guard let url = components?.url else {
            throw APIError.invalidURL
        }

        do {
            let (data, response) = try await session.data(from: url)

            guard let httpResponse = response as? HTTPURLResponse else {
                throw APIError.invalidResponse
            }

            // Rate limit 체크
            if httpResponse.statusCode == 429 {
                throw APIError.rateLimitExceeded
            }

            guard httpResponse.statusCode == 200 else {
                throw APIError.invalidResponse
            }

            let decoder = JSONDecoder()
            let candles = try decoder.decode([Candle].self, from: data)

            // 업비트 API는 최신순으로 반환하므로 역순으로 변환 (오래된 것부터)
            return candles.reversed()

        } catch let error as DecodingError {
            throw APIError.decodingError(error)
        } catch let error as APIError {
            throw error
        } catch {
            throw APIError.networkError(error)
        }
    }

    /// 마켓 목록 조회
    func fetchMarkets() async throws -> [Market] {
        let endpoint = "/market/all"
        guard let url = URL(string: baseURL + endpoint) else {
            throw APIError.invalidURL
        }

        do {
            let (data, response) = try await session.data(from: url)

            guard let httpResponse = response as? HTTPURLResponse,
                  httpResponse.statusCode == 200 else {
                throw APIError.invalidResponse
            }

            let decoder = JSONDecoder()
            let markets = try decoder.decode([Market].self, from: data)

            // KRW 마켓만 필터링하고 티커 알파벳 순으로 정렬
            return markets
                .filter { $0.market.hasPrefix("KRW-") }
                .sorted { $0.market < $1.market }

        } catch let error as DecodingError {
            throw APIError.decodingError(error)
        } catch let error as APIError {
            throw error
        } catch {
            throw APIError.networkError(error)
        }
    }
}

// MARK: - Market Model
struct Market: Codable, Hashable {
    let market: String
    let koreanName: String
    let englishName: String

    enum CodingKeys: String, CodingKey {
        case market
        case koreanName = "korean_name"
        case englishName = "english_name"
    }

    var displayName: String {
        return "\(koreanName) (\(market))"
    }
}
