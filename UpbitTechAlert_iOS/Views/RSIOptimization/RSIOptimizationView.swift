//
//  RSIOptimizationView.swift
//  UpbitTechAlert_iOS
//
//  RSI 최적화 메인 뷰 (iOS)
//

import SwiftUI

struct RSIOptimizationView: View {
    @StateObject private var viewModel = RSIOptimizationViewModel()

    var body: some View {
        NavigationStack {
            Form {
                basicSettingsSection
                buyLevelsSection
                dailyMASection
                sellRSISection
                targetProfitSection
                infoSection
                executeSection
                resultsSection
                savedResultsSection
            }
            .navigationTitle("RSI 최적화")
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

    // MARK: - Sections

    private var basicSettingsSection: some View {
        Section("기본 설정") {
            Picker("마켓", selection: $viewModel.config.baseConfig.ticker) {
                Text("선택").tag("")
                ForEach(viewModel.markets, id: \.market) { market in
                    Text("\(market.market) - \(market.koreanName)")
                        .tag(market.market)
                }
            }

            Picker("시간대", selection: $viewModel.config.baseConfig.timeframe) {
                ForEach(Timeframe.allCases, id: \.self) { tf in
                    Text(tf.displayName).tag(tf)
                }
            }

            DatePicker("시작일", selection: $viewModel.config.baseConfig.startDate, displayedComponents: .date)
            DatePicker("종료일", selection: $viewModel.config.baseConfig.endDate, displayedComponents: .date)
        }
    }

    private var buyLevelsSection: some View {
        Section {
            ForEach(viewModel.config.buyLevelRanges.indices, id: \.self) { index in
                levelRow(for: index)
            }
            .onDelete { indexSet in
                viewModel.config.buyLevelRanges.remove(atOffsets: indexSet)
                viewModel.updateCombinationsCache()
            }

            Button("레벨 추가") {
                viewModel.config.buyLevelRanges.append(RSILevelRange())
                viewModel.updateCombinationsCache()
            }
        } header: {
            Text("매수 RSI 레벨")
        }
    }

    private func levelRow(for index: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("레벨 \(index + 1)")
                .font(.caption)
                .foregroundColor(.secondary)

            HStack {
                Text("RSI 범위")
                Spacer()
                TextField("최소", value: $viewModel.config.buyLevelRanges[index].rsiMin, format: .number)
                    .keyboardType(.numberPad)
                    .frame(width: 50)
                    .textFieldStyle(.roundedBorder)
                Text("~")
                TextField("최대", value: $viewModel.config.buyLevelRanges[index].rsiMax, format: .number)
                    .keyboardType(.numberPad)
                    .frame(width: 50)
                    .textFieldStyle(.roundedBorder)
            }
        }
    }

    private var dailyMASection: some View {
        Section("일봉 MA 필터") {
            Picker("MA 조건", selection: $viewModel.config.baseConfig.dailyMACondition) {
                ForEach(DailyMAConditionType.allCases, id: \.self) { condition in
                    Text(condition.displayName).tag(condition)
                }
            }

            if viewModel.config.baseConfig.dailyMACondition.isEnabled {
                Text("캔들 종가가 일봉 MA 조건을 만족할 때만 매수")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

    private var sellRSISection: some View {
        Section("매도 RSI") {
            HStack {
                Text("RSI 범위")
                Spacer()
                TextField("최소", value: $viewModel.config.sellRSIMin, format: .number)
                    .keyboardType(.numberPad)
                    .frame(width: 50)
                    .textFieldStyle(.roundedBorder)
                Text("~")
                TextField("최대", value: $viewModel.config.sellRSIMax, format: .number)
                    .keyboardType(.numberPad)
                    .frame(width: 50)
                    .textFieldStyle(.roundedBorder)
            }
        }
    }

    private var targetProfitSection: some View {
        Section("목표 수익률") {
            Toggle("사용", isOn: $viewModel.config.useTargetProfit)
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
            }
        }
    }

    private var infoSection: some View {
        Section("예상 정보") {
            LabeledContent("총 조합 수", value: "\(viewModel.cachedTotalCombinations.formatted())개")
            LabeledContent("예상 시간", value: viewModel.cachedEstimatedTime)
        }
    }

    private var executeSection: some View {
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
    }

    @ViewBuilder
    private var resultsSection: some View {
        if let result = viewModel.currentResult {
            Section("결과 (Top 5)") {
                ForEach(result.allResults.prefix(5)) { combo in
                    NavigationLink {
                        RSIOptimizationResultView(result: result, selectedCombo: combo)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("수익률: \(String(format: "%.2f%%", combo.totalProfitPercent))")
                                .font(.headline)
                                .foregroundColor(combo.totalProfitPercent >= 0 ? .green : .red)
                            Text("매수: \(combo.rsiLevelsDisplay) | 매도: \(Int(combo.sellRSI))")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }

                NavigationLink("전체 결과 보기") {
                    RSIOptimizationResultView(result: result, selectedCombo: nil)
                }
            }
        }
    }

    @ViewBuilder
    private var savedResultsSection: some View {
        if !viewModel.savedResults.isEmpty {
            Section("저장된 결과") {
                ForEach(viewModel.savedResults.prefix(5)) { result in
                    NavigationLink {
                        RSIOptimizationResultView(result: result, selectedCombo: nil)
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
}

#Preview {
    RSIOptimizationView()
}
