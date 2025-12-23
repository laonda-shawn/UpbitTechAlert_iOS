//
//  ChartPatternDetector.swift
//  UpbitTechAlert
//
//  차트 패턴 감지 알고리즘
//

import Foundation

class ChartPatternDetector {

    // MARK: - 설정값

    private let pivotWindowSize = 5              // 피벗 포인트 감지 윈도우 (3→5: 더 견고한 감지)
    private let shoulderTolerancePercent = 0.05  // 어깨 대칭 허용 오차 (5%)
    private let peakTolerancePercent = 0.015     // 이중천정/바닥 허용 오차 (1.5%: 균형잡힌 설정)
    private let minPeakDistance = 12             // 최소 피크 간격 (12캔들 = 10분봉 기준 2시간)
    private let minProminencePercent = 0.015     // 최소 돌출도 1.5%
    private let minWMDepthPercent = 0.03         // W/M 형태 최소 깊이 3%

    // MARK: - 메인 감지 진입점

    /// 설정에 따라 패턴을 감지합니다
    static func detectPattern(
        candles: [Candle],
        patternType: ChartPatternType,
        triangleType: TriangleType? = nil,
        hsType: HeadAndShouldersType? = nil,
        dtbType: DoubleTopBottomType? = nil,
        lookbackPeriod: Int = 50
    ) -> DetectedPattern? {
        let detector = ChartPatternDetector()
        let relevantCandles = Array(candles.suffix(lookbackPeriod))

        guard relevantCandles.count >= 20 else { return nil }

        switch patternType {
        case .triangle:
            return detector.detectTriangle(candles: relevantCandles, requestedType: triangleType)
        case .headAndShoulders:
            return detector.detectHeadAndShoulders(candles: relevantCandles, requestedType: hsType)
        case .doubleTopBottom:
            return detector.detectDoubleTopBottom(candles: relevantCandles, requestedType: dtbType)
        }
    }

    /// 복수 패턴 조건에서 매칭되는 패턴을 감지합니다
    /// - Returns: 감지된 첫 번째 패턴 (OR 조건)
    static func detectPatternFromConditions(
        candles: [Candle],
        conditions: [PatternCondition],
        lookbackPeriod: Int = 50
    ) -> DetectedPattern? {
        let detector = ChartPatternDetector()
        let relevantCandles = Array(candles.suffix(lookbackPeriod))

        guard relevantCandles.count >= 20 else { return nil }

        for condition in conditions {
            let pattern: DetectedPattern?

            switch condition.subType {
            // 삼각수렴
            case .triangleSymmetric:
                pattern = detector.detectTriangle(candles: relevantCandles, requestedType: .symmetric)
            case .triangleAscending:
                pattern = detector.detectTriangle(candles: relevantCandles, requestedType: .ascending)
            case .triangleDescending:
                pattern = detector.detectTriangle(candles: relevantCandles, requestedType: .descending)
            // 헤드앤숄더
            case .hsTop:
                pattern = detector.detectHeadAndShoulders(candles: relevantCandles, requestedType: .top)
            case .hsBottom:
                pattern = detector.detectHeadAndShoulders(candles: relevantCandles, requestedType: .bottom)
            // 이중천정/바닥
            case .doubleTop:
                pattern = detector.detectDoubleTopBottom(candles: relevantCandles, requestedType: .doubleTop)
            case .doubleBottom:
                pattern = detector.detectDoubleTopBottom(candles: relevantCandles, requestedType: .doubleBottom)
            }

            if let detected = pattern, detected.isComplete {
                return detected
            }
        }

        return nil
    }

