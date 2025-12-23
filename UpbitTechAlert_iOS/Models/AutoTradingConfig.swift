//
//  AutoTradingConfig.swift
//  UpbitTechAlert
//
//  자동매매 설정 모델
//

import Foundation

/// RSI 다단계 매수 레벨
struct RSIBuyLevel: Codable, Equatable, Identifiable, Hashable {
    let id: UUID
    var rsiThreshold: Double      // RSI 임계값 (예: 30, 25, 20)
    var investmentRatio: Double   // 투자 비율 (0.0~1.0, 예: 0.2 = 20%)

    init(id: UUID = UUID(), rsiThreshold: Double = 30, investmentRatio: Double = 0.2) {
        self.id = id
        self.rsiThreshold = rsiThreshold
        self.investmentRatio = investmentRatio
    }
}

/// 자동매매 투자 방식
enum AutoTradingReinvestmentType: String, Codable, CaseIterable {
    case simple = "단리"      // 최대 투자금 (min(잔고, 설정금액))
    case compound = "복리"    // 전체 잔고 투자

    var displayName: String { rawValue }
}

/// 자동매매 설정 (BacktestConfig 기반)
struct AutoTradingConfig: Codable, Equatable, Identifiable {
    let id: UUID
    var name: String                    // 태스크 이름
    var ticker: String                  // 마켓 코드 (예: KRW-BTC)
    var timeframe: Timeframe            // 시간대
    var investAmount: Double            // 투자금액 (KRW) - 단리: 최대 투자금, 복리: 초기 투자금
    var reinvestmentType: AutoTradingReinvestmentType  // 투자 방식

    // MARK: - 매수 조건 (OR 조건)
    var buyPatterns: Set<PatternCondition.PatternSubType>
    var buyMinConfidence: Double        // 매수 패턴 최소 신뢰도
    var patternLookbackPeriod: Int?     // 패턴 분석 캔들 수 (nil이면 자동)
    var useBuyBollingerLower: Bool      // 볼린저 하단 매수
    var useBuyRSI: Bool                 // RSI 매수 (단일)
    var rsiBuyThreshold: Double         // RSI 매수 기준값 (단일)
    var useMultiLevelRSIBuy: Bool       // 다단계 RSI 매수 사용
    var rsiBuyLevels: [RSIBuyLevel]     // RSI 다단계 매수 레벨
    var useBuyPriceDrop: Bool           // 급락 감지 매수
    var priceDropBuyConfig: PriceDropConfig  // 급락 감지 설정

    // MARK: - 일봉 MA 매수 필터 (AND 조건)
    var dailyMACondition: DailyMAConditionType  // 일봉 MA 조건

    /// 실제 사용할 패턴 분석 캔들 수
    var effectiveLookbackPeriod: Int {
        patternLookbackPeriod ?? timeframe.optimalLookbackPeriod
    }

    // MARK: - 매도 조건 (OR 조건)
    var sellPatterns: Set<PatternCondition.PatternSubType>
    var sellMinConfidence: Double       // 매도 패턴 최소 신뢰도
    var useBollingerMiddle: Bool        // 볼린저 중단 매도
    var useBollingerUpper: Bool         // 볼린저 상단 매도
    var useRSI: Bool                    // RSI 매도
    var rsiSellThreshold: Double        // RSI 매도 기준값
    var useTargetProfit: Bool           // 목표 수익률 매도
    var targetProfitPercent: Double     // 목표 수익률 (%)

    // MARK: - Initializer

    init(
        id: UUID = UUID(),
        name: String = "새 자동매매",
        ticker: String = "KRW-BTC",
        timeframe: Timeframe = .tenMinutes,
        investAmount: Double = 100_000,
        reinvestmentType: AutoTradingReinvestmentType = .simple,
        buyPatterns: Set<PatternCondition.PatternSubType> = [],
        buyMinConfidence: Double = 0.6,
        patternLookbackPeriod: Int? = nil,
        useBuyBollingerLower: Bool = false,
        useBuyRSI: Bool = false,
        rsiBuyThreshold: Double = 30,
        useMultiLevelRSIBuy: Bool = false,
        rsiBuyLevels: [RSIBuyLevel] = [],
        useBuyPriceDrop: Bool = false,
        priceDropBuyConfig: PriceDropConfig = PriceDropConfig(),
        dailyMACondition: DailyMAConditionType = .disabled,
        sellPatterns: Set<PatternCondition.PatternSubType> = [],
        sellMinConfidence: Double = 0.6,
        useBollingerMiddle: Bool = false,
        useBollingerUpper: Bool = false,
        useRSI: Bool = false,
        rsiSellThreshold: Double = 70,
        useTargetProfit: Bool = true,
        targetProfitPercent: Double = 5.0
    ) {
        self.id = id
        self.name = name
        self.ticker = ticker
        self.timeframe = timeframe
        self.investAmount = investAmount
        self.reinvestmentType = reinvestmentType
        self.buyPatterns = buyPatterns
        self.buyMinConfidence = buyMinConfidence
        self.patternLookbackPeriod = patternLookbackPeriod
        self.useBuyBollingerLower = useBuyBollingerLower
        self.useBuyRSI = useBuyRSI
        self.rsiBuyThreshold = rsiBuyThreshold
        self.useMultiLevelRSIBuy = useMultiLevelRSIBuy
        self.rsiBuyLevels = rsiBuyLevels
        self.useBuyPriceDrop = useBuyPriceDrop
        self.priceDropBuyConfig = priceDropBuyConfig
        self.dailyMACondition = dailyMACondition
        self.sellPatterns = sellPatterns
        self.sellMinConfidence = sellMinConfidence
        self.useBollingerMiddle = useBollingerMiddle
        self.useBollingerUpper = useBollingerUpper
        self.useRSI = useRSI
        self.rsiSellThreshold = rsiSellThreshold
        self.useTargetProfit = useTargetProfit
        self.targetProfitPercent = targetProfitPercent
    }

