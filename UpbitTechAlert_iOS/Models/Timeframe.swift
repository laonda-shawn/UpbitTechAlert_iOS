//
//  Timeframe.swift
//  UpbitTechAlert
//
//  차트 시간대 정의
//

import Foundation

enum Timeframe: String, Codable, CaseIterable {
    case oneMinute = "1m"
    case threeMinutes = "3m"
    case fiveMinutes = "5m"
    case tenMinutes = "10m"
    case fifteenMinutes = "15m"
    case thirtyMinutes = "30m"
    case oneHour = "1h"
    case fourHours = "4h"
    case oneDay = "1d"

    var displayName: String {
        switch self {
        case .oneMinute: return "1분"
        case .threeMinutes: return "3분"
        case .fiveMinutes: return "5분"
        case .tenMinutes: return "10분"
        case .fifteenMinutes: return "15분"
        case .thirtyMinutes: return "30분"
        case .oneHour: return "1시간"
        case .fourHours: return "4시간"
        case .oneDay: return "일봉"
        }
    }

    var minutes: Int {
        switch self {
        case .oneMinute: return 1
        case .threeMinutes: return 3
        case .fiveMinutes: return 5
        case .tenMinutes: return 10
        case .fifteenMinutes: return 15
        case .thirtyMinutes: return 30
        case .oneHour: return 60
        case .fourHours: return 240
        case .oneDay: return 1440
        }
    }

    var apiParameter: String {
        switch self {
        case .oneMinute: return "1"
        case .threeMinutes: return "3"
        case .fiveMinutes: return "5"
        case .tenMinutes: return "10"
        case .fifteenMinutes: return "15"
        case .thirtyMinutes: return "30"
        case .oneHour: return "60"
        case .fourHours: return "240"
        case .oneDay: return "days"  // 일봉은 별도 API 엔드포인트 사용
        }
    }

    /// 일봉 여부
    var isDaily: Bool {
        return self == .oneDay
    }
    
    /// 차트 패턴 분석을 위한 최적 봉 개수 (균형 잡힌 설정)
    var optimalLookbackPeriod: Int {
        switch self {
        case .oneMinute:
            return 100  // ~1.6시간
        case .threeMinutes:
            return 80   // ~4시간
        case .fiveMinutes:
            return 60   // ~5시간
        case .tenMinutes:
            return 54   // ~9시간
        case .fifteenMinutes:
            return 48   // ~12시간
        case .thirtyMinutes:
            return 48   // ~24시간 (1일)
        case .oneHour:
            return 48   // ~2일
        case .fourHours:
            return 36   // ~6일
        case .oneDay:
            return 60   // ~60일
        }
    }
    
    /// 분석 기간에 대한 설명
    func lookbackPeriodDescription(candleCount: Int) -> String {
        let totalMinutes = minutes * candleCount
        let hours = totalMinutes / 60
        let days = hours / 24
        
        if days >= 1 {
            let remainingHours = hours % 24
            if remainingHours > 0 {
                return "\(days)일 \(remainingHours)시간"
            } else {
                return "\(days)일"
            }
        } else if hours >= 1 {
            let remainingMinutes = totalMinutes % 60
            if remainingMinutes > 0 {
                return "\(hours)시간 \(remainingMinutes)분"
            } else {
                return "\(hours)시간"
            }
        } else {
            return "\(totalMinutes)분"
        }
    }
}

