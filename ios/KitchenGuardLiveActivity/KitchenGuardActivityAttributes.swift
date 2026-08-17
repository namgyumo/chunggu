import ActivityKit
import Foundation

@available(iOS 16.1, *)
struct KitchenGuardActivityAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    let endsAt: Date
    let phase: String
  }

  let startedAt: Date
  let title: String
}
