//
//  CandleCacheService.swift
//  UpbitTechAlert
//
//  캔들 데이터 캐시 서비스 (CoreData)
//

import Foundation
import CoreData

/// 캔들 데이터 캐시 서비스
class CandleCacheService {
    static let shared = CandleCacheService()

    private let coreDataStack = CoreDataStack.shared

    private init() {}

    // MARK: - 캐시 조회

    /// 캐시된 캔들 조회 (백그라운드에서 실행)
    func getCachedCandles(market: String, timeframe: Timeframe, startDate: Date, endDate: Date) async -> [Candle] {
        let context = coreDataStack.newBackgroundContext()

        return await context.perform {
            let fetchRequest: NSFetchRequest<CachedCandle> = CachedCandle.fetchRequest()

            let startTimestamp = Int64(startDate.timeIntervalSince1970 * 1000)
            let endTimestamp = Int64(endDate.timeIntervalSince1970 * 1000)

            fetchRequest.predicate = NSPredicate(
                format: "market == %@ AND timeframe == %@ AND timestamp >= %lld AND timestamp <= %lld",
                market, timeframe.rawValue, startTimestamp, endTimestamp
            )
            fetchRequest.sortDescriptors = [NSSortDescriptor(key: "timestamp", ascending: true)]

            do {
                let cachedCandles = try context.fetch(fetchRequest)
                return cachedCandles.map { cached in
                    Candle(
                        market: cached.market ?? market,
                        candleDateTimeUtc: cached.candleDateTimeUtc ?? "",
                        candleDateTimeKst: cached.candleDateTimeKst ?? "",
                        openingPrice: cached.openingPrice,
                        highPrice: cached.highPrice,
                        lowPrice: cached.lowPrice,
                        tradePrice: cached.tradePrice,
                        timestamp: cached.timestamp,
                        candleAccTradePrice: cached.candleAccTradePrice,
                        candleAccTradeVolume: cached.candleAccTradeVolume
                    )
                }
            } catch {
                print("캐시 조회 실패: \(error)")
                return []
            }
        }
    }

    /// 캐시된 타임스탬프 Set 조회 (빠른 검색용, 백그라운드에서 실행)
    func getCachedTimestamps(market: String, timeframe: Timeframe, startDate: Date, endDate: Date) async -> Set<Int64> {
        let context = coreDataStack.newBackgroundContext()

        return await context.perform {
            let fetchRequest = NSFetchRequest<NSDictionary>(entityName: "CachedCandle")

            let startTimestamp = Int64(startDate.timeIntervalSince1970 * 1000)
            let endTimestamp = Int64(endDate.timeIntervalSince1970 * 1000)

            fetchRequest.predicate = NSPredicate(
                format: "market == %@ AND timeframe == %@ AND timestamp >= %lld AND timestamp <= %lld",
                market, timeframe.rawValue, startTimestamp, endTimestamp
            )
            fetchRequest.propertiesToFetch = ["timestamp"]
            fetchRequest.resultType = .dictionaryResultType

            do {
                let results = try context.fetch(fetchRequest)
                let timestamps = results.compactMap { $0["timestamp"] as? Int64 }
                return Set(timestamps)
            } catch {
                print("타임스탬프 조회 실패: \(error)")
                return []
            }
        }
    }

    // MARK: - 캐시 저장

