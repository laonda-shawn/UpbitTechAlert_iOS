//
//  BacktestResultView.swift
//  UpbitTechAlert_iOS
//
//  백테스트 결과 상세 뷰 (iOS)
//

import SwiftUI

struct BacktestResultView: View {
    let result: BacktestResult

    var body: some View {
        List {
            // 요약
            Section("요약") {
                LabeledContent("티커", value: result.config.ticker)
                LabeledContent("기간", value: "\(formatDate(result.config.startDate)) ~ \(formatDate(result.config.endDate))")
                LabeledContent("시간대", value: result.config.timeframe.displayName)

                // 차트에서 보기 (캔들 데이터가 있는 경우)
                if let candles = result.candles, !candles.isEmpty {
                    NavigationLink {
                        SimpleCandlestickChartView(
                            candles: candles,
                            trades: result.trades,
                            title: result.config.ticker
                        )
                    } label: {
                        Label("차트에서 보기", systemImage: "chart.xyaxis.line")
                    }
                }
            }

            // 성과
            Section("성과") {
                LabeledContent("총 거래", value: "\(result.totalTrades)회")
                LabeledContent("승리/패배", value: "\(result.winningTrades) / \(result.losingTrades)")
                LabeledContent("승률", value: String(format: "%.1f%%", result.winRate))
                LabeledContent("총 수익률", value: String(format: "%.2f%%", result.totalProfitPercent))
                    .foregroundColor(result.totalProfitPercent >= 0 ? .green : .red)
                LabeledContent("총 수익금", value: String(format: "%.0f원", result.totalProfit))
                    .foregroundColor(result.totalProfit >= 0 ? .green : .red)
                LabeledContent("손익비", value: String(format: "%.2f", result.profitLossRatio))
                LabeledContent("최대낙폭 (MDD)", value: String(format: "%.0f원", result.maxDrawdown))
            }

            // 거래 내역
            Section("거래 내역 (\(result.trades.count)건)") {
                ForEach(Array(result.trades.enumerated()), id: \.offset) { index, trade in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("#\(index + 1)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Spacer()
                            Text(String(format: "%.2f%%", trade.profitPercent))
                                .font(.headline)
                                .foregroundColor(trade.profitPercent >= 0 ? .green : .red)
                        }

                        HStack {
                            VStack(alignment: .leading) {
                                Text("매수")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                Text(formatDateTime(trade.buyDate))
                                    .font(.caption)
                                Text(String(format: "%.0f원", trade.buyPrice))
                                    .font(.subheadline)
                            }

                            Spacer()

                            Image(systemName: "arrow.right")
                                .foregroundColor(.secondary)

                            Spacer()

                            VStack(alignment: .trailing) {
                                Text("매도")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                Text(formatDateTime(trade.sellDate))
                                    .font(.caption)
                                Text(String(format: "%.0f원", trade.sellPrice))
                                    .font(.subheadline)
                            }
                        }

                        HStack {
                            Text("매수: \(trade.buyReason)")
                                .font(.caption2)
                            Spacer()
                            Text("매도: \(trade.sellReason)")
                                .font(.caption2)
                        }
                        .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .navigationTitle("백테스트 결과")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy.MM.dd"
        return formatter.string(from: date)
    }

    private func formatDateTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM/dd HH:mm"
        formatter.timeZone = TimeZone(identifier: "Asia/Seoul")
        return formatter.string(from: date)
    }
}
