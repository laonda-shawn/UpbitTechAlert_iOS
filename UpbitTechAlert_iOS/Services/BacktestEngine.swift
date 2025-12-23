//
//  BacktestEngine.swift
//  UpbitTechAlert
//
//  백테스트 실행 엔진
//

import Foundation

/// 포지션 상태 (다단계 매수 지원)
struct Position {
    let buyIndex: Int
    let buyDate: Date
    var buyPrice: Double         // 평균 매수가
    var quantity: Double         // 총 수량
    var investedAmount: Double   // 총 투자금
    var buyFee: Double           // 총 수수료
    var buyReason: String        // 마지막 매수 사유
    let buyTimestamp: Int64      // 최초 매수 시점 캔들 timestamp

    /// 부분 매수 추가 (다단계 매수용)
    mutating func addPartialBuy(price: Double, quantity: Double, amount: Double, fee: Double, reason: String) {
        let totalQuantity = self.quantity + quantity

        // 평균 매수가 계산
        let existingValue = self.buyPrice * self.quantity
        let newValue = price * quantity
        self.buyPrice = (existingValue + newValue) / totalQuantity

        self.quantity = totalQuantity
        self.investedAmount += amount
        self.buyFee += fee
        self.buyReason = reason
    }
}

/// 백테스트 엔진
class BacktestEngine {

    private let config: BacktestConfig
    private var candles: [Candle] = []
    private var trades: [Trade] = []
    private var currentPosition: Position?
    private var currentCapital: Double
    private var cumulativeProfit: Double = 0

    private var isCancelled = false

    // 다음 캔들에서 실행할 대기 신호 (실제 거래와 동일하게 다음 캔들 시가로 매매)
    private var pendingBuySignal: String? = nil
    private var pendingSellSignal: String? = nil

    // 실시간 패턴 분석용 중복 제거 (자동매매와 동일)
    private var checkCount: Int = 0
    private var recentBuyPatterns: [(name: String, checkCount: Int)] = []
    private var recentSellPatterns: [(name: String, checkCount: Int)] = []
    private var lastSellTimestamp: Int64 = 0  // 마지막 매도 시점 (매수 패턴 검증용)
    private var executedRSILevelIds: Set<UUID> = []  // 실행된 다단계 RSI 레벨 ID
    private var executedPriceDropBuyCount: Int = 0   // 실행된 급락 다단계 매수 횟수

    // RSI 사전 계산 캐시 (성능 최적화)
    private var preCalculatedRSI: [Double?] = []

    // 일봉 MA 조건용 데이터
    private var dailyCandles: [Candle] = []
    private var dailyMAValues: [Date: Double] = [:]  // 날짜별 MA 값
    private var candleDateMap: [Int64: Date] = [:]  // 캔들 타임스탬프 → 날짜(startOfDay) 매핑 (성능 최적화)

    init(config: BacktestConfig) {
        self.config = config
        self.currentCapital = config.initialCapital
    }

    /// 백테스트 취소
    func cancel() {
        isCancelled = true
    }

