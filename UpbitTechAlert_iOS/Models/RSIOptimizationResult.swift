//
//  RSIOptimizationResult.swift
//  UpbitTechAlert
//
//  RSI 백테스트 최적화 결과 모델
//

import Foundation

/// 단일 RSI 조합 결과
struct RSICombinationResult: Codable, Identifiable, Equatable {
    let id: UUID
    let rsiLevels: [RSIBuyLevel]     // 테스트한 RSI 레벨들
    let sellRSI: Double               // 매도 RSI 임계값
    let targetProfit: Double?         // 목표 수익률 (%), nil = 미사용
    let backtestResult: BacktestResult

    init(id: UUID = UUID(), rsiLevels: [RSIBuyLevel], sellRSI: Double, targetProfit: Double? = nil, backtestResult: BacktestResult) {
        self.id = id
        self.rsiLevels = rsiLevels
        self.sellRSI = sellRSI
        self.targetProfit = targetProfit
        self.backtestResult = backtestResult
    }

    // MARK: - 빠른 접근 속성

    var totalProfit: Double { backtestResult.totalProfit }
    var totalProfitPercent: Double { backtestResult.totalProfitPercent }
    var totalTrades: Int { backtestResult.totalTrades }
    var winRate: Double { backtestResult.winRate }
    var maxDrawdownPercent: Double { backtestResult.maxDrawdownPercent }
    var winningTrades: Int { backtestResult.winningTrades }
    var losingTrades: Int { backtestResult.losingTrades }
    var profitLossRatio: Double { backtestResult.profitLossRatio }

    // MARK: - 표시 문자열

    /// RSI 레벨 표시 (예: "30/25")
    var rsiLevelsDisplay: String {
        rsiLevels.map { "\(Int($0.rsiThreshold))" }.joined(separator: "/")
    }

    /// 투자 비율 표시 (예: "50%/50%")
    var ratiosDisplay: String {
        rsiLevels.map { "\(Int($0.investmentRatio * 100))%" }.joined(separator: "/")
    }

    /// 상세 레벨 표시 (예: "1차: RSI 30 (50%) / 2차: RSI 25 (50%)")
    var detailedLevelsDisplay: String {
        rsiLevels.enumerated().map { index, level in
            "\(index + 1)차: RSI \(Int(level.rsiThreshold)) (\(Int(level.investmentRatio * 100))%)"
        }.joined(separator: " / ")
    }

    /// 목표 수익률 표시 문자열
    var targetProfitDisplay: String {
        if let tp = targetProfit {
            return String(format: "%.1f%%", tp)
        }
        return "-"
    }
}

/// 전체 결과 기반 통계 (Top 20 저장 전 계산)
struct RSIOptimizationStatistics: Codable, Equatable {
    let totalCount: Int              // 전체 테스트된 조합 수
    let profitableCount: Int         // 수익 조합 수
    let losingCount: Int             // 손실 조합 수
    let averageProfit: Double        // 전체 평균 수익
    let averageProfitPercent: Double // 전체 평균 수익률
    let profitStdDev: Double         // 수익 표준편차

    var profitableRatio: Double {
        totalCount > 0 ? Double(profitableCount) / Double(totalCount) * 100 : 0
    }

    init(totalCount: Int, profitableCount: Int, averageProfit: Double, averageProfitPercent: Double, profitStdDev: Double) {
        self.totalCount = totalCount
        self.profitableCount = profitableCount
        self.losingCount = totalCount - profitableCount
        self.averageProfit = averageProfit
        self.averageProfitPercent = averageProfitPercent
        self.profitStdDev = profitStdDev
    }
}

/// 전체 최적화 결과
struct RSIOptimizationResult: Codable, Identifiable, Equatable {
    let id: UUID
    let config: RSIOptimizationConfig
    let allResults: [RSICombinationResult]
    let totalCombinationsTested: Int
    let totalExecutionTime: TimeInterval
    let createdAt: Date

    // 전체 결과 기반 통계 (Top 20 저장 전 계산됨)
    var fullStatistics: RSIOptimizationStatistics?

    // 차트 표시용 캔들 데이터 (저장 시 제외)
    var candles: [Candle]?

    enum CodingKeys: String, CodingKey {
        case id, config, allResults, totalCombinationsTested, totalExecutionTime, createdAt, fullStatistics
        // candles는 제외 (저장하지 않음)
    }

