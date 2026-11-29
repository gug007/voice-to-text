import Foundation
import Observation

@Observable
@MainActor
final class StarPrompt {
    static let shared = StarPrompt()

    private static let deliveriesKey = "starPrompt.deliveries"
    private static let answeredKey = "starPrompt.answered"

    private var deliveries: Int
    private var answered: Bool

    var isAsking: Bool {
        StarPromptPolicy.asks(deliveries: deliveries, answered: answered)
    }

    private init() {
        deliveries = UserDefaults.standard.integer(forKey: Self.deliveriesKey)
        answered = UserDefaults.standard.bool(forKey: Self.answeredKey)
    }

    func recordDelivery() {
        let next = StarPromptPolicy.deliveries(afterOneMore: deliveries)
        guard next != deliveries else { return }
        deliveries = next
        UserDefaults.standard.set(next, forKey: Self.deliveriesKey)
    }

    func markAnswered() {
        guard !answered else { return }
        answered = true
        UserDefaults.standard.set(true, forKey: Self.answeredKey)
    }
}
