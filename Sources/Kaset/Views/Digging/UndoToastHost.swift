import SwiftUI

struct UndoToastHost: View {
    @State private var center = UndoToastCenter.shared

    var body: some View {
        Group {
            if let toast = self.center.current {
                UndoToastView(toast: toast, center: self.center)
                    .id(toast.id)
                    .task(id: toast.id) {
                        try? await Task.sleep(for: toast.duration)
                        guard !Task.isCancelled else { return }
                        self.center.dismiss(toast.id)
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.3), value: self.center.current?.id)
    }
}

private struct UndoToastView: View {
    let toast: UndoToastCenter.Toast
    let center: UndoToastCenter

    var body: some View {
        CompatGlassContainer(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: self.toast.systemImage)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(self.toast.isError ? Color.red : PackageResourceLookup.brandAccent)

                Text(self.toast.message)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)

                Spacer(minLength: 0)

                ForEach(self.toast.actions) { action in
                    Button(action.title) {
                        self.center.perform(action, in: self.toast.id)
                    }
                    .buttonStyle(.borderless)
                }

                if self.toast.undo != nil {
                    Button(String(localized: "Undo")) {
                        self.center.performUndo(self.toast.id)
                    }
                    .buttonStyle(.borderless)
                    .fontWeight(.semibold)
                    .accessibilityIdentifier(AccessibilityID.Digging.toastUndoButton)
                }

                Button {
                    self.center.dismiss(self.toast.id)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "Dismiss"))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(minWidth: 280, maxWidth: 520)
            .compatGlass(in: .rect(cornerRadius: 10))
            .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
        }
        .compatGlassTransition(.materialize)
        .accessibilityIdentifier(AccessibilityID.Digging.toast)
    }
}
