//
//  RSIOptimizationConfig.swift
//  UpbitTechAlert
//
//  RSI 백테스트 최적화 설정 모델
//

import Foundation

/// RSI 레벨별 범위 설정
struct RSILevelRange: Codable, Equatable, Identifiable, Hashable {
    let id: UUID
    var rsiMin: Int           // 최소 RSI (예: 30)
    var rsiMax: Int           // 최대 RSI (예: 35)
    var investmentRatio: Double  // 투자 비율 (예: 0.5 = 50%)

    init(id: UUID = UUID(), rsiMin: Int = 30, rsiMax: Int = 35, investmentRatio: Double = 0.5) {
        self.id = id
        self.rsiMin = rsiMin
        self.rsiMax = rsiMax
        self.investmentRatio = investmentRatio
    }

    /// 이 범위의 모든 RSI 값 (포함)
    var allRSIValues: [Int] {
        guard rsiMin <= rsiMax else { return [] }
        return Array(rsiMin...rsiMax)
    }

    /// RSI 값 개수
    var valueCount: Int {
        max(0, rsiMax - rsiMin + 1)
    }

    /// 범위 표시 문자열
    var displayRange: String {
        "\(rsiMin)~\(rsiMax)"
    }
}

/// RSI 최적화 전체 설정
struct RSIOptimizationConfig: Codable, Equatable {
    /// 기본 백테스트 설정 (종목, 기간, 투자금 등)
    var baseConfig: BacktestConfig

    /// 레벨별 RSI 범위 (최대 5개)
    var buyLevelRanges: [RSILevelRange]

    /// 매도 RSI 범위
    var sellRSIMin: Int
    var sellRSIMax: Int

    // MARK: - 목표 수익률 매도 조건

    /// 목표 수익률 사용 여부
    var useTargetProfit: Bool = false

    /// 목표 수익률 최소 (%)
    var targetProfitMin: Double = 0.5

    /// 목표 수익률 최대 (%)
    var targetProfitMax: Double = 6.0

    /// 목표 수익률 단위 (%)
    var targetProfitStep: Double = 0.5

    init() {
        self.baseConfig = BacktestConfig()
        self.baseConfig.useMultiLevelRSIBuy = true
        self.baseConfig.useRSI = true

        // 기본값: 2개 레벨 (RSI 20~35)
        self.buyLevelRanges = [
            RSILevelRange(rsiMin: 20, rsiMax: 35, investmentRatio: 0.5),
            RSILevelRange(rsiMin: 20, rsiMax: 35, investmentRatio: 0.5)
        ]
        self.sellRSIMin = 50
        self.sellRSIMax = 80
    }

    /// 매도 RSI 값 개수
    var sellRSIValueCount: Int {
        guard sellRSIMin <= sellRSIMax else { return 0 }
        return sellRSIMax - sellRSIMin + 1
    }

    /// 매도 RSI 모든 값
    var allSellRSIValues: [Int] {
        guard sellRSIMin <= sellRSIMax else { return [] }
        return Array(sellRSIMin...sellRSIMax)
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
        while value <= targetProfitMax + 0.001 {  // 부동소수점 오차 보정
            values.append(value)
            value += targetProfitStep
        }
        return values
    }

    /// 매수 RSI 조합 수
    var buyCombinations: Int {
        RSIOptimizationEngine.calculateTotalCombinations(levelRanges: buyLevelRanges)
    }

    /// 유효한 조합 수 계산 (매수 조합 × 매도 RSI × 목표 수익률)
    var totalCombinations: Int {
        buyCombinations * sellRSIValueCount * targetProfitCount
    }

    /// 투자 비율 합계
    var totalInvestmentRatio: Double {
        buyLevelRanges.reduce(0) { $0 + $1.investmentRatio }
    }

    /// 투자 비율이 100%인지 확인
    var isInvestmentRatioValid: Bool {
        abs(totalInvestmentRatio - 1.0) < 0.01
    }

    /// 설정이 유효한지 확인
    var isValid: Bool {
        guard !buyLevelRanges.isEmpty else { return false }
        guard isInvestmentRatioValid else { return false }
        guard totalCombinations > 0 else { return false }

        // 각 레벨의 범위가 유효한지 확인
        for range in buyLevelRanges {
            if range.rsiMin > range.rsiMax { return false }
            if range.rsiMin < 1 || range.rsiMax > 99 { return false }
            if range.investmentRatio <= 0 { return false }
        }

        // 매도 RSI 범위 확인
        if sellRSIMin > sellRSIMax { return false }
        if sellRSIMin < 1 || sellRSIMax > 99 { return false }

        return true
    }

    /// 검증 오류 메시지
    var validationError: String? {
        if buyLevelRanges.isEmpty {
            return "최소 1개 이상의 RSI 레벨이 필요합니다."
        }

        if !isInvestmentRatioValid {
            return "투자 비율 합계가 100%가 되어야 합니다. (현재: \(Int(totalInvestmentRatio * 100))%)"
        }

        for (index, range) in buyLevelRanges.enumerated() {
            if range.rsiMin > range.rsiMax {
                return "\(index + 1)차 레벨의 최소 RSI가 최대 RSI보다 큽니다."
            }
            if range.rsiMin < 1 || range.rsiMax > 99 {
                return "\(index + 1)차 레벨의 RSI 범위가 유효하지 않습니다. (1~99)"
            }
            if range.investmentRatio <= 0 {
                return "\(index + 1)차 레벨의 투자 비율이 0 이하입니다."
            }
        }

        // 매도 RSI 범위 검증
        if sellRSIMin > sellRSIMax {
            return "매도 RSI 최소값이 최대값보다 큽니다."
        }
        if sellRSIMin < 1 || sellRSIMax > 99 {
            return "매도 RSI 범위가 유효하지 않습니다. (1~99)"
        }

        // 목표 수익률 검증 (사용 시에만)
        if useTargetProfit {
            if targetProfitMin > targetProfitMax {
                return "목표 수익률 최소값이 최대값보다 큽니다."
            }
            if targetProfitStep <= 0 {
                return "목표 수익률 단위는 0보다 커야 합니다."
            }
        }

        if totalCombinations == 0 {
            return "유효한 RSI 조합이 없습니다. 나중 차수의 RSI 범위가 이전 차수보다 낮아야 합니다."
        }

        if totalCombinations > 10000 {
            return "조합 수가 너무 많습니다 (\(totalCombinations)개). RSI 범위를 좁혀주세요."
        }

        return nil
    }

    /// 예상 실행 시간 (초 단위, 대략적 추정)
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
