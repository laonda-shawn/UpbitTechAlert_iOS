//
//  RSIOptimizationEngine.swift
//  UpbitTechAlert
//
//  RSI 백테스트 최적화 엔진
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

/// RSI 조합 (내부 사용)
struct RSICombination {
    let rsiLevels: [RSIBuyLevel]

    var displayString: String {
        rsiLevels.map { "\(Int($0.rsiThreshold))" }.joined(separator: "/")
    }
}

/// RSI 최적화 에러
enum RSIOptimizationError: LocalizedError, Equatable {
    case noCombinations
    case cancelled
    case invalidConfiguration(String)
    case dataLoadFailed(String)

    var errorDescription: String? {
        switch self {
        case .noCombinations:
            return "유효한 RSI 조합이 없습니다. 레벨별 RSI 범위를 확인해주세요."
        case .cancelled:
            return "최적화가 취소되었습니다."
        case .invalidConfiguration(let message):
            return "설정 오류: \(message)"
        case .dataLoadFailed(let message):
            return "데이터 로드 실패: \(message)"
        }
    }
}

/// RSI 최적화 엔진
actor RSIOptimizationEngine {

    private var isCancelled = false

    /// 최적화 취소
    func cancel() {
        isCancelled = true
    }

    /// 최적화 실행
    /// - Parameters:
    ///   - config: 최적화 설정
    ///   - progressHandler: 진행률 콜백 (progress, message, currentIndex, totalCount)
    /// - Returns: 최적화 결과
    func runOptimization(
        config: RSIOptimizationConfig,
        progressHandler: @escaping (Double, String, Int, Int) async -> Void
    ) async throws -> RSIOptimizationResult {
        isCancelled = false
        let startTime = Date()

        // App Nap 방지 (백그라운드에서도 최적화 동작 보장)
        let activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleSystemSleepDisabled],
            reason: "RSI 최적화 실행 중"
        )
        defer { ProcessInfo.processInfo.endActivity(activity) }

        // 1. 유효 매수 조합 생성
        let buyCombinations = Self.generateValidCombinations(config: config)
        let sellRSIValues = config.allSellRSIValues
        let targetProfits = config.allTargetProfits
        let totalCount = buyCombinations.count * sellRSIValues.count * targetProfits.count

        guard totalCount > 0 else {
            throw RSIOptimizationError.noCombinations
        }

        await progressHandler(0, "조합 생성 완료: \(totalCount)개 (매수 \(buyCombinations.count) × 매도 \(sellRSIValues.count) × 수익률 \(targetProfits.count))", 0, totalCount)

        guard !isCancelled else {
            throw RSIOptimizationError.cancelled
        }

        // 2. 캔들 데이터 1회 로드 (공유)
        let candles: [Candle]
        do {
            candles = try await HistoricalDataService.shared.fetchHistoricalCandles(
                market: config.baseConfig.ticker,
                timeframe: config.baseConfig.timeframe,
                startDate: config.baseConfig.startDate,
                endDate: config.baseConfig.endDate,
                progressHandler: { progress in
                    // 0~5% 범위로 매핑
                    let scaled = progress * 0.05
                    Task { @MainActor in
                        await progressHandler(scaled, "캔들 데이터 로딩 중... \(Int(progress * 100))%", 0, totalCount)
                    }
                }
            )
        } catch {
            throw RSIOptimizationError.dataLoadFailed(error.localizedDescription)
        }

        guard candles.count >= 50 else {
            throw BacktestError.insufficientData(required: 50, actual: candles.count)
        }

        guard !isCancelled else {
            throw RSIOptimizationError.cancelled
        }

        // 3. RSI 사전 계산 (1회만 - 모든 백테스트에서 공유)
        await progressHandler(0.08, "RSI 계산 중...", 0, totalCount)
        let preCalculatedRSI = Self.calculateRSIForCandles(candles)

        guard !isCancelled else {
            throw RSIOptimizationError.cancelled
        }

        // 3-1. 일봉 MA 사전 계산 (1회만 - 모든 백테스트에서 공유)
        var preCalculatedDailyMA: [Date: Double]? = nil
        var preCalculatedCandleDates: [Int64: Date]? = nil
        if config.baseConfig.dailyMACondition.isEnabled {
            await progressHandler(0.09, "일봉 MA 계산 중...", 0, totalCount)
            preCalculatedDailyMA = try await Self.loadAndCalculateDailyMA(config: config.baseConfig)
            // 캔들별 날짜 사전 계산 (MA 조건 체크 성능 최적화)
            preCalculatedCandleDates = Self.preCalculateCandleDates(candles: candles)
        }

        guard !isCancelled else {
            throw RSIOptimizationError.cancelled
        }

        // 4. 각 조합별 백테스트 실행 (병렬 처리)
        var results: [RSICombinationResult] = []
        var completedCount = 0

        // 동시 실행 수 제한 (코어 수의 1/2)
        let maxConcurrency = max(1, ProcessInfo.processInfo.activeProcessorCount / 2)
        let semaphore = AsyncSemaphore(count: maxConcurrency)

        // 모든 조합을 (buyCombination, sellRSI, targetProfit) 튜플로 평탄화
        var allCombinations: [(RSICombination, Int, Double?)] = []
        for buyCombination in buyCombinations {
            for sellRSI in sellRSIValues {
                for targetProfit in targetProfits {
                    allCombinations.append((buyCombination, sellRSI, targetProfit))
                }
            }
        }

        // 병렬 백테스트 실행
        await withTaskGroup(of: RSICombinationResult?.self) { group in
            for (buyCombination, sellRSI, targetProfit) in allCombinations {
                group.addTask {
                    // 세마포어로 동시 실행 수 제한
                    await semaphore.wait()

                    // 취소 확인
                    guard await !self.isCancelled else {
                        await semaphore.signal()
                        return nil
                    }

                    // 이 조합에 대한 백테스트 설정 생성
                    var testConfig = config.baseConfig
                    testConfig.useMultiLevelRSIBuy = true
                    testConfig.rsiBuyLevels = buyCombination.rsiLevels
                    testConfig.useBuyRSI = false
                    testConfig.useRSI = true
                    testConfig.rsiSellThreshold = Double(sellRSI)

                    // 목표 수익률 설정
                    if let tp = targetProfit {
                        testConfig.useTargetProfit = true
                        testConfig.targetProfitPercent = tp
                    } else {
                        testConfig.useTargetProfit = false
                    }

                    // RSI만 테스트 - 불필요한 패턴/볼린저 분석 비활성화 (속도 최적화)
                    testConfig.buyPatterns = []
                    testConfig.sellPatterns = []
                    testConfig.useBuyBollingerLower = false
                    testConfig.useBollingerUpper = false
                    testConfig.useBollingerMiddle = false

                    // 백테스트 실행 (미리 계산된 RSI, 일봉 MA, 캔들 날짜 전달)
                    let engine = BacktestEngine(config: testConfig)
                    let result: RSICombinationResult?
                    if let backtestResult = try? await engine.runWithCandles(candles: candles, preCalculatedRSI: preCalculatedRSI, preCalculatedDailyMA: preCalculatedDailyMA, preCalculatedCandleDates: preCalculatedCandleDates) {
                        result = RSICombinationResult(
                            rsiLevels: buyCombination.rsiLevels,
                            sellRSI: Double(sellRSI),
                            targetProfit: targetProfit,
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

                // 매 10번마다 또는 마지막에만 UI 업데이트 (성능 최적화)
                if completedCount % 10 == 0 || completedCount == totalCount {
                    let progress = 0.1 + (Double(completedCount) / Double(totalCount)) * 0.9
                    await progressHandler(progress, "테스트 중: \(completedCount)/\(totalCount) (병렬 \(maxConcurrency))", completedCount, totalCount)
                }
            }
        }

        // 취소 확인
        guard !isCancelled else {
            throw RSIOptimizationError.cancelled
        }

        await progressHandler(1.0, "완료", totalCount, totalCount)

        let executionTime = Date().timeIntervalSince(startTime)

        // 전체 결과 기반 통계 계산 (Top 20 필터링 전)
        let fullStatistics: RSIOptimizationStatistics?
        if !results.isEmpty {
            let profitableCount = results.filter { $0.totalProfit > 0 }.count
            let avgProfit = results.reduce(0) { $0 + $1.totalProfit } / Double(results.count)
            let avgProfitPercent = results.reduce(0) { $0 + $1.totalProfitPercent } / Double(results.count)

            // 표준편차 계산
            let profitStdDev: Double
            if results.count > 1 {
                let variance = results.reduce(0) { $0 + pow($1.totalProfit - avgProfit, 2) } / Double(results.count - 1)
                profitStdDev = sqrt(variance)
            } else {
                profitStdDev = 0
            }

            fullStatistics = RSIOptimizationStatistics(
                totalCount: results.count,
                profitableCount: profitableCount,
                averageProfit: avgProfit,
                averageProfitPercent: avgProfitPercent,
                profitStdDev: profitStdDev
            )
        } else {
            fullStatistics = nil
        }

        // 수익순 정렬 후 Top 20만 보관 (메모리 및 성능 최적화)
        let top20Results = Array(results.sorted { $0.totalProfit > $1.totalProfit }.prefix(20))

        return RSIOptimizationResult(
            config: config,
            allResults: top20Results,
            totalCombinationsTested: totalCount,
            totalExecutionTime: executionTime,
            candles: candles,
            fullStatistics: fullStatistics
        )
    }

    // MARK: - 조합 생성

    /// 유효 조합 수 계산 (조합 생성 없이)
    static func calculateTotalCombinations(levelRanges: [RSILevelRange]) -> Int {
        guard !levelRanges.isEmpty else { return 0 }

        if levelRanges.count == 1 {
            return levelRanges[0].valueCount
        }

        // 재귀적으로 유효 조합 수 계산
        return countValidCombinationsRecursive(
            levelRanges: levelRanges,
            levelIndex: 0,
            previousRSI: Int.max
        )
    }

    private static func countValidCombinationsRecursive(
        levelRanges: [RSILevelRange],
        levelIndex: Int,
        previousRSI: Int
    ) -> Int {
        guard levelIndex < levelRanges.count else { return 1 }

        let range = levelRanges[levelIndex]
        var count = 0

        // rsiMin > rsiMax인 경우 빈 범위로 처리
        guard range.rsiMin <= range.rsiMax else { return 0 }

        // 이 레벨의 유효 RSI 값들 (이전 레벨보다 작은 값만)
        for rsi in range.rsiMin...range.rsiMax {
            if rsi < previousRSI {
                count += countValidCombinationsRecursive(
                    levelRanges: levelRanges,
                    levelIndex: levelIndex + 1,
                    previousRSI: rsi
                )
            }
        }

        return count
    }

    /// 모든 유효 조합 생성
    static func generateValidCombinations(config: RSIOptimizationConfig) -> [RSICombination] {
        var combinations: [RSICombination] = []

        generateCombinationsRecursive(
            levelRanges: config.buyLevelRanges,
            levelIndex: 0,
            currentLevels: [],
            previousRSI: Int.max,
            combinations: &combinations
        )

        return combinations
    }

    private static func generateCombinationsRecursive(
        levelRanges: [RSILevelRange],
        levelIndex: Int,
        currentLevels: [RSIBuyLevel],
        previousRSI: Int,
        combinations: inout [RSICombination]
    ) {
        // 기저 조건: 모든 레벨 처리 완료
        guard levelIndex < levelRanges.count else {
            let combination = RSICombination(rsiLevels: currentLevels)
            combinations.append(combination)
            return
        }

        let range = levelRanges[levelIndex]

        // rsiMin > rsiMax인 경우 빈 범위로 처리
        guard range.rsiMin <= range.rsiMax else { return }

        // 이 레벨의 유효 RSI 값들 (이전 레벨보다 작은 값만)
        for rsi in range.rsiMin...range.rsiMax {
            if rsi < previousRSI {
                let level = RSIBuyLevel(
                    rsiThreshold: Double(rsi),
                    investmentRatio: range.investmentRatio
                )

                var newLevels = currentLevels
                newLevels.append(level)

                generateCombinationsRecursive(
                    levelRanges: levelRanges,
                    levelIndex: levelIndex + 1,
                    currentLevels: newLevels,
                    previousRSI: rsi,
                    combinations: &combinations
                )
            }
        }
    }

    // MARK: - RSI 사전 계산

    /// Wilder's Smoothing RSI 계산 - O(n) 단일 패스
    /// 웹앱과 동일한 방식으로 증분 계산하여 속도 최적화
    static func calculateRSIForCandles(_ candles: [Candle]) -> [Double?] {
        var preCalculatedRSI: [Double?] = Array(repeating: nil, count: candles.count)
        let period = 14

        guard candles.count > period else { return preCalculatedRSI }

        // 첫 번째 평균 계산 (단순 평균)
        var totalGain: Double = 0
        var totalLoss: Double = 0

        for i in 1...period {
            let change = candles[i].tradePrice - candles[i-1].tradePrice
            if change > 0 {
                totalGain += change
            } else {
                totalLoss += abs(change)
            }
        }

        var avgGain = totalGain / Double(period)
        var avgLoss = totalLoss / Double(period)

        // 첫 번째 RSI
        if avgLoss == 0 {
            preCalculatedRSI[period] = 100
        } else {
            let rs = avgGain / avgLoss
            preCalculatedRSI[period] = 100 - (100 / (1 + rs))
        }

        // Wilder's smoothing - 증분 계산 (O(1) per candle)
        for i in (period + 1)..<candles.count {
            let change = candles[i].tradePrice - candles[i-1].tradePrice
            let gain = change > 0 ? change : 0
            let loss = change < 0 ? abs(change) : 0

            avgGain = (avgGain * Double(period - 1) + gain) / Double(period)
            avgLoss = (avgLoss * Double(period - 1) + loss) / Double(period)

            if avgLoss == 0 {
                preCalculatedRSI[i] = 100
            } else {
                let rs = avgGain / avgLoss
                preCalculatedRSI[i] = 100 - (100 / (1 + rs))
            }
        }

        return preCalculatedRSI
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
