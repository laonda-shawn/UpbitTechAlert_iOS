//
//  BacktestConfig.swift
//  UpbitTechAlert
//
//  백테스트 설정 모델
//

import Foundation

/// 재투자 방식
enum ReinvestmentType: String, Codable, CaseIterable {
    case simple = "단리"      // 고정 금액으로 매매
    case compound = "복리"    // 수익금을 재투자

    var displayName: String { rawValue }
}

/// 매도 조건 유형
enum SellConditionType: String, Codable, CaseIterable, Identifiable {
    case pattern = "차트패턴"
    case bollingerMiddle = "볼린저중단"
    case bollingerUpper = "볼린저상단"
    case rsi = "RSI"

    var id: String { rawValue }
    var displayName: String { rawValue }
}

/// 일봉 MA 매수 조건 유형
enum DailyMAConditionType: String, Codable, CaseIterable {
    case disabled = "사용안함"
    case aboveMA15 = "MA15 이상"
    case belowMA15 = "MA15 이하"
    case aboveMA20 = "MA20 이상"
    case belowMA20 = "MA20 이하"
    case aboveMA50 = "MA50 이상"
    case belowMA50 = "MA50 이하"

    var displayName: String { rawValue }

    /// MA 기간 (nil이면 비활성화)
    var maPeriod: Int? {
        switch self {
        case .disabled: return nil
        case .aboveMA15, .belowMA15: return 15
        case .aboveMA20, .belowMA20: return 20
        case .aboveMA50, .belowMA50: return 50
        }
    }

    /// 가격이 MA 이상이어야 하는지
    var isAbove: Bool {
        switch self {
        case .aboveMA15, .aboveMA20, .aboveMA50: return true
        default: return false
        }
    }

    /// 조건이 활성화되어 있는지
    var isEnabled: Bool {
        return self != .disabled
    }
}

/// 백테스트 설정
struct BacktestConfig: Codable, Equatable {
    // MARK: - 기본 설정
    var ticker: String = "KRW-BTC"
    var timeframe: Timeframe = .tenMinutes
    var startDate: Date
    var endDate: Date
    var initialCapital: Double = 1_000_000  // 투자금
    var reinvestmentType: ReinvestmentType = .compound
    var patternLookbackPeriod: Int? = nil  // 패턴 분석 캔들 수 (nil이면 자동)

    /// 실제 사용할 패턴 분석 캔들 수
    var effectiveLookbackPeriod: Int {
        patternLookbackPeriod ?? timeframe.optimalLookbackPeriod
    }

    // MARK: - 매수 조건 (OR 조건 - 하나만 만족해도 매수)
    var buyPatterns: Set<PatternCondition.PatternSubType> = []
    var buyMinConfidence: Double = 0.6  // 매수 패턴 최소 신뢰도
    var useBuyBollingerLower: Bool = false  // 볼린저 하단 매수
    var useBuyRSI: Bool = false             // RSI 매수 (단일)
    var rsiBuyThreshold: Double = 30        // RSI 매수 기준값 (단일)
    var useMultiLevelRSIBuy: Bool = false   // 다단계 RSI 매수 사용
    var rsiBuyLevels: [RSIBuyLevel] = []    // RSI 다단계 매수 레벨
    var useBuyPriceDrop: Bool = false       // 급락 감지 매수
    var priceDropBuyConfig: PriceDropConfig = PriceDropConfig()  // 급락 감지 설정

    // 급락 다단계 매수 설정
    var usePriceDropMultiLevel: Bool = false                           // 다단계 매수 사용
    var priceDropAdditionalBuyType: AdditionalBuyType = .sameCondition // 추가 매수 방식
    var priceDropAdditionalDropThreshold: Double = 3.0                 // 추가하락 방식용 임계값 (%)
    var priceDropFirstBuyRatio: Double = 0.5                           // 1차 매수 비율
    var priceDropSecondBuyRatio: Double = 0.5                          // 2차 매수 비율

    // MARK: - 일봉 MA 매수 필터 (AND 조건 - 다른 매수 조건과 함께 충족해야 함)
    var dailyMACondition: DailyMAConditionType = .disabled

    // MARK: - 매도 조건 (OR 조건 - 하나만 만족해도 매도)
    var sellPatterns: Set<PatternCondition.PatternSubType> = []
    var sellMinConfidence: Double = 0.6  // 매도 패턴 최소 신뢰도
    var useBollingerMiddle: Bool = false   // 볼린저 중단 매도
    var useBollingerUpper: Bool = false    // 볼린저 상단 매도
    var useRSI: Bool = false               // RSI 매도
    var rsiSellThreshold: Double = 70      // RSI 매도 기준값
    var useTargetProfit: Bool = false      // 목표 수익률 매도
    var targetProfitPercent: Double = 5.0  // 목표 수익률 (%)

    init() {
        let calendar = Calendar.current
        self.endDate = Date()
        self.startDate = calendar.date(byAdding: .month, value: -3, to: endDate) ?? endDate
    }

    /// 예상 캔들 개수
    var estimatedCandleCount: Int {
        let minutes = endDate.timeIntervalSince(startDate) / 60
        return max(0, Int(minutes / Double(timeframe.minutes)))
    }

    /// 기간 표시 문자열
    var displayDateRange: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yy.MM.dd"
        return "\(formatter.string(from: startDate)) ~ \(formatter.string(from: endDate))"
    }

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
}
