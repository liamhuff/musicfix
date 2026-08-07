import SwiftUI

@main
struct MusicFixApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup("MusicFix") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 820, minHeight: 540)
        }
        .windowToolbarStyle(.unified)
    }
}
