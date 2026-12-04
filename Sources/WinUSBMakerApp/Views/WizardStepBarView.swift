import SwiftUI

struct WizardStepBarView: View {
    let currentStep: MainViewModel.WizardStep
    let isLocked: Bool
    let onSelectStep: (MainViewModel.WizardStep) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(MainViewModel.WizardStep.allCases.enumerated()), id: \.element.id) { index, step in
                let isCurrent = step == currentStep
                let isCompleted = step.rawValue < currentStep.rawValue
                let isClickable = !isLocked && currentStep != .creating && isCompleted

                Button {
                    if isClickable {
                        onSelectStep(step)
                    }
                } label: {
                    VStack(spacing: 6) {
                        ZStack {
                            Circle()
                                .fill(circleFill(isCurrent: isCurrent, isCompleted: isCompleted))
                                .frame(width: 28, height: 28)
                                .overlay(
                                    Circle()
                                        .strokeBorder(
                                            isCurrent ? Color.accentColor : (isCompleted ? Color.accentColor : AppTheme.cardBorder),
                                            lineWidth: isCurrent ? 2 : 1
                                        )
                                )

                            if isCompleted {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(.white)
                            } else {
                                Text("\(step.number)")
                                    .font(.system(size: 13, weight: .bold, design: .rounded))
                                    .foregroundStyle(isCurrent ? .white : AppTheme.secondaryText)
                            }
                        }

                        Text(step.shortTitle)
                            .font(.system(size: 13, weight: isCurrent ? .semibold : .medium))
                            .foregroundStyle(isCurrent ? AppTheme.primaryText : AppTheme.secondaryText)
                            .lineLimit(1)
                    }
                    .frame(minWidth: 66)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!isClickable)

                if index < MainViewModel.WizardStep.allCases.count - 1 {
                    Rectangle()
                        .fill(isCompleted ? Color.accentColor.opacity(0.65) : AppTheme.divider)
                        .frame(height: 2)
                        .padding(.bottom, 22)
                        .padding(.horizontal, 2)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(AppTheme.canvasBackground)
    }

    private func circleFill(isCurrent: Bool, isCompleted: Bool) -> Color {
        if isCurrent || isCompleted {
            return Color.accentColor
        }
        return AppTheme.cardBackground
    }
}
