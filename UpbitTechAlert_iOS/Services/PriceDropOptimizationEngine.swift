//
//  PriceDropOptimizationEngine.swift
//  UpbitTechAlert
//
//  급락감지 최적화 엔진
//

import Foundation

/// 비동기 세마포어 (동시 실행 수 제한)
private actor AsyncSemaphore {
    private var count: Int
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(count: Int) {
        self.count = max(1, count)
    }

    func wait() async {
        if count > 0 {
            count -= 1
        } else {
            await withCheckedContinuation { continuation in
                waiters.append(continuation)
            }
        }
    }

    func signal() {
        if let waiter = waiters.first {
            waiters.removeFirst()
            waiter.resume()
        } else {
            count += 1
        }
    }
}

/// 테스트 조합 (내부 사용)
struct PriceDropTestCombination {
    let timeframe: Timeframe
    let dropThreshold: Double
    let detectionType: PriceDropDetectionType
    let nCandlePeriod: Int?
    let highLookbackPeriod: Int?  // 고점 대비 감지 방식용
    let bollingerTarget: BollingerTarget
    let targetProfit: Double?  // nil = 목표 수익률 미사용

    // 다단계 매수 설정
    let useMultiLevelBuy: Bool
    let additionalBuyType: AdditionalBuyType?     // nil = 단일 매수
    let additionalDropThreshold: Double?          // 추가하락 방식용
    let firstBuyRatio: Double
    let secondBuyRatio: Double
}

/// 급락감지 최적화 에러
enum PriceDropOptimizationError: LocalizedError, Equatable {
    case noCombinations
    case cancelled
    case invalidConfiguration(String)
    case dataLoadFailed(String)

    var errorDescription: String? {
        switch self {
        case .noCombinations:
            return "유효한 조합이 없습니다. 설정을 확인해주세요."
        case .cancelled:
            return "최적화가 취소되었습니다."
        case .invalidConfiguration(let message):
            return "설정 오류: \(message)"
        case .dataLoadFailed(let message):
            return "데이터 로드 실패: \(message)"
        }
    }
}

