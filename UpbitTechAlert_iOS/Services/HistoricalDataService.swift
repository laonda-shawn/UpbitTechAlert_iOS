//
//  HistoricalDataService.swift
//  UpbitTechAlert
//
//  과거 데이터 조회 서비스 (페이지네이션 + 캐싱)
//

import Foundation

enum HistoricalDataError: LocalizedError {
    case insufficientData(required: Int, actual: Int)
    case apiError(Error)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .insufficientData(let required, let actual):
            return "데이터 부족: 최소 \(required)개 캔들 필요 (현재: \(actual)개)"
        case .apiError(let error):
            return "API 오류: \(error.localizedDescription)"
        case .cancelled:
            return "데이터 조회가 취소되었습니다"
        }
    }
}

class HistoricalDataService {
    static let shared = HistoricalDataService()
    private init() {}

    private let apiService = UpbitAPIService.shared
    private var cache: [String: CachedData] = [:]
    private let cacheExpiration: TimeInterval = 3600  // 1시간

    private struct CachedData {
        let candles: [Candle]
        let timestamp: Date
    }

    /// 기간별 캔들 데이터 조회 (CoreData 캐시 우선 + 자동 페이지네이션)
    /// - Parameters:
    ///   - market: 마켓 코드 (예: "KRW-BTC")
    ///   - timeframe: 시간대
    ///   - startDate: 시작 날짜
    ///   - endDate: 종료 날짜
    ///   - progressHandler: 진행률 콜백 (0.0 ~ 1.0)
    /// - Returns: 캔들 배열 (오래된 순)
    func fetchHistoricalCandles(
        market: String,
        timeframe: Timeframe,
        startDate: Date,
        endDate: Date,
        progressHandler: ((Double) -> Void)? = nil
    ) async throws -> [Candle] {
        // 메모리 캐시 키 생성
        let cacheKey = generateCacheKey(market: market, timeframe: timeframe, startDate: startDate, endDate: endDate)

        // 메모리 캐시 확인
        if let cached = cache[cacheKey],
           Date().timeIntervalSince(cached.timestamp) < cacheExpiration {
            progressHandler?(1.0)
            return cached.candles
        }

        // CoreData 캐시에서 조회
        let candleCache = CandleCacheService.shared
        let cachedCandles = await candleCache.getCachedCandles(
            market: market,
            timeframe: timeframe,
            startDate: startDate,
            endDate: endDate
        )

        // 빠진 구간 찾기
        let missingRanges = await candleCache.findMissingRanges(
            market: market,
            timeframe: timeframe,
            startDate: startDate,
            endDate: endDate
        )

        // 빠진 구간이 없으면 캐시 데이터 반환
        if missingRanges.isEmpty && !cachedCandles.isEmpty {
            print("캐시 히트: \(market) \(timeframe.rawValue) \(cachedCandles.count)개")
            // 메모리 캐시 저장
            cache[cacheKey] = CachedData(candles: cachedCandles, timestamp: Date())
            progressHandler?(1.0)
            return cachedCandles
        }

        // API에서 빠진 구간 조회
        var newCandles: [Candle] = []
        let totalRanges = max(1, missingRanges.count)
        var currentRange = 0

        for (rangeStart, rangeEnd) in missingRanges {
            // 취소 체크
            try Task.checkCancellation()

            let rangeCandles = try await fetchCandlesFromAPI(
                market: market,
                timeframe: timeframe,
                startDate: rangeStart,
                endDate: rangeEnd,
                progressHandler: { progress in
                    let overallProgress = (Double(currentRange) + progress) / Double(totalRanges)
                    progressHandler?(min(overallProgress, 0.95))
                }
            )

            newCandles.append(contentsOf: rangeCandles)

            // 새로 받은 캔들 CoreData에 저장 (완료 대기)
            if !rangeCandles.isEmpty {
                await candleCache.saveCandles(rangeCandles, market: market, timeframe: timeframe)
            }

            currentRange += 1
        }

        // 전체 데이터 병합 (캐시 + 새로 받은 것)
        var allCandles = cachedCandles + newCandles

        // 시간순 정렬
        allCandles.sort { $0.timestamp < $1.timestamp }

        // 중복 제거
        let uniqueCandles = removeDuplicates(from: allCandles)

        // 메모리 캐시 저장
        cache[cacheKey] = CachedData(candles: uniqueCandles, timestamp: Date())

        progressHandler?(1.0)

        print("캐시 미스: \(market) \(timeframe.rawValue) - 캐시 \(cachedCandles.count)개 + 신규 \(newCandles.count)개")

        return uniqueCandles
    }

