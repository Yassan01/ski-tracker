import ActivityKit
import SkiCore
import SwiftUI
import WidgetKit

@main
struct SkiWidgets: WidgetBundle {
    var body: some Widget { SkiLiveActivity() }
}

struct SkiLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SkiActivity.self) { context in
            LockScreenCard(state: context.state, lastLift: context.attributes.lastLift)
                .activityBackgroundTint(context.state.background)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    if context.state.phase == .run {
                        PisteBadge(tag: context.state.piste, size: 40)
                    } else {
                        PhaseIcon(onLift: context.state.phase == .lift, size: 36)
                    }
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.title).font(.headline).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.figure).font(.figure(40))
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.state.detail)
                }
            } compactLeading: {
                if context.state.phase == .run {
                    PisteBadge(tag: context.state.piste, size: 24)
                } else {
                    PhaseIcon(onLift: context.state.phase == .lift, size: 22).foregroundStyle(.white)
                }
            } compactTrailing: {
                Text(context.state.figure).font(.figure(20))
            } minimal: {
                Text(context.state.figure).font(.figure(18))
            }
        }
    }
}