    /// 미리 로드된 캔들로 백테스트 실행 (최적화용)
    /// - Parameters:
    ///   - candles: 캔들 데이터
    ///   - preCalculatedRSI: 외부에서 미리 계산된 RSI (nil이면 내부에서 계산)
    ///   - preCalculatedDailyMA: 외부에서 미리 계산된 일봉 MA (nil이면 내부에서 로드/계산)
    ///   - preCalculatedCandleDates: 외부에서 미리 계산된 캔들 날짜 (nil이면 내부에서 계산)
    func runWithCandles(candles: [Candle], preCalculatedRSI: [Double?]? = nil, preCalculatedDailyMA: [Date: Double]? = nil, preCalculatedCandleDates: [Int64: Date]? = nil) async throws -> BacktestResult {
        let startTime = Date()
        isCancelled = false

        self.candles = candles

        guard candles.count >= 50 else {
            throw BacktestError.insufficientData(required: 50, actual: candles.count)
        }

        // RSI 사전 계산 (외부 주입 또는 내부 계산)
        if let rsi = preCalculatedRSI {
            self.preCalculatedRSI = rsi
        } else {
            preCalculateRSI()
        }

        // 일봉 MA 사전 계산 (외부 주입 또는 내부 로드/계산)
        if let dailyMA = preCalculatedDailyMA {
            self.dailyMAValues = dailyMA
        } else if config.dailyMACondition.isEnabled {
            try await loadDailyCandles()
        }

        // 캔들 날짜 사전 계산 (외부 주입 또는 내부 계산 - MA 조건 체크 성능 최적화)
        if let candleDates = preCalculatedCandleDates {
            self.candleDateMap = candleDates
        } else if config.dailyMACondition.isEnabled {
            preCalculateCandleDates()
        }

        // 캔들 순회하며 매매 시뮬레이션
        pendingBuySignal = nil
        pendingSellSignal = nil
        checkCount = 0
        recentBuyPatterns = []
        recentSellPatterns = []
        lastSellTimestamp = 0
        executedRSILevelIds = []
        executedPriceDropBuyCount = 0

        for i in 0..<candles.count {
            guard !isCancelled else {
                throw BacktestError.cancelled
            }

            checkCount += 1
            let currentCandle = candles[i]

            // 1. 이전 캔들에서 발생한 매수 신호 실행
            if let pendingBuy = pendingBuySignal {
                let isMultiLevelRSIBuy = pendingBuy.hasPrefix("다단계RSI|")
                let isPriceDropMultiLevel = pendingBuy.hasPrefix("급락다단계|")
                if currentPosition == nil || isMultiLevelRSIBuy || isPriceDropMultiLevel {
                    executeBuy(at: i, candle: currentCandle, reason: pendingBuy, useOpenPrice: true)
                }
                pendingBuySignal = nil
            }

            // 2. 이전 캔들에서 발생한 매도 신호 실행
            if let pendingSell = pendingSellSignal {
                executeSell(at: i, candle: currentCandle, reason: pendingSell, useOpenPrice: true)
                pendingSellSignal = nil
            }

            let hasUnexecutedRSILevels = config.useMultiLevelRSIBuy &&
                !config.rsiBuyLevels.isEmpty &&
                config.rsiBuyLevels.contains { !executedRSILevelIds.contains($0.id) }

            // 급락 다단계 매수 가능 여부 (최대 2회 = 1차 + 추가 1회)
            let hasPriceDropMultiLevelBuy = config.usePriceDropMultiLevel &&
                config.useBuyPriceDrop &&
                executedPriceDropBuyCount < 2

            // 3. 현재 캔들에서 신호 감지
            if currentPosition == nil && pendingBuySignal == nil {
                if let buySignal = checkBuyConditionAt(index: i, currentCandle: currentCandle) {
                    pendingBuySignal = buySignal
                }
            } else if currentPosition != nil {
                if pendingSellSignal == nil {
                    if let sellSignal = checkSellConditionAt(index: i, currentCandle: currentCandle) {
                        pendingSellSignal = sellSignal
                    }
                }

                // 다단계 RSI 추가 매수
                if hasUnexecutedRSILevels && pendingBuySignal == nil && pendingSellSignal == nil {
                    if let buySignal = checkBuyConditionAt(index: i, currentCandle: currentCandle) {
                        pendingBuySignal = buySignal
                    }
                }

                // 급락 다단계 추가 매수
                if hasPriceDropMultiLevelBuy && pendingBuySignal == nil && pendingSellSignal == nil {
                    if let buySignal = checkPriceDropMultiLevelBuy(index: i, currentCandle: currentCandle) {
                        pendingBuySignal = buySignal
                    }
                }
            }
        }

        // 마지막 포지션 강제 청산
        if currentPosition != nil {
            let lastCandle = candles[candles.count - 1]
            executeSell(at: candles.count - 1, candle: lastCandle, reason: "기간 종료", useOpenPrice: false)
        }

        let analysisTime = Date().timeIntervalSince(startTime)

        var result = BacktestResult(
            id: UUID(),
            config: config,
            trades: trades,
            analysisTime: analysisTime,
            createdAt: Date()
        )
        result.candles = candles

        return result
    }

