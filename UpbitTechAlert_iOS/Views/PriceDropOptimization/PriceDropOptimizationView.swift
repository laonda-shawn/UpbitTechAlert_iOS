//
//  PriceDropOptimizationView.swift
//  UpbitTechAlert_iOS
//
//  급락 최적화 메인 뷰 (iOS)
//

import SwiftUI

struct PriceDropOptimizationView: View {
    @StateObject private var viewModel = PriceDropOptimizationViewModel()

    var body: some View {
        NavigationStack {
            Form {
                // 기본 설정
                Section("기본 설정") {
                    Picker("마켓", selection: $viewModel.config.baseConfig.ticker) {
                        Text("선택").tag("")
                        ForEach(viewModel.markets, id: \.market) { market in
                            Text("\(market.market) - \(market.koreanName)")
                                .tag(market.market)
                        }
                    }

                    DatePicker("시작일", selection: $viewModel.config.baseConfig.startDate, displayedComponents: .date)
                    DatePicker("종료일", selection: $viewModel.config.baseConfig.endDate, displayedComponents: .date)
                }

                // 시간대 선택
                Section("시간대") {
                    ForEach(Timeframe.allCases, id: \.self) { tf in
                        Toggle(tf.displayName, isOn: Binding(
                            get: { viewModel.config.timeframesToTest.contains(tf) },
                            set: { isOn in
                                if isOn {
                                    viewModel.config.timeframesToTest.insert(tf)
                                } else {
                                    viewModel.config.timeframesToTest.remove(tf)
                                }
                                viewModel.updateCombinationsCache()
                            }
                        ))
                    }
                }

                // 하락률 설정
                Section("하락률 설정") {
                    HStack {
                        Text("하락률 범위 (%)")
                        Spacer()
                        TextField("최소", value: $viewModel.config.dropThresholdMin, format: .number)
                            .keyboardType(.decimalPad)
                            .frame(width: 50)
                            .textFieldStyle(.roundedBorder)
                        Text("~")
                        TextField("최대", value: $viewModel.config.dropThresholdMax, format: .number)
                            .keyboardType(.decimalPad)
                            .frame(width: 50)
                            .textFieldStyle(.roundedBorder)
                    }

                    HStack {
                        Text("간격 (%)")
                        Spacer()
                        TextField("", value: $viewModel.config.dropThresholdStep, format: .number)
                            .keyboardType(.decimalPad)
                            .frame(width: 50)
                            .textFieldStyle(.roundedBorder)
                    }
                }

                // 캔들 수 설정
                Section("캔들 수 설정") {
                    HStack {
                        Text("캔들 수 범위")
                        Spacer()
                        TextField("최소", value: $viewModel.config.nCandlePeriodMin, format: .number)
                            .keyboardType(.numberPad)
                            .frame(width: 50)
                            .textFieldStyle(.roundedBorder)
                        Text("~")
                        TextField("최대", value: $viewModel.config.nCandlePeriodMax, format: .number)
                            .keyboardType(.numberPad)
                            .frame(width: 50)
                            .textFieldStyle(.roundedBorder)
                    }
                }

                // 매도 조건
                Section("매도 조건") {
                    // 볼린저 밴드 타겟
                    Text("볼린저 밴드 매도")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    Toggle("중단 돌파시 매도", isOn: Binding(
                        get: { viewModel.config.bollingerTargets.contains(.middle) },
                        set: { _ in viewModel.toggleBollingerTarget(.middle) }
                    ))

                    Toggle("상단 돌파시 매도", isOn: Binding(
                        get: { viewModel.config.bollingerTargets.contains(.upper) },
                        set: { _ in viewModel.toggleBollingerTarget(.upper) }
                    ))

                    Divider()

                    // 목표 수익률
                    Toggle("목표 수익률 사용", isOn: $viewModel.config.useTargetProfit)
                        .onChange(of: viewModel.config.useTargetProfit) { _ in
                            viewModel.updateCombinationsCache()
                        }

                    if viewModel.config.useTargetProfit {
                        HStack {
                            Text("범위 (%)")
                            Spacer()
                            TextField("최소", value: $viewModel.config.targetProfitMin, format: .number)
                                .keyboardType(.decimalPad)
                                .frame(width: 50)
                                .textFieldStyle(.roundedBorder)
                            Text("~")
                            TextField("최대", value: $viewModel.config.targetProfitMax, format: .number)
                                .keyboardType(.decimalPad)
                                .frame(width: 50)
                                .textFieldStyle(.roundedBorder)
                        }

                        HStack {
                            Text("간격 (%)")
                            Spacer()
                            TextField("", value: $viewModel.config.targetProfitStep, format: .number)
                                .keyboardType(.decimalPad)
                                .frame(width: 50)
                                .textFieldStyle(.roundedBorder)
                        }
                    } else {
                        Text("볼린저 밴드 조건만으로 매도")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                // 조합 수 및 예상 시간
                Section("예상 정보") {
                    LabeledContent("총 조합 수", value: "\(viewModel.cachedTotalCombinations.formatted())개")
                    LabeledContent("예상 시간", value: viewModel.cachedEstimatedTime)
                }

                // 실행 버튼
                Section {
                    if viewModel.isRunning {
                        VStack(spacing: 12) {
                            ProgressView(value: viewModel.progress)
                            Text(viewModel.statusMessage)
                                .font(.caption)
                                .foregroundColor(.secondary)
                            if viewModel.totalCount > 0 {
                                Text("\(viewModel.currentIndex) / \(viewModel.totalCount)")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }

                            Button("취소", role: .destructive) {
                                viewModel.cancelOptimization()
                            }
                        }
                        .padding(.vertical, 8)
                    } else {
                        Button {
                            viewModel.runOptimization()
                        } label: {
                            HStack {
                                Spacer()
                                Text("최적화 실행")
                                    .fontWeight(.semibold)
                                Spacer()
                            }
                        }
                    }
                }

                // 결과 미리보기
                if let result = viewModel.currentResult {
                    Section("결과 (Top 5)") {
                        ForEach(result.allResults.prefix(5)) { combo in
                            NavigationLink {
                                PriceDropOptimizationResultView(result: result, selectedCombo: combo)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("수익률: \(String(format: "%.2f%%", combo.totalProfitPercent))")
                                        .font(.headline)
                                        .foregroundColor(combo.totalProfitPercent >= 0 ? .green : .red)
                                    Text(combo.dropConditionDisplay)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }

                        NavigationLink("전체 결과 보기") {
                            PriceDropOptimizationResultView(result: result, selectedCombo: nil)
                        }
                    }
                }

                // 저장된 결과
                if !viewModel.savedResults.isEmpty {
                    Section("저장된 결과") {
                        ForEach(viewModel.savedResults.prefix(5)) { result in
                            NavigationLink {
                                PriceDropOptimizationResultView(result: result, selectedCombo: nil)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(result.config.baseConfig.ticker)
                                        .font(.headline)
                                    if let best = result.allResults.first {
                                        Text(String(format: "최고 수익률: %.2f%%", best.totalProfitPercent))
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }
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
            .navigationTitle("급락 최적화")
            .onAppear {
                viewModel.updateCombinationsCache()
            }
            .alert("오류", isPresented: $viewModel.showError) {
                Button("확인", role: .cancel) { }
            } message: {
                Text(viewModel.errorMessage ?? "알 수 없는 오류")
            }
        }
    }
}

#Preview {
    PriceDropOptimizationView()
}
