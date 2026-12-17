import ActivityKit
import SwiftUI
import WidgetKit

// The Live Activity extension (project.yml target NexusLiveActivity, bundle app.nexus.mobile.live): it only draws the one activity the
// app starts (Sources/LiveActivity/LiveActivities.swift). Its views and buttons are shared with the app (Sources/LiveActivity/).
// NexusMobile-Live.ipa carries it (build.yml): one more App ID under free signing. The Home Screen widgets (NexusHomeWidget.swift) live here too.
// The same activity shows on a paired Apple Watch (Smart Stack) in its small size: no watch app, no slot of its own.

@main
struct NexusWidgets: WidgetBundle {
    var body: some Widget {
        NexusLiveWidget()
        NexusDayWidget() // the Home Screen widgets (NexusHomeWidget.swift), in this same extension: no slot of their own
        NexusGlanceWidget() // the next class, due today and the exam countdown (same file, same key)
        NexusLaunchWidget() // Go: tiles that open Nexus on a thing or a place (NexusLaunchWidget.swift; no key)
        // your laptop's buttons in Control Center (LaptopControls.swift)
        if #available(iOS 18.0, *) {
            CaptureControl()
            GoControl()
            SendClipboardControl()
            PasteFromLaptopControl()
            RingLaptopControl()
        }
    }
}

struct NexusLiveWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: NexusActivityAttributes.self) { context in
            NexusLiveFamilyView(state: context.state)
                .widgetURL(NexusLive.url(context.state))
                .activitySystemActionForegroundColor(.primary)
        } dynamicIsland: { context in
            let state = context.state
            let line = state.line(at: Date())
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 8) {
                        NexusLiveIcon(state: state, size: 30)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(state.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                            Text(state.detail).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if state.clocks(Date()) || (state.focus == .next && state.timed) {
                        NexusLiveClock(state: state)
                            .font(.system(size: 22, weight: .semibold, design: .rounded))
                            .frame(maxWidth: 96, alignment: .trailing)
                            .padding(.trailing, 4)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        NexusLiveEstimate(state: state)
                        if let line { NexusLiveLineRow(line: line) }
                        HStack {
                            NexusLiveDay(state: state)
                            Spacer(minLength: 6)
                            NexusLiveButtons(state: state)
                        }
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                NexusLiveChipBadge(state: state, size: 22)
            } compactTrailing: {
                if state.clocks(Date()) {
                    NexusLiveClock(state: state)
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 56)
                } else {
                    // nothing counts: how far the day has got
                    Text(state.total > 0 ? "\(state.done)/\(state.total)" : "")
                        .font(.system(size: 14, weight: .semibold)).monospacedDigit()
                }
            } minimal: {
                NexusLiveChipBadge(state: state, size: 22)
            }
            .widgetURL(NexusLive.url(state))
            .keylineTint(state.focus == .recording ? .red : NexusLive.color(state.dark))
        }
        // the small size: the card in Apple Watch's Smart Stack (watchOS 11), which needs no watch app (this target is iOS 18+)
        .supplementalActivityFamilies([.small])
    }
}

/// The Lock Screen card, or on Apple Watch (the small family) the watch's own (NexusLiveWatchView in LiveActivityViews.swift).
struct NexusLiveFamilyView: View {
    let state: NexusLiveState
    @Environment(\.activityFamily) private var family

    var body: some View {
        switch family {
        case .small:
            NexusLiveWatchView(state: state)
        default:
            NexusLiveLockView(state: state)
        }
    }
}