    /// 백테스트 실행
    func run(progressHandler: ((Double, String) -> Void)? = nil) async throws -> BacktestResult {
        let startTime = Date()
        isCancelled = false

        // 1. 데이터 로드 (30%)
        progressHandler?(0.05, "캔들 데이터 로딩 중...")

        candles = try await HistoricalDataService.shared.fetchHistoricalCandles(
            market: config.ticker,
            timeframe: config.timeframe,
            startDate: config.startDate,
            endDate: config.endDate,
            progressHandler: { progress in
                progressHandler?(progress * 0.3, "캔들 데이터 로딩 중... \(Int(progress * 100))%")
            }
        )

        guard !isCancelled else {
            throw BacktestError.cancelled
        }

        guard candles.count >= 50 else {
            throw BacktestError.insufficientData(required: 50, actual: candles.count)
        }

        guard !isCancelled else {
            throw BacktestError.cancelled
        }

        // 일봉 MA 조건이 활성화된 경우 일봉 데이터 로드
        if config.dailyMACondition.isEnabled {
            progressHandler?(0.25, "일봉 MA 계산 중...")
            try await loadDailyCandles()
        }

        // RSI 사전 계산 (성능 최적화)
        preCalculateRSI()

        progressHandler?(0.3, "백테스트 실행 중...")

        // 2. 캔들 순회하며 매매 시뮬레이션 (실시간 패턴 분석 - 자동매매와 동일)
        // 실제 거래와 동일하게: 신호 감지 → 다음 캔들 시가로 실행
        let totalCandles = candles.count
        pendingBuySignal = nil
        pendingSellSignal = nil

        // 실시간 패턴 분석용 변수 초기화 (자동매매와 동일)
        checkCount = 0
        recentBuyPatterns = []
        recentSellPatterns = []
        lastSellTimestamp = 0
        executedRSILevelIds = []
        executedPriceDropBuyCount = 0

        for i in 0..<candles.count {
            guard !isCancelled else {
                throw BacktestError.cancelled
            }

            // 자동매매와 동일하게 매 캔들마다 checkCount 증가
            checkCount += 1

            if i % 50 == 0 {
                let progress = 0.3 + (Double(i) / Double(totalCandles)) * 0.7
                progressHandler?(progress, "백테스트 실행 중... \(trades.count)건 거래")
            }

            let currentCandle = candles[i]

            // 1. 이전 캔들에서 발생한 매수 신호 실행 (현재 캔들의 시가로)
            if let pendingBuy = pendingBuySignal {
                // 다단계 RSI/급락은 포지션이 있어도 추가 매수 허용
                let isMultiLevelRSIBuy = pendingBuy.hasPrefix("다단계RSI|")
                let isPriceDropMultiLevel = pendingBuy.hasPrefix("급락다단계|")
                if currentPosition == nil || isMultiLevelRSIBuy || isPriceDropMultiLevel {
                    executeBuy(at: i, candle: currentCandle, reason: pendingBuy, useOpenPrice: true)
                }
                pendingBuySignal = nil
            }

            // 2. 이전 캔들에서 발생한 매도 신호 실행 (현재 캔들의 시가로)
            if let pendingSell = pendingSellSignal {
                executeSell(at: i, candle: currentCandle, reason: pendingSell, useOpenPrice: true)
                pendingSellSignal = nil
            }

            // 다단계 RSI 추가 매수 가능 여부 확인
            let hasUnexecutedRSILevels = config.useMultiLevelRSIBuy &&
                !config.rsiBuyLevels.isEmpty &&
                config.rsiBuyLevels.contains { !executedRSILevelIds.contains($0.id) }

            // 급락 다단계 매수 가능 여부 (최대 2회 = 1차 + 추가 1회)
            let hasPriceDropMultiLevelBuy = config.usePriceDropMultiLevel &&
                config.useBuyPriceDrop &&
                executedPriceDropBuyCount < 2

            // 3. 현재 캔들에서 신호 감지 → 다음 캔들에서 실행
            if currentPosition == nil && pendingBuySignal == nil {
                // 포지션 없음 → 해당 캔들에서 매수 조건 확인
                if let buySignal = checkBuyConditionAt(index: i, currentCandle: currentCandle) {
                    pendingBuySignal = buySignal  // 다음 캔들에서 실행
                }
            } else if currentPosition != nil {
                // 포지션 있음 → 매도 조건 확인
                if pendingSellSignal == nil {
                    if let sellSignal = checkSellConditionAt(index: i, currentCandle: currentCandle) {
                        pendingSellSignal = sellSignal  // 다음 캔들에서 실행
                    }
                }

                // 다단계 RSI: 포지션 있어도 미실행 레벨이 있으면 추가 매수 조건 확인
                if hasUnexecutedRSILevels && pendingBuySignal == nil && pendingSellSignal == nil {
                    if let buySignal = checkBuyConditionAt(index: i, currentCandle: currentCandle) {
                        pendingBuySignal = buySignal
                    }
                }

                // 급락 다단계 추가 매수
                if hasPriceDropMultiLevelBuy && pendingBuySignal == nil && pendingSellSignal == nil {
                    if let buySignal = checkPriceDropMultiLevelBuy(index: i, currentCandle: currentCandle) {
                        pendingBuySignal = buySignal
                    }
                }
            }
        }

        // 4. 마지막 캔들에서 발생한 신호는 실행 불가 (다음 캔들이 없음)
        // pendingBuySignal, pendingSellSignal은 무시됨

        // 5. 마지막 포지션 강제 청산 (기간 종료 - 마지막 캔들 종가로)
        if currentPosition != nil {
            let lastCandle = candles[candles.count - 1]
            executeSell(at: candles.count - 1, candle: lastCandle, reason: "기간 종료", useOpenPrice: false)
        }

        progressHandler?(1.0, "완료")

        // 6. 결과 생성 (캔들 데이터 포함)
        let analysisTime = Date().timeIntervalSince(startTime)

        var result = BacktestResult(
            id: UUID(),
            config: config,
            trades: trades,
            analysisTime: analysisTime,
            createdAt: Date()
        )
        result.candles = candles  // 차트 표시용 캔들 데이터

        return result
    }

