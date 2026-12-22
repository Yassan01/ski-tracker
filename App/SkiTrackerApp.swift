import SkiCore
import SwiftUI

@main
struct SkiTrackerApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            Group {
                if model.showsCards { LockScreenDemo() } else { RootView() }
            }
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
        .sheet(isPresented: $model.showsFriends) { FriendsSheet() }
        .onOpenURL { model.open($0) }
        .alert(model.notice ?? "", isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } })) {
            Button("OK") {}
        }
    }
}

/// The Lock Screen card in both states, because a simulator can't be photographed while locked.
struct LockScreenDemo: View {
    var body: some View {
        VStack(spacing: 20) {
            ForEach([726.0, 794], id: \.self) { minute in
                let state = SkiActivity.ContentState(Demo.engine(on: Date(), until: minute).live)
                LockScreenCard(state: state, lastLift: LastLift().time(on: Date()))
                    .background(state.background, in: .rect(cornerRadius: 24))
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hex: 0x22405C))
        .onAppear { ScreenshotSignal.send() }
    }
}
