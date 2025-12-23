import SwiftUI
import UIKit

@main
struct UpbitTechAlert_iOSApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .onAppear {
                    // 앱 사용 중 화면이 꺼지지 않도록 설정
                    UIApplication.shared.isIdleTimerDisabled = true
                }
        }
    }
}
