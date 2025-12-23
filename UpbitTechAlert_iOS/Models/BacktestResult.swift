//
//  BacktestResult.swift
//  UpbitTechAlert
//
//  백테스트 결과 모델
//

import Foundation

/// 업비트 거래 수수료 (0.05%)
let upbitFeeRate: Double = 0.0005

/// 개별 거래 기록
struct Trade: Codable, Identifiable, Equatable {
    let id: UUID
    let buyIndex: Int           // 매수 캔들 인덱스
    let sellIndex: Int          // 매도 캔들 인덱스
    let buyDate: Date           // 매수 시간
    let sellDate: Date          // 매도 시간
    let buyPrice: Double        // 매수가
    let sellPrice: Double       // 매도가
    let quantity: Double        // 매수 수량
    let investedAmount: Double  // 투자금액
    let buyFee: Double          // 매수 수수료
    let sellFee: Double         // 매도 수수료
    let totalFee: Double        // 총 수수료
    let returnAmount: Double    // 회수금액 (수수료 차감 후)
    let profit: Double          // 순손익 (수수료 반영)
    let profitPercent: Double   // 수익률 (%)
    let buyReason: String       // 매수 사유 (패턴명)
    let sellReason: String      // 매도 사유

    init(
        buyIndex: Int,
        sellIndex: Int,
        buyDate: Date,
        sellDate: Date,
        buyPrice: Double,
        sellPrice: Double,
        quantity: Double,
        investedAmount: Double,
        buyFee: Double,
        buyReason: String,
        sellReason: String
    ) {
        self.id = UUID()
        self.buyIndex = buyIndex
        self.sellIndex = sellIndex
        self.buyDate = buyDate
        self.sellDate = sellDate
        self.buyPrice = buyPrice
        self.sellPrice = sellPrice
        self.quantity = quantity
        self.investedAmount = investedAmount

        // 매수 수수료는 이미 계산되어 전달됨 (quantity에 이미 반영)
        self.buyFee = buyFee

        // 매도 수수료 계산 (0.05%)
        let grossReturn = sellPrice * quantity
        self.sellFee = grossReturn * upbitFeeRate
        self.totalFee = buyFee + sellFee

        // 수수료 차감 후 회수금액 및 손익
        // buyFee는 이미 quantity 계산에 반영되었으므로 여기서 다시 빼지 않음
        self.returnAmount = grossReturn - sellFee
        self.profit = returnAmount - investedAmount
        self.profitPercent = (profit / investedAmount) * 100

        self.buyReason = buyReason
        self.sellReason = sellReason
    }

    /// 수익 여부
    var isProfit: Bool { profit > 0 }

    /// 보유 기간 (캔들 개수)
    var holdingPeriod: Int { sellIndex - buyIndex }
}

/// 백테스트 결과
struct BacktestResult: Codable, Identifiable, Equatable {
    let id: UUID
    let config: BacktestConfig
    let trades: [Trade]
    let analysisTime: TimeInterval
    let createdAt: Date

    // 차트 표시용 캔들 데이터 (저장 시 제외)
    var candles: [Candle]?

    enum CodingKeys: String, CodingKey {
        case id, config, trades, analysisTime, createdAt
        // candles는 제외 (저장하지 않음)
    }

    // Equatable 수동 구현 (candles 제외)
    static func == (lhs: BacktestResult, rhs: BacktestResult) -> Bool {
        lhs.id == rhs.id &&
        lhs.config == rhs.config &&
        lhs.trades == rhs.trades &&
        lhs.analysisTime == rhs.analysisTime &&
        lhs.createdAt == rhs.createdAt
    }

    // MARK: - 기본 통계

    /// 총 거래 횟수
    var totalTrades: Int { trades.count }

    /// 승리 거래 수
    var winningTrades: Int { trades.filter { $0.isProfit }.count }

    /// 패배 거래 수
    var losingTrades: Int { trades.filter { !$0.isProfit }.count }

    /// 승률 (%)
    var winRate: Double {
        guard totalTrades > 0 else { return 0 }
        return Double(winningTrades) / Double(totalTrades) * 100
    }

    // MARK: - 수익 통계

    /// 총 수익금 (수수료 반영)
    var totalProfit: Double {
        trades.reduce(0) { $0 + $1.profit }
    }

    /// 총 수수료
    var totalFees: Double {
        trades.reduce(0) { $0 + $1.totalFee }
    }

    /// 총 수익률 (%)
    var totalProfitPercent: Double {
        guard config.initialCapital > 0 else { return 0 }
        return (totalProfit / config.initialCapital) * 100
    }

    /// 최종 자본금
    var finalCapital: Double {
        config.initialCapital + totalProfit
    }

    /// 평균 수익률 (%)
    var averageProfitPercent: Double {
        guard totalTrades > 0 else { return 0 }
        return trades.reduce(0) { $0 + $1.profitPercent } / Double(totalTrades)
    }

