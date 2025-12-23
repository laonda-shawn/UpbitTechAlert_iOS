//
//  PriceDropOptimizationConfig.swift
//  UpbitTechAlert
//
//  급락감지 최적화 설정 모델
//

import Foundation

/// 볼린저 밴드 매도 타겟
enum BollingerTarget: String, Codable, CaseIterable {
    case middle = "중단"
    case upper = "상단"

    var displayName: String {
        return rawValue
    }
}

/// 추가 매수 방식
enum AdditionalBuyType: String, Codable, CaseIterable, Hashable {
    case sameCondition = "동일조건"      // 같은 급락 조건 재충족
    case additionalDrop = "추가하락"     // 평균 매수가 대비 추가 하락

    var displayName: String {
        return rawValue
    }

    var description: String {
        switch self {
        case .sameCondition:
            return "포지션 보유 중 같은 급락 조건 재충족 시 추가 매수"
        case .additionalDrop:
            return "평균 매수가 대비 N% 추가 하락 시 추가 매수"
        }
    }
}

/// 급락감지 최적화 설정
struct PriceDropOptimizationConfig: Codable, Equatable {
    /// 기본 백테스트 설정 (종목, 기간, 투자금 등)
    var baseConfig: BacktestConfig

    // MARK: - 매수 조건 범위

    /// 테스트할 시간대들 (5분, 10분, 15분, 30분, 1시간)
    var timeframesToTest: Set<Timeframe>

    /// 급락 임계값 최소 (예: 1.0 = 1%)
    var dropThresholdMin: Double

    /// 급락 임계값 최대 (예: 4.0 = 4%)
    var dropThresholdMax: Double

    /// 급락 임계값 단위 (기본 0.5%)
    var dropThresholdStep: Double

    /// 테스트할 감지 방식들 (직전 종가, N캔들 전)
    var detectionTypesToTest: Set<PriceDropDetectionType>

    /// N캔들 기간 최소 (기본 2)
    var nCandlePeriodMin: Int

    /// N캔들 기간 최대 (기본 5)
    var nCandlePeriodMax: Int

    /// 고점 탐색 기간 최소 (기본 12)
    var highLookbackPeriodMin: Int

    /// 고점 탐색 기간 최대 (기본 48)
    var highLookbackPeriodMax: Int

    /// 고점 탐색 기간 단위 (기본 12)
    var highLookbackPeriodStep: Int

    // MARK: - 매도 조건 범위

    /// 테스트할 볼린저 밴드 타겟들 (중단, 상단)
    var bollingerTargets: Set<BollingerTarget>

    /// 목표 수익률 사용 여부
    var useTargetProfit: Bool

    /// 목표 수익률 최소 (1%)
    var targetProfitMin: Double

    /// 목표 수익률 최대 (6%)
    var targetProfitMax: Double

    /// 목표 수익률 단위 (0.5%)
    var targetProfitStep: Double

    // MARK: - 다단계 매수 설정

    /// 다단계 매수 사용 여부
    var useMultiLevelBuy: Bool

    /// 테스트할 추가 매수 방식들 (동일조건, 추가하락)
    var additionalBuyTypesToTest: Set<AdditionalBuyType>

    /// 추가 하락 임계값 최소 (평균 매수가 대비 %)
    var additionalDropMin: Double

    /// 추가 하락 임계값 최대
    var additionalDropMax: Double

    /// 추가 하락 임계값 단위
    var additionalDropStep: Double

    /// 1차 매수 비율 (0.0 ~ 1.0)
    var firstBuyRatio: Double

    /// 2차 매수 비율 (0.0 ~ 1.0)
    var secondBuyRatio: Double

    // MARK: - 초기화

    init() {
        self.baseConfig = BacktestConfig()

        // 매수 조건 기본값 (모두 OFF)
        self.timeframesToTest = []
        self.dropThresholdMin = 1.0
        self.dropThresholdMax = 4.0
        self.dropThresholdStep = 0.5
        self.detectionTypesToTest = []
        self.nCandlePeriodMin = 2
        self.nCandlePeriodMax = 5
        self.highLookbackPeriodMin = 12
        self.highLookbackPeriodMax = 48
        self.highLookbackPeriodStep = 12

        // 매도 조건 기본값 (모두 OFF)
        self.bollingerTargets = []
        self.useTargetProfit = false
        self.targetProfitMin = 1.0
        self.targetProfitMax = 6.0
        self.targetProfitStep = 0.5

        // 다단계 매수 기본값 (모두 OFF)
        self.useMultiLevelBuy = false
        self.additionalBuyTypesToTest = []
        self.additionalDropMin = 2.0
        self.additionalDropMax = 5.0
        self.additionalDropStep = 1.0
        self.firstBuyRatio = 0.5
        self.secondBuyRatio = 0.5
    }

