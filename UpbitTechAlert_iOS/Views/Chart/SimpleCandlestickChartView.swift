//
//  SimpleCandlestickChartView.swift
//  UpbitTechAlert_iOS
//
//  간단한 캔들스틱 차트 뷰 (iOS)
//  - 캔들스틱 (OHLC)
//  - 거래 마커 (매수/매도)
//  - 버튼 기반 줌/스크롤
//

import SwiftUI
import Charts

// MARK: - 캔들 데이터 모델

struct CandleData: Identifiable {
    let id = UUID()
    let index: Int
    let open: Double
    let high: Double
    let low: Double
    let close: Double
    let timestamp: Int64

    var isUp: Bool { close >= open }

    var timeLabel: String {
        let date = Date(timeIntervalSince1970: Double(timestamp) / 1000)
        let formatter = DateFormatter()
        formatter.dateFormat = "MM/dd HH:mm"
        formatter.timeZone = TimeZone(identifier: "Asia/Seoul")
        return formatter.string(from: date)
    }

    var fullTimeLabel: String {
        let date = Date(timeIntervalSince1970: Double(timestamp) / 1000)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        formatter.timeZone = TimeZone(identifier: "Asia/Seoul")
        return formatter.string(from: date)
    }
}

// MARK: - 거래 마커 데이터

struct TradeMarker: Identifiable {
    let id = UUID()
    let index: Int
    let price: Double
    let isBuy: Bool
    let profitPercent: Double?
}

// MARK: - 메인 차트 뷰

struct SimpleCandlestickChartView: View {
    let candles: [Candle]
    let trades: [Trade]
    let title: String

    // 차트 상태
    @State private var visibleCandleCount: Int = 100
    @State private var scrollOffset: Int = 0
    @State private var selectedCandle: CandleData?

    init(candles: [Candle], trades: [Trade], title: String = "차트") {
        self.candles = candles
        self.trades = trades
        self.title = title
    }

