//
//  Toast.swift
//  ApexPerformance
//
//  Created by Milan Trbojevic on 05.01.2026..
//

import SwiftUI

struct ToastView: View {
    let messageKey: LocalizedStringKey
    let toastType: ToastType
    // A button such as "Undo", shown on the right.
    var actionLabel: LocalizedStringKey? = nil
    var onAction: () -> Void = {}
    
    private var accessibilityText: Text {
        Text(toastType.title) + Text(": ") + Text(messageKey)
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: toastType.icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)

            VStack(alignment: .leading, spacing: 2) {
                Text(toastType.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)

                Text(messageKey)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.95))
                    .lineLimit(2)
            }

            Spacer(minLength: 0)

            if let actionLabel {
                Button(action: onAction) {
                    Text(actionLabel)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.white.opacity(0.2), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("toast-action")
            }
        }
        .padding(.vertical, 15)
        .padding(.horizontal, 20)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(toastType.color.opacity(0.85))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(.white.opacity(0.12), lineWidth: 1)
        }
        .shadow(radius: 12, y: 6)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .accessibilityElement(children: actionLabel == nil ? .combine : .contain)
        .accessibilityLabel(accessibilityText)
    }
}

#Preview {
    ToastView(
        messageKey: LocalizedStringKey("successfully_updated_user"),
        toastType: ToastType.success
    )
}