    // MARK: - 매수 조건 확인 (실시간 패턴 분석 - 자동매매와 동일)

    private func checkBuyConditionAt(index: Int, currentCandle: Candle) -> String? {
        // 0. 일봉 MA 조건 먼저 체크 (AND 필터 - 불충족 시 매수 안함)
        if !checkDailyMACondition(at: currentCandle.timestamp, price: currentCandle.tradePrice) {
            return nil
        }

        // 1. 차트 패턴 매수 - 패턴이 있을 때만 실행 (성능 최적화)
        if !config.buyPatterns.isEmpty {
            let lookbackPeriod = config.effectiveLookbackPeriod
            let windowSize = lookbackPeriod
            let stepSize = max(1, windowSize / 4)  // 25%씩 이동 (자동매매와 동일)

            // 현재 인덱스까지의 캔들만 사용 (미래 데이터 참조 방지)
            let availableCandles = Array(candles[0...index])

            var windowStart = max(0, availableCandles.count - windowSize)
            while windowStart + windowSize <= availableCandles.count {
                let windowEnd = min(windowStart + windowSize, availableCandles.count)
                let windowCandles = Array(availableCandles[windowStart..<windowEnd])

                for subType in config.buyPatterns {
                    if let detected = detectPattern(candles: windowCandles, subType: subType) {
                        if detected.confidence >= config.buyMinConfidence &&
                           detected.subType == subType.displayName {

                            // 방향 검증: 매수는 bullish 패턴만 허용
                            guard detected.direction == .bullish else {
                                continue
                            }

                            // 넥라인 돌파 확인: 이중바닥은 넥라인 상향 돌파 시에만 매수
                            guard ChartPatternDetector.checkBreakout(candles: windowCandles, pattern: detected) else {
                                continue
                            }

                            // 패턴 시작 캔들의 timestamp 확인 (자동매매와 동일)
                            let patternStartIndex = windowStart + detected.formationStartIndex
                            let patternStartTimestamp = availableCandles[patternStartIndex].timestamp

                            // 패턴 시작이 마지막 매도 시점 이전이면 스킵 (매도 전 존재한 패턴)
                            if patternStartTimestamp < lastSellTimestamp {
                                continue
                            }

                            // 중복 체크 (자동매매와 동일)
                            if isBuyPatternDuplicate(subType.displayName) {
                                continue
                            }
                            recordBuyPattern(subType.displayName)
                            return "\(detected.subType) (\(Int(detected.confidence * 100))%)"
                        }
                    }
                }

                windowStart += stepSize
            }
        }

        // 2. 볼린저 하단 - 활성화된 경우만 배열 생성 (성능 최적화)
        if config.useBuyBollingerLower {
            let lookbackPeriod = config.effectiveLookbackPeriod
            let indicatorWindowStart = max(0, index - lookbackPeriod)
            let indicatorCandles = Array(candles[indicatorWindowStart...index])
            if let bands = IndicatorCalculator.calculateBollingerBands(candles: indicatorCandles, period: 20) {
                if currentCandle.tradePrice <= bands.lower {
                    return "볼린저 하단"
                }
            }
        }

        // 3. RSI 기준 이하 (단일) - 사전 계산된 RSI 사용 (배열 복사 불필요)
        if config.useBuyRSI {
            if let rsi = preCalculatedRSI[index] {
                if rsi <= config.rsiBuyThreshold {
                    return "RSI \(Int(rsi))"
                }
            }
        }

        // 4. 다단계 RSI 매수 - 사전 계산된 RSI 사용 (배열 복사 불필요)
        if config.useMultiLevelRSIBuy && !config.rsiBuyLevels.isEmpty {
            if let rsi = preCalculatedRSI[index] {
                // RSI 임계값이 낮은 순으로 정렬 (20 → 25 → 30)
                let sortedLevels = config.rsiBuyLevels.sorted { $0.rsiThreshold < $1.rsiThreshold }

                for level in sortedLevels {
                    // 이미 실행된 레벨은 스킵
                    guard !executedRSILevelIds.contains(level.id) else { continue }

                    if rsi <= level.rsiThreshold {
                        // 레벨 ID를 반환값에 포함 (executeBuy에서 파싱)
                        return "다단계RSI|\(level.id.uuidString)|\(Int(rsi))|\(Int(level.rsiThreshold))|\(level.investmentRatio)"
                    }
                }
            }
        }

        // 5. 급락 감지 매수 (미래 데이터 참조 없이 현재 캔들에서 급락 확인)
        if config.useBuyPriceDrop && config.priceDropBuyConfig.isEnabled {
            if let dropPercent = checkPriceDropAt(index: index, currentCandle: currentCandle) {
                if dropPercent <= config.priceDropBuyConfig.threshold {
                    // 다단계 매수 모드인 경우
                    if config.usePriceDropMultiLevel {
                        let ratio = config.priceDropFirstBuyRatio
                        return "급락다단계|1|\(String(format: "%.1f", dropPercent))|\(ratio)"
                    } else {
                        return "급락 \(String(format: "%.1f", dropPercent))%"
                    }
                }
            }
        }

        return nil
    }

