//
//  AlertConfig.swift
//  UpbitTechAlert
//
//  알림 설정 모델
//

import Foundation

struct AlertConfig: Identifiable, Codable, Equatable {
    let id: UUID
    var ticker: String
    var strategy: Strategy
    var alertType: AlertType
    var timeframe: Timeframe
    var isEnabled: Bool

    // RSI 조건
    var rsiValue: Double?

    // 볼린저밴드 조건
    var bollingerCondition: BollingerCondition?

    // 차트패턴 조건 (기존 단일 패턴 - 하위 호환용)
    var chartPatternType: ChartPatternType?
    var triangleType: TriangleType?
    var headAndShouldersType: HeadAndShouldersType?
    var doubleTopBottomType: DoubleTopBottomType?
    var patternAlertCondition: PatternAlertCondition?  // 하위 호환용 (단일 선택)
    var patternLookbackPeriod: Int?

    // 차트패턴 복수 조건 (새로운 방식)
    var patternConditions: [PatternCondition]?
    var patternAlertConditions: Set<PatternAlertCondition>?  // 복수 알림 조건 (형성 + 돌파)

    // 마지막 체크 시간
    var lastCheckedAt: Date?

    // 마지막 알림 발생 시간 (중복 방지용)
    var lastAlertedAt: Date?
    
    // 각 조건별 마지막 알림 시간 (형성과 돌파를 별도로 관리)
    var lastFormationAlertAt: Date?
    var lastBreakoutAlertAt: Date?

    init(id: UUID = UUID(),
         ticker: String,
         strategy: Strategy,
         alertType: AlertType,
         timeframe: Timeframe,
         isEnabled: Bool = true,
         rsiValue: Double? = nil,
         bollingerCondition: BollingerCondition? = nil,
         chartPatternType: ChartPatternType? = nil,
         triangleType: TriangleType? = nil,
         headAndShouldersType: HeadAndShouldersType? = nil,
         doubleTopBottomType: DoubleTopBottomType? = nil,
         patternAlertCondition: PatternAlertCondition? = nil,
         patternLookbackPeriod: Int? = nil) {  // 기본값 50 → nil로 변경 (optimalLookbackPeriod 사용)
        self.id = id
        self.ticker = ticker
        self.strategy = strategy
        self.alertType = alertType
        self.timeframe = timeframe
        self.isEnabled = isEnabled
        self.rsiValue = rsiValue
        self.bollingerCondition = bollingerCondition
        self.chartPatternType = chartPatternType
        self.triangleType = triangleType
        self.headAndShouldersType = headAndShouldersType
        self.doubleTopBottomType = doubleTopBottomType
        self.patternAlertCondition = patternAlertCondition
        self.patternLookbackPeriod = patternLookbackPeriod
        // 새 필드들은 nil로 초기화 (이후 설정됨)
        self.patternConditions = nil
        self.patternAlertConditions = nil
        self.lastCheckedAt = nil
        self.lastAlertedAt = nil
        self.lastFormationAlertAt = nil
        self.lastBreakoutAlertAt = nil
    }

    var displayTitle: String {
        let strategyText: String
        switch strategy {
        case .rsi:
            strategyText = "RSI \(alertType.rawValue) (\(Int(rsiValue ?? 0)))"
        case .bollingerBand:
            strategyText = "볼린저 \(alertType.rawValue) (\(bollingerCondition?.rawValue ?? ""))"
        case .chartPattern:
            let patternName = patternDisplayName
            let conditionNames = effectiveAlertConditions.map { $0.displayName }.sorted().joined(separator: ", ")
            strategyText = "\(patternName) (\(conditionNames))"
        }
        return "\(ticker) - \(strategyText)"
    }

    /// 패턴 세부 유형 표시 이름
    private var patternDisplayName: String {
        // 복수 패턴 조건이 있으면 우선 사용
        if let conditions = patternConditions, !conditions.isEmpty {
            if conditions.count == 1 {
                return conditions[0].displayName
            } else {
                return conditions.map { $0.displayName }.joined(separator: ", ")
            }
        }

        // 기존 단일 패턴 조건 (하위 호환)
        guard let patternType = chartPatternType else { return "패턴" }
        switch patternType {
        case .triangle:
            return triangleType?.displayName ?? "삼각수렴"
        case .headAndShoulders:
            return headAndShouldersType?.displayName ?? "헤드앤숄더"
        case .doubleTopBottom:
            return doubleTopBottomType?.displayName ?? "이중천정/바닥"
        }
    }

    var displayTimeframe: String {
        return timeframe.displayName
    }
    
    /// 실제 사용할 lookback period (사용자 지정값이 있으면 우선, 없으면 시간대별 최적값)
    var effectiveLookbackPeriod: Int {
        return patternLookbackPeriod ?? timeframe.optimalLookbackPeriod
    }
    
    /// 실제 사용할 알림 조건들 (복수 선택 우선, 없으면 단일 선택)
    var effectiveAlertConditions: Set<PatternAlertCondition> {
        // 복수 선택이 있으면 우선
        if let conditions = patternAlertConditions, !conditions.isEmpty {
            return conditions
        }
        // 단일 선택 (하위 호환)
        if let condition = patternAlertCondition {
            return [condition]
        }
        // 기본값: 형성 시
        return [.onFormation]
    }
}
