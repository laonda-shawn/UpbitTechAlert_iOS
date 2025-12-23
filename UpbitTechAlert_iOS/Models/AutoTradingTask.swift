//
//  AutoTradingTask.swift
//  UpbitTechAlert
//
//  자동매매 태스크 모델
//

import Foundation
import SwiftUI

/// 자동매매 태스크 상태
enum TaskStatus: String, Codable {
    case stopped    // 중지됨
    case running    // 실행 중
    case error      // 에러

    var displayName: String {
        switch self {
        case .stopped: return "중지됨"
        case .running: return "실행 중"
        case .error: return "에러"
        }
    }

    var color: Color {
        switch self {
        case .stopped: return .secondary
        case .running: return .green
        case .error: return .red
        }
    }

    var icon: String {
        switch self {
        case .stopped: return "stop.circle.fill"
        case .running: return "play.circle.fill"
        case .error: return "exclamationmark.circle.fill"
        }
    }
}

/// 현재 보유 포지션 (다단계 매수 지원)
struct TradingPosition: Codable, Equatable {
    let buyDate: Date
    var buyPrice: Double            // 평균 매수가
    var quantity: Double            // 총 수량
    var investedAmount: Double      // 총 투자금
    var buyFee: Double              // 총 수수료
    var buyReason: String           // 매수 사유 (마지막)
    var buyOrderId: String          // 주문 ID (마지막)
    let buyTimestamp: Int64         // 최초 매수 시점의 마지막 캔들 timestamp (밀리초)

    /// 현재가 기준 수익률 계산
    func profitPercent(currentPrice: Double) -> Double {
        let sellValue = quantity * currentPrice
        let sellFee = sellValue * upbitFeeRate
        let netProfit = sellValue - sellFee - investedAmount
        return (netProfit / investedAmount) * 100
    }

    /// 현재가 기준 수익금 계산
    func profit(currentPrice: Double) -> Double {
        let sellValue = quantity * currentPrice
        let sellFee = sellValue * upbitFeeRate
        return sellValue - sellFee - investedAmount
    }

    /// 부분 매수 추가 (다단계 매수용)
    mutating func addPartialBuy(price: Double, quantity: Double, amount: Double, fee: Double, reason: String, orderId: String) {
        let totalQuantity = self.quantity + quantity
        let totalAmount = self.investedAmount + amount

        // 평균 매수가 계산: (기존 총액 + 신규 총액) / (기존 수량 + 신규 수량)
        // 수수료 제외한 실제 매수 금액 기준
        let existingValue = self.buyPrice * self.quantity
        let newValue = price * quantity
        self.buyPrice = (existingValue + newValue) / totalQuantity

        self.quantity = totalQuantity
        self.investedAmount = totalAmount
        self.buyFee += fee
        self.buyReason = reason
        self.buyOrderId = orderId
    }
}

/// 완료된 거래 기록
struct AutoTrade: Codable, Identifiable, Equatable {
    let id: UUID
    let buyDate: Date
    let sellDate: Date
    let buyPrice: Double
    let sellPrice: Double
    let quantity: Double
    let investedAmount: Double
    let profit: Double
    let profitPercent: Double
    let buyFee: Double
    let sellFee: Double
    let buyReason: String
    let sellReason: String
    let buyOrderId: String
    let sellOrderId: String

    /// 수익 여부
    var isProfit: Bool {
        profit >= 0
    }

    /// 총 수수료
    var totalFee: Double {
        buyFee + sellFee
    }

    /// 보유 시간 (시간 단위)
    var holdingHours: Double {
        sellDate.timeIntervalSince(buyDate) / 3600
    }
}

/// 자동매매 태스크
struct AutoTradingTask: Codable, Identifiable, Equatable {
    let id: UUID
    var config: AutoTradingConfig
    var status: TaskStatus
    var currentPosition: TradingPosition?
    var trades: [AutoTrade]
    var createdAt: Date
    var lastCheckedAt: Date?
    var errorMessage: String?
    var pendingSellSignal: String?  // 대기 중인 매도 신호 (다음 캔들에서 실행)
    var pendingBuySignal: String?   // 대기 중인 매수 신호 (다음 캔들에서 실행)
    var checkCount: Int             // 체크 횟수 (캔들 카운트 역할)
    var recentBuyPatterns: [String: Int]   // 최근 감지된 매수 패턴 (패턴명: 체크 횟수)
    var recentSellPatterns: [String: Int]  // 최근 감지된 매도 패턴 (패턴명: 체크 횟수)
    var lastSellTimestamp: Int64    // 마지막 매도 시점 (매수 패턴 검증용)
    var executedRSILevelIds: Set<UUID>  // 실행된 다단계 RSI 레벨 ID (매도 시 초기화)