    /// 급락 감지 (미래 데이터 참조 없이)
    private func checkPriceDropAt(index: Int, currentCandle: Candle) -> Double? {
        let priceDropConfig = config.priceDropBuyConfig

        let basePrice: Double
        switch priceDropConfig.detectionType {
        case .previousClose:
            // 이전 캔들 종가 대비
            guard index > 0 else { return nil }
            basePrice = candles[index - 1].tradePrice
        case .currentOpen:
            // 현재 캔들 시가 대비
            basePrice = currentCandle.openingPrice
        case .nCandlesAgo:
            // N캔들 전 종가 대비
            let nPeriod = priceDropConfig.nCandlePeriod
            guard index >= nPeriod else { return nil }
            basePrice = candles[index - nPeriod].tradePrice
        case .recentHigh:
            // 최근 N캔들 중 최고가 대비
            let lookback = priceDropConfig.highLookbackPeriod
            guard index >= lookback else { return nil }

            var highPrice = candles[index - lookback].highPrice
            for i in (index - lookback + 1)..<index {
                highPrice = max(highPrice, candles[i].highPrice)
            }
            basePrice = highPrice
        }

        guard basePrice > 0 else { return nil }

        let changePercent = ((currentCandle.tradePrice - basePrice) / basePrice) * 100
        return changePercent
    }

    /// 급락 다단계 매수 조건 확인 (포지션 보유 중 추가 매수)
    private func checkPriceDropMultiLevelBuy(index: Int, currentCandle: Candle) -> String? {
        guard let position = currentPosition else { return nil }
        guard executedPriceDropBuyCount < 2 else { return nil }

        // 아직 1차 매수 안 했으면 checkBuyConditionAt에서 처리
        guard executedPriceDropBuyCount >= 1 else { return nil }

        switch config.priceDropAdditionalBuyType {
        case .sameCondition:
            // 동일 조건 재충족: 같은 급락 조건이 다시 충족되면 추가 매수
            if let dropPercent = checkPriceDropAt(index: index, currentCandle: currentCandle) {
                if dropPercent <= config.priceDropBuyConfig.threshold {
                    let ratio = config.priceDropSecondBuyRatio
                    return "급락다단계|\(executedPriceDropBuyCount + 1)|\(String(format: "%.1f", dropPercent))|\(ratio)"
                }
            }

        case .additionalDrop:
            // 추가 하락: 평균 매수가 대비 N% 추가 하락 시 추가 매수
            let avgBuyPrice = position.buyPrice
            let currentPrice = currentCandle.tradePrice
            let dropFromAvg = ((currentPrice - avgBuyPrice) / avgBuyPrice) * 100

            // 추가 하락 임계값 (음수, 예: -3%)
            let threshold = -config.priceDropAdditionalDropThreshold
            if dropFromAvg <= threshold {
                let ratio = config.priceDropSecondBuyRatio
                return "급락다단계|\(executedPriceDropBuyCount + 1)|\(String(format: "%.1f", dropFromAvg))|\(ratio)"
            }
        }

        return nil
    }

    // MARK: - 매도 조건 확인 (실시간 패턴 분석 - 자동매매와 동일)

