import SwiftUI
import Shared

@main
struct BrisCourierApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .preferredColorScheme(model.themeKey == "classic" ? .dark : .light)
        }
    }
}
