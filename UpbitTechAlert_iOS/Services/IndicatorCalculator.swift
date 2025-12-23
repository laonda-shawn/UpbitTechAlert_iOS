//
//  IndicatorCalculator.swift
//  UpbitTechAlert
//
//  기술 지표 계산 (RSI, 볼린저밴드)
//

import Foundation

struct BollingerBands {
    let upper: Double
    let middle: Double
    let lower: Double
}

class IndicatorCalculator {

    // MARK: - RSI 계산
    /// RSI (Relative Strength Index) 계산
    /// - Parameters:
    ///   - candles: 캔들 데이터 (오래된 것부터 정렬)
    ///   - period: RSI 기간 (기본값: 14)
    /// - Returns: RSI 값 (0-100)
    static func calculateRSI(candles: [Candle], period: Int = 14) -> Double? {
        guard candles.count > period else { return nil }

        var gains: [Double] = []
        var losses: [Double] = []

        // 가격 변화 계산
        for i in 1..<candles.count {
            let change = candles[i].tradePrice - candles[i-1].tradePrice
            if change > 0 {
                gains.append(change)
                losses.append(0)
            } else {
                gains.append(0)
                losses.append(abs(change))
            }
        }

        // 첫 번째 평균 계산 (단순 평균)
        let initialAvgGain = gains.prefix(period).reduce(0, +) / Double(period)
        let initialAvgLoss = losses.prefix(period).reduce(0, +) / Double(period)

        // 이후 평균 계산 (지수 이동 평균)
        var avgGain = initialAvgGain
        var avgLoss = initialAvgLoss

        for i in period..<gains.count {
            avgGain = (avgGain * Double(period - 1) + gains[i]) / Double(period)
            avgLoss = (avgLoss * Double(period - 1) + losses[i]) / Double(period)
        }

        // RSI 계산
        if avgLoss == 0 {
            return 100
        }

        let rs = avgGain / avgLoss
        let rsi = 100 - (100 / (1 + rs))

        return rsi
    }

    // MARK: - 볼린저밴드 계산
    /// 볼린저밴드 계산
    /// - Parameters:
    ///   - candles: 캔들 데이터 (오래된 것부터 정렬)
    ///   - period: 이동평균 기간 (기본값: 20)
    ///   - stdDevMultiplier: 표준편차 배수 (기본값: 2)
    /// - Returns: BollingerBands 구조체
    static func calculateBollingerBands(
        candles: [Candle],
        period: Int = 20,
        stdDevMultiplier: Double = 2.0
    ) -> BollingerBands? {
        guard candles.count >= period else { return nil }

        // 최근 period 개의 종가 추출
        let recentPrices = candles.suffix(period).map { $0.tradePrice }

        // SMA (Simple Moving Average) 계산 - 중단
        let middle = recentPrices.reduce(0, +) / Double(period)

        // 표준편차 계산
        let variance = recentPrices.map { pow($0 - middle, 2) }.reduce(0, +) / Double(period)
        let standardDeviation = sqrt(variance)

        // 상단, 하단 계산
        let upper = middle + (standardDeviation * stdDevMultiplier)
        let lower = middle - (standardDeviation * stdDevMultiplier)

        return BollingerBands(upper: upper, middle: middle, lower: lower)
    }

    // MARK: - 볼린저밴드 돌파 체크
    /// 볼린저밴드 돌파 조건 체크
    /// - Parameters:
    ///   - currentCandle: 현재 봉
    ///   - previousCandle: 이전 봉
    ///   - bands: 볼린저밴드 값
    ///   - condition: 돌파 조건
    /// - Returns: 조건 충족 여부
    static func checkBollingerBreak(
        currentCandle: Candle,
        previousCandle: Candle,
        bands: BollingerBands,
        condition: BollingerCondition
    ) -> Bool {
        let currentPrice = currentCandle.tradePrice
        let previousPrice = previousCandle.tradePrice

        switch condition {
        case .lowerDownBreak:
            // 하단 하락 돌파: 이전 >= 하단 && 현재 < 하단
            return previousPrice >= bands.lower && currentPrice < bands.lower

        case .lowerUpBreak:
            // 하단 상승 돌파: 이전 <= 하단 && 현재 > 하단
            return previousPrice <= bands.lower && currentPrice > bands.lower

        case .middleDownBreak:
            // 중단 하락 돌파: 이전 >= 중단 && 현재 < 중단
            return previousPrice >= bands.middle && currentPrice < bands.middle

        case .middleUpBreak:
            // 중단 상승 돌파: 이전 <= 중단 && 현재 > 중단
            return previousPrice <= bands.middle && currentPrice > bands.middle

        case .upperDownBreak:
            // 상단 하락 돌파: 이전 >= 상단 && 현재 < 상단
            return previousPrice >= bands.upper && currentPrice < bands.upper

        case .upperUpBreak:
            // 상단 상승 돌파: 이전 <= 상단 && 현재 > 상단
            return previousPrice <= bands.upper && currentPrice > bands.upper
        }
    }

    // MARK: - 급락 감지