    // MARK: - 계산된 속성

    /// 급락 임계값 개수
    var dropThresholdCount: Int {
        guard dropThresholdMin <= dropThresholdMax, dropThresholdStep > 0 else { return 0 }
        return Int((dropThresholdMax - dropThresholdMin) / dropThresholdStep) + 1
    }

    /// 모든 급락 임계값 배열
    var allDropThresholds: [Double] {
        guard dropThresholdMin <= dropThresholdMax, dropThresholdStep > 0 else { return [] }
        var values: [Double] = []
        var value = dropThresholdMin
        while value <= dropThresholdMax + 0.001 {  // 부동소수점 오차 보정
            values.append(value)
            value += dropThresholdStep
        }
        return values
    }

    /// N캔들 기간 개수
    var nCandlePeriodCount: Int {
        guard nCandlePeriodMin <= nCandlePeriodMax else { return 0 }
        return nCandlePeriodMax - nCandlePeriodMin + 1
    }

    /// 모든 N캔들 기간 배열
    var allNCandlePeriods: [Int] {
        guard nCandlePeriodMin <= nCandlePeriodMax else { return [] }
        return Array(nCandlePeriodMin...nCandlePeriodMax)
    }

    /// 고점 탐색 기간 개수
    var highLookbackPeriodCount: Int {
        guard highLookbackPeriodMin <= highLookbackPeriodMax, highLookbackPeriodStep > 0 else { return 0 }
        return ((highLookbackPeriodMax - highLookbackPeriodMin) / highLookbackPeriodStep) + 1
    }

    /// 모든 고점 탐색 기간 배열
    var allHighLookbackPeriods: [Int] {
        guard highLookbackPeriodMin <= highLookbackPeriodMax, highLookbackPeriodStep > 0 else { return [] }
        var values: [Int] = []
        var value = highLookbackPeriodMin
        while value <= highLookbackPeriodMax {
            values.append(value)
            value += highLookbackPeriodStep
        }
        return values
    }

    /// 목표 수익률 개수
    var targetProfitCount: Int {
        if !useTargetProfit {
            return 1  // 목표 수익률 미사용 = 1가지 케이스
        }
        guard targetProfitMin <= targetProfitMax, targetProfitStep > 0 else { return 0 }
        return Int((targetProfitMax - targetProfitMin) / targetProfitStep) + 1
    }

    /// 모든 목표 수익률 배열 (nil = 목표 수익률 미사용)
    var allTargetProfits: [Double?] {
        if !useTargetProfit {
            return [nil]  // 목표 수익률 미사용
        }
        guard targetProfitMin <= targetProfitMax, targetProfitStep > 0 else { return [] }
        var values: [Double?] = []
        var value = targetProfitMin
        while value <= targetProfitMax + 0.001 {
            values.append(value)
            value += targetProfitStep
        }
        return values
    }

    /// 감지 방식별 조합 수 계산
    /// - previousClose: 1개 (N 값 무관)
    /// - nCandlesAgo: N 값 개수만큼
    /// - recentHigh: 고점 탐색 기간 개수만큼
    var detectionCombinations: Int {
        var count = 0
        if detectionTypesToTest.contains(.previousClose) {
            count += 1
        }
        if detectionTypesToTest.contains(.nCandlesAgo) {
            count += nCandlePeriodCount
        }
        if detectionTypesToTest.contains(.recentHigh) {
            count += highLookbackPeriodCount
        }
        return count
    }

    /// 추가 하락 임계값 개수
    var additionalDropCount: Int {
        guard additionalDropMin <= additionalDropMax, additionalDropStep > 0 else { return 0 }
        return Int((additionalDropMax - additionalDropMin) / additionalDropStep) + 1
    }

    /// 모든 추가 하락 임계값 배열
    var allAdditionalDropThresholds: [Double] {
        guard additionalDropMin <= additionalDropMax, additionalDropStep > 0 else { return [] }
        var values: [Double] = []
        var value = additionalDropMin
        while value <= additionalDropMax + 0.001 {
            values.append(value)
            value += additionalDropStep
        }
        return values
    }

    /// 다단계 매수 조합 수
    /// - 미사용: 1 (단일 매수)
    /// - 동일조건만: 2 (단일 + 동일조건)
    /// - 추가하락만: 1 + 추가하락개수
    /// - 둘 다: 2 + 추가하락개수
    var multiLevelBuyCombinations: Int {
        if !useMultiLevelBuy {
            return 1  // 단일 매수만
        }

        var count = 1  // 단일 매수 (다단계 미사용)
        if additionalBuyTypesToTest.contains(.sameCondition) {
            count += 1  // 동일조건
        }
        if additionalBuyTypesToTest.contains(.additionalDrop) {
            count += additionalDropCount  // 각 추가 하락 임계값
        }
        return count
    }