    /// 캔들 저장 (백그라운드에서 실행, 완료 대기)
    func saveCandles(_ candles: [Candle], market: String, timeframe: Timeframe) async {
        guard !candles.isEmpty else { return }

        let context = coreDataStack.newBackgroundContext()

        await context.perform {
            // 기존 캐시된 타임스탬프 조회 (중복 방지)
            let timestamps = candles.map { $0.timestamp }
            let minTimestamp = timestamps.min() ?? 0
            let maxTimestamp = timestamps.max() ?? 0

            let fetchRequest = NSFetchRequest<NSDictionary>(entityName: "CachedCandle")
            fetchRequest.predicate = NSPredicate(
                format: "market == %@ AND timeframe == %@ AND timestamp >= %lld AND timestamp <= %lld",
                market, timeframe.rawValue, minTimestamp, maxTimestamp
            )
            fetchRequest.propertiesToFetch = ["timestamp"]
            fetchRequest.resultType = .dictionaryResultType

            var existingTimestamps = Set<Int64>()
            if let results = try? context.fetch(fetchRequest) {
                existingTimestamps = Set(results.compactMap { $0["timestamp"] as? Int64 })
            }

            // 새로운 캔들만 저장
            var savedCount = 0
            for candle in candles {
                if !existingTimestamps.contains(candle.timestamp) {
                    let cachedCandle = CachedCandle(context: context)
                    cachedCandle.market = market
                    cachedCandle.timeframe = timeframe.rawValue
                    cachedCandle.timestamp = candle.timestamp
                    cachedCandle.openingPrice = candle.openingPrice
                    cachedCandle.highPrice = candle.highPrice
                    cachedCandle.lowPrice = candle.lowPrice
                    cachedCandle.tradePrice = candle.tradePrice
                    cachedCandle.candleAccTradeVolume = candle.candleAccTradeVolume
                    cachedCandle.candleAccTradePrice = candle.candleAccTradePrice
                    cachedCandle.candleDateTimeUtc = candle.candleDateTimeUtc
                    cachedCandle.candleDateTimeKst = candle.candleDateTimeKst
                    savedCount += 1
                }
            }

            if savedCount > 0 {
                do {
                    try context.save()
                    print("캔들 캐시 저장 완료: \(savedCount)개 (\(market), \(timeframe.rawValue))")
                } catch {
                    print("캔들 캐시 저장 실패: \(error)")
                }
            }
        }
    }

    // MARK: - 빠진 구간 찾기

    /// 캐시에서 빠진 구간 찾기
    /// - Returns: 빠진 구간들의 (시작일, 종료일) 배열
    func findMissingRanges(market: String, timeframe: Timeframe, startDate: Date, endDate: Date) async -> [(Date, Date)] {
        // 캐시된 타임스탬프 조회
        let cachedTimestamps = await getCachedTimestamps(market: market, timeframe: timeframe, startDate: startDate, endDate: endDate)

        // 예상되는 모든 타임스탬프 계산
        let expectedTimestamps = generateExpectedTimestamps(timeframe: timeframe, startDate: startDate, endDate: endDate)

        // 빠진 타임스탬프 찾기
        let missingTimestamps = expectedTimestamps.subtracting(cachedTimestamps).sorted()

        if missingTimestamps.isEmpty {
            return []
        }

        // 연속된 빠진 구간 병합
        return mergeConsecutiveRanges(timestamps: missingTimestamps, timeframe: timeframe)
    }

    /// 예상 타임스탬프 생성
    private func generateExpectedTimestamps(timeframe: Timeframe, startDate: Date, endDate: Date) -> Set<Int64> {
        var timestamps = Set<Int64>()
        var current = startDate

        let intervalSeconds: TimeInterval
        switch timeframe {
        case .oneMinute: intervalSeconds = 60
        case .threeMinutes: intervalSeconds = 180
        case .fiveMinutes: intervalSeconds = 300
        case .tenMinutes: intervalSeconds = 600
        case .fifteenMinutes: intervalSeconds = 900
        case .thirtyMinutes: intervalSeconds = 1800
        case .oneHour: intervalSeconds = 3600
        case .fourHours: intervalSeconds = 14400
        case .oneDay: intervalSeconds = 86400
        }

        while current <= endDate {
            let timestamp = Int64(current.timeIntervalSince1970 * 1000)
            timestamps.insert(timestamp)
            current = current.addingTimeInterval(intervalSeconds)
        }

        return timestamps
    }