    private func checkSellConditionAt(index: Int, currentCandle: Candle) -> String? {
        // 1. 차트 패턴 매도 - 패턴이 있을 때만 실행 (성능 최적화)
        if !config.sellPatterns.isEmpty {
            let lookbackPeriod = config.effectiveLookbackPeriod
            let windowSize = lookbackPeriod
            let stepSize = max(1, windowSize / 4)  // 25%씩 이동 (자동매매와 동일)

            // 현재 인덱스까지의 캔들만 사용 (미래 데이터 참조 방지)
            let availableCandles = Array(candles[0...index])

            var windowStart = max(0, availableCandles.count - windowSize)
            while windowStart + windowSize <= availableCandles.count {
                let windowEnd = min(windowStart + windowSize, availableCandles.count)
                let windowCandles = Array(availableCandles[windowStart..<windowEnd])

                for subType in config.sellPatterns {
                    if let detected = detectPattern(candles: windowCandles, subType: subType) {
                        if detected.confidence >= config.sellMinConfidence &&
                           detected.subType == subType.displayName {

                            // 방향 검증: 매도는 bearish 패턴만 허용
                            guard detected.direction == .bearish else {
                                continue
                            }

                            // 넥라인 돌파 확인: 이중천장은 넥라인 하향 돌파 시에만 매도
                            guard ChartPatternDetector.checkBreakout(candles: windowCandles, pattern: detected) else {
                                continue
                            }

                            // 패턴 시작 캔들의 timestamp 확인 (자동매매와 동일)
                            let patternStartIndex = windowStart + detected.formationStartIndex
                            let patternStartTimestamp = availableCandles[patternStartIndex].timestamp

                            // 패턴 시작이 매수 시점 이전이면 스킵 (매수 전 존재한 패턴)
                            if patternStartTimestamp < (currentPosition?.buyTimestamp ?? 0) {
                                continue
                            }

                            // 중복 체크 (자동매매와 동일)
                            if isSellPatternDuplicate(subType.displayName) {
                                continue
                            }
                            recordSellPattern(subType.displayName)
                            return "\(detected.subType) (\(Int(detected.confidence * 100))%)"
                        }
                    }
                }

                windowStart += stepSize
            }
        }

        // 2. 볼린저 상단 - 활성화된 경우만 배열 생성 (성능 최적화)
        if config.useBollingerUpper {
            let lookbackPeriod = config.effectiveLookbackPeriod
            let indicatorWindowStart = max(0, index - lookbackPeriod)
            let indicatorCandles = Array(candles[indicatorWindowStart...index])
            if let bands = IndicatorCalculator.calculateBollingerBands(candles: indicatorCandles, period: 20) {
                if currentCandle.tradePrice >= bands.upper {
                    return "볼린저 상단"
                }
            }
        }

        // 3. 볼린저 중단 - 활성화된 경우만 배열 생성 (성능 최적화)
        if config.useBollingerMiddle {
            let lookbackPeriod = config.effectiveLookbackPeriod
            let indicatorWindowStart = max(0, index - lookbackPeriod)
            let indicatorCandles = Array(candles[indicatorWindowStart...index])
            if let bands = IndicatorCalculator.calculateBollingerBands(candles: indicatorCandles, period: 20) {
                if currentCandle.tradePrice >= bands.middle {
                    return "볼린저 중단"
                }
            }
        }

        // 4. RSI 기준 초과 - 사전 계산된 RSI 사용 (배열 복사 불필요)
        if config.useRSI {
            if let rsi = preCalculatedRSI[index] {
                if rsi >= config.rsiSellThreshold {
                    return "RSI \(Int(rsi))"
                }
            }
        }

        // 5. 목표 수익률 달성 (매도 수수료 반영)
        if config.useTargetProfit, let position = currentPosition {
            let currentPrice = currentCandle.tradePrice
            // 매도 시 수수료를 반영한 실제 수익률 계산 (자동매매와 동일)
            let sellValue = position.quantity * currentPrice
            let sellFee = sellValue * upbitFeeRate
            let netProfit = sellValue - sellFee - position.investedAmount
            let profitPercent = (netProfit / position.investedAmount) * 100

            if profitPercent >= config.targetProfitPercent {
                return "목표수익 \(String(format: "%.1f", profitPercent))%"
            }
        }

        return nil
    }

    // MARK: - RSI 사전 계산 (성능 최적화)

    private func preCalculateRSI() {
        preCalculatedRSI = Array(repeating: nil, count: candles.count)

        guard candles.count >= 14 else { return }

        for i in 14..<candles.count {
            let windowStart = max(0, i - 50)
            let windowCandles = Array(candles[windowStart...i])
            preCalculatedRSI[i] = IndicatorCalculator.calculateRSI(candles: windowCandles, period: 14)
        }
    }

    // MARK: - 패턴 중복 제거 (자동매매와 동일)

    private func isBuyPatternDuplicate(_ patternName: String) -> Bool {
        return recentBuyPatterns.contains { $0.name == patternName && (checkCount - $0.checkCount) <= 5 }
    }

    private func recordBuyPattern(_ patternName: String) {
        recentBuyPatterns.append((name: patternName, checkCount: checkCount))
        // 오래된 패턴 정리 (10회 이상 지난 것)
        recentBuyPatterns.removeAll { (checkCount - $0.checkCount) > 10 }
    }

    private func isSellPatternDuplicate(_ patternName: String) -> Bool {
        return recentSellPatterns.contains { $0.name == patternName && (checkCount - $0.checkCount) <= 5 }
    }

    private func recordSellPattern(_ patternName: String) {
        recentSellPatterns.append((name: patternName, checkCount: checkCount))
        // 오래된 패턴 정리 (10회 이상 지난 것)
        recentSellPatterns.removeAll { (checkCount - $0.checkCount) > 10 }
    }

    // MARK: - 패턴 감지

    private func detectPattern(candles: [Candle], subType: PatternCondition.PatternSubType) -> DetectedPattern? {
        let patternType = subType.patternType
        let triangleType = subType.triangleType
        let hsType = subType.hsType
        let dtbType = subType.dtbType

        return ChartPatternDetector.detectPattern(
            candles: candles,
            patternType: patternType,
            triangleType: triangleType,
            hsType: hsType,
            dtbType: dtbType,
            lookbackPeriod: candles.count
        )
    }