    /// 돌파 여부를 확인합니다
    /// - 2캔들 연속 돌파 확인
    /// - 넥라인에서 3% 이내에서만 돌파 인정 (너무 늦은 진입 방지)
    static func checkBreakout(candles: [Candle], pattern: DetectedPattern) -> Bool {
        guard candles.count >= 2,
              let currentCandle = candles.last,
              let previousCandle = candles.dropLast().last else { return false }

        let currentPrice = currentCandle.tradePrice
        let previousPrice = previousCandle.tradePrice
        let maxDistancePercent = 0.03  // 넥라인에서 최대 3% 이내에서만 진입

        switch pattern.direction {
        case .bullish:
            // 상승 돌파: 2캔들 연속 저항선/넥라인 위에 있어야 돌파 인정
            if let resistance = pattern.resistanceLevel ?? pattern.neckline {
                let isBreakout = previousPrice > resistance && currentPrice > resistance
                let distancePercent = (currentPrice - resistance) / resistance
                // 넥라인에서 3% 이상 멀어지면 진입하지 않음 (너무 늦은 매수 방지)
                return isBreakout && distancePercent <= maxDistancePercent
            }
        case .bearish:
            // 하락 돌파: 2캔들 연속 지지선/넥라인 아래에 있어야 돌파 인정
            if let support = pattern.supportLevel ?? pattern.neckline {
                let isBreakout = previousPrice < support && currentPrice < support
                let distancePercent = (support - currentPrice) / support
                // 넥라인에서 3% 이상 멀어지면 진입하지 않음 (너무 늦은 매도 방지)
                return isBreakout && distancePercent <= maxDistancePercent
            }
        }
        return false
    }

    // MARK: - 피벗 포인트 감지 (scipy find_peaks prominence 알고리즘 기반)

    private func findPivotPoints(candles: [Candle]) -> [PivotPoint] {
        var pivots: [PivotPoint] = []
        let windowSize = pivotWindowSize

        guard candles.count > windowSize * 2 else { return pivots }

        // 고가/저가 배열 추출
        let highs = candles.map { $0.highPrice }
        let lows = candles.map { $0.lowPrice }

        for i in windowSize..<(candles.count - windowSize) {
            let currentHigh = highs[i]
            let currentLow = lows[i]

            // 고점 피벗 확인
            var isPivotHigh = true
            for j in (i - windowSize)..<i {
                if highs[j] > currentHigh {
                    isPivotHigh = false
                    break
                }
            }
            if isPivotHigh {
                for j in (i + 1)...(i + windowSize) {
                    if highs[j] > currentHigh {
                        isPivotHigh = false
                        break
                    }
                }
            }

            // 고점 피벗이면 prominence 계산 (scipy find_peaks 알고리즘)
            if isPivotHigh {
                let prominence = calculateProminence(data: highs, peakIndex: i, isPeak: true)
                let prominencePercent = prominence / currentHigh

                // 최소 돌출도 이상인 경우만 진짜 피벗으로 인정
                if prominencePercent >= minProminencePercent {
                    pivots.append(PivotPoint(index: i, price: currentHigh, type: .high))
                }
            }

            // 저점 피벗 확인
            var isPivotLow = true
            for j in (i - windowSize)..<i {
                if lows[j] < currentLow {
                    isPivotLow = false
                    break
                }
            }
            if isPivotLow {
                for j in (i + 1)...(i + windowSize) {
                    if lows[j] < currentLow {
                        isPivotLow = false
                        break
                    }
                }
            }

            // 저점 피벗이면 prominence 계산
            if isPivotLow {
                let prominence = calculateProminence(data: lows, peakIndex: i, isPeak: false)
                let prominencePercent = prominence / currentLow

                // 최소 돌출도 이상인 경우만 진짜 피벗으로 인정
                if prominencePercent >= minProminencePercent {
                    pivots.append(PivotPoint(index: i, price: currentLow, type: .low))
                }
            }
        }

        return pivots.sorted { $0.index < $1.index }
    }

    /// scipy find_peaks의 prominence 계산 알고리즘
    /// - Parameters:
    ///   - data: 가격 데이터 배열
    ///   - peakIndex: 피크/저점의 인덱스
    ///   - isPeak: true면 고점, false면 저점
    /// - Returns: prominence 값 (돌출도)
    private func calculateProminence(data: [Double], peakIndex: Int, isPeak: Bool) -> Double {
        let peakValue = data[peakIndex]

        // 왼쪽으로 탐색: 피크보다 높은(낮은) 값을 만나거나 끝에 도달할 때까지
        var leftBound = peakIndex
        for j in stride(from: peakIndex - 1, through: 0, by: -1) {
            if isPeak {
                if data[j] > peakValue { break }
            } else {
                if data[j] < peakValue { break }
            }
            leftBound = j
        }

        // 오른쪽으로 탐색
        var rightBound = peakIndex
        for j in (peakIndex + 1)..<data.count {
            if isPeak {
                if data[j] > peakValue { break }
            } else {
                if data[j] < peakValue { break }
            }
            rightBound = j
        }

        // 범위 내에서 contour line 찾기 (고점이면 최저값, 저점이면 최고값)
        let range = data[leftBound...rightBound]
        let contourLine: Double
        if isPeak {
            contourLine = range.min() ?? peakValue
        } else {
            contourLine = range.max() ?? peakValue
        }

        // prominence = 피크와 contour line의 차이
        return abs(peakValue - contourLine)
    }

