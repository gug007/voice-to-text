import Foundation

struct StarPromptPolicyHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw StarPromptPolicyHarnessFailure(description: message)
    }
}

@main
struct StarPromptPolicyHarness {
    static func main() throws {
        let threshold = StarPromptPolicy.deliveriesBeforeAsking
        try expect(threshold == 50, "the ask waits for 50 pasted dictations")

        try expect(!StarPromptPolicy.asks(deliveries: 0, answered: false), "a new install isn't asked")
        try expect(!StarPromptPolicy.asks(deliveries: threshold - 1, answered: false), "one short of the threshold isn't asked")
        try expect(StarPromptPolicy.asks(deliveries: threshold, answered: false), "the threshold asks")
        try expect(StarPromptPolicy.asks(deliveries: threshold + 10, answered: false), "past the threshold still asks")
        try expect(!StarPromptPolicy.asks(deliveries: threshold, answered: true), "an answer ends the ask")
        try expect(!StarPromptPolicy.asks(deliveries: 0, answered: true), "answering early from Settings never asks later")

        try expect(StarPromptPolicy.deliveries(afterOneMore: 0) == 1, "the first paste counts")
        try expect(StarPromptPolicy.deliveries(afterOneMore: threshold - 1) == threshold, "the paste that reaches the threshold counts")
        try expect(StarPromptPolicy.deliveries(afterOneMore: threshold) == threshold, "counting stops at the threshold")
        try expect(StarPromptPolicy.deliveries(afterOneMore: threshold + 5) == threshold, "a stored count past the threshold is clamped")
        try expect(StarPromptPolicy.deliveries(afterOneMore: -3) == 1, "a negative stored count starts over")

        var count = 0
        for _ in 0..<(threshold * 2) {
            count = StarPromptPolicy.deliveries(afterOneMore: count)
        }
        try expect(count == threshold, "any number of pastes settles at the threshold")

        print("StarPromptPolicyHarness passed")
    }
}
