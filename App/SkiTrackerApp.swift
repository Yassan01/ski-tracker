import SkiCore
import SwiftUI

@main
struct SkiTrackerApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .preferredColorScheme(.light)
                .tint(Palette.ink)
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.tab) {
            TodayView()
                .tabItem { Label("Today", systemImage: "mountain.2.fill") }
                .tag(AppModel.Tab.today)
            PisteMapView()
                .tabItem { Label("Map", systemImage: "map") }
                .tag(AppModel.Tab.map)
            SeasonView()
                .tabItem { Label("Season", systemImage: "chart.bar.fill") }
                .tag(AppModel.Tab.season)
        }
        .onAppear { ScreenshotSignal.send() }
        .fullScreenCover(isPresented: $model.showsLive) { LiveView() }
        .alert(model.notice ?? "", isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } })) {
            Button("OK") {}
        }
    }
}