    // MARK: - 삼각수렴 패턴 감지

    private func detectTriangle(candles: [Candle], requestedType: TriangleType?) -> DetectedPattern? {
        let pivots = findPivotPoints(candles: candles)

        let highs = pivots.filter { $0.type == .high }
        let lows = pivots.filter { $0.type == .low }

        guard highs.count >= 2, lows.count >= 2 else { return nil }

        // 선형 회귀로 추세선 기울기 계산
        let highSlope = calculateSlope(points: highs)
        let lowSlope = calculateSlope(points: lows)

        // 삼각형 유형 판별
        let detectedType: TriangleType
        let direction: PatternDirection

        if highSlope < -0.0005 && lowSlope > 0.0005 {
            // 수렴: 대칭삼각형
            detectedType = .symmetric
            direction = determinePriorTrend(candles: candles)
        } else if abs(highSlope) < 0.0005 && lowSlope > 0.0005 {
            // 평탄한 고점, 상승 저점: 상승삼각형 (상승 돌파 예상)
            detectedType = .ascending
            direction = .bullish
        } else if highSlope < -0.0005 && abs(lowSlope) < 0.0005 {
            // 하락 고점, 평탄한 저점: 하락삼각형 (하락 돌파 예상)
            detectedType = .descending
            direction = .bearish
        } else {
            return nil
        }

        // 요청한 유형과 일치하는지 확인
        if let requested = requestedType, requested != detectedType {
            return nil
        }

        // 지지/저항 수준 계산
        guard let resistance = highs.last?.price ?? candles.map({ $0.highPrice }).max(),
              let support = lows.last?.price ?? candles.map({ $0.lowPrice }).min() else {
            return nil
        }

        // 신뢰도 계산
        let confidence = calculateTriangleConfidence(
            highs: highs,
            lows: lows,
            highSlope: highSlope,
            lowSlope: lowSlope
        )

        return DetectedPattern(
            patternType: .triangle,
            subType: detectedType.displayName,
            direction: direction,
            confidence: confidence,
            supportLevel: support,
            resistanceLevel: resistance,
            neckline: nil,
            formationStartIndex: min(highs.first?.index ?? 0, lows.first?.index ?? 0),
            formationEndIndex: candles.count - 1,
            isComplete: confidence >= 0.6,
            description: "\(detectedType.displayName) 패턴 감지 (\(direction.displayName) 예상)",
            firstPeakPrice: nil,
            secondPeakPrice: nil,
            firstPeakIndex: nil,
            secondPeakIndex: nil
        )
    }

    // MARK: - 헤드앤숄더 패턴 감지

    private func detectHeadAndShoulders(candles: [Candle], requestedType: HeadAndShouldersType?) -> DetectedPattern? {
        let pivots = findPivotPoints(candles: candles)

        let highs = pivots.filter { $0.type == .high }
        let lows = pivots.filter { $0.type == .low }

        // 상단 헤드앤숄더 (하락 전환)
        if requestedType == nil || requestedType == .top {
            if let pattern = detectHSTop(highs: highs, lows: lows, candles: candles) {
                return pattern
            }
        }

        // 하단 헤드앤숄더 (상승 전환) - 역헤드앤숄더
        if requestedType == nil || requestedType == .bottom {
            if let pattern = detectHSBottom(highs: highs, lows: lows, candles: candles) {
                return pattern
            }
        }

        return nil
    }

