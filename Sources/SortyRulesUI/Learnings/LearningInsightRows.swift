import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Pending Rule Approval

/// Low-confidence induced rules start as `.pendingApproval`: the model sees
/// them only as flagged candidates and they never apply on their own. Rule
/// rows use this to say so, and the Approve button promotes the rule to active.
func ruleStateLabel(_ rule: InferredRule) -> String {
    if rule.status == .pendingApproval {
        return rule.isEnabled ? "Awaiting approval" : "Awaiting approval, disabled"
    }
    return rule.isEnabled ? "Enabled" : "Disabled"
}

func ruleApprovalLabel(_ status: RuleStatus) -> String {
    switch status {
    case .active: return "Approved"
    case .pendingApproval: return "Awaiting approval"
    case .rejected: return "Rejected"
    case .cooldown: return "Cooling down"
    }
}

struct PendingRuleApprovalButton: View {
    let rule: InferredRule
    @ObservedObject var manager: LearningsManager

    var body: some View {
        Button("Approve") {
            Task {
                await manager.approveRule(ruleId: rule.id)
                HapticFeedbackManager.shared.success()
            }
        }
        .buttonStyle(.sortyBordered(size: .small))
        .help("Let Sorty apply this pattern on its own")
        .accessibilityLabel("Approve pattern")
        .accessibilityIdentifier("ApprovePendingRuleButton")
    }
}
