//
//  BacktestView.swift
//  UpbitTechAlert_iOS
//
//  백테스트 메인 뷰 (iOS)
//

import SwiftUI

struct BacktestView: View {
    @StateObject private var viewModel = BacktestViewModel()

    var body: some View {
        NavigationStack {
            Form {
                // 기본 설정
                Section("기본 설정") {
                    TextField("티커 (예: KRW-BTC)", text: $viewModel.config.ticker)
                        .textInputAutocapitalization(.characters)

                    Picker("시간대", selection: $viewModel.config.timeframe) {
                        ForEach(Timeframe.allCases, id: \.self) { tf in
                            Text(tf.displayName).tag(tf)
                        }
                    }

                    DatePicker("시작일", selection: $viewModel.config.startDate, displayedComponents: .date)
                    DatePicker("종료일", selection: $viewModel.config.endDate, displayedComponents: .date)

                    HStack {
                        Text("초기 자본")
                        Spacer()
                        TextField("", value: $viewModel.config.initialCapital, format: .number)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 120)
                        Text("원")
                    }
                }

                // 매수 조건 - RSI
                Section("매수 조건 - RSI") {
                    Toggle("RSI 매수 사용", isOn: $viewModel.config.useBuyRSI)

                    if viewModel.config.useBuyRSI {
                        HStack {
                            Text("RSI 이하일 때 매수")
                            Spacer()
                            TextField("", value: $viewModel.config.rsiBuyThreshold, format: .number)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 60)
                        }
                    }
                }

                // 매수 조건 - 급락 감지
                Section("매수 조건 - 급락 감지") {
                    Toggle("급락 감지 매수", isOn: $viewModel.config.useBuyPriceDrop)

                    if viewModel.config.useBuyPriceDrop {
                        HStack {
                            Text("하락률 (%)")
                            Spacer()
                            TextField("", value: $viewModel.config.priceDropBuyConfig.threshold, format: .number)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 60)
                        }

                        HStack {
                            Text("캔들 수")
                            Spacer()
                            TextField("", value: $viewModel.config.priceDropBuyConfig.nCandlePeriod, format: .number)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 60)
                        }
                    }
                }

                // 매도 조건
                Section("매도 조건") {
                    Toggle("볼린저 중단 매도", isOn: $viewModel.config.useBollingerMiddle)
                    Toggle("볼린저 상단 매도", isOn: $viewModel.config.useBollingerUpper)

                    Toggle("RSI 매도", isOn: $viewModel.config.useRSI)
                    if viewModel.config.useRSI {
                        HStack {
                            Text("RSI 이상일 때 매도")
                            Spacer()
                            TextField("", value: $viewModel.config.rsiSellThreshold, format: .number)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 60)
                        }
                    }

                    Toggle("목표 수익률 매도", isOn: $viewModel.config.useTargetProfit)
                    if viewModel.config.useTargetProfit {
                        HStack {
                            Text("목표 수익률 (%)")
                            Spacer()
                            TextField("", value: $viewModel.config.targetProfitPercent, format: .number)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 60)
                        }
                    }
                }

                // 실행 버튼
                Section {
                    if viewModel.isRunning {
                        VStack(spacing: 12) {
                            ProgressView(value: viewModel.progress)
                            Text(viewModel.statusMessage)
                                .font(.caption)
                                .foregroundColor(.secondary)

                            Button("취소", role: .destructive) {
                                viewModel.cancelBacktest()
                            }
                        }
                        .padding(.vertical, 8)
                    } else {
                        Button {
                            viewModel.runBacktest()
                        } label: {
                            HStack {
                                Spacer()
                                Text("백테스트 실행")
                                    .fontWeight(.semibold)
                                Spacer()
                            }
                        }
                    }
                }

                // 결과 미리보기
                if let result = viewModel.currentResult {
                    Section("결과 요약") {
                        LabeledContent("총 거래", value: "\(result.totalTrades)회")
                        LabeledContent("승률", value: String(format: "%.1f%%", result.winRate))
                        LabeledContent("총 수익률", value: String(format: "%.2f%%", result.totalProfitPercent))
                        LabeledContent("총 수익금", value: String(format: "%.0f원", result.totalProfit))

                        NavigationLink("상세 보기") {
                            BacktestResultView(result: result)
                        }
                    }
                }

                // 저장된 결과
                if !viewModel.savedResults.isEmpty {
                    Section("저장된 결과") {
                        ForEach(viewModel.savedResults) { result in
                            NavigationLink {
                                BacktestResultView(result: result)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(result.config.ticker)
                                        .font(.headline)
                                    Text(String(format: "수익률: %.2f%% | 승률: %.1f%%", result.totalProfitPercent, result.winRate))
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                        .onDelete { indexSet in
                            for index in indexSet {
                                viewModel.deleteResult(viewModel.savedResults[index])
                            }
                        }
                    }
                }
            }
            .navigationTitle("백테스트")
            .alert("오류", isPresented: $viewModel.showError) {
                Button("확인", role: .cancel) { }
            } message: {
                Text(viewModel.errorMessage ?? "알 수 없는 오류")
            }
        }
    }
}

#Preview {
    BacktestView()
}