    private func detectHSTop(highs: [PivotPoint], lows: [PivotPoint], candles: [Candle]) -> DetectedPattern? {
        guard highs.count >= 3 else { return nil }

        // 가장 높은 고점을 헤드로 탐색
        for headIdx in 1..<(highs.count - 1) {
            let head = highs[headIdx]
            let leftShoulder = highs[headIdx - 1]
            let rightShoulder = highs[headIdx + 1]

            // 헤드가 양쪽 어깨보다 높아야 함
            guard head.price > leftShoulder.price && head.price > rightShoulder.price else { continue }

            // 어깨 대칭성 검증
            let shoulderDiff = abs(leftShoulder.price - rightShoulder.price) / leftShoulder.price
            guard shoulderDiff < shoulderTolerancePercent else { continue }

            // 넥라인 계산 (어깨 사이의 저점)
            let necklineLows = lows.filter {
                $0.index > leftShoulder.index && $0.index < rightShoulder.index
            }
            let neckline: Double
            if !necklineLows.isEmpty {
                guard let minNeckline = necklineLows.map({ $0.price }).min() else { continue }
                neckline = minNeckline
            } else {
                // 어깨 캔들 제외하고 사이 구간만 사용
                let rangeStart = leftShoulder.index + 1
                let rangeEnd = rightShoulder.index - 1
                guard rangeStart <= rangeEnd, rangeStart >= 0, rangeEnd < candles.count,
                      let minPrice = candles[rangeStart...rangeEnd].map({ $0.lowPrice }).min() else { continue }
                neckline = minPrice
            }

            let confidence = calculateHSConfidence(
                leftShoulder: leftShoulder,
                head: head,
                rightShoulder: rightShoulder,
                neckline: neckline
            )

            return DetectedPattern(
                patternType: .headAndShoulders,
                subType: HeadAndShouldersType.top.displayName,
                direction: .bearish,
                confidence: confidence,
                supportLevel: neckline,
                resistanceLevel: head.price,
                neckline: neckline,
                formationStartIndex: leftShoulder.index,
                formationEndIndex: rightShoulder.index,
                isComplete: confidence >= 0.6,
                description: "헤드앤숄더 상단 패턴 감지 (하락 전환 예상)",
                firstPeakPrice: nil,
                secondPeakPrice: nil,
                firstPeakIndex: nil,
                secondPeakIndex: nil
            )
        }

        return nil
    }

    private func detectHSBottom(highs: [PivotPoint], lows: [PivotPoint], candles: [Candle]) -> DetectedPattern? {
        guard lows.count >= 3 else { return nil }

        // 가장 낮은 저점을 헤드로 탐색
        for headIdx in 1..<(lows.count - 1) {
            let head = lows[headIdx]
            let leftShoulder = lows[headIdx - 1]
            let rightShoulder = lows[headIdx + 1]

            // 헤드가 양쪽 어깨보다 낮아야 함
            guard head.price < leftShoulder.price && head.price < rightShoulder.price else { continue }

            // 어깨 대칭성 검증
            let shoulderDiff = abs(leftShoulder.price - rightShoulder.price) / leftShoulder.price
            guard shoulderDiff < shoulderTolerancePercent else { continue }

            // 넥라인 계산 (어깨 사이의 고점)
            let necklineHighs = highs.filter {
                $0.index > leftShoulder.index && $0.index < rightShoulder.index
            }
            let neckline: Double
            if !necklineHighs.isEmpty {
                guard let maxNeckline = necklineHighs.map({ $0.price }).max() else { continue }
                neckline = maxNeckline
            } else {
                // 어깨 캔들 제외하고 사이 구간만 사용
                let rangeStart = leftShoulder.index + 1
                let rangeEnd = rightShoulder.index - 1
                guard rangeStart <= rangeEnd, rangeStart >= 0, rangeEnd < candles.count,
                      let maxPrice = candles[rangeStart...rangeEnd].map({ $0.highPrice }).max() else { continue }
                neckline = maxPrice
            }

            let confidence = calculateHSConfidence(
                leftShoulder: leftShoulder,
                head: head,
                rightShoulder: rightShoulder,
                neckline: neckline
            )

            return DetectedPattern(
                patternType: .headAndShoulders,
                subType: HeadAndShouldersType.bottom.displayName,
                direction: .bullish,
                confidence: confidence,
                supportLevel: head.price,
                resistanceLevel: neckline,
                neckline: neckline,
                formationStartIndex: leftShoulder.index,
                formationEndIndex: rightShoulder.index,
                isComplete: confidence >= 0.6,
                description: "역헤드앤숄더 패턴 감지 (상승 전환 예상)",
                firstPeakPrice: nil,
                secondPeakPrice: nil,
                firstPeakIndex: nil,
                secondPeakIndex: nil
            )
        }

        return nil
    }

    // MARK: - 이중천정/바닥 패턴 감지

