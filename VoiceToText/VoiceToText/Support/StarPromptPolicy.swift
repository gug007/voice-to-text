import Foundation

nonisolated enum StarPromptPolicy {
    static let deliveriesBeforeAsking = 50

    static func asks(deliveries: Int, answered: Bool) -> Bool {
        !answered && deliveries >= deliveriesBeforeAsking
    }

    static func deliveries(afterOneMore deliveries: Int) -> Int {
        min(max(deliveries, 0) + 1, deliveriesBeforeAsking)
    }
}
