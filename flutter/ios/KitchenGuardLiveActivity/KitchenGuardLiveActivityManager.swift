import ActivityKit
import Foundation

@available(iOS 16.1, *)
enum KitchenGuardLiveActivityManager {
  private enum LiveActivityError: LocalizedError {
    case disabled
    case invalidEndTime

    var errorDescription: String? {
      switch self {
      case .disabled:
        return "설정에서 Kitchen Guard의 실시간 현황을 허용해 주세요."
      case .invalidEndTime:
        return "타이머 종료 시각이 이미 지났습니다."
      }
    }
  }

  static func show(endsAt: Date) async throws {
    guard endsAt > Date() else {
      throw LiveActivityError.invalidEndTime
    }
    guard ActivityAuthorizationInfo().areActivitiesEnabled else {
      throw LiveActivityError.disabled
    }

    let state = KitchenGuardActivityAttributes.ContentState(
      endsAt: endsAt,
      phase: "cooking"
    )
    let activities = Activity<KitchenGuardActivityAttributes>.activities

    if let current = activities.first {
      await update(current, state: state)
      for duplicate in activities.dropFirst() {
        await end(duplicate)
      }
      return
    }

    let attributes = KitchenGuardActivityAttributes(
      startedAt: Date(),
      title: "조리 타이머"
    )
    if #available(iOS 16.2, *) {
      let content = ActivityContent(
        state: state,
        staleDate: endsAt,
        relevanceScore: 100
      )
      _ = try Activity<KitchenGuardActivityAttributes>.request(
        attributes: attributes,
        content: content,
        pushType: nil
      )
    } else {
      _ = try Activity<KitchenGuardActivityAttributes>.request(
        attributes: attributes,
        contentState: state,
        pushType: nil
      )
    }
  }

  static func cancel() async {
    for activity in Activity<KitchenGuardActivityAttributes>.activities {
      await end(activity)
    }
  }

  private static func update(
    _ activity: Activity<KitchenGuardActivityAttributes>,
    state: KitchenGuardActivityAttributes.ContentState
  ) async {
    if #available(iOS 16.2, *) {
      await activity.update(ActivityContent(
        state: state,
        staleDate: state.endsAt,
        relevanceScore: 100
      ))
    } else {
      await activity.update(using: state)
    }
  }

  private static func end(
    _ activity: Activity<KitchenGuardActivityAttributes>
  ) async {
    let finalState = KitchenGuardActivityAttributes.ContentState(
      endsAt: Date(),
      phase: "ended"
    )
    if #available(iOS 16.2, *) {
      await activity.end(
        ActivityContent(state: finalState, staleDate: Date()),
        dismissalPolicy: .immediate
      )
    } else {
      await activity.end(using: finalState, dismissalPolicy: .immediate)
    }
  }
}