    private func detectDoubleTopBottom(candles: [Candle], requestedType: DoubleTopBottomType?) -> DetectedPattern? {
        let pivots = findPivotPoints(candles: candles)

        let highs = pivots.filter { $0.type == .high }
        let lows = pivots.filter { $0.type == .low }

        // 이중천정 (하락 전환)
        if requestedType == nil || requestedType == .doubleTop {
            if let pattern = detectDoubleTop(highs: highs, lows: lows, candles: candles) {
                return pattern
            }
        }

        // 이중바닥 (상승 전환)
        if requestedType == nil || requestedType == .doubleBottom {
            if let pattern = detectDoubleBottom(highs: highs, lows: lows, candles: candles) {
                return pattern
            }
        }

        return nil
    }

    /// 이중 천장 패턴 감지 (전면 재설계)
    /// 필수 조건:
    /// 1. 패턴 전 상승 추세
    /// 2. 두 고점 가격 유사성 (1% 이내)
    /// 3. M 형태: 넥라인이 고점 대비 최소 2% 이상 낮음
    /// 4. 두 고점 사이에 명확한 저점(넥라인) 존재
    private func detectDoubleTop(highs: [PivotPoint], lows: [PivotPoint], candles: [Candle]) -> DetectedPattern? {
        guard highs.count >= 2 else { return nil }

        let recentHighs = Array(highs.suffix(8))

        for i in 0..<(recentHighs.count - 1) {
            let high1 = recentHighs[i]
            let high2 = recentHighs[i + 1]

            // 1. 가격 유사성 검증 (1% 이내)
            let priceDiff = abs(high1.price - high2.price) / high1.price
            guard priceDiff < peakTolerancePercent else { continue }

            // 2. 최소 간격 검증 (10캔들 이상)
            guard high2.index - high1.index >= minPeakDistance else { continue }

            // 3. 넥라인 찾기 - 두 고점 사이에 명확한 저점 필수
            let troughLows = lows.filter { $0.index > high1.index && $0.index < high2.index }
            guard !troughLows.isEmpty else { continue }  // 저점 피벗이 없으면 패턴 아님
            guard let neckline = troughLows.map({ $0.price }).min() else { continue }

            // 4. M 형태 필수 검증: 넥라인이 고점 대비 최소 4% 이상 낮아야 함
            let avgHigh = (high1.price + high2.price) / 2
            let mDepth = (avgHigh - neckline) / avgHigh
            guard mDepth >= minWMDepthPercent else { continue }  // 4% 미만이면 M 형태가 아님

            // 5. 패턴 전 상승 추세 확인 (첫 고점 전 10캔들)
            let trendCheckStart = max(0, high1.index - 10)
            if trendCheckStart < high1.index {
                let preTrendCandles = Array(candles[trendCheckStart..<high1.index])
                if preTrendCandles.count >= 5 {
                    let firstPrice = preTrendCandles.first!.tradePrice
                    let lastPrice = preTrendCandles.last!.tradePrice
                    let trendChange = (lastPrice - firstPrice) / firstPrice
                    // 하락 추세였으면 이중 천장이 아님 (최소 +1% 상승 필요)
                    guard trendChange >= 0.01 else { continue }
                }
            }

            // 6. 두 번째 고점이 첫 번째보다 낮거나 같아야 함 (진짜 천장 확인)
            // (약간의 여유 허용: 0.5% 이내)
            guard high2.price <= high1.price * 1.005 else { continue }

            // 7. 두 번째 고점 이후 하락 확인 필수 (최소 2캔들 이후, 가격 하락)
            // 아직 상승 중이면 이중 천장 패턴 미완성
            let candlesAfterHigh2 = candles.count - high2.index - 1
            guard candlesAfterHigh2 >= 2 else { continue }  // 최소 2캔들 경과 필요

            // 두 번째 고점 이후 최근 가격이 고점보다 낮아야 함 (하락 확인)
            let recentPrice = candles.last!.tradePrice
            let dropPercent = (high2.price - recentPrice) / high2.price
            guard dropPercent >= 0.005 else { continue }  // 최소 0.5% 하락 필요

            let resistance = avgHigh
            let confidence = calculateDoubleConfidence(
                peak1: high1,
                peak2: high2,
                neckline: neckline,
                priceDiff: priceDiff
            )

            return DetectedPattern(
                patternType: .doubleTopBottom,
                subType: DoubleTopBottomType.doubleTop.displayName,
                direction: .bearish,
                confidence: confidence,
                supportLevel: neckline,
                resistanceLevel: resistance,
                neckline: neckline,
                formationStartIndex: high1.index,
                formationEndIndex: high2.index,
                isComplete: confidence >= 0.6,
                description: "이중천정 패턴 감지 (하락 전환 예상)",
                firstPeakPrice: high1.price,
                secondPeakPrice: high2.price,
                firstPeakIndex: high1.index,
                secondPeakIndex: high2.index
            )
        }

        return nil
    }