    /// 연속된 타임스탬프를 구간으로 병합
    private func mergeConsecutiveRanges(timestamps: [Int64], timeframe: Timeframe) -> [(Date, Date)] {
        guard !timestamps.isEmpty else { return [] }

        let intervalMs: Int64
        switch timeframe {
        case .oneMinute: intervalMs = 60_000
        case .threeMinutes: intervalMs = 180_000
        case .fiveMinutes: intervalMs = 300_000
        case .tenMinutes: intervalMs = 600_000
        case .fifteenMinutes: intervalMs = 900_000
        case .thirtyMinutes: intervalMs = 1_800_000
        case .oneHour: intervalMs = 3_600_000
        case .fourHours: intervalMs = 14_400_000
        case .oneDay: intervalMs = 86_400_000
        }

        var ranges: [(Date, Date)] = []
        var rangeStart = timestamps[0]
        var rangeEnd = timestamps[0]

        for i in 1..<timestamps.count {
            let current = timestamps[i]
            // 현재 타임스탬프가 이전 것과 연속된 경우
            if current - rangeEnd <= intervalMs * 2 {
                rangeEnd = current
            } else {
                // 연속되지 않으면 새 구간 시작
                ranges.append((
                    Date(timeIntervalSince1970: Double(rangeStart) / 1000),
                    Date(timeIntervalSince1970: Double(rangeEnd) / 1000)
                ))
                rangeStart = current
                rangeEnd = current
            }
        }

        // 마지막 구간 추가
        ranges.append((
            Date(timeIntervalSince1970: Double(rangeStart) / 1000),
            Date(timeIntervalSince1970: Double(rangeEnd) / 1000)
        ))

        return ranges
    }

    // MARK: - 캐시 관리

