//
//  RSIOptimizationResultView.swift
//  UpbitTechAlert_iOS
//
//  RSI 최적화 결과 상세 뷰 (iOS)
//

import SwiftUI

struct RSIOptimizationResultView: View {
    let result: RSIOptimizationResult
    let selectedCombo: RSICombinationResult?

    var body: some View {
        List {
            // 설정 요약
            Section("설정") {
                LabeledContent("마켓", value: result.config.baseConfig.ticker)
                LabeledContent("기간", value: "\(formatDate(result.config.baseConfig.startDate)) ~ \(formatDate(result.config.baseConfig.endDate))")
                LabeledContent("시간대", value: result.config.baseConfig.timeframe.displayName)
                if result.config.baseConfig.dailyMACondition.isEnabled {
                    LabeledContent("일봉 MA", value: result.config.baseConfig.dailyMACondition.displayName)
                }
                LabeledContent("테스트 조합", value: "\(result.totalCombinationsTested)개")
            }

            // 선택된 조합 상세
            if let combo = selectedCombo {
                Section("선택된 조합") {
                    LabeledContent("매수 레벨", value: combo.rsiLevelsDisplay)
                    LabeledContent("매도 RSI", value: "\(combo.sellRSI)")
                    if let targetProfit = combo.targetProfit {
                        LabeledContent("목표 수익률", value: String(format: "%.1f%%", targetProfit))
                    }
                    LabeledContent("총 수익률", value: String(format: "%.2f%%", combo.totalProfitPercent))
                        .foregroundColor(combo.totalProfitPercent >= 0 ? .green : .red)
                    LabeledContent("총 수익금", value: String(format: "%.0f원", combo.totalProfit))
                    LabeledContent("거래 횟수", value: "\(combo.totalTrades)회")
                    LabeledContent("승률", value: String(format: "%.1f%%", combo.winRate))
                    LabeledContent("손익비", value: String(format: "%.2f", combo.profitLossRatio))
                    LabeledContent("MDD", value: String(format: "%.0f원", combo.backtestResult.maxDrawdown))

                    // 차트에서 보기 (캔들 데이터가 있는 경우)
                    if let candles = result.candles, !candles.isEmpty {
                        NavigationLink {
                            SimpleCandlestickChartView(
                                candles: candles,
                                trades: combo.backtestResult.trades,
                                title: "\(result.config.baseConfig.ticker) RSI \(combo.rsiLevelsDisplay)"
                            )
                        } label: {
                            Label("차트에서 보기", systemImage: "chart.xyaxis.line")
                        }
                    }
                }
            }

            // Top 20 리스트
            Section("Top 20 조합") {
                ForEach(Array(result.allResults.prefix(20).enumerated()), id: \.element.id) { index, combo in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("#\(index + 1)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .frame(width: 30)

                            VStack(alignment: .leading) {
                                Text(String(format: "수익률: %.2f%%", combo.totalProfitPercent))
                                    .font(.headline)
                                    .foregroundColor(combo.totalProfitPercent >= 0 ? .green : .red)

                                HStack {
                                    Text("매수: \(combo.rsiLevelsDisplay)")
                                    Text("|")
                                    Text("매도: \(Int(combo.sellRSI))")
                                    if let tp = combo.targetProfit {
                                        Text("|")
                                        Text(String(format: "목표: %.1f%%", tp))
                                    }
                                }
                                .font(.caption)
                                .foregroundColor(.secondary)
                            }

                            Spacer()

                            VStack(alignment: .trailing) {
                                Text("\(combo.totalTrades)회")
                                    .font(.subheadline)
                                Text(String(format: "승률 %.0f%%", combo.winRate))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .navigationTitle("RSI 최적화 결과")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy.MM.dd"
        return formatter.string(from: date)
    }
}