    /// API에서 캔들 조회 (페이지네이션)
    private func fetchCandlesFromAPI(
        market: String,
        timeframe: Timeframe,
        startDate: Date,
        endDate: Date,
        progressHandler: ((Double) -> Void)? = nil
    ) async throws -> [Candle] {
        // 필요한 캔들 개수 계산
        let totalMinutes = endDate.timeIntervalSince(startDate) / 60
        let requiredCandles = Int(totalMinutes / Double(timeframe.minutes)) + 1

        var allCandles: [Candle] = []
        var currentEndDate = endDate
        let maxPerRequest = 200
        let totalRequests = max(1, (requiredCandles + maxPerRequest - 1) / maxPerRequest)
        var currentRequest = 0

        // 페이지네이션 루프
        while allCandles.count < requiredCandles {
            // 취소 체크
            try Task.checkCancellation()

            let count = min(maxPerRequest, requiredCandles - allCandles.count + 50)  // 여유분 추가

            do {
                let candles = try await apiService.fetchCandles(
                    market: market,
                    timeframe: timeframe,
                    count: count,
                    to: currentEndDate
                )

                if candles.isEmpty {
                    break
                }

                // 새로운 캔들을 앞에 추가 (오래된 순 정렬 유지)
                allCandles.insert(contentsOf: candles, at: 0)

                // 다음 페이지를 위한 날짜 계산
                if let firstCandle = candles.first,
                   let candleDate = parseDate(firstCandle.candleDateTimeUtc) {
                    currentEndDate = candleDate.addingTimeInterval(-1)
                } else {
                    break
                }

                // 시작 날짜 이전 데이터에 도달하면 중단
                if let firstDate = parseDate(candles.first?.candleDateTimeUtc ?? ""),
                   firstDate < startDate {
                    break
                }

            } catch {
                throw HistoricalDataError.apiError(error)
            }

            currentRequest += 1
            progressHandler?(min(Double(currentRequest) / Double(totalRequests), 0.95))

            // Rate limit 방지 (초당 10회 제한)
            try await Task.sleep(nanoseconds: 100_000_000)  // 0.1초
        }

        // startDate ~ endDate 범위로 필터링
        let filteredCandles = allCandles.filter { candle in
            guard let date = parseDate(candle.candleDateTimeUtc) else { return false }
            return date >= startDate && date <= endDate
        }

        return filteredCandles
    }

    /// 캐시 초기화
    func clearCache() {
        cache.removeAll()
    }

    /// 특정 캐시 항목 삭제
    func clearCache(for market: String, timeframe: Timeframe) {
        let keyPrefix = "\(market)_\(timeframe.rawValue)_"
        cache = cache.filter { !$0.key.hasPrefix(keyPrefix) }
    }

    // MARK: - Private Methods

    private func generateCacheKey(market: String, timeframe: Timeframe, startDate: Date, endDate: Date) -> String {
        let startTimestamp = Int(startDate.timeIntervalSince1970 / 60) * 60  // 분 단위 정규화
        let endTimestamp = Int(endDate.timeIntervalSince1970 / 60) * 60
        return "\(market)_\(timeframe.rawValue)_\(startTimestamp)_\(endTimestamp)"
    }

    private func parseDate(_ dateString: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate, .withTime, .withDashSeparatorInDate, .withColonSeparatorInTime]
        return formatter.date(from: dateString)
    }

    private func removeDuplicates(from candles: [Candle]) -> [Candle] {
        var seen = Set<Int64>()
        return candles.filter { candle in
            if seen.contains(candle.timestamp) {
                return false
            }
            seen.insert(candle.timestamp)
            return true
        }
    }
}