/// 급락감지 최적화 엔진
actor PriceDropOptimizationEngine {

    private var isCancelled = false

    /// 최적화 취소
    func cancel() {
        isCancelled = true
    }

    /// 최적화 실행
    func runOptimization(
        config: PriceDropOptimizationConfig,
        progressHandler: @escaping (Double, String, Int, Int) async -> Void
    ) async throws -> PriceDropOptimizationResult {
        isCancelled = false
        let startTime = Date()

        // App Nap 방지 (백그라운드에서도 최적화 동작 보장)
        let activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleSystemSleepDisabled],
            reason: "급락 최적화 실행 중"
        )
        defer { ProcessInfo.processInfo.endActivity(activity) }

        // 1. 모든 조합 생성
        let combinations = Self.generateAllCombinations(config: config)
        let totalCount = combinations.count

        guard totalCount > 0 else {
            throw PriceDropOptimizationError.noCombinations
        }

        await progressHandler(0, "조합 생성 완료: \(totalCount)개", 0, totalCount)

        guard !isCancelled else {
            throw PriceDropOptimizationError.cancelled
        }

        // 동시 실행 수 제한 (코어 수의 1/2)
        let maxConcurrency = max(1, ProcessInfo.processInfo.activeProcessorCount / 2)

        // 2. 시간대별 캔들 데이터 병렬 로드
        var candlesByTimeframe: [Timeframe: [Candle]] = [:]
        let timeframes = Array(config.timeframesToTest)
        let totalTimeframes = timeframes.count
        var loadedTimeframes = 0

        await progressHandler(0.0, "캔들 데이터 로딩 중... (0/\(totalTimeframes))", 0, totalCount)

        // 시간대별 캔들 병렬 로드
        try await withThrowingTaskGroup(of: (Timeframe, [Candle]).self) { group in
            for timeframe in timeframes {
                group.addTask {
                    let candles = try await HistoricalDataService.shared.fetchHistoricalCandles(
                        market: config.baseConfig.ticker,
                        timeframe: timeframe,
                        startDate: config.baseConfig.startDate,
                        endDate: config.baseConfig.endDate,
                        progressHandler: nil
                    )
                    return (timeframe, candles)
                }
            }

            for try await (timeframe, candles) in group {
                candlesByTimeframe[timeframe] = candles
                loadedTimeframes += 1
                // 0~6% 범위로 매핑
                let progress = Double(loadedTimeframes) / Double(totalTimeframes) * 0.06
                await progressHandler(progress, "캔들 로딩: \(loadedTimeframes)/\(totalTimeframes) 시간대", 0, totalCount)
            }
        }

        await progressHandler(0.07, "캔들 데이터 로드 완료 (\(timeframes.count)개 시간대)", 0, totalCount)

        guard !isCancelled else {
            throw PriceDropOptimizationError.cancelled
        }

        // 2-1. 일봉 MA 사전 계산 (1회만 - 모든 백테스트에서 공유)
        var preCalculatedDailyMA: [Date: Double]? = nil
        var candleDatesByTimeframe: [Timeframe: [Int64: Date]] = [:]

        if config.baseConfig.dailyMACondition.isEnabled {
            await progressHandler(0.09, "일봉 MA 계산 중...", 0, totalCount)
            preCalculatedDailyMA = try await Self.loadAndCalculateDailyMA(config: config.baseConfig)

            // 시간대별 캔들 날짜 사전 계산
            for (timeframe, candles) in candlesByTimeframe {
                candleDatesByTimeframe[timeframe] = Self.preCalculateCandleDates(candles: candles)
            }

            await progressHandler(0.1, "일봉 MA 계산 완료", 0, totalCount)
        }

        guard !isCancelled else {
            throw PriceDropOptimizationError.cancelled
        }

        // 3. 각 조합별 백테스트 병렬 실행
        var results: [PriceDropCombinationResult] = []
        var completedCount = 0

        let semaphore = AsyncSemaphore(count: maxConcurrency)

        await withTaskGroup(of: PriceDropCombinationResult?.self) { group in
            for combination in combinations {
                group.addTask {
                    // 세마포어로 동시 실행 수 제한
                    await semaphore.wait()

                    // 취소 확인
                    guard await !self.isCancelled else {
                        await semaphore.signal()
                        return nil
                    }

                    // 해당 시간대의 캔들 가져오기
                    guard let candles = candlesByTimeframe[combination.timeframe],
                          candles.count >= 50 else {
                        await semaphore.signal()
                        return nil
                    }

                    // 백테스트 설정 생성
                    var testConfig = config.baseConfig
                    testConfig.timeframe = combination.timeframe

                    // 매수 조건: 급락 감지만 활성화
                    testConfig.useBuyPriceDrop = true
                    testConfig.priceDropBuyConfig = PriceDropConfig(
                        isEnabled: true,
                        detectionType: combination.detectionType,
                        threshold: -combination.dropThreshold,  // 음수로 변환
                        nCandlePeriod: combination.nCandlePeriod ?? 2,
                        highLookbackPeriod: combination.highLookbackPeriod ?? 24
                    )

                    // 다른 매수 조건 비활성화
                    testConfig.buyPatterns = []
                    testConfig.useBuyBollingerLower = false
                    testConfig.useBuyRSI = false
                    testConfig.useMultiLevelRSIBuy = false

                    // 다단계 매수 설정
                    testConfig.usePriceDropMultiLevel = combination.useMultiLevelBuy
                    if combination.useMultiLevelBuy, let additionalBuyType = combination.additionalBuyType {
                        testConfig.priceDropAdditionalBuyType = additionalBuyType
                        testConfig.priceDropAdditionalDropThreshold = combination.additionalDropThreshold ?? 3.0
                        testConfig.priceDropFirstBuyRatio = combination.firstBuyRatio
                        testConfig.priceDropSecondBuyRatio = combination.secondBuyRatio
                    }

                    // 매도 조건: 볼린저 밴드 + 목표 수익률 (선택적)
                    testConfig.sellPatterns = []
                    testConfig.useBollingerMiddle = (combination.bollingerTarget == .middle)
                    testConfig.useBollingerUpper = (combination.bollingerTarget == .upper)
                    testConfig.useRSI = false
                    if let targetProfit = combination.targetProfit {
                        testConfig.useTargetProfit = true
                        testConfig.targetProfitPercent = targetProfit
                    } else {
                        testConfig.useTargetProfit = false
                    }

                    // 백테스트 실행 (일봉 MA 조건 포함)
                    let engine = BacktestEngine(config: testConfig)
                    let preCalculatedCandleDates = candleDatesByTimeframe[combination.timeframe]
                    let result: PriceDropCombinationResult?
                    if let backtestResult = try? await engine.runWithCandles(
                        candles: candles,
                        preCalculatedDailyMA: preCalculatedDailyMA,
                        preCalculatedCandleDates: preCalculatedCandleDates
                    ) {
                        result = PriceDropCombinationResult(
                            timeframe: combination.timeframe,
                            dropThreshold: combination.dropThreshold,
                            detectionType: combination.detectionType,
                            nCandlePeriod: combination.nCandlePeriod,
                            highLookbackPeriod: combination.highLookbackPeriod,
                            bollingerTarget: combination.bollingerTarget,
                            targetProfit: combination.targetProfit,
                            useMultiLevelBuy: combination.useMultiLevelBuy,
                            additionalBuyType: combination.additionalBuyType,
                            additionalDropThreshold: combination.additionalDropThreshold,
                            firstBuyRatio: combination.firstBuyRatio,
                            secondBuyRatio: combination.secondBuyRatio,
                            backtestResult: backtestResult
                        )
                    } else {
                        result = nil
                    }

                    await semaphore.signal()
                    return result
                }
            }

            // 결과 수집 및 진행률 업데이트
            for await result in group {
                if let result = result {
                    results.append(result)
                }
                completedCount += 1

                // 매 10개마다 UI 업데이트
                if completedCount % 10 == 0 || completedCount == totalCount {
                    let progress = 0.1 + (Double(completedCount) / Double(totalCount)) * 0.9
                    await progressHandler(progress, "테스트 중: \(completedCount)/\(totalCount) (병렬 \(maxConcurrency))", completedCount, totalCount)
                }
            }
        }

        // 취소 확인
        guard !isCancelled else {
            throw PriceDropOptimizationError.cancelled
        }

        await progressHandler(1.0, "완료", totalCount, totalCount)

        let executionTime = Date().timeIntervalSince(startTime)

        // 4. 전체 결과 기반 통계 계산
        let fullStatistics: PriceDropOptimizationStatistics?
        if !results.isEmpty {
            let profitableCount = results.filter { $0.totalProfit > 0 }.count
            let avgProfit = results.reduce(0) { $0 + $1.totalProfit } / Double(results.count)
            let avgProfitPercent = results.reduce(0) { $0 + $1.totalProfitPercent } / Double(results.count)

            let profitStdDev: Double
            if results.count > 1 {
                let variance = results.reduce(0) { $0 + pow($1.totalProfit - avgProfit, 2) } / Double(results.count - 1)
                profitStdDev = sqrt(variance)
            } else {
                profitStdDev = 0
            }

            fullStatistics = PriceDropOptimizationStatistics(
                totalCount: results.count,
                profitableCount: profitableCount,
                averageProfit: avgProfit,
                averageProfitPercent: avgProfitPercent,
                profitStdDev: profitStdDev
            )
        } else {
            fullStatistics = nil
        }

        // 5. 수익순 정렬 후 Top 20만 보관
        let top20Results = Array(results.sorted { $0.totalProfit > $1.totalProfit }.prefix(20))

        return PriceDropOptimizationResult(
            config: config,
            allResults: top20Results,
            totalCombinationsTested: totalCount,
            totalExecutionTime: executionTime,
            candlesByTimeframe: candlesByTimeframe,
            fullStatistics: fullStatistics
        )
    }

    // MARK: - 조합 생성

    /// 모든 테스트 조합 생성
    static func generateAllCombinations(config: PriceDropOptimizationConfig) -> [PriceDropTestCombination] {
        var combinations: [PriceDropTestCombination] = []

        let timeframes = Array(config.timeframesToTest)
        let thresholds = config.allDropThresholds
        let bollingerTargets = Array(config.bollingerTargets)
        let targetProfits = config.allTargetProfits

        // 다단계 매수 조합 생성
        let multiLevelConfigs = generateMultiLevelConfigs(config: config)

        for timeframe in timeframes {
            for threshold in thresholds {
                // 직전 종가 대비
                if config.detectionTypesToTest.contains(.previousClose) {
                    for bollinger in bollingerTargets {
                        for profit in targetProfits {
                            for multiLevel in multiLevelConfigs {
                                combinations.append(PriceDropTestCombination(
                                    timeframe: timeframe,
                                    dropThreshold: threshold,
                                    detectionType: .previousClose,
                                    nCandlePeriod: nil,
                                    highLookbackPeriod: nil,
                                    bollingerTarget: bollinger,
                                    targetProfit: profit,
                                    useMultiLevelBuy: multiLevel.useMultiLevel,
                                    additionalBuyType: multiLevel.additionalBuyType,
                                    additionalDropThreshold: multiLevel.additionalDropThreshold,
                                    firstBuyRatio: multiLevel.firstBuyRatio,
                                    secondBuyRatio: multiLevel.secondBuyRatio
                                ))
                            }
                        }
                    }
                }

                // N캔들 전 대비
                if config.detectionTypesToTest.contains(.nCandlesAgo) {
                    for nPeriod in config.allNCandlePeriods {
                        for bollinger in bollingerTargets {
                            for profit in targetProfits {
                                for multiLevel in multiLevelConfigs {
                                    combinations.append(PriceDropTestCombination(
                                        timeframe: timeframe,
                                        dropThreshold: threshold,
                                        detectionType: .nCandlesAgo,
                                        nCandlePeriod: nPeriod,
                                        highLookbackPeriod: nil,
                                        bollingerTarget: bollinger,
                                        targetProfit: profit,
                                        useMultiLevelBuy: multiLevel.useMultiLevel,
                                        additionalBuyType: multiLevel.additionalBuyType,
                                        additionalDropThreshold: multiLevel.additionalDropThreshold,
                                        firstBuyRatio: multiLevel.firstBuyRatio,
                                        secondBuyRatio: multiLevel.secondBuyRatio
                                    ))
                                }
                            }
                        }
                    }
                }

                // 고점 대비
                if config.detectionTypesToTest.contains(.recentHigh) {
                    for lookbackPeriod in config.allHighLookbackPeriods {
                        for bollinger in bollingerTargets {
                            for profit in targetProfits {
                                for multiLevel in multiLevelConfigs {
                                    combinations.append(PriceDropTestCombination(
                                        timeframe: timeframe,
                                        dropThreshold: threshold,
                                        detectionType: .recentHigh,
                                        nCandlePeriod: nil,
                                        highLookbackPeriod: lookbackPeriod,
                                        bollingerTarget: bollinger,
                                        targetProfit: profit,
                                        useMultiLevelBuy: multiLevel.useMultiLevel,
                                        additionalBuyType: multiLevel.additionalBuyType,
                                        additionalDropThreshold: multiLevel.additionalDropThreshold,
                                        firstBuyRatio: multiLevel.firstBuyRatio,
                                        secondBuyRatio: multiLevel.secondBuyRatio
                                    ))
                                }
                            }
                        }
                    }
                }
            }
        }

        return combinations
    }

    /// 다단계 매수 조합 생성
    private static func generateMultiLevelConfigs(config: PriceDropOptimizationConfig) -> [(
        useMultiLevel: Bool,
        additionalBuyType: AdditionalBuyType?,
        additionalDropThreshold: Double?,
        firstBuyRatio: Double,
        secondBuyRatio: Double
    )] {
        var configs: [(Bool, AdditionalBuyType?, Double?, Double, Double)] = []

        // 1. 단일 매수 (다단계 미사용)
        configs.append((false, nil, nil, 1.0, 0.0))

        // 다단계 매수 사용 시
        if config.useMultiLevelBuy {
            let firstRatio = config.firstBuyRatio
            let secondRatio = config.secondBuyRatio

            // 2. 동일조건 방식
            if config.additionalBuyTypesToTest.contains(.sameCondition) {
                configs.append((true, .sameCondition, nil, firstRatio, secondRatio))
            }

            // 3. 추가하락 방식 (각 임계값별)
            if config.additionalBuyTypesToTest.contains(.additionalDrop) {
                for threshold in config.allAdditionalDropThresholds {
                    configs.append((true, .additionalDrop, threshold, firstRatio, secondRatio))
                }
            }
        }

        return configs
    }

    // MARK: - 일봉 MA 사전 계산

    /// 일봉 데이터 로드 및 MA 계산
    static func loadAndCalculateDailyMA(config: BacktestConfig) async throws -> [Date: Double] {
        guard config.dailyMACondition.isEnabled,
              let maPeriod = config.dailyMACondition.maPeriod else {
            return [:]
        }

        // MA 계산에 필요한 추가 기간 포함하여 로드
        let extendedStartDate = Calendar.current.date(
            byAdding: .day, value: -(maPeriod + 10), to: config.startDate
        ) ?? config.startDate

        let dailyCandles = try await HistoricalDataService.shared.fetchHistoricalCandles(
            market: config.ticker,
            timeframe: .oneDay,
            startDate: extendedStartDate,
            endDate: config.endDate,
            progressHandler: nil
        )

        return calculateDailyMA(candles: dailyCandles, period: maPeriod)
    }

    /// 일봉 MA 계산
    static func calculateDailyMA(candles: [Candle], period: Int) -> [Date: Double] {
        guard candles.count >= period else { return [:] }

        var maValues: [Date: Double] = [:]
        let calendar = Calendar.current

        for i in (period - 1)..<candles.count {
            let candle = candles[i]
            let prices = candles[(i - period + 1)...i].map { $0.tradePrice }
            let ma = prices.reduce(0, +) / Double(period)

            // 날짜만 추출 (시간 제외) - timestamp는 밀리초 단위 Int64
            let candleDate = Date(timeIntervalSince1970: Double(candle.timestamp) / 1000)
            let dateOnly = calendar.startOfDay(for: candleDate)
            maValues[dateOnly] = ma
        }

        return maValues
    }

    // MARK: - 캔들 날짜 사전 계산

    /// 캔들별 날짜(startOfDay) 사전 계산 - MA 조건 체크 성능 최적화
    static func preCalculateCandleDates(candles: [Candle]) -> [Int64: Date] {
        var dateMap: [Int64: Date] = [:]
        let calendar = Calendar.current

        for candle in candles {
            let candleDate = Date(timeIntervalSince1970: Double(candle.timestamp) / 1000)
            let dateOnly = calendar.startOfDay(for: candleDate)
            dateMap[candle.timestamp] = dateOnly
        }

        return dateMap
    }
}