    /// 캐시 용량 계산 (바이트)
    func getCacheSize() -> Int64 {
        guard let storeURL = coreDataStack.storeURL else { return 0 }

        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: storeURL.path)
            return attributes[.size] as? Int64 ?? 0
        } catch {
            print("캐시 용량 계산 실패: \(error)")
            return 0
        }
    }

    /// 캐시 용량 문자열 (포맷팅)
    func getCacheSizeString() -> String {
        let bytes = getCacheSize()

        if bytes == 0 {
            return "0 B"
        }

        let units = ["B", "KB", "MB", "GB"]
        var size = Double(bytes)
        var unitIndex = 0

        while size >= 1024 && unitIndex < units.count - 1 {
            size /= 1024
            unitIndex += 1
        }

        return String(format: "%.1f %@", size, units[unitIndex])
    }

    /// 캐시된 캔들 개수 (백그라운드에서 실행)
    func getCachedCandleCount() async -> Int {
        let context = coreDataStack.newBackgroundContext()

        return await context.perform {
            let fetchRequest: NSFetchRequest<CachedCandle> = CachedCandle.fetchRequest()

            do {
                return try context.count(for: fetchRequest)
            } catch {
                print("캔들 개수 조회 실패: \(error)")
                return 0
            }
        }
    }

    /// 모든 캐시 삭제 (백그라운드에서 실행, 완료 대기)
    func clearAllCache() async {
        let context = coreDataStack.newBackgroundContext()

        await context.perform {
            let fetchRequest: NSFetchRequest<NSFetchRequestResult> = CachedCandle.fetchRequest()
            let deleteRequest = NSBatchDeleteRequest(fetchRequest: fetchRequest)
            deleteRequest.resultType = .resultTypeCount

            do {
                let result = try context.execute(deleteRequest) as? NSBatchDeleteResult
                let deletedCount = result?.result as? Int ?? 0
                print("캐시 삭제 완료: \(deletedCount)개")
            } catch {
                print("캐시 삭제 실패: \(error)")
            }
        }

        // 메인 컨텍스트 리셋은 MainActor에서 실행
        await MainActor.run {
            coreDataStack.viewContext.reset()
        }
    }

    /// 특정 기간 이전의 캐시 삭제 (백그라운드에서 실행, 완료 대기)
    func clearOldCache(olderThan days: Int) async {
        let context = coreDataStack.newBackgroundContext()
        let cutoffDate = Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? Date()
        let cutoffTimestamp = Int64(cutoffDate.timeIntervalSince1970 * 1000)

        await context.perform {
            let fetchRequest: NSFetchRequest<NSFetchRequestResult> = CachedCandle.fetchRequest()
            fetchRequest.predicate = NSPredicate(format: "timestamp < %lld", cutoffTimestamp)
            let deleteRequest = NSBatchDeleteRequest(fetchRequest: fetchRequest)
            deleteRequest.resultType = .resultTypeCount

            do {
                let result = try context.execute(deleteRequest) as? NSBatchDeleteResult
                let deletedCount = result?.result as? Int ?? 0
                print("\(days)일 이전 캐시 삭제 완료: \(deletedCount)개")
            } catch {
                print("오래된 캐시 삭제 실패: \(error)")
            }
        }

        // 메인 컨텍스트 리셋은 MainActor에서 실행
        await MainActor.run {
            coreDataStack.viewContext.reset()
        }
    }

    /// 특정 종목+시간대의 캐시 삭제
    func clearCache(market: String, timeframe: String) async -> Int {
        let context = coreDataStack.newBackgroundContext()

        let deletedCount = await context.perform {
            let fetchRequest: NSFetchRequest<NSFetchRequestResult> = CachedCandle.fetchRequest()
            fetchRequest.predicate = NSPredicate(
                format: "market == %@ AND timeframe == %@",
                market, timeframe
            )
            let deleteRequest = NSBatchDeleteRequest(fetchRequest: fetchRequest)
            deleteRequest.resultType = .resultTypeCount

            do {
                let result = try context.execute(deleteRequest) as? NSBatchDeleteResult
                let count = result?.result as? Int ?? 0
                print("캐시 삭제 완료: \(market) \(timeframe) \(count)개")
                return count
            } catch {
                print("캐시 삭제 실패: \(error)")
                return 0
            }
        }

        await MainActor.run {
            coreDataStack.viewContext.reset()
        }

        return deletedCount
    }

    /// 종목+시간대별 캐시 통계 조회
    func getCacheStats() async -> [CacheStatItem] {
        let context = coreDataStack.newBackgroundContext()

        return await context.perform {
            // GROUP BY를 위한 Expression Description
            let marketExpression = NSExpressionDescription()
            marketExpression.name = "market"
            marketExpression.expression = NSExpression(forKeyPath: "market")
            marketExpression.expressionResultType = .stringAttributeType

            let timeframeExpression = NSExpressionDescription()
            timeframeExpression.name = "timeframe"
            timeframeExpression.expression = NSExpression(forKeyPath: "timeframe")
            timeframeExpression.expressionResultType = .stringAttributeType

            let countExpression = NSExpressionDescription()
            countExpression.name = "count"
            countExpression.expression = NSExpression(forFunction: "count:", arguments: [NSExpression(forKeyPath: "timestamp")])
            countExpression.expressionResultType = .integer64AttributeType

            let fetchRequest = NSFetchRequest<NSDictionary>(entityName: "CachedCandle")
            fetchRequest.propertiesToFetch = [marketExpression, timeframeExpression, countExpression]
            fetchRequest.propertiesToGroupBy = ["market", "timeframe"]
            fetchRequest.resultType = .dictionaryResultType

            do {
                let results = try context.fetch(fetchRequest)
                return results.compactMap { dict -> CacheStatItem? in
                    guard let market = dict["market"] as? String,
                          let timeframe = dict["timeframe"] as? String,
                          let count = dict["count"] as? Int else {
                        return nil
                    }
                    return CacheStatItem(market: market, timeframe: timeframe, count: count)
                }.sorted { ($0.market, $0.timeframe) < ($1.market, $1.timeframe) }
            } catch {
                print("캐시 통계 조회 실패: \(error)")
                return []
            }
        }
    }
}

/// 캐시 통계 항목
struct CacheStatItem: Identifiable {
    let id = UUID()
    let market: String
    let timeframe: String
    let count: Int

    var displayName: String {
        "\(market) / \(timeframe)"
    }
}