    // Equatable 수동 구현 (candles 제외)
    static func == (lhs: RSIOptimizationResult, rhs: RSIOptimizationResult) -> Bool {
        lhs.id == rhs.id &&
        lhs.config == rhs.config &&
        lhs.allResults == rhs.allResults &&
        lhs.totalCombinationsTested == rhs.totalCombinationsTested &&
        lhs.totalExecutionTime == rhs.totalExecutionTime &&
        lhs.createdAt == rhs.createdAt &&
        lhs.fullStatistics == rhs.fullStatistics
    }

    init(
        id: UUID = UUID(),
        config: RSIOptimizationConfig,
        allResults: [RSICombinationResult],
        totalCombinationsTested: Int,
        totalExecutionTime: TimeInterval,
        createdAt: Date = Date(),
        candles: [Candle]? = nil,
        fullStatistics: RSIOptimizationStatistics? = nil
    ) {
        self.id = id
        self.config = config
        self.allResults = allResults
        self.totalCombinationsTested = totalCombinationsTested
        self.totalExecutionTime = totalExecutionTime
        self.createdAt = createdAt
        self.candles = candles
        self.fullStatistics = fullStatistics
    }

    // MARK: - 상위 N개 결과

    /// 수익순 상위 결과 (이미 수익순 정렬되어 있으므로 prefix만 사용)
    func topResults(count: Int = 20) -> [RSICombinationResult] {
        Array(allResults.prefix(count))
    }

    /// 승률순 상위 결과
    func topResultsByWinRate(count: Int = 20) -> [RSICombinationResult] {
        Array(allResults.sorted { $0.winRate > $1.winRate }.prefix(count))
    }

    /// MDD 낮은순 상위 결과
    func topResultsByLowMDD(count: Int = 20) -> [RSICombinationResult] {
        Array(allResults.sorted { $0.maxDrawdownPercent < $1.maxDrawdownPercent }.prefix(count))
    }

    // MARK: - 최고/최저 결과

    /// 최고 수익 결과
    var bestResult: RSICombinationResult? {
        allResults.max { $0.totalProfit < $1.totalProfit }
    }

    /// 최저 수익 결과
    var worstResult: RSICombinationResult? {
        allResults.min { $0.totalProfit < $1.totalProfit }
    }

    /// 최고 승률 결과
    var highestWinRateResult: RSICombinationResult? {
        allResults.max { $0.winRate < $1.winRate }
    }

    /// 최저 MDD 결과
    var lowestMDDResult: RSICombinationResult? {
        allResults.min { $0.maxDrawdownPercent < $1.maxDrawdownPercent }
    }

    // MARK: - 통계 (fullStatistics 우선 사용, 없으면 allResults 기반)

    /// 평균 수익 (전체 결과 기준)
    var averageProfit: Double {
        if let stats = fullStatistics { return stats.averageProfit }
        guard !allResults.isEmpty else { return 0 }
        return allResults.reduce(0) { $0 + $1.totalProfit } / Double(allResults.count)
    }

    /// 평균 수익률 (%) (전체 결과 기준)
    var averageProfitPercent: Double {
        if let stats = fullStatistics { return stats.averageProfitPercent }
        guard !allResults.isEmpty else { return 0 }
        return allResults.reduce(0) { $0 + $1.totalProfitPercent } / Double(allResults.count)
    }

    /// 수익 표준편차 (전체 결과 기준)
    var profitStdDev: Double {
        if let stats = fullStatistics { return stats.profitStdDev }
        guard allResults.count > 1 else { return 0 }
        let mean = averageProfit
        let variance = allResults.reduce(0) { $0 + pow($1.totalProfit - mean, 2) } / Double(allResults.count - 1)
        return sqrt(variance)
    }

    /// 수익 조합 수 (전체 결과 기준)
    var profitableCount: Int {
        if let stats = fullStatistics { return stats.profitableCount }
        return allResults.filter { $0.totalProfit > 0 }.count
    }

    /// 손실 조합 수 (전체 결과 기준)
    var losingCount: Int {
        if let stats = fullStatistics { return stats.losingCount }
        return allResults.filter { $0.totalProfit <= 0 }.count
    }

    /// 수익 조합 비율 (%) (전체 결과 기준)
    var profitableRatio: Double {
        if let stats = fullStatistics { return stats.profitableRatio }
        guard !allResults.isEmpty else { return 0 }
        return Double(profitableCount) / Double(allResults.count) * 100
    }

