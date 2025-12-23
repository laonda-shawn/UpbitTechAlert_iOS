import SwiftUI

struct ContentView: View {
    var body: some View {
        TabView {
            BacktestView()
                .tabItem {
                    Label("백테스트", systemImage: "chart.line.uptrend.xyaxis")
                }

            RSIOptimizationView()
                .tabItem {
                    Label("RSI 최적화", systemImage: "dial.high")
                }

            PriceDropOptimizationView()
                .tabItem {
                    Label("급락 최적화", systemImage: "arrow.down.circle")
                }
        }
    }
}

#Preview {
    ContentView()
}
