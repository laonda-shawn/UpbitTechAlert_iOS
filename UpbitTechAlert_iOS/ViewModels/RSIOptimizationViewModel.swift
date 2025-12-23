//
//  RSIOptimizationViewModel.swift
//  UpbitTechAlert_iOS
//
//  RSI 백테스트 최적화 ViewModel (iOS)
//

import Foundation
import SwiftUI

@MainActor
class RSIOptimizationViewModel: ObservableObject {

    // MARK: - Published Properties

    @Published var config = RSIOptimizationConfig()
    @Published var currentResult: RSIOptimizationResult?
    @Published var savedResults: [RSIOptimizationResult] = []

    @Published var isRunning = false
    @Published var progress: Double = 0
    @Published var statusMessage = ""
    @Published var currentIndex = 0
    @Published var totalCount = 0

    @Published var showError = false
    @Published var errorMessage: String?

    // 마켓 목록
    @Published var markets: [Market] = []
    @Published var isLoadingMarkets = false

    // 캐시된 조합 수
    @Published var cachedTotalCombinations: Int = 0
    @Published var cachedEstimatedTime: String = ""

    // MARK: - Private Properties

    private let engine = RSIOptimizationEngine()
    private var runTask: Task<Void, Never>?

    // 조합 수 캐시 무효화용
    private var lastBuyLevelRanges: [RSILevelRange] = []
    private var lastSellRSIMin: Int = 0
    private var lastSellRSIMax: Int = 0
    private var lastUseTargetProfit: Bool = false
    private var lastTargetProfitMin: Double = 0
    private var lastTargetProfitMax: Double = 0
    private var lastTargetProfitStep: Double = 0

    // MARK: - Initialization

    init() {
        loadSavedResults()
        loadMarkets()
        updateCombinationsCache()
    }

    // MARK: - 조합 수 캐싱

    func updateCombinationsCache() {
        let rangesChanged = config.buyLevelRanges != lastBuyLevelRanges
        let sellChanged = config.sellRSIMin != lastSellRSIMin || config.sellRSIMax != lastSellRSIMax
        let targetProfitChanged = config.useTargetProfit != lastUseTargetProfit ||
                                  config.targetProfitMin != lastTargetProfitMin ||
                                  config.targetProfitMax != lastTargetProfitMax ||
                                  config.targetProfitStep != lastTargetProfitStep

        guard rangesChanged || sellChanged || targetProfitChanged else { return }

        lastBuyLevelRanges = config.buyLevelRanges
        lastSellRSIMin = config.sellRSIMin
        lastSellRSIMax = config.sellRSIMax
        lastUseTargetProfit = config.useTargetProfit
        lastTargetProfitMin = config.targetProfitMin
        lastTargetProfitMax = config.targetProfitMax
        lastTargetProfitStep = config.targetProfitStep

        Task { [weak self] in
            guard let self = self else { return }

            let buyLevelRanges = self.config.buyLevelRanges
            let sellCount = self.config.sellRSIValueCount
            let targetProfitCount = self.config.targetProfitCount

            let combinations = await Task.detached(priority: .userInitiated) {
                RSIOptimizationEngine.calculateTotalCombinations(levelRanges: buyLevelRanges) * sellCount * targetProfitCount
            }.value

            await MainActor.run {
                self.cachedTotalCombinations = combinations
                self.cachedEstimatedTime = self.formatEstimatedTime(combinations)
            }
        }
    }

    private func formatEstimatedTime(_ combinations: Int) -> String {
        let estimatedSeconds = Double(combinations) * 0.01
        if estimatedSeconds < 60 {
            return String(format: "약 %.0f초", max(1, estimatedSeconds))
        } else if estimatedSeconds < 3600 {
            let minutes = Int(estimatedSeconds / 60)
            return "약 \(minutes)분"
        } else {
            let hours = Int(estimatedSeconds / 3600)
            let minutes = Int((Int(estimatedSeconds) % 3600) / 60)
            return "약 \(hours)시간 \(minutes)분"
        }
    }

    // MARK: - Public Methods

    /// 최적화 실행
    func runOptimization() {
        guard validateConfig() else { return }

        isRunning = true
        progress = 0
        statusMessage = "준비 중..."
        currentIndex = 0
        totalCount = 0
        currentResult = nil

        runTask = Task {
            do {
                let result = try await engine.runOptimization(config: config) { [weak self] progress, message, current, total in
                    await MainActor.run {
                        self?.progress = progress
                        self?.statusMessage = message
                        self?.currentIndex = current
                        self?.totalCount = total
                    }
                }

                self.currentResult = result
                self.isRunning = false
                self.statusMessage = "완료"

                Task.detached(priority: .background) {
                    RSIOptimizationStorageService.shared.addResult(result)
                    await MainActor.run {
                        self.loadSavedResults()
                    }
                }

            } catch let error as RSIOptimizationError {
                self.errorMessage = error.errorDescription
                self.showError = error != .cancelled
                self.isRunning = false
                self.statusMessage = error == .cancelled ? "취소됨" : "오류"

            } catch let error as BacktestError {
                self.errorMessage = error.errorDescription
                self.showError = true
                self.isRunning = false
                self.statusMessage = "오류"

            } catch {
                self.errorMessage = error.localizedDescription
                self.showError = true
                self.isRunning = false
                self.statusMessage = "오류"
            }
        }
    }

    /// 최적화 취소
    func cancelOptimization() {
        Task {
            await engine.cancel()
        }
        runTask?.cancel()
        isRunning = false
        statusMessage = "취소됨"
    }

    /// 저장된 결과 로드
    func loadResult(_ result: RSIOptimizationResult) {
        currentResult = result
    }

    /// 저장된 결과 삭제
    func deleteResult(_ result: RSIOptimizationResult) {
        RSIOptimizationStorageService.shared.deleteResult(id: result.id)
        loadSavedResults()

        if currentResult?.id == result.id {
            currentResult = nil
        }
    }

    /// 마켓 목록 로드
    func loadMarkets() {
        guard markets.isEmpty else { return }
        isLoadingMarkets = true

        Task {
            do {
                let loadedMarkets = try await UpbitAPIService.shared.fetchMarkets()
                    .filter { $0.market.hasPrefix("KRW-") }
                    .sorted { $0.market < $1.market }

                await MainActor.run {
                    self.markets = loadedMarkets
                    self.isLoadingMarkets = false
                }
            } catch {
                await MainActor.run {
                    self.isLoadingMarkets = false
                }
            }
        }
    }

    // MARK: - Private Methods

    private func validateConfig() -> Bool {
        guard !config.baseConfig.ticker.isEmpty else {
            errorMessage = "마켓을 선택해주세요."
            showError = true
            return false
        }

        guard !config.buyLevelRanges.isEmpty else {
            errorMessage = "매수 레벨을 추가해주세요."
            showError = true
            return false
        }

        return true
    }

    private func loadSavedResults() {
        savedResults = RSIOptimizationStorageService.shared.loadResults()
    }
}