    init(config: AutoTradingConfig) {
        self.id = UUID()
        self.config = config
        self.status = .stopped
        self.currentPosition = nil
        self.trades = []
        self.createdAt = Date()
        self.lastCheckedAt = nil
        self.errorMessage = nil
        self.pendingSellSignal = nil
        self.pendingBuySignal = nil
        self.checkCount = 0
        self.recentBuyPatterns = [:]
        self.recentSellPatterns = [:]
        self.lastSellTimestamp = 0
        self.executedRSILevelIds = []
    }

    // MARK: - 패턴 중복 확인 (±5 캔들 내 동일 패턴)

    /// 매수 패턴이 최근에 감지되었는지 확인
    func isBuyPatternDuplicate(_ patternName: String) -> Bool {
        guard let lastCheck = recentBuyPatterns[patternName] else { return false }
        return abs(checkCount - lastCheck) <= 5
    }

    /// 매도 패턴이 최근에 감지되었는지 확인
    func isSellPatternDuplicate(_ patternName: String) -> Bool {
        guard let lastCheck = recentSellPatterns[patternName] else { return false }
        return abs(checkCount - lastCheck) <= 5
    }

    /// 매수 패턴 감지 기록
    mutating func recordBuyPattern(_ patternName: String) {
        recentBuyPatterns[patternName] = checkCount
        // 오래된 패턴 제거 (10 체크 이상 지난 것)
        recentBuyPatterns = recentBuyPatterns.filter { abs(checkCount - $0.value) <= 10 }
    }

    /// 매도 패턴 감지 기록
    mutating func recordSellPattern(_ patternName: String) {
        recentSellPatterns[patternName] = checkCount
        // 오래된 패턴 제거 (10 체크 이상 지난 것)
        recentSellPatterns = recentSellPatterns.filter { abs(checkCount - $0.value) <= 10 }
    }

    // MARK: - Computed Properties

    /// 총 거래 횟수
    var totalTrades: Int {
        trades.count
    }

    /// 승리 거래 횟수
    var winningTrades: Int {
        trades.filter { $0.isProfit }.count
    }

    /// 패배 거래 횟수
    var losingTrades: Int {
        trades.filter { !$0.isProfit }.count
    }

    /// 승률 (%)
    var winRate: Double {
        guard totalTrades > 0 else { return 0 }
        return Double(winningTrades) / Double(totalTrades) * 100
    }

    /// 총 수익금
    var totalProfit: Double {
        trades.reduce(0) { $0 + $1.profit }
    }

    /// 총 수익률 (평균)
    var averageProfitPercent: Double {
        guard totalTrades > 0 else { return 0 }
        return trades.reduce(0) { $0 + $1.profitPercent } / Double(totalTrades)
    }

    /// 총 수수료
    var totalFees: Double {
        trades.reduce(0) { $0 + $1.totalFee }
    }

    /// 최대 수익 거래
    var maxWin: AutoTrade? {
        trades.filter { $0.isProfit }.max { $0.profit < $1.profit }
    }

    /// 최대 손실 거래
    var maxLoss: AutoTrade? {
        trades.filter { !$0.isProfit }.min { $0.profit < $1.profit }
    }

    /// 평균 수익률 (수익 거래만)
    var averageWinPercent: Double {
        let wins = trades.filter { $0.isProfit }
        guard !wins.isEmpty else { return 0 }
        return wins.reduce(0) { $0 + $1.profitPercent } / Double(wins.count)
    }

    /// 평균 손실률 (손실 거래만)
    var averageLossPercent: Double {
        let losses = trades.filter { !$0.isProfit }
        guard !losses.isEmpty else { return 0 }
        return losses.reduce(0) { $0 + $1.profitPercent } / Double(losses.count)
    }

    /// 손익비
    var profitLossRatio: Double {
        guard averageLossPercent != 0 else { return 0 }
        return abs(averageWinPercent / averageLossPercent)
    }

    /// 평균 보유 시간 (시간)
    var averageHoldingHours: Double {
        guard !trades.isEmpty else { return 0 }
        return trades.reduce(0) { $0 + $1.holdingHours } / Double(trades.count)
    }

    /// 상태 요약 텍스트
    var statusSummary: String {
        switch status {
        case .stopped:
            return "중지됨"
        case .running:
            if let position = currentPosition {
                return "매수 중 (\(String(format: "%.0f", position.buyPrice))원)"
            }
            return "실행 중 (대기)"
        case .error:
            return errorMessage ?? "에러 발생"
        }
    }
}