    /// 총 조합 수
    /// = 시간대 × 임계값 × 감지방식조합 × 볼린저 × 수익률 × 다단계매수
    var totalCombinations: Int {
        let timeframes = timeframesToTest.count
        let thresholds = dropThresholdCount
        let detection = detectionCombinations
        let bollinger = bollingerTargets.count
        let profit = targetProfitCount
        let multiLevel = multiLevelBuyCombinations

        return timeframes * thresholds * detection * bollinger * profit * multiLevel
    }

    /// 설정이 유효한지 확인
    var isValid: Bool {
        guard !timeframesToTest.isEmpty else { return false }
        guard !detectionTypesToTest.isEmpty else { return false }
        guard !bollingerTargets.isEmpty else { return false }
        guard dropThresholdCount > 0 else { return false }
        guard targetProfitCount > 0 else { return false }
        guard totalCombinations > 0 else { return false }
        guard totalCombinations <= 50000 else { return false }  // 최대 5만개 제한

        return true
    }

    /// 검증 오류 메시지
    var validationError: String? {
        if timeframesToTest.isEmpty {
            return "최소 1개 이상의 시간대를 선택해주세요."
        }
        if detectionTypesToTest.isEmpty {
            return "최소 1개 이상의 감지 방식을 선택해주세요."
        }
        if bollingerTargets.isEmpty {
            return "최소 1개 이상의 볼린저 밴드 타겟을 선택해주세요."
        }
        if dropThresholdMin > dropThresholdMax {
            return "급락 임계값 최소값이 최대값보다 큽니다."
        }
        if dropThresholdStep <= 0 {
            return "급락 임계값 단위는 0보다 커야 합니다."
        }
        // 목표 수익률 사용 시에만 검증
        if useTargetProfit {
            if targetProfitMin > targetProfitMax {
                return "목표 수익률 최소값이 최대값보다 큽니다."
            }
            if targetProfitStep <= 0 {
                return "목표 수익률 단위는 0보다 커야 합니다."
            }
        }
        if nCandlePeriodMin > nCandlePeriodMax {
            return "N캔들 기간 최소값이 최대값보다 큽니다."
        }
        // 고점 탐색 기간 검증 (고점 대비 감지 방식 선택 시)
        if detectionTypesToTest.contains(.recentHigh) {
            if highLookbackPeriodMin > highLookbackPeriodMax {
                return "고점 탐색 기간 최소값이 최대값보다 큽니다."
            }
            if highLookbackPeriodStep <= 0 {
                return "고점 탐색 기간 단위는 0보다 커야 합니다."
            }
        }
        // 다단계 매수 검증
        if useMultiLevelBuy {
            if additionalBuyTypesToTest.isEmpty {
                return "다단계 매수 사용 시 최소 1개 이상의 추가 매수 방식을 선택해주세요."
            }
            if additionalBuyTypesToTest.contains(.additionalDrop) {
                if additionalDropMin > additionalDropMax {
                    return "추가 하락 임계값 최소값이 최대값보다 큽니다."
                }
                if additionalDropStep <= 0 {
                    return "추가 하락 임계값 단위는 0보다 커야 합니다."
                }
            }
            if firstBuyRatio <= 0 || firstBuyRatio > 1 {
                return "1차 매수 비율은 0보다 크고 1 이하여야 합니다."
            }
            if secondBuyRatio <= 0 || secondBuyRatio > 1 {
                return "2차 매수 비율은 0보다 크고 1 이하여야 합니다."
            }
            if firstBuyRatio + secondBuyRatio > 1.001 {  // 부동소수점 오차 허용
                return "1차 + 2차 매수 비율의 합이 100%를 초과합니다."
            }
        }
        if totalCombinations == 0 {
            return "유효한 조합이 없습니다."
        }
        if totalCombinations > 50000 {
            return "조합 수가 너무 많습니다 (\(totalCombinations)개). 범위를 좁혀주세요."
        }

        return nil
    }

    /// 예상 실행 시간 (초 단위)
    func estimatedExecutionTime(baseDurationPerTest: TimeInterval = 0.3) -> TimeInterval {
        Double(totalCombinations) * baseDurationPerTest
    }

    /// 예상 실행 시간 표시 문자열
    var estimatedExecutionTimeDisplay: String {
        let seconds = estimatedExecutionTime()
        if seconds < 60 {
            return "\(Int(seconds))초"
        } else if seconds < 3600 {
            let minutes = Int(seconds / 60)
            let remainingSeconds = Int(seconds) % 60
            return "\(minutes)분 \(remainingSeconds)초"
        } else {
            let hours = Int(seconds / 3600)
            let minutes = Int((Int(seconds) % 3600) / 60)
            return "\(hours)시간 \(minutes)분"
        }
    }
}