    /// 평균 거래 횟수
    var averageTrades: Double {
        guard !allResults.isEmpty else { return 0 }
        return Double(allResults.reduce(0) { $0 + $1.totalTrades }) / Double(allResults.count)
    }

    /// 평균 승률 (%)
    var averageWinRate: Double {
        guard !allResults.isEmpty else { return 0 }
        return allResults.reduce(0) { $0 + $1.winRate } / Double(allResults.count)
    }

    /// 평균 MDD (%)
    var averageMDD: Double {
        guard !allResults.isEmpty else { return 0 }
        return allResults.reduce(0) { $0 + $1.maxDrawdownPercent } / Double(allResults.count)
    }

    // MARK: - 표시 문자열

    /// 실행 시간 표시
    var executionTimeDisplay: String {
        if totalExecutionTime < 60 {
            return String(format: "%.1f초", totalExecutionTime)
        } else if totalExecutionTime < 3600 {
            let minutes = Int(totalExecutionTime / 60)
            let seconds = Int(totalExecutionTime) % 60
            return "\(minutes)분 \(seconds)초"
        } else {
            let hours = Int(totalExecutionTime / 3600)
            let minutes = Int((Int(totalExecutionTime) % 3600) / 60)
            return "\(hours)시간 \(minutes)분"
        }
    }

    /// 생성 시간 표시
    var createdAtDisplay: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy.MM.dd HH:mm"
        return formatter.string(from: createdAt)
    }
}

// MARK: - 최적화 결과 저장 서비스

class RSIOptimizationStorageService {
    static let shared = RSIOptimizationStorageService()
    private let legacyUserDefaultsKey = "rsiOptimizationSavedResults"
    private let storageDirectoryName = "RSIOptimizationResults"
    private let indexFileName = "index.json"
    private let lock = NSLock()

    private init() {
        // 앱 시작 시 마이그레이션 수행
        migrateFromUserDefaultsIfNeeded()
    }

    // MARK: - 파일 저장소 경로

    private var storageDirectoryURL: URL {
        let documentsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return documentsURL.appendingPathComponent(storageDirectoryName)
    }

    private var indexFileURL: URL {
        storageDirectoryURL.appendingPathComponent(indexFileName)
    }

    private func resultFileURL(for id: UUID) -> URL {
        storageDirectoryURL.appendingPathComponent("\(id.uuidString).json")
    }

    private func ensureStorageDirectoryExists() {
        let fileManager = FileManager.default
        if !fileManager.fileExists(atPath: storageDirectoryURL.path) {
            try? fileManager.createDirectory(at: storageDirectoryURL, withIntermediateDirectories: true)
        }
    }

    // MARK: - 인덱스 관리 (결과 목록 메타데이터)

    private struct ResultIndex: Codable {
        let id: UUID
        let createdAt: Date
        let ticker: String
        let totalCombinationsTested: Int
    }

    private func saveIndex(_ indices: [ResultIndex]) {
        ensureStorageDirectoryExists()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(indices) {
            try? data.write(to: indexFileURL, options: .atomic)
        }
    }

    private func loadIndex() -> [ResultIndex] {
        guard let data = try? Data(contentsOf: indexFileURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([ResultIndex].self, from: data)) ?? []
    }

    // MARK: - 파일 기반 저장/로드

    func saveResults(_ results: [RSIOptimizationResult]) {
        lock.lock()
        defer { lock.unlock() }

        ensureStorageDirectoryExists()

        // 기존 파일 모두 삭제
        let existingIndices = loadIndex()
        for index in existingIndices {
            try? FileManager.default.removeItem(at: resultFileURL(for: index.id))
        }

        // 새 결과 저장
        var newIndices: [ResultIndex] = []
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601

        for result in results {
            if let data = try? encoder.encode(result) {
                try? data.write(to: resultFileURL(for: result.id), options: .atomic)
                newIndices.append(ResultIndex(
                    id: result.id,
                    createdAt: result.createdAt,
                    ticker: result.config.baseConfig.ticker,
                    totalCombinationsTested: result.totalCombinationsTested
                ))
            }
        }

        saveIndex(newIndices)
    }

    func loadResults() -> [RSIOptimizationResult] {
        lock.lock()
        defer { lock.unlock() }

        let indices = loadIndex()
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        var results: [RSIOptimizationResult] = []
        for index in indices {
            let fileURL = resultFileURL(for: index.id)
            if let data = try? Data(contentsOf: fileURL),
               let result = try? decoder.decode(RSIOptimizationResult.self, from: data) {
                results.append(result)
            }
        }

        return results.sorted { $0.createdAt > $1.createdAt }
    }

