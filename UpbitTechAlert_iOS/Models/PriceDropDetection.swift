//
//  PriceDropDetection.swift
//  UpbitTechAlert
//
//  급락/급등 감지 설정 및 결과 모델
//

import Foundation
import SwiftUI

// MARK: - 급락 감지 방식

enum PriceDropDetectionType: String, Codable, CaseIterable {
    case previousClose = "직전 종가 대비"
    case currentOpen = "시가 대비"
    case nCandlesAgo = "N캔들 전 대비"
    case recentHigh = "고점 대비"

    var description: String {
        switch self {
        case .previousClose:
            return "이전 캔들 종가 대비 현재 종가"
        case .currentOpen:
            return "현재 캔들 시가 대비 종가"
        case .nCandlesAgo:
            return "N개 전 캔들 종가 대비 현재 종가"
        case .recentHigh:
            return "최근 N캔들 중 최고가 대비 현재 종가"
        }
    }
}

// MARK: - 급락 감지 설정

struct PriceDropConfig: Codable, Equatable {
    var isEnabled: Bool = false
    var detectionType: PriceDropDetectionType = .previousClose
    var threshold: Double = -3.0  // 기본 -3%
    var nCandlePeriod: Int = 5    // N캔들 전 대비에서 사용
    var highLookbackPeriod: Int = 24  // 고점 대비에서 사용 (기본 24캔들 = 5분봉 기준 2시간)
}

// MARK: - 급락 감지 결과

struct DetectedPriceDrop: Identifiable, Codable {
    let id: UUID
    let candleIndex: Int              // 급락이 발생한 캔들 인덱스
    let changePercent: Double         // 변화율 (%)
    let basePrice: Double             // 기준 가격
    let currentPrice: Double          // 현재 가격
    let detectionType: PriceDropDetectionType
    let timestamp: Int64

    init(
        id: UUID = UUID(),
        candleIndex: Int,
        changePercent: Double,
        basePrice: Double,
        currentPrice: Double,
        detectionType: PriceDropDetectionType,
        timestamp: Int64
    ) {
        self.id = id
        self.candleIndex = candleIndex
        self.changePercent = changePercent
        self.basePrice = basePrice
        self.currentPrice = currentPrice
        self.detectionType = detectionType
        self.timestamp = timestamp
    }

    /// 마커에 표시할 텍스트
    var annotationText: String {
        return String(format: "급락 %.1f%%", changePercent)
    }

    /// 색상 (급락 정도에 따라)
    var color: Color {
        if changePercent <= -7.0 {
            return Color.red
        } else if changePercent <= -5.0 {
            return Color(red: 1.0, green: 0.3, blue: 0.3)
        } else {
            return Color(red: 1.0, green: 0.5, blue: 0.5)
        }
    }
}

// MARK: - 급등 감지 설정

struct PriceSpikeConfig: Codable, Equatable {
    var isEnabled: Bool = false
    var detectionType: PriceDropDetectionType = .previousClose  // 급락과 동일한 감지 방식 사용
    var threshold: Double = 3.0   // 기본 +3%
    var nCandlePeriod: Int = 5    // N캔들 전 대비에서 사용
}

// MARK: - 급등 감지 결과

struct DetectedPriceSpike: Identifiable, Codable {
    let id: UUID
    let candleIndex: Int              // 급등이 발생한 캔들 인덱스
    let changePercent: Double         // 변화율 (%)
    let basePrice: Double             // 기준 가격
    let currentPrice: Double          // 현재 가격
    let detectionType: PriceDropDetectionType
    let timestamp: Int64

    init(
        id: UUID = UUID(),
        candleIndex: Int,
        changePercent: Double,
        basePrice: Double,
        currentPrice: Double,
        detectionType: PriceDropDetectionType,
        timestamp: Int64
    ) {
        self.id = id
        self.candleIndex = candleIndex
        self.changePercent = changePercent
        self.basePrice = basePrice
        self.currentPrice = currentPrice
        self.detectionType = detectionType
        self.timestamp = timestamp
    }

    /// 마커에 표시할 텍스트
    var annotationText: String {
        return String(format: "급등 +%.1f%%", changePercent)
    }

    /// 색상 (급등 정도에 따라)
    var color: Color {
        if changePercent >= 7.0 {
            return Color.green
        } else if changePercent >= 5.0 {
            return Color(red: 0.3, green: 0.8, blue: 0.3)
        } else {
            return Color(red: 0.5, green: 0.7, blue: 0.5)
        }
    }
}