    /// 이중 바닥 패턴 감지 (전면 재설계)
    /// 필수 조건:
    /// 1. 패턴 전 하락 추세
    /// 2. 두 저점 가격 유사성 (1% 이내)
    /// 3. W 형태: 넥라인이 저점 대비 최소 2% 이상 높음
    /// 4. 두 저점 사이에 명확한 고점(넥라인) 존재
    private func detectDoubleBottom(highs: [PivotPoint], lows: [PivotPoint], candles: [Candle]) -> DetectedPattern? {
        guard lows.count >= 2 else { return nil }

        let recentLows = Array(lows.suffix(8))

        for i in 0..<(recentLows.count - 1) {
            let low1 = recentLows[i]
            let low2 = recentLows[i + 1]

            // 1. 가격 유사성 검증 (1% 이내)
            let priceDiff = abs(low1.price - low2.price) / low1.price
            guard priceDiff < peakTolerancePercent else { continue }

            // 2. 최소 간격 검증 (10캔들 이상)
            guard low2.index - low1.index >= minPeakDistance else { continue }

            // 3. 넥라인 찾기 - 두 저점 사이에 명확한 고점 필수
            let peakHighs = highs.filter { $0.index > low1.index && $0.index < low2.index }
            guard !peakHighs.isEmpty else { continue }  // 고점 피벗이 없으면 패턴 아님
            guard let neckline = peakHighs.map({ $0.price }).max() else { continue }

            // 4. W 형태 필수 검증: 넥라인이 저점 대비 최소 4% 이상 높아야 함
            let avgLow = (low1.price + low2.price) / 2
            let wDepth = (neckline - avgLow) / avgLow
            guard wDepth >= minWMDepthPercent else { continue }  // 4% 미만이면 W 형태가 아님

            // 5. 패턴 전 하락 추세 확인 (첫 저점 전 10캔들)
            let trendCheckStart = max(0, low1.index - 10)
            if trendCheckStart < low1.index {
                let preTrendCandles = Array(candles[trendCheckStart..<low1.index])
                if preTrendCandles.count >= 5 {
                    let firstPrice = preTrendCandles.first!.tradePrice
                    let lastPrice = preTrendCandles.last!.tradePrice
                    let trendChange = (lastPrice - firstPrice) / firstPrice
                    // 상승 추세였으면 이중 바닥이 아님 (최소 -1% 하락 필요)
                    guard trendChange <= -0.01 else { continue }
                }
            }

            // 6. 두 번째 저점이 첫 번째보다 높거나 같아야 함 (진짜 바닥 확인)
            // (약간의 여유 허용: 0.5% 이내)
            guard low2.price >= low1.price * 0.995 else { continue }

            // 7. 두 번째 저점 이후 반등 확인 필수 (최소 2캔들 이후, 가격 상승)
            // 아직 하락 중이면 이중 바닥 패턴 미완성
            let candlesAfterLow2 = candles.count - low2.index - 1
            guard candlesAfterLow2 >= 2 else { continue }  // 최소 2캔들 경과 필요

            // 두 번째 저점 이후 최근 가격이 저점보다 높아야 함 (반등 확인)
            let recentPrice = candles.last!.tradePrice
            let reboundPercent = (recentPrice - low2.price) / low2.price
            guard reboundPercent >= 0.005 else { continue }  // 최소 0.5% 반등 필요

            let support = avgLow
            let confidence = calculateDoubleConfidence(
                peak1: low1,
                peak2: low2,
                neckline: neckline,
                priceDiff: priceDiff
            )

            return DetectedPattern(
                patternType: .doubleTopBottom,
                subType: DoubleTopBottomType.doubleBottom.displayName,
                direction: .bullish,
                confidence: confidence,
                supportLevel: support,
                resistanceLevel: neckline,
                neckline: neckline,
                formationStartIndex: low1.index,
                formationEndIndex: low2.index,
                isComplete: confidence >= 0.6,
                description: "이중바닥 패턴 감지 (상승 전환 예상)",
                firstPeakPrice: low1.price,
                secondPeakPrice: low2.price,
                firstPeakIndex: low1.index,
                secondPeakIndex: low2.index
            )
        }

        return nil
    }

