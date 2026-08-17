import SwiftUI
import ZebraDesignSystem

public final class ToastCenter: ObservableObject {
    public static let shared = ToastCenter()

    @Published public var isPresented: Bool = false
    @Published public var text: String = ""
    @Published public var alignment: Alignment = .topTrailing
    @Published public var duration: TimeInterval = 2.0
    @Published public var iconName: String? = nil
    @Published public var iconColor: Color? = nil

    private var hideTask: Task<Void, Never>?

    private init() {}

    @MainActor
    public func show(_ text: String, alignment: Alignment = .topTrailing, duration: TimeInterval = 2.0, iconName: String? = nil, iconColor: Color? = nil) {
        hideTask?.cancel()
        self.text = text
        self.alignment = alignment
        self.duration = duration
        self.iconName = iconName
        self.iconColor = iconColor
        withAnimation(.easeIn(duration: 0.2)) {
            self.isPresented = true
        }
        hideTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            await MainActor.run {
                withAnimation(.easeOut(duration: 0.25)) {
                    self?.isPresented = false
                }
            }
        }
    }
}

public struct ToastOverlay: View {
    @ObservedObject private var center: ToastCenter

    public init(center: ToastCenter = .shared) {
        self.center = center
    }

    public var body: some View {
        ZStack(alignment: center.alignment) {
            Color.clear
            if center.isPresented {
                HStack(spacing: Spacing.small) {
                    if let icon = center.iconName, !icon.isEmpty {
                        Image(systemName: icon)
                            .resizable()
                            .frame(width: 38 , height: 38)
                            .foregroundColor(center.iconColor ?? ZebraIPTVTheme.Colors.textPrimary)

                    }

                    Text(center.text)
                        .font(Font.sfPro(size: 23, weight: .bold))
                        .foregroundColor(ZebraIPTVTheme.Colors.textPrimary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, Spacing.small)
                .padding(.horizontal, Spacing.medium)
                .background(
                    
                    RoundedRectangle(cornerRadius: 999, style: .continuous)
                        .fill(.ultraThinMaterial)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 999)
                        .stroke(ZebraIPTVTheme.Colors.textPrimary.opacity(0.3), lineWidth: 4)
                )
                .padding(.top, Spacing.medium)
                .padding(.trailing, Spacing.large)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .allowsHitTesting(false)
        .animation(.easeInOut(duration: 0.25), value: center.isPresented)
    }
}
