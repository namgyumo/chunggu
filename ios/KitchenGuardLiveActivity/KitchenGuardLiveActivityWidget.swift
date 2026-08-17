import ActivityKit
import SwiftUI
import WidgetKit

@main
struct KitchenGuardLiveActivityBundle: WidgetBundle {
  var body: some Widget {
    KitchenGuardLiveActivityWidget()
  }
}

struct KitchenGuardLiveActivityWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: KitchenGuardActivityAttributes.self) { context in
      HStack(spacing: 14) {
        ZStack {
          Circle()
            .fill(Color.orange.opacity(0.18))
          Image(systemName: "timer")
            .font(.title2.weight(.semibold))
            .foregroundStyle(.orange)
        }
        .frame(width: 46, height: 46)

        VStack(alignment: .leading, spacing: 3) {
          Text(context.attributes.title)
            .font(.headline)
          Text("종료 시 조리를 자동으로 멈춥니다")
            .font(.caption)
            .foregroundStyle(.secondary)
        }

        Spacer(minLength: 8)

        CountdownText(context: context)
          .font(.title3.monospacedDigit().weight(.semibold))
          .foregroundStyle(.orange)
      }
      .padding()
      .activityBackgroundTint(Color(uiColor: .systemBackground))
      .activitySystemActionForegroundColor(.orange)
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Label("조리 중", systemImage: "timer")
            .font(.headline)
            .foregroundStyle(.orange)
        }

        DynamicIslandExpandedRegion(.trailing) {
          CountdownText(context: context)
            .font(.headline.monospacedDigit())
        }

        DynamicIslandExpandedRegion(.bottom) {
          HStack {
            Text("Kitchen Guard")
              .font(.caption.weight(.semibold))
            Spacer()
            Text("종료 시 조리 자동 종료")
              .font(.caption)
              .foregroundStyle(.secondary)
          }
        }
      } compactLeading: {
        Image(systemName: "timer")
          .foregroundStyle(.orange)
      } compactTrailing: {
        CountdownText(context: context)
          .font(.caption2.monospacedDigit())
          .frame(maxWidth: 46)
      } minimal: {
        Image(systemName: "timer")
          .foregroundStyle(.orange)
      }
      .keylineTint(.orange)
    }
  }
}

private struct CountdownText: View {
  let context: ActivityViewContext<KitchenGuardActivityAttributes>

  var body: some View {
    Text(
      timerInterval: context.attributes.startedAt...context.state.endsAt,
      countsDown: true
    )
    .lineLimit(1)
    .accessibilityLabel("조리 타이머 남은 시간")
  }
}