    // MARK: - 매수 실행

    private func executeBuy(at index: Int, candle: Candle, reason: String, useOpenPrice: Bool = false) {
        // 다단계 RSI 매수 처리
        let isMultiLevelRSI = reason.hasPrefix("다단계RSI|")
        // 급락 다단계 매수 처리
        let isPriceDropMultiLevel = reason.hasPrefix("급락다단계|")
        var investRatio: Double = 1.0
        var levelId: UUID? = nil
        var displayReason = reason

        if isMultiLevelRSI {
            // 신호 형식: "다단계RSI|{levelId}|{rsi}|{threshold}|{ratio}"
            let components = reason.split(separator: "|")
            if components.count >= 5,
               let uuid = UUID(uuidString: String(components[1])),
               let rsi = Int(components[2]),
               let threshold = Int(components[3]),
               let ratio = Double(components[4]) {
                levelId = uuid
                investRatio = ratio
                displayReason = "다단계RSI \(rsi) (≤\(threshold), \(Int(ratio * 100))%)"
            }
        } else if isPriceDropMultiLevel {
            // 신호 형식: "급락다단계|{buyCount}|{dropPercent}|{ratio}"
            let components = reason.split(separator: "|")
            if components.count >= 4,
               let buyCount = Int(components[1]),
               let ratio = Double(components[3]) {
                let dropPercent = String(components[2])
                investRatio = ratio
                displayReason = "급락다단계 \(buyCount)차 (\(dropPercent)%, \(Int(ratio * 100))%)"
            }
        }

        // 투자금 계산 (단리/복리에 따라 다름) - 자동매매와 동일한 로직
        let baseInvestAmount: Double
        switch config.reinvestmentType {
        case .simple:
            // 단리: 최대 투자금 - 손실만 반영 (수익은 재투자 안함)
            baseInvestAmount = config.initialCapital + min(0, cumulativeProfit)
        case .compound:
            // 복리: 초기 투자금 + 누적 손익 (수익/손실 모두 반영)
            baseInvestAmount = config.initialCapital + cumulativeProfit
        }

        // 실제 투자금 = 기본 투자금 × 비율 (AutoTradingEngine과 동일)
        let investAmount = baseInvestAmount * investRatio

        // 레벨 ID 먼저 기록 (재시도 방지 - 최소 투자금 미달 시에도 기록)
        if let id = levelId {
            executedRSILevelIds.insert(id)
        }

        // 최소 투자금 체크 (5000원 미만이면 거래 불가 - AutoTradingEngine과 동일)
        guard investAmount >= 5000 else { return }

        // 실제 거래와 동일하게: 다음 캔들 시가로 매수
        let buyPrice = useOpenPrice ? candle.openingPrice : candle.tradePrice
        let buyFee = investAmount * upbitFeeRate       // 매수 수수료
        let actualBuyAmount = investAmount - buyFee    // 실제 매수 가능 금액
        let quantity = actualBuyAmount / buyPrice      // 수수료 차감 후 수량

        // 기존 포지션이 있으면 추가 매수 (다단계 RSI 또는 급락 다단계)
        if isMultiLevelRSI, var existingPosition = currentPosition {
            existingPosition.addPartialBuy(
                price: buyPrice,
                quantity: quantity,
                amount: investAmount,
                fee: buyFee,
                reason: displayReason
            )
            currentPosition = existingPosition
        } else if isPriceDropMultiLevel, var existingPosition = currentPosition {
            // 급락 다단계 추가 매수
            existingPosition.addPartialBuy(
                price: buyPrice,
                quantity: quantity,
                amount: investAmount,
                fee: buyFee,
                reason: displayReason
            )
            currentPosition = existingPosition
            executedPriceDropBuyCount += 1
        } else if isPriceDropMultiLevel {
            // 급락 다단계 1차 매수 (신규 포지션)
            currentPosition = Position(
                buyIndex: index,
                buyDate: candle.candleDate,
                buyPrice: buyPrice,
                quantity: quantity,
                investedAmount: investAmount,
                buyFee: buyFee,
                buyReason: displayReason,
                buyTimestamp: candle.timestamp
            )
            executedPriceDropBuyCount = 1
        } else {
            // 신규 포지션 생성
            currentPosition = Position(
                buyIndex: index,
                buyDate: candle.candleDate,
                buyPrice: buyPrice,
                quantity: quantity,
                investedAmount: investAmount,
                buyFee: buyFee,
                buyReason: displayReason,
                buyTimestamp: candle.timestamp
            )
        }
    }

    // MARK: - 매도 실행

