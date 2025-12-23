//
//  PriceDropOptimizationViewModel.swift
//  UpbitTechAlert_iOS
//
//  급락감지 최적화 ViewModel (iOS)
//

import Foundation
import SwiftUI

@MainActor
class PriceDropOptimizationViewModel: ObservableObject {

    // MARK: - Published Properties

    @Published var config = PriceDropOptimizationConfig()
    @Published var currentResult: PriceDropOptimizationResult?
    @Published var savedResults: [PriceDropOptimizationResult] = []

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

    private let engine = PriceDropOptimizationEngine()
    private var runTask: Task<Void, Never>?

    // MARK: - Initialization

    init() {
        loadSavedResults()
        loadMarkets()
        updateCombinationsCache()
    }

    // MARK: - 조합 수 캐싱

    func updateCombinationsCache() {
        cachedTotalCombinations = config.totalCombinations
        cachedEstimatedTime = config.estimatedExecutionTimeDisplay
    }

    // MARK: - 볼린저 타겟 토글

    func toggleBollingerTarget(_ target: BollingerTarget) {
        if config.bollingerTargets.contains(target) {
            config.bollingerTargets.remove(target)
        } else {
            config.bollingerTargets.insert(target)
        }
        updateCombinationsCache()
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
                    PriceDropOptimizationStorageService.shared.addResult(result)
                    await MainActor.run {
                        self.loadSavedResults()
                    }
                }

            } catch let error as PriceDropOptimizationError {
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
    func loadResult(_ result: PriceDropOptimizationResult) {
        currentResult = result
    }

    /// 저장된 결과 삭제
    func deleteResult(_ result: PriceDropOptimizationResult) {
        PriceDropOptimizationStorageService.shared.deleteResult(id: result.id)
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

        guard !config.timeframesToTest.isEmpty else {
            errorMessage = "시간대를 선택해주세요."
            showError = true
            return false
        }

        return true
    }

    private func loadSavedResults() {
        savedResults = PriceDropOptimizationStorageService.shared.loadResults()
    }
}
