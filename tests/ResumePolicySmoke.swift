import Foundation

@main
struct ResumePolicySmoke {
    static func main() {
        precondition(ResumeMode.resolved("", legacyEnabled: true) == .automatic)
        precondition(ResumeMode.resolved("", legacyEnabled: false) == .never)
        precondition(ResumeMode.resolved("ask", legacyEnabled: false) == .ask)
        precondition(ResumePolicy.decide(mode: .automatic, checkpoint: 31) == .start(31))
        precondition(ResumePolicy.decide(mode: .ask, checkpoint: 31) == .ask(31))
        precondition(ResumePolicy.decide(mode: .never, checkpoint: 31) == .start(0))
        for invalid: Double? in [nil, 0, -1, .nan, .infinity] {
            precondition(ResumePolicy.decide(mode: .ask, checkpoint: invalid) == .start(0))
        }
        print("Resume policy, legacy preference migration and explicit choice passed")
    }
}