    // MARK: - 헬퍼 메서드

    /// 선형 회귀로 기울기 계산 (정규화된 값)
    private func calculateSlope(points: [PivotPoint]) -> Double {
        guard points.count >= 2 else { return 0 }

        let n = Double(points.count)
        let sumX = points.enumerated().map { Double($0.offset) }.reduce(0, +)
        let sumY = points.map { $0.price }.reduce(0, +)
        let sumXY = points.enumerated().map { Double($0.offset) * $0.element.price }.reduce(0, +)
        let sumX2 = points.enumerated().map { pow(Double($0.offset), 2) }.reduce(0, +)

        let denominator = n * sumX2 - pow(sumX, 2)
        guard denominator != 0 else { return 0 }

        let slope = (n * sumXY - sumX * sumY) / denominator
        let avgPrice = sumY / n
        guard avgPrice != 0 else { return 0 }

        return slope / avgPrice  // 평균 가격으로 정규화
    }

    /// 이전 추세 방향 결정 (대칭삼각형용)
    private func determinePriorTrend(candles: [Candle]) -> PatternDirection {
        guard candles.count >= 10 else { return .bullish }

        let first10 = Array(candles.prefix(10))
        let avgFirst = first10.map { $0.tradePrice }.reduce(0, +) / Double(first10.count)
        let avgAll = candles.map { $0.tradePrice }.reduce(0, +) / Double(candles.count)

        return avgFirst < avgAll ? .bullish : .bearish
    }

    /// 삼각수렴 신뢰도 계산
    private func calculateTriangleConfidence(
        highs: [PivotPoint],
        lows: [PivotPoint],
        highSlope: Double,
        lowSlope: Double
    ) -> Double {
        var confidence = 0.5

        // 피벗 포인트 개수에 따른 보너스 (최대 0.25)
        confidence += min(Double(highs.count + lows.count) * 0.05, 0.25)

        // 수렴 기울기에 따른 보너스
        if highSlope < 0 && lowSlope > 0 {
            confidence += 0.15
        }

        return min(confidence, 1.0)
    }

    /// 헤드앤숄더 신뢰도 계산
    private func calculateHSConfidence(
        leftShoulder: PivotPoint,
        head: PivotPoint,
        rightShoulder: PivotPoint,
        neckline: Double
    ) -> Double {
        var confidence = 0.5

        // 어깨 대칭성 보너스 (음수 방지)
        let shoulderDiff = abs(leftShoulder.price - rightShoulder.price) / leftShoulder.price
        confidence += max(0, (1 - shoulderDiff * 10)) * 0.2

        // 헤드 돌출도 보너스
        let avgShoulder = (leftShoulder.price + rightShoulder.price) / 2
        let headProminence = abs(head.price - avgShoulder) / avgShoulder
        confidence += min(headProminence * 2, 0.2)

        // 패턴 범위 보너스
        let span = rightShoulder.index - leftShoulder.index
        confidence += min(Double(span) * 0.01, 0.1)

        return min(confidence, 1.0)
    }

    /// 이중천정/바닥 신뢰도 계산
    private func calculateDoubleConfidence(
        peak1: PivotPoint,
        peak2: PivotPoint,
        neckline: Double,
        priceDiff: Double
    ) -> Double {
        var confidence = 0.4  // 초기값 낮춤 (0.6→0.4): 더 엄격한 기준

        // 가격 유사성 보너스 (두 피크의 가격이 유사할수록)
        confidence += (1 - priceDiff * 20) * 0.2

        // 피크 간격 보너스 (10-30 캔들이 이상적)
        let distance = peak2.index - peak1.index
        if distance >= 10 && distance <= 30 {
            confidence += 0.15
        } else if distance >= 10 {  // minPeakDistance와 일치
            confidence += 0.05
        }

        // W/M 형태 명확성 보너스 (넥라인과 피크 간 깊이/높이 검증)
        let avgPeak = (peak1.price + peak2.price) / 2
        let depth = abs(neckline - avgPeak) / avgPeak
        if depth >= 0.03 {  // 3% 이상 깊이: 명확한 W/M 형태
            confidence += 0.20
        } else if depth >= 0.02 {  // 2% 이상
            confidence += 0.10
        } else if depth >= 0.01 {  // 1% 이상
            confidence += 0.05
        }
        // depth < 1%: 보너스 없음 (불명확한 패턴)

        return min(confidence, 1.0)
    }
}
