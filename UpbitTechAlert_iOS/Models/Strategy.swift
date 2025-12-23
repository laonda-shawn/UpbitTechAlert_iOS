//
//  Strategy.swift
//  UpbitTechAlert
//
//  트레이딩 전략 정의
//

import Foundation

enum Strategy: String, Codable, CaseIterable {
    case rsi = "RSI"
    case bollingerBand = "볼린저밴드"
    case chartPattern = "차트패턴"

    var displayName: String {
        return self.rawValue
    }
}

enum AlertType: String, Codable {
    case buy = "매수"
    case sell = "매도"

    var displayName: String {
        return self.rawValue
    }
}

enum BollingerCondition: String, Codable, CaseIterable {
    case lowerDownBreak = "하단 하락 돌파"
    case lowerUpBreak = "하단 상승 돌파"
    case middleDownBreak = "중단 하락 돌파"
    case middleUpBreak = "중단 상승 돌파"
    case upperDownBreak = "상단 하락 돌파"
    case upperUpBreak = "상단 상승 돌파"

    var displayName: String {
        return self.rawValue
    }
}

// MARK: - 차트 패턴 관련 Enum

enum ChartPatternType: String, Codable, CaseIterable {
    case triangle = "삼각수렴"
    case headAndShoulders = "헤드앤숄더"
    case doubleTopBottom = "이중천정/바닥"

    var displayName: String {
        return self.rawValue
    }
}

enum TriangleType: String, Codable, CaseIterable {
    case symmetric = "대칭삼각형"
    case ascending = "상승삼각형"
    case descending = "하락삼각형"

    var displayName: String {
        return self.rawValue
    }
}

enum HeadAndShouldersType: String, Codable, CaseIterable {
    case top = "상단 (하락 전환)"
    case bottom = "하단 (상승 전환)"

    var displayName: String {
        return self.rawValue
    }
}

enum DoubleTopBottomType: String, Codable, CaseIterable {
    case doubleTop = "이중천정"
    case doubleBottom = "이중바닥"

    var displayName: String {
        return self.rawValue
    }
}

enum PatternAlertCondition: String, Codable, CaseIterable {
    case onFormation = "패턴 형성 시"
    case onBreakout = "돌파 시"

    var displayName: String {
        return self.rawValue
    }
}