    // MARK: - Computed Properties

    /// 매도 조건 요약
    var sellConditionSummary: String {
        var conditions: [String] = []

        if !sellPatterns.isEmpty {
            conditions.append("패턴(\(sellPatterns.count))")
        }
        if useBollingerMiddle {
            conditions.append("BB중단")
        }
        if useBollingerUpper {
            conditions.append("BB상단")
        }
        if useRSI {
            conditions.append("RSI≥\(Int(rsiSellThreshold))")
        }
        if useTargetProfit {
            conditions.append("수익률≥\(Int(targetProfitPercent))%")
        }

        return conditions.isEmpty ? "없음" : conditions.joined(separator: " | ")
    }

    /// 매도 조건이 설정되어 있는지
    var hasSellCondition: Bool {
        !sellPatterns.isEmpty || useBollingerMiddle || useBollingerUpper || useRSI || useTargetProfit
    }

    /// 매수 조건이 설정되어 있는지
    var hasBuyCondition: Bool {
        !buyPatterns.isEmpty || useBuyBollingerLower || useBuyRSI || (useMultiLevelRSIBuy && !rsiBuyLevels.isEmpty) || useBuyPriceDrop
    }

    /// 매수 조건 요약
    var buyConditionSummary: String {
        var conditions: [String] = []

        if !buyPatterns.isEmpty {
            conditions.append("패턴(\(buyPatterns.count))")
        }
        if useBuyBollingerLower {
            conditions.append("BB하단")
        }
        if useBuyRSI {
            conditions.append("RSI≤\(Int(rsiBuyThreshold))")
        }
        if useMultiLevelRSIBuy && !rsiBuyLevels.isEmpty {
            let thresholds = rsiBuyLevels.sorted { $0.rsiThreshold > $1.rsiThreshold }
                .map { "\(Int($0.rsiThreshold))" }
                .joined(separator: "/")
            conditions.append("다단계RSI(\(thresholds))")
        }
        if useBuyPriceDrop {
            conditions.append("급락≤\(String(format: "%.1f", priceDropBuyConfig.threshold))%")
        }
        if dailyMACondition.isEnabled {
            conditions.append("일봉\(dailyMACondition.displayName)")
        }

        return conditions.isEmpty ? "없음" : conditions.joined(separator: " | ")
    }

    /// 설정이 유효한지
    var isValid: Bool {
        hasBuyCondition && hasSellCondition && investAmount >= 5000
    }

    /// 표시용 이름
    var displayName: String {
        let coinName = ticker.replacingOccurrences(of: "KRW-", with: "")
        return "\(name) (\(coinName) \(timeframe.displayName))"
    }

    // MARK: - BacktestConfig에서 생성

    /// BacktestConfig에서 AutoTradingConfig 생성
    init(from backtestConfig: BacktestConfig, name: String? = nil) {
        self.id = UUID()
        self.name = name ?? "백테스트 → \(backtestConfig.ticker.replacingOccurrences(of: "KRW-", with: ""))"
        self.ticker = backtestConfig.ticker
        self.timeframe = backtestConfig.timeframe
        self.investAmount = backtestConfig.initialCapital
        self.reinvestmentType = backtestConfig.reinvestmentType.toAutoTrading
        self.patternLookbackPeriod = backtestConfig.patternLookbackPeriod
        // 매수 조건
        self.buyPatterns = backtestConfig.buyPatterns
        self.buyMinConfidence = backtestConfig.buyMinConfidence
        self.useBuyBollingerLower = backtestConfig.useBuyBollingerLower
        self.useBuyRSI = backtestConfig.useBuyRSI
        self.rsiBuyThreshold = backtestConfig.rsiBuyThreshold
        self.useMultiLevelRSIBuy = backtestConfig.useMultiLevelRSIBuy
        self.rsiBuyLevels = backtestConfig.rsiBuyLevels
        self.useBuyPriceDrop = backtestConfig.useBuyPriceDrop
        self.priceDropBuyConfig = backtestConfig.priceDropBuyConfig
        self.dailyMACondition = backtestConfig.dailyMACondition
        // 매도 조건
        self.sellPatterns = backtestConfig.sellPatterns
        self.sellMinConfidence = backtestConfig.sellMinConfidence
        self.useBollingerMiddle = backtestConfig.useBollingerMiddle
        self.useBollingerUpper = backtestConfig.useBollingerUpper
        self.useRSI = backtestConfig.useRSI
        self.rsiSellThreshold = backtestConfig.rsiSellThreshold
        self.useTargetProfit = backtestConfig.useTargetProfit
        self.targetProfitPercent = backtestConfig.targetProfitPercent
    }

