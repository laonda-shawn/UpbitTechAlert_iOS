//
//  Candle.swift
//  UpbitTechAlert
//
//  캔들스틱 데이터 모델
//

import Foundation

struct Candle: Codable {
    let market: String
    let candleDateTimeUtc: String
    let candleDateTimeKst: String
    let openingPrice: Double
    let highPrice: Double
    let lowPrice: Double
    let tradePrice: Double  // 종가
    let timestamp: Int64
    let candleAccTradePrice: Double
    let candleAccTradeVolume: Double

    enum CodingKeys: String, CodingKey {
        case market
        case candleDateTimeUtc = "candle_date_time_utc"
        case candleDateTimeKst = "candle_date_time_kst"
        case openingPrice = "opening_price"
        case highPrice = "high_price"
        case lowPrice = "low_price"
        case tradePrice = "trade_price"
        case timestamp
        case candleAccTradePrice = "candle_acc_trade_price"
        case candleAccTradeVolume = "candle_acc_trade_volume"
    }

    /// 캔들 시간 (KST 기준) - candleDateTimeKst를 Date로 변환
    var candleDate: Date {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate, .withTime, .withDashSeparatorInDate, .withColonSeparatorInTime]
        formatter.timeZone = TimeZone(identifier: "Asia/Seoul")
        return formatter.date(from: candleDateTimeKst) ?? Date(timeIntervalSince1970: Double(timestamp) / 1000)
    }
}
