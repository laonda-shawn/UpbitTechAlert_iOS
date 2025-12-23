//
//  BacktestViewModel.swift
//  UpbitTechAlert_iOS
//
//  백테스트 뷰모델 (iOS)
//

import Foundation
import SwiftUI

@MainActor
class BacktestViewModel: ObservableObject {

    // MARK: - Published Properties

    @Published var config = BacktestConfig()
    @Published var currentResult: BacktestResult?
    @Published var savedResults: [BacktestResult] = []

    @Published var isRunning = false
    @Published var progress: Double = 0
    @Published var statusMessage = ""

    @Published var showError = false
    @Published var errorMessage: String?

    // MARK: - Private Properties

    private var engine: BacktestEngine?
    private var runTask: Task<Void, Never>?

    // MARK: - Init

    init() {
        loadSavedResults()
    }

    // MARK: - Public Methods

    /// 백테스트 실행
    func runBacktest() {
        // 유효성 검사
        guard config.hasBuyCondition else {
            errorMessage = "매수 조건을 설정해주세요."
            showError = true
            return
        }

        guard config.hasSellCondition else {
            errorMessage = "매도 조건을 설정해주세요."
            showError = true
            return
        }

        isRunning = true
        progress = 0
        statusMessage = "준비 중..."
        currentResult = nil

        engine = BacktestEngine(config: config)

        runTask = Task {
            do {
                let result = try await engine!.run { [weak self] progress, message in
                    Task { @MainActor in
                        self?.progress = progress
                        self?.statusMessage = message
                    }
                }

                self.currentResult = result
                self.isRunning = false
                self.statusMessage = "완료"

            } catch let error as BacktestError {
                self.errorMessage = error.errorDescription
                self.showError = true
                self.isRunning = false

            } catch {
                self.errorMessage = error.localizedDescription
                self.showError = true
                self.isRunning = false
            }
        }
    }

    /// 백테스트 취소
    func cancelBacktest() {
        engine?.cancel()
        runTask?.cancel()
        isRunning = false
        statusMessage = "취소됨"
    }

    /// 결과 저장
    func saveCurrentResult() {
        guard let result = currentResult else { return }
        BacktestStorageService.shared.addResult(result)
        loadSavedResults()
    }

    /// 저장된 결과 로드
    func loadResult(_ result: BacktestResult) {
        currentResult = result
        config = result.config
    }

    /// 저장된 결과 삭제
    func deleteResult(_ result: BacktestResult) {
        BacktestStorageService.shared.deleteResult(id: result.id)
        loadSavedResults()

        if currentResult?.id == result.id {
            currentResult = nil
        }
    }

    // MARK: - Private Methods

    private func loadSavedResults() {
        savedResults = BacktestStorageService.shared.loadResults()
    }
}