    /// 평균 수익 거래 수익률 (%)
    var averageWinPercent: Double {
        let wins = trades.filter { $0.isProfit }
        guard !wins.isEmpty else { return 0 }
        return wins.reduce(0) { $0 + $1.profitPercent } / Double(wins.count)
    }

    /// 평균 손실 거래 손실률 (%)
    var averageLossPercent: Double {
        let losses = trades.filter { !$0.isProfit }
        guard !losses.isEmpty else { return 0 }
        return losses.reduce(0) { $0 + $1.profitPercent } / Double(losses.count)
    }

    /// 손익비 (평균 수익 / 평균 손실)
    var profitLossRatio: Double {
        guard averageLossPercent != 0 else { return 0 }
        return abs(averageWinPercent / averageLossPercent)
    }

    // MARK: - 리스크 통계

    /// 최대 이익 거래
    var maxWin: Trade? {
        trades.max(by: { $0.profit < $1.profit })
    }

    /// 최대 손실 거래
    var maxLoss: Trade? {
        trades.min(by: { $0.profit < $1.profit })
    }

    /// 최대 낙폭률 (MDD %) - 고점 대비 하락률
    var maxDrawdownPercent: Double {
        guard !trades.isEmpty else { return 0 }

        var peakCapital: Double = config.initialCapital
        var currentCapital: Double = config.initialCapital
        var maxDDPercent: Double = 0

        for trade in trades {
            currentCapital += trade.profit
            peakCapital = max(peakCapital, currentCapital)

            // 고점 대비 하락률 계산
            if peakCapital > 0 {
                let ddPercent = (peakCapital - currentCapital) / peakCapital * 100
                maxDDPercent = max(maxDDPercent, ddPercent)
            }
        }

        return maxDDPercent
    }

    /// 최대 낙폭 금액
    var maxDrawdown: Double {
        guard !trades.isEmpty else { return 0 }

        var peakCapital: Double = config.initialCapital
        var currentCapital: Double = config.initialCapital
        var maxDD: Double = 0

        for trade in trades {
            currentCapital += trade.profit
            peakCapital = max(peakCapital, currentCapital)
            let drawdown = peakCapital - currentCapital
            maxDD = max(maxDD, drawdown)
        }

        return maxDD
    }

    /// 연속 승리 최대 횟수
    var maxConsecutiveWins: Int {
        var current = 0
        var maxWins = 0
        for trade in trades {
            if trade.isProfit {
                current += 1
                maxWins = max(maxWins, current)
            } else {
                current = 0
            }
        }
        return maxWins
    }

    /// 연속 패배 최대 횟수
    var maxConsecutiveLosses: Int {
        var current = 0
        var maxLosses = 0
        for trade in trades {
            if !trade.isProfit {
                current += 1
                maxLosses = max(maxLosses, current)
            } else {
                current = 0
            }
        }
        return maxLosses
    }

    // MARK: - 시간 통계

    /// 평균 보유 기간 (캔들)
    var averageHoldingPeriod: Double {
        guard totalTrades > 0 else { return 0 }
        return Double(trades.reduce(0) { $0 + $1.holdingPeriod }) / Double(totalTrades)
    }

    /// 평균 보유 기간 (시간)
    var averageHoldingHours: Double {
        averageHoldingPeriod * Double(config.timeframe.minutes) / 60
    }

    // MARK: - 누적 수익 계산 (차트용)

    /// 누적 수익 배열
    var cumulativeProfits: [Double] {
        var result: [Double] = [0]
        var cumulative: Double = 0
        for trade in trades {
            cumulative += trade.profit
            result.append(cumulative)
        }
        return result
    }

    /// 누적 수익률 배열 (%)
    var cumulativeProfitPercents: [Double] {
        guard config.initialCapital > 0 else { return [0] }
        return cumulativeProfits.map { ($0 / config.initialCapital) * 100 }
    }
}

// MARK: - 결과 저장 서비스

class BacktestStorageService {
    static let shared = BacktestStorageService()
    private let savedResultsKey = "backtestSavedResults"

    private init() {}

    func saveResults(_ results: [BacktestResult]) {
        if let encoded = try? JSONEncoder().encode(results) {
            UserDefaults.standard.set(encoded, forKey: savedResultsKey)
        }
    }

    func loadResults() -> [BacktestResult] {
        guard let data = UserDefaults.standard.data(forKey: savedResultsKey),
              let results = try? JSONDecoder().decode([BacktestResult].self, from: data) else {
            return []
        }
        return results
    }

    func addResult(_ result: BacktestResult) {
        var results = loadResults()
        results.insert(result, at: 0)
        // 최대 20개 유지
        if results.count > 20 {
            results = Array(results.prefix(20))
        }
        saveResults(results)
    }

    func deleteResult(id: UUID) {
        var results = loadResults()
        results.removeAll { $0.id == id }
        saveResults(results)
    }
}