    /// 급락 감지 (미래 캔들 정보 사용 금지)
    /// - Parameters:
    ///   - candles: 캔들 데이터 (오래된 것부터 정렬)
    ///   - config: 급락 감지 설정
    /// - Returns: 감지된 급락 목록
    static func detectPriceDrops(
        candles: [Candle],
        config: PriceDropConfig
    ) -> [DetectedPriceDrop] {
        guard config.isEnabled, candles.count >= 2 else { return [] }

        var results: [DetectedPriceDrop] = []

        // 각 캔들을 순회하며 급락 감지 (미래 정보 사용 금지)
        for currentIndex in 0..<candles.count {
            let currentCandle = candles[currentIndex]

            // 해당 캔들까지의 데이터만 사용하여 급락 여부 판단
            var changePercent: Double?
            var basePrice: Double?

            switch config.detectionType {
            case .previousClose:
                // 직전 종가 대비: 최소 2번째 캔들부터 분석 가능
                guard currentIndex >= 1 else { continue }
                let previousCandle = candles[currentIndex - 1]
                basePrice = previousCandle.tradePrice
                changePercent = calculateChangePercent(
                    from: previousCandle.tradePrice,
                    to: currentCandle.tradePrice
                )

            case .currentOpen:
                // 시가 대비: 첫 캔들부터 분석 가능
                basePrice = currentCandle.openingPrice
                changePercent = calculateChangePercent(
                    from: currentCandle.openingPrice,
                    to: currentCandle.tradePrice
                )

            case .nCandlesAgo:
                // N캔들 전 대비: N+1번째 캔들부터 분석 가능
                let n = config.nCandlePeriod
                guard currentIndex >= n else { continue }
                let nCandlesAgoCandle = candles[currentIndex - n]
                basePrice = nCandlesAgoCandle.tradePrice
                changePercent = calculateChangePercent(
                    from: nCandlesAgoCandle.tradePrice,
                    to: currentCandle.tradePrice
                )

            case .recentHigh:
                // 고점 대비: 최근 N캔들 중 최고가 대비
                let lookback = config.highLookbackPeriod
                guard currentIndex >= lookback else { continue }
                var highPrice = candles[currentIndex - lookback].highPrice
                for i in (currentIndex - lookback + 1)..<currentIndex {
                    highPrice = max(highPrice, candles[i].highPrice)
                }
                basePrice = highPrice
                changePercent = calculateChangePercent(from: highPrice, to: currentCandle.tradePrice)
            }

            // 임계값 이하면 급락으로 판정
            if let change = changePercent, let base = basePrice, change <= config.threshold {
                let priceDrop = DetectedPriceDrop(
                    candleIndex: currentIndex,
                    changePercent: change,
                    basePrice: base,
                    currentPrice: currentCandle.tradePrice,
                    detectionType: config.detectionType,
                    timestamp: currentCandle.timestamp
                )
                results.append(priceDrop)
            }
        }

        return results
    }

    /// 변화율 계산 (%)
    private static func calculateChangePercent(from basePrice: Double, to currentPrice: Double) -> Double {
        guard basePrice != 0 else { return 0 }
        return ((currentPrice - basePrice) / basePrice) * 100
    }

    // MARK: - 급등 감지

    /// 급등 감지 (미래 캔들 정보 사용 금지)
    /// - Parameters:
    ///   - candles: 캔들 데이터 (오래된 것부터 정렬)
    ///   - config: 급등 감지 설정
    /// - Returns: 감지된 급등 목록
    static func detectPriceSpikes(
        candles: [Candle],
        config: PriceSpikeConfig
    ) -> [DetectedPriceSpike] {
        guard config.isEnabled, candles.count >= 2 else { return [] }

        var results: [DetectedPriceSpike] = []

        // 각 캔들을 순회하며 급등 감지 (미래 정보 사용 금지)
        for currentIndex in 0..<candles.count {
            let currentCandle = candles[currentIndex]

            // 해당 캔들까지의 데이터만 사용하여 급등 여부 판단
            var changePercent: Double?
            var basePrice: Double?

            switch config.detectionType {
            case .previousClose:
                // 직전 종가 대비: 최소 2번째 캔들부터 분석 가능
                guard currentIndex >= 1 else { continue }
                let previousCandle = candles[currentIndex - 1]
                basePrice = previousCandle.tradePrice
                changePercent = calculateChangePercent(
                    from: previousCandle.tradePrice,
                    to: currentCandle.tradePrice
                )

            case .currentOpen:
                // 시가 대비: 첫 캔들부터 분석 가능
                basePrice = currentCandle.openingPrice
                changePercent = calculateChangePercent(
                    from: currentCandle.openingPrice,
                    to: currentCandle.tradePrice
                )

            case .nCandlesAgo:
                // N캔들 전 대비: N+1번째 캔들부터 분석 가능
                let n = config.nCandlePeriod
                guard currentIndex >= n else { continue }
                let nCandlesAgoCandle = candles[currentIndex - n]
                basePrice = nCandlesAgoCandle.tradePrice
                changePercent = calculateChangePercent(
                    from: nCandlesAgoCandle.tradePrice,
                    to: currentCandle.tradePrice
                )

            case .recentHigh:
                // 고점 대비 (급등 감지에서는 최근 저점 대비로 사용)
                let lookback = config.nCandlePeriod  // 급등에서는 nCandlePeriod 사용
                guard currentIndex >= lookback else { continue }
                var lowPrice = candles[currentIndex - lookback].lowPrice
                for i in (currentIndex - lookback + 1)..<currentIndex {
                    lowPrice = min(lowPrice, candles[i].lowPrice)
                }
                basePrice = lowPrice
                changePercent = calculateChangePercent(from: lowPrice, to: currentCandle.tradePrice)
            }

            // 임계값 이상이면 급등으로 판정 (급락과 반대: >= threshold)
            if let change = changePercent, let base = basePrice, change >= config.threshold {
                let priceSpike = DetectedPriceSpike(
                    candleIndex: currentIndex,
                    changePercent: change,
                    basePrice: base,
                    currentPrice: currentCandle.tradePrice,
                    detectionType: config.detectionType,
                    timestamp: currentCandle.timestamp
                )
                results.append(priceSpike)
            }
        }

        return results
    }
}