    func addResult(_ result: RSIOptimizationResult) {
        lock.lock()
        defer { lock.unlock() }

        ensureStorageDirectoryExists()

        // 새 결과 파일 저장
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(result) {
            try? data.write(to: resultFileURL(for: result.id), options: .atomic)
        }

        // 인덱스 업데이트
        var indices = loadIndex()
        indices.insert(ResultIndex(
            id: result.id,
            createdAt: result.createdAt,
            ticker: result.config.baseConfig.ticker,
            totalCombinationsTested: result.totalCombinationsTested
        ), at: 0)

        // 최대 10개 유지, 초과분 삭제
        if indices.count > 10 {
            let toRemove = indices.suffix(from: 10)
            for index in toRemove {
                try? FileManager.default.removeItem(at: resultFileURL(for: index.id))
            }
            indices = Array(indices.prefix(10))
        }

        saveIndex(indices)
    }

    func deleteResult(id: UUID) {
        lock.lock()
        defer { lock.unlock() }

        // 파일 삭제
        try? FileManager.default.removeItem(at: resultFileURL(for: id))

        // 인덱스에서 제거
        var indices = loadIndex()
        indices.removeAll { $0.id == id }
        saveIndex(indices)
    }

    // MARK: - UserDefaults에서 마이그레이션

    private func migrateFromUserDefaultsIfNeeded() {
        // 이미 마이그레이션 되었는지 확인
        let migrationKey = "rsiOptimizationMigratedToFiles"
        if UserDefaults.standard.bool(forKey: migrationKey) {
            return
        }

        // 기존 UserDefaults 데이터 로드
        guard let data = UserDefaults.standard.data(forKey: legacyUserDefaultsKey),
              let legacyResults = try? JSONDecoder().decode([RSIOptimizationResult].self, from: data) else {
            UserDefaults.standard.set(true, forKey: migrationKey)
            return
        }

        // 파일로 마이그레이션
        ensureStorageDirectoryExists()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601

        var indices: [ResultIndex] = []
        for result in legacyResults.prefix(10) {
            if let fileData = try? encoder.encode(result) {
                try? fileData.write(to: resultFileURL(for: result.id), options: .atomic)
                indices.append(ResultIndex(
                    id: result.id,
                    createdAt: result.createdAt,
                    ticker: result.config.baseConfig.ticker,
                    totalCombinationsTested: result.totalCombinationsTested
                ))
            }
        }
        saveIndex(indices)

        // 기존 UserDefaults 데이터 삭제
        UserDefaults.standard.removeObject(forKey: legacyUserDefaultsKey)
        UserDefaults.standard.set(true, forKey: migrationKey)

        print("[RSIOptimizationStorageService] UserDefaults에서 파일 저장소로 마이그레이션 완료: \(indices.count)개 결과")
    }

    /// 저장소 정리 (모든 데이터 삭제)
    func clearAllData() {
        lock.lock()
        defer { lock.unlock() }

        try? FileManager.default.removeItem(at: storageDirectoryURL)
        ensureStorageDirectoryExists()
    }

    // MARK: - JSON 파일 내보내기/불러오기

    /// 결과를 JSON 데이터로 내보내기
    func exportToJSON(_ result: RSIOptimizationResult) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(result)
    }

    /// JSON 데이터에서 결과 불러오기
    func importFromJSON(_ data: Data) -> RSIOptimizationResult? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(RSIOptimizationResult.self, from: data)
    }

    /// 파일 URL에서 결과 불러오기
    func importFromFile(_ url: URL) -> RSIOptimizationResult? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return importFromJSON(data)
    }

    /// 결과를 파일로 저장 (atomic 쓰기)
    func exportToFile(_ result: RSIOptimizationResult, to url: URL) throws {
        guard let data = exportToJSON(result) else {
            throw NSError(domain: "RSIOptimizationStorageService", code: 1,
                         userInfo: [NSLocalizedDescriptionKey: "JSON 인코딩 실패"])
        }
        try data.write(to: url, options: .atomic)
    }

    /// 기본 파일명 생성
    func defaultFileName(for result: RSIOptimizationResult) -> String {
        let ticker = result.config.baseConfig.ticker.replacingOccurrences(of: "KRW-", with: "")
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyyMMdd_HHmmss"
        let dateStr = dateFormatter.string(from: result.createdAt)
        return "RSI최적화_\(ticker)_\(dateStr).json"
    }
}
