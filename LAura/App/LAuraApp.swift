import SwiftUI

@main
struct LAuraApp: App {
    @State private var performance = Performance()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            StageView(performance: performance)
                .statusBarHidden(true)
                .persistentSystemOverlays(.hidden)
                .preferredColorScheme(.dark)
                .onAppear { performance.start() }
                .onChange(of: scenePhase) { _, phase in
                    switch phase {
                    case .active: performance.start()
                    case .background: performance.stop()
                    default: break
                    }
                }
        }
    }
}