    // MARK: - RSICombinationResult에서 생성

    /// RSI 최적화 결과에서 AutoTradingConfig 생성
    init(from combinationResult: RSICombinationResult, optimizationResult: RSIOptimizationResult, name: String? = nil) {
        let baseConfig = optimizationResult.config.baseConfig
        let coinName = baseConfig.ticker.replacingOccurrences(of: "KRW-", with: "")

        self.id = UUID()
        self.name = name ?? "RSI최적화 → \(coinName) \(baseConfig.timeframe.displayName)"
        self.ticker = baseConfig.ticker
        self.timeframe = baseConfig.timeframe
        self.investAmount = baseConfig.initialCapital
        self.reinvestmentType = baseConfig.reinvestmentType.toAutoTrading
        self.patternLookbackPeriod = nil

        // 매수 조건: 다단계 RSI 매수만 사용
        self.buyPatterns = []
        self.buyMinConfidence = 0.6
        self.useBuyBollingerLower = false
        self.useBuyRSI = false
        self.rsiBuyThreshold = 30
        self.useMultiLevelRSIBuy = true
        self.rsiBuyLevels = combinationResult.rsiLevels
        self.useBuyPriceDrop = false
        self.priceDropBuyConfig = PriceDropConfig()

        // 일봉 MA 조건
        self.dailyMACondition = baseConfig.dailyMACondition

        // 매도 조건: RSI 매도 + 목표 수익률 (OR 조건)
        self.sellPatterns = []
        self.sellMinConfidence = 0.6
        self.useBollingerMiddle = false
        self.useBollingerUpper = false
        self.useRSI = true
        self.rsiSellThreshold = combinationResult.sellRSI
        self.useTargetProfit = combinationResult.targetProfit != nil
        self.targetProfitPercent = combinationResult.targetProfit ?? 5.0
    }

    // MARK: - PriceDropCombinationResult에서 생성

    /// 급락감지 최적화 결과에서 AutoTradingConfig 생성
    init(from combinationResult: PriceDropCombinationResult, optimizationResult: PriceDropOptimizationResult, name: String? = nil) {
        let baseConfig = optimizationResult.config.baseConfig
        let coinName = baseConfig.ticker.replacingOccurrences(of: "KRW-", with: "")

        self.id = UUID()
        self.name = name ?? "급락최적화 → \(coinName) \(combinationResult.timeframe.displayName)"
        self.ticker = baseConfig.ticker
        self.timeframe = combinationResult.timeframe
        self.investAmount = baseConfig.initialCapital
        self.reinvestmentType = baseConfig.reinvestmentType.toAutoTrading
        self.patternLookbackPeriod = nil

        // 매수 조건: 급락 감지만 사용
        self.buyPatterns = []
        self.buyMinConfidence = 0.6
        self.useBuyBollingerLower = false
        self.useBuyRSI = false
        self.rsiBuyThreshold = 30
        self.useMultiLevelRSIBuy = false
        self.rsiBuyLevels = []
        self.useBuyPriceDrop = true
        self.priceDropBuyConfig = PriceDropConfig(
            isEnabled: true,
            detectionType: combinationResult.detectionType,
            threshold: -combinationResult.dropThreshold,  // 음수로 변환
            nCandlePeriod: combinationResult.nCandlePeriod ?? 5,
            highLookbackPeriod: combinationResult.highLookbackPeriod ?? 24
        )

        // 일봉 MA 조건
        self.dailyMACondition = baseConfig.dailyMACondition

        // 매도 조건
        self.sellPatterns = []
        self.sellMinConfidence = 0.6
        self.useBollingerMiddle = combinationResult.bollingerTarget == .middle
        self.useBollingerUpper = combinationResult.bollingerTarget == .upper
        self.useRSI = false
        self.rsiSellThreshold = 70
        self.useTargetProfit = combinationResult.targetProfit != nil
        self.targetProfitPercent = combinationResult.targetProfit ?? 5.0
    }
}

// MARK: - ReinvestmentType Extension

extension ReinvestmentType {
    /// AutoTradingReinvestmentType으로 변환
    var toAutoTrading: AutoTradingReinvestmentType {
        switch self {
        case .simple: return .simple
        case .compound: return .compound
        }
    }
}
