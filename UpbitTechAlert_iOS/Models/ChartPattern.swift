//
//  ChartPattern.swift
//  UpbitTechAlert
//
//  차트 패턴 감지 관련 데이터 모델
//

import Foundation

// MARK: - 감지된 패턴 결과

struct DetectedPattern: Equatable, Codable {
    let patternType: ChartPatternType
    let subType: String                  // 세부 유형 (대칭삼각형, 이중천정 등)
    let direction: PatternDirection      // 예상 방향 (상승/하락)
    let confidence: Double               // 신뢰도 (0.0 - 1.0)
    let supportLevel: Double?            // 지지선
    let resistanceLevel: Double?         // 저항선
    let neckline: Double?                // 넥라인 (헤드앤숄더, 이중천정/바닥)
    let formationStartIndex: Int         // 패턴 시작 인덱스
    let formationEndIndex: Int           // 패턴 종료 인덱스
    let isComplete: Bool                 // 패턴 완성 여부
    let description: String              // 한글 설명 (알림용)
    
    // 이중천정/바닥 전용 추가 정보
    let firstPeakPrice: Double?          // 첫 번째 고점/저점 가격
    let secondPeakPrice: Double?         // 두 번째 고점/저점 가격
    let firstPeakIndex: Int?             // 첫 번째 고점/저점 인덱스
    let secondPeakIndex: Int?            // 두 번째 고점/저점 인덱스

    /// 신뢰도를 퍼센트 문자열로 반환
    var confidencePercent: String {
        return String(format: "%.1f%%", confidence * 100)
    }
    
    /// 이중천정/바닥 패턴의 상세 설명
    var detailedDescription: String {
        guard patternType == .doubleTopBottom,
              let first = firstPeakPrice,
              let second = secondPeakPrice else {
            return description
        }
        
        if direction == .bullish {
            // 이중바닥
            return "이중바닥: 1차 바닥 \(formatPrice(first))원, 2차 바닥 \(formatPrice(second))원"
        } else {
            // 이중천정
            return "이중천정: 1차 천정 \(formatPrice(first))원, 2차 천정 \(formatPrice(second))원"
        }
    }
    
    private func formatPrice(_ price: Double) -> String {
        if price >= 1000 {
            return String(format: "%.0f", price)
        } else if price >= 1 {
            return String(format: "%.2f", price)
        } else {
            return String(format: "%.4f", price)
        }
    }
}

// MARK: - 패턴 방향

enum PatternDirection: String, Codable {
    case bullish = "상승"
    case bearish = "하락"

    var displayName: String {
        return self.rawValue
    }
}

// MARK: - 피벗 포인트

struct PivotPoint {
    let index: Int
    let price: Double
    let type: PivotType
}

enum PivotType {
    case high  // 고점
    case low   // 저점
}

// MARK: - 패턴 조건 (복수 선택용)

/// 개별 패턴 조건 설정
struct PatternCondition: Codable, Equatable, Hashable, Identifiable {
    let id: UUID
    let patternType: ChartPatternType
    let subType: PatternSubType

    var displayName: String {
        return subType.displayName
    }

    private enum CodingKeys: String, CodingKey {
        case id, patternType, subType
    }

    /// 패턴 세부 유형을 하나의 enum으로 통합
    enum PatternSubType: String, Codable, Hashable, CaseIterable {
        // 삼각수렴
        case triangleSymmetric = "대칭삼각형"
        case triangleAscending = "상승삼각형"
        case triangleDescending = "하락삼각형"
        // 헤드앤숄더
        case hsTop = "헤드앤숄더 상단"
        case hsBottom = "역헤드앤숄더"
        // 이중천정/바닥
        case doubleTop = "이중천정"
        case doubleBottom = "이중바닥"

        var displayName: String {
            return self.rawValue
        }

        var patternType: ChartPatternType {
            switch self {
            case .triangleSymmetric, .triangleAscending, .triangleDescending:
                return .triangle
            case .hsTop, .hsBottom:
                return .headAndShoulders
            case .doubleTop, .doubleBottom:
                return .doubleTopBottom
            }
        }

        var triangleType: TriangleType? {
            switch self {
            case .triangleSymmetric: return .symmetric
            case .triangleAscending: return .ascending
            case .triangleDescending: return .descending
            default: return nil
            }
        }

        var hsType: HeadAndShouldersType? {
            switch self {
            case .hsTop: return .top
            case .hsBottom: return .bottom
            default: return nil
            }
        }

        var dtbType: DoubleTopBottomType? {
            switch self {
            case .doubleTop: return .doubleTop
            case .doubleBottom: return .doubleBottom
            default: return nil
            }
        }

        /// 모든 서브타입 목록
        static var allCases: [PatternSubType] {
            return [
                .triangleSymmetric, .triangleAscending, .triangleDescending,
                .hsTop, .hsBottom,
                .doubleTop, .doubleBottom
            ]
        }
    }

    init(id: UUID = UUID(), subType: PatternSubType) {
        self.id = id
        self.patternType = subType.patternType
        self.subType = subType
    }
}
