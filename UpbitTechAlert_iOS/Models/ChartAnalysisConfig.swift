//
//  ChartAnalysisConfig.swift
//  UpbitTechAlert
//
//  차트 분석 설정 및 결과 모델
//

import Foundation
import SwiftUI

// MARK: - 분석 설정

struct ChartAnalysisConfig: Codable, Equatable {
    var ticker: String = "KRW-BTC"
    var timeframe: Timeframe = .oneHour
    var startDate: Date = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
    var endDate: Date = Date()
    var selectedPatterns: Set<PatternCondition.PatternSubType> = []
    var minConfidence: Double = 0.6  // 60%
    var showBollingerBands: Bool = true
    var priceDropConfig: PriceDropConfig = PriceDropConfig()  // 급락 감지 설정
    var priceSpikeConfig: PriceSpikeConfig = PriceSpikeConfig()  // 급등 감지 설정

    /// 예상 캔들 수 계산
    var estimatedCandleCount: Int {
        let totalMinutes = endDate.timeIntervalSince(startDate) / 60
        return Int(totalMinutes / Double(timeframe.minutes))
    }

    /// 분석 기간 문자열
    var displayDateRange: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM/dd"
        return "\(formatter.string(from: startDate)) ~ \(formatter.string(from: endDate))"
    }
}

// MARK: - 분석 결과

struct ChartAnalysisResult: Identifiable, Codable {
    let id: UUID
    let config: ChartAnalysisConfig
    let candles: [Candle]
    let detectedPatterns: [AnalyzedPattern]
    let detectedPriceDrops: [DetectedPriceDrop]  // 급락 감지 결과
    let detectedPriceSpikes: [DetectedPriceSpike]  // 급등 감지 결과
    let analysisTime: TimeInterval  // 분석 소요 시간
    let createdAt: Date

    init(
        id: UUID = UUID(),
        config: ChartAnalysisConfig,
        candles: [Candle],
        detectedPatterns: [AnalyzedPattern],
        detectedPriceDrops: [DetectedPriceDrop] = [],  // 기본값으로 기존 호환성 유지
        detectedPriceSpikes: [DetectedPriceSpike] = [],  // 기본값으로 기존 호환성 유지
        analysisTime: TimeInterval,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.config = config
        self.candles = candles
        self.detectedPatterns = detectedPatterns
        self.detectedPriceDrops = detectedPriceDrops
        self.detectedPriceSpikes = detectedPriceSpikes
        self.analysisTime = analysisTime
        self.createdAt = createdAt
    }

    /// 결과 요약 텍스트
    var summary: String {
        var text = "\(config.ticker) | \(config.timeframe.displayName) | 패턴 \(detectedPatterns.count)개"
        if !detectedPriceDrops.isEmpty {
            text += " | 급락 \(detectedPriceDrops.count)개"
        }
        if !detectedPriceSpikes.isEmpty {
            text += " | 급등 \(detectedPriceSpikes.count)개"
        }
        return text
    }
}

// MARK: - 분석된 패턴

struct AnalyzedPattern: Identifiable, Codable {
    let id: UUID
    let pattern: DetectedPattern
    let candleIndex: Int          // 패턴 종료 캔들 인덱스
    let annotationText: String    // 예: "이중 바닥 형성"
    let colorName: String         // 색상명 (Codable용)

    init(
        id: UUID = UUID(),
        pattern: DetectedPattern,
        candleIndex: Int,
        annotationText: String,
        colorName: String
    ) {
        self.id = id
        self.pattern = pattern
        self.candleIndex = candleIndex
        self.annotationText = annotationText
        self.colorName = colorName
    }

    /// Color 변환
    var color: Color {
        switch colorName {
        case "purple": return .purple
        case "green": return .green
        case "red": return .red
        case "orange": return .orange
        case "cyan": return .cyan
        case "pink": return .pink
        case "blue": return .blue
        default: return .gray
        }
    }
}

// MARK: - 패턴 색상 매핑

extension PatternCondition.PatternSubType {
    var color: Color {
        switch self {
        case .triangleSymmetric: return .purple
        case .triangleAscending: return .green
        case .triangleDescending: return .red
        case .hsTop: return .orange
        case .hsBottom: return .cyan
        case .doubleTop: return .pink
        case .doubleBottom: return .blue
        }
    }

    var colorName: String {
        switch self {
        case .triangleSymmetric: return "purple"
        case .triangleAscending: return "green"
        case .triangleDescending: return "red"
        case .hsTop: return "orange"
        case .hsBottom: return "cyan"
        case .doubleTop: return "pink"
        case .doubleBottom: return "blue"
        }
    }

    /// 라벨 텍스트
    var annotationLabel: String {
        switch self {
        case .triangleSymmetric: return "대칭삼각형"
        case .triangleAscending: return "상승삼각형"
        case .triangleDescending: return "하락삼각형"
        case .hsTop: return "헤드앤숄더"
        case .hsBottom: return "역헤드앤숄더"
        case .doubleTop: return "이중천정"
        case .doubleBottom: return "이중바닥"
        }
    }
}

// MARK: - 저장소 서비스

class ChartAnalysisStorageService {
    static let shared = ChartAnalysisStorageService()
    private let savedResultsKey = "chartAnalysisSavedResults"

    private init() {}

    func saveResults(_ results: [ChartAnalysisResult]) {
        do {
            let data = try JSONEncoder().encode(results)
            UserDefaults.standard.set(data, forKey: savedResultsKey)
        } catch {
            print("차트 분석 결과 저장 실패: \(error)")
        }
    }

    func loadResults() -> [ChartAnalysisResult] {
        guard let data = UserDefaults.standard.data(forKey: savedResultsKey) else {
            return []
        }
        do {
            return try JSONDecoder().decode([ChartAnalysisResult].self, from: data)
        } catch {
            print("차트 분석 결과 로드 실패: \(error)")
            return []
        }
    }

    func deleteResult(id: UUID) {
        var results = loadResults()
        results.removeAll { $0.id == id }
        saveResults(results)
    }

    func addResult(_ result: ChartAnalysisResult) {
        var results = loadResults()
        results.insert(result, at: 0)
        // 최대 20개 유지
        if results.count > 20 {
            results = Array(results.prefix(20))
        }
        saveResults(results)
    }
}
