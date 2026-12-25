//
//  ToastManager.swift
//  ApexPerformance
//
//  Created by Milan Trbojevic on 07.01.2026..
//

import Foundation

import SwiftUI

/// A button in a toast, e.g. "Undo" after a change that can be taken back.
struct ToastAction {
    let label: LocalizedStringKey
    let perform: () -> Void
}

@MainActor
final class ToastManager: ObservableObject {
    struct Toast {
        let id = UUID()
        let message: LocalizedStringKey
        let type: ToastType
        var action: ToastAction? = nil
    }

    @Published var toast: Toast?

    func show(_ message: LocalizedStringKey, type: ToastType, duration: Double = 5, action: ToastAction? = nil) {
        let shown = Toast(message: message, type: type, action: action)
        withAnimation {
            toast = shown
        }

        Task {
            try? await Task.sleep(for: .seconds(duration))
            // A newer toast stays for its own time.
            guard toast?.id == shown.id else { return }
            withAnimation {
                toast = nil
            }
        }
    }

    /// Runs the shown toast's action and hides it.
    func performAction() {
        let action = toast?.action
        withAnimation {
            toast = nil
        }
        action?.perform()
    }
}