    private func executeSell(at index: Int, candle: Candle, reason: String, useOpenPrice: Bool = false) {
        guard let position = currentPosition else { return }

        // 실제 거래와 동일하게: 다음 캔들 시가로 매도
        let sellPrice = useOpenPrice ? candle.openingPrice : candle.tradePrice
        let sellDate = candle.candleDate

        let trade = Trade(
            buyIndex: position.buyIndex,
            sellIndex: index,
            buyDate: position.buyDate,
            sellDate: sellDate,
            buyPrice: position.buyPrice,
            sellPrice: sellPrice,
            quantity: position.quantity,
            investedAmount: position.investedAmount,
            buyFee: position.buyFee,
            buyReason: position.buyReason,
            sellReason: reason
        )

        trades.append(trade)
        cumulativeProfit += trade.profit
        currentPosition = nil

        // 마지막 매도 시점 기록 (다음 매수 패턴 검증용)
        lastSellTimestamp = candle.timestamp

        // 다단계 RSI 레벨 초기화 (다음 사이클에서 다시 매수 가능)
        executedRSILevelIds.removeAll()

        // 급락 다단계 매수 횟수 초기화
        executedPriceDropBuyCount = 0
    }

    // MARK: - 일봉 MA 조건

    /// 일봉 데이터 로드
    private func loadDailyCandles() async throws {
        guard config.dailyMACondition.isEnabled,
              let maPeriod = config.dailyMACondition.maPeriod else {
            return
        }

        // MA 계산에 필요한 추가 기간 포함하여 로드
        let extendedStartDate = Calendar.current.date(
            byAdding: .day, value: -(maPeriod + 10), to: config.startDate
        ) ?? config.startDate

        dailyCandles = try await HistoricalDataService.shared.fetchHistoricalCandles(
            market: config.ticker,
            timeframe: .oneDay,
            startDate: extendedStartDate,
            endDate: config.endDate,
            progressHandler: nil
        )

        calculateDailyMA()
    }

    /// 일봉 MA 사전 계산
    private func calculateDailyMA() {
        guard let period = config.dailyMACondition.maPeriod else { return }
        guard dailyCandles.count >= period else { return }

        dailyMAValues = [:]
        let calendar = Calendar.current

        for i in (period - 1)..<dailyCandles.count {
            let candle = dailyCandles[i]
            let prices = dailyCandles[(i - period + 1)...i].map { $0.tradePrice }
            let ma = prices.reduce(0, +) / Double(period)

            // 날짜만 추출 (시간 제외) - timestamp는 밀리초 단위 Int64
            let candleDate = Date(timeIntervalSince1970: Double(candle.timestamp) / 1000)
            let dateOnly = calendar.startOfDay(for: candleDate)
            dailyMAValues[dateOnly] = ma
        }
    }

    /// 캔들 날짜 사전 계산 (MA 조건 체크 성능 최적화)
    private func preCalculateCandleDates() {
        candleDateMap = [:]
        let calendar = Calendar.current

        for candle in candles {
            let candleDate = Date(timeIntervalSince1970: Double(candle.timestamp) / 1000)
            let dateOnly = calendar.startOfDay(for: candleDate)
            candleDateMap[candle.timestamp] = dateOnly
        }
    }

    /// 일봉 MA 조건 체크
    /// - Parameters:
    ///   - timestamp: 체크할 캔들의 타임스탬프 (밀리초)
    ///   - price: 캔들의 종가
    /// - Returns: MA 조건 충족 여부 (비활성화 시 항상 true)
    private func checkDailyMACondition(at timestamp: Int64, price: Double) -> Bool {
        guard config.dailyMACondition.isEnabled else { return true }

        // 사전 계산된 날짜 사용 (없으면 계산 - fallback)
        let dateOnly: Date
        if let cached = candleDateMap[timestamp] {
            dateOnly = cached
        } else {
            let calendar = Calendar.current
            let candleDate = Date(timeIntervalSince1970: Double(timestamp) / 1000)
            dateOnly = calendar.startOfDay(for: candleDate)
        }

        // 해당 날짜의 MA 값이 없으면 (데이터 부족) 조건 불충족
        guard let ma = dailyMAValues[dateOnly] else { return false }

        return config.dailyMACondition.isAbove ? (price >= ma) : (price <= ma)
    }
}

// MARK: - 에러 정의

enum BacktestError: LocalizedError {
    case insufficientData(required: Int, actual: Int)
    case cancelled
    case noConditions

    var errorDescription: String? {
        switch self {
        case .insufficientData(let required, let actual):
            return "데이터가 부족합니다. 최소 \(required)개 필요, 현재 \(actual)개"
        case .cancelled:
            return "백테스트가 취소되었습니다."
        case .noConditions:
            return "매수 또는 매도 조건을 설정해주세요."
        }
    }
}