    var body: some View {
        VStack(spacing: 0) {
            // 차트 컨트롤 바
            chartControlBar

            Divider()

            // 메인 차트
            if candles.isEmpty {
                emptyState
            } else {
                chartView
            }

            // 선택된 캔들 정보
            if let selected = selectedCandle {
                selectedCandleInfo(selected)
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            // 초기 스크롤 위치를 끝으로 설정 (최신 데이터 표시)
            if candles.count > visibleCandleCount {
                scrollOffset = candles.count - visibleCandleCount
            }
        }
    }

    // MARK: - 차트 컨트롤 바

    private var chartControlBar: some View {
        HStack {
            // 확대/축소 버튼
            HStack(spacing: 4) {
                Button(action: { zoomIn() }) {
                    Image(systemName: "plus.magnifyingglass")
                }
                .buttonStyle(.bordered)
                .disabled(visibleCandleCount <= 20)

                Button(action: { zoomOut() }) {
                    Image(systemName: "minus.magnifyingglass")
                }
                .buttonStyle(.bordered)
                .disabled(visibleCandleCount >= min(200, candles.count))

                Text("\(visibleCandleCount)개")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .frame(width: 45)
            }

            Divider()
                .frame(height: 20)
                .padding(.horizontal, 8)

            // 네비게이션 버튼
            HStack(spacing: 8) {
                Button(action: { scrollToStart() }) {
                    Image(systemName: "backward.end.fill")
                }
                .buttonStyle(.bordered)
                .disabled(scrollOffset == 0)

                Button(action: { scrollLeft() }) {
                    Image(systemName: "chevron.left")
                }
                .buttonStyle(.bordered)
                .disabled(scrollOffset == 0)

                Text("\(scrollOffset + 1)-\(min(scrollOffset + visibleCandleCount, candles.count))/\(candles.count)")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .frame(minWidth: 80)

                Button(action: { scrollRight() }) {
                    Image(systemName: "chevron.right")
                }
                .buttonStyle(.bordered)
                .disabled(scrollOffset + visibleCandleCount >= candles.count)

                Button(action: { scrollToEnd() }) {
                    Image(systemName: "forward.end.fill")
                }
                .buttonStyle(.bordered)
                .disabled(scrollOffset + visibleCandleCount >= candles.count)
            }

            Spacer()

            // 거래 범례
            if !trades.isEmpty {
                tradeLegend
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(Color(UIColor.secondarySystemBackground))
    }

    // MARK: - 거래 범례

    private var tradeLegend: some View {
        HStack(spacing: 8) {
            HStack(spacing: 4) {
                Image(systemName: "arrowtriangle.up.fill")
                    .foregroundColor(.blue)
                    .font(.system(size: 10))
                Text("매수")
                    .font(.caption2)
            }

            HStack(spacing: 4) {
                Image(systemName: "arrowtriangle.down.fill")
                    .foregroundColor(.orange)
                    .font(.system(size: 10))
                Text("매도")
                    .font(.caption2)
            }

            Text("\(trades.count)회")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
    }

    // MARK: - 메인 차트

    private var chartView: some View {
        let visibleData = getVisibleCandleData()
        let candleArray = getCandleDataArray()
        let tradeMarkers = getVisibleTradeMarkers()
        let candleWidth: CGFloat = max(2, min(10, 300 / CGFloat(visibleCandleCount)))

        return Chart {
            candleChartContent(visibleData: visibleData, candleWidth: candleWidth)
            tradeMarkerContent(tradeMarkers: tradeMarkers)
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 6)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let index = value.as(Int.self),
                       index >= 0 && index < candleArray.count {
                        Text(candleArray[index].timeLabel)
                            .font(.caption2)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let price = value.as(Double.self) {
                        Text(formatPrice(price))
                            .font(.caption2)
                    }
                }
            }
        }
        .chartYScale(domain: getYAxisDomain(from: visibleData))
        .chartXScale(domain: getXAxisDomain())
        .chartOverlay { _ in
            GeometryReader { geometry in
                Rectangle()
                    .fill(.clear)
                    .contentShape(Rectangle())
                    .onTapGesture { location in
                        handleTap(at: location, geometry: geometry, candleArray: candleArray)
                    }
            }
        }
        .frame(minHeight: 350)
        .padding()
    }

    // MARK: - 차트 컨텐츠 (분리)

    @ChartContentBuilder
    private func candleChartContent(visibleData: [CandleData], candleWidth: CGFloat) -> some ChartContent {
        ForEach(visibleData) { candle in
            // 심지 (고가-저가)
            RuleMark(
                x: .value("Time", candle.index),
                yStart: .value("Low", candle.low),
                yEnd: .value("High", candle.high)
            )
            .foregroundStyle(candle.isUp ? Color.green : Color.red)
            .lineStyle(StrokeStyle(lineWidth: 1))

            // 몸통 (시가-종가)
            RectangleMark(
                x: .value("Time", candle.index),
                yStart: .value("Open", candle.open),
                yEnd: .value("Close", candle.close),
                width: .fixed(candleWidth)
            )
            .foregroundStyle(candle.isUp ? Color.green : Color.red)
        }
    }

    @ChartContentBuilder
    private func tradeMarkerContent(tradeMarkers: [TradeMarker]) -> some ChartContent {
        ForEach(tradeMarkers) { marker in
            makeTradeMark(for: marker)
        }
    }

    @ChartContentBuilder
    private func makeTradeMark(for marker: TradeMarker) -> some ChartContent {
        let color: Color = marker.isBuy ? .blue : .orange
        let symbolType: BasicChartSymbolShape = marker.isBuy ? .triangle : .circle
        let position: AnnotationPosition = marker.isBuy ? .bottom : .top

        PointMark(
            x: .value("Time", marker.index),
            y: .value("Price", marker.price)
        )
        .foregroundStyle(color)
        .symbolSize(80)
        .symbol(symbolType)
        .annotation(position: position, spacing: 4) {
            tradeMarkerLabel(for: marker)
        }
    }

    // MARK: - 거래 마커 라벨

    private func tradeMarkerLabel(for marker: TradeMarker) -> some View {
        VStack(spacing: 1) {
            Text(marker.isBuy ? "매수" : "매도")
                .font(.system(size: 9))
                .fontWeight(.medium)
                .foregroundColor(.white)

            if !marker.isBuy, let profit = marker.profitPercent {
                Text(String(format: "%.1f%%", profit))
                    .font(.system(size: 8))
                    .foregroundColor(.white.opacity(0.9))
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(
            RoundedRectangle(cornerRadius: 3)
                .fill(marker.isBuy ? Color.blue : Color.orange)
        )
    }

    // MARK: - 선택된 캔들 정보

    private func selectedCandleInfo(_ candle: CandleData) -> some View {
        HStack(spacing: 12) {
            Text(candle.fullTimeLabel)
                .font(.caption)

            HStack(spacing: 8) {
                InfoItem(label: "시가", value: formatPrice(candle.open))
                InfoItem(label: "고가", value: formatPrice(candle.high), color: .green)
                InfoItem(label: "저가", value: formatPrice(candle.low), color: .red)
                InfoItem(label: "종가", value: formatPrice(candle.close))
            }

            // 해당 캔들의 거래 정보
            if let trade = trades.first(where: { $0.buyIndex == candle.index || $0.sellIndex == candle.index }) {
                Divider()
                    .frame(height: 20)

                if trade.buyIndex == candle.index {
                    HStack(spacing: 4) {
                        Image(systemName: "arrowtriangle.up.fill")
                            .foregroundColor(.blue)
                            .font(.system(size: 8))
                        Text("매수")
                            .font(.caption)
                            .fontWeight(.medium)
                    }
                } else {
                    HStack(spacing: 4) {
                        Image(systemName: "arrowtriangle.down.fill")
                            .foregroundColor(.orange)
                            .font(.system(size: 8))
                        Text("매도")
                            .font(.caption)
                            .fontWeight(.medium)
                        Text(String(format: "%.1f%%", trade.profitPercent))
                            .font(.caption)
                            .foregroundColor(trade.isProfit ? .green : .red)
                    }
                }
            }

            Spacer()

            Button(action: { selectedCandle = nil }) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(Color(UIColor.secondarySystemBackground))
    }

    // MARK: - Empty State

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "chart.bar.xaxis")
                .font(.system(size: 48))
                .foregroundColor(.secondary)

            Text("차트 데이터가 없습니다")
                .font(.title3)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 데이터 변환

    private func getCandleDataArray() -> [CandleData] {
        candles.enumerated().map { index, candle in
            CandleData(
                index: index,
                open: candle.openingPrice,
                high: candle.highPrice,
                low: candle.lowPrice,
                close: candle.tradePrice,
                timestamp: candle.timestamp
            )
        }
    }

    private func getVisibleCandleData() -> [CandleData] {
        let candleArray = getCandleDataArray()
        let start = scrollOffset
        let end = min(scrollOffset + visibleCandleCount, candleArray.count)
        guard start < end else { return [] }
        return Array(candleArray[start..<end])
    }

    private func getVisibleTradeMarkers() -> [TradeMarker] {
        let start = scrollOffset
        let end = scrollOffset + visibleCandleCount
        var markers: [TradeMarker] = []

        for trade in trades {
            // 매수 마커
            if trade.buyIndex >= start && trade.buyIndex < end {
                markers.append(TradeMarker(
                    index: trade.buyIndex,
                    price: trade.buyPrice,
                    isBuy: true,
                    profitPercent: nil
                ))
            }

            // 매도 마커
            if trade.sellIndex >= start && trade.sellIndex < end {
                markers.append(TradeMarker(
                    index: trade.sellIndex,
                    price: trade.sellPrice,
                    isBuy: false,
                    profitPercent: trade.profitPercent
                ))
            }
        }

        return markers
    }

    // MARK: - 축 도메인

    private func getXAxisDomain() -> ClosedRange<Int> {
        let start = scrollOffset
        let end = scrollOffset + visibleCandleCount - 1
        return start...max(start, end)
    }

    private func getYAxisDomain(from visibleData: [CandleData]) -> ClosedRange<Double> {
        guard !visibleData.isEmpty else { return 0...100 }

        let minPrice = visibleData.map { $0.low }.min() ?? 0
        let maxPrice = visibleData.map { $0.high }.max() ?? 100

        let padding = (maxPrice - minPrice) * 0.15
        return (minPrice - padding)...(maxPrice + padding)
    }

    // MARK: - 확대/축소

    private func zoomIn() {
        let newCount = max(20, visibleCandleCount - 20)
        visibleCandleCount = newCount
        // 스크롤 위치 조정
        if scrollOffset + visibleCandleCount > candles.count {
            scrollOffset = max(0, candles.count - visibleCandleCount)
        }
    }

    private func zoomOut() {
        let newCount = min(min(200, candles.count), visibleCandleCount + 20)
        visibleCandleCount = newCount
        // 스크롤 위치 조정
        if scrollOffset + visibleCandleCount > candles.count {
            scrollOffset = max(0, candles.count - visibleCandleCount)
        }
    }

    // MARK: - 네비게이션

    private func scrollLeft() {
        scrollOffset = max(0, scrollOffset - visibleCandleCount / 2)
    }

    private func scrollRight() {
        scrollOffset = min(max(0, candles.count - visibleCandleCount), scrollOffset + visibleCandleCount / 2)
    }

    private func scrollToStart() {
        scrollOffset = 0
    }

    private func scrollToEnd() {
        scrollOffset = max(0, candles.count - visibleCandleCount)
    }

    // MARK: - 탭 핸들러

    private func handleTap(at location: CGPoint, geometry: GeometryProxy, candleArray: [CandleData]) {
        // 차트 영역 계산 (여백 고려)
        let chartPadding: CGFloat = 40
        let plotWidth = geometry.size.width - chartPadding * 2
        let relativeX = location.x - chartPadding

        // 상대 위치를 인덱스로 변환
        guard plotWidth > 0 else { return }
        let normalizedX = relativeX / plotWidth
        let estimatedIndex = scrollOffset + Int(normalizedX * CGFloat(visibleCandleCount))

        if estimatedIndex >= 0 && estimatedIndex < candleArray.count {
            if selectedCandle?.index == estimatedIndex {
                selectedCandle = nil
            } else {
                selectedCandle = candleArray[estimatedIndex]
            }
        }
    }

    // MARK: - 포맷팅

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

// MARK: - 정보 아이템

struct InfoItem: View {
    let label: String
    let value: String
    var color: Color = .primary

    var body: some View {
        VStack(spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundColor(.secondary)
            Text(value)
                .font(.caption)
                .fontWeight(.medium)
                .foregroundColor(color)
        }
    }
}

// MARK: - Preview

#Preview {
    NavigationStack {
        SimpleCandlestickChartView(
            candles: [],
            trades: [],
            title: "차트 미리보기"
        )
    }
}
