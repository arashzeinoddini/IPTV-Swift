import SwiftUI
import ZebraDesignSystem

struct AnchoredContextMenuItem: Identifiable {
    enum Style {
        case primary
        case destructive
        case plain
    }

    let id: String
    let title: String
    let systemIcon: String?
    let style: Style
    let action: () -> Void
    
    var isLoading: Bool = false
    
    var autoDismiss: Bool = true
}


struct AnchoredContextMenu: View {
    let title: String
    let targetFrame: CGRect
    let items: [AnchoredContextMenuItem]
    let onDismiss: () -> Void
    var menuSize: CGSize = CGSize(width: 340, height: 220)
    var focusNamespace: Namespace.ID

    @FocusState private var focusedItemId: String?
    @State private var lastFocusedItemId: String?
    @State private var hasInitializedFocus = false
    @FocusState private var menuFocusAnchor: Bool
    private var defaultFocusId: String? {
        items.last?.id
    }

    var body: some View {
        GeometryReader { proxy in
            let containerSize = proxy.size
            let spacing = Spacing.medium

            let proposedXRight = targetFrame.maxX + spacing
            let proposedXLeft = targetFrame.minX - menuSize.width - spacing
            let fitsRight = proposedXRight + menuSize.width + spacing <= containerSize.width
            let fitsLeft = proposedXLeft >= spacing

            let xPosition: CGFloat = {
                if fitsRight { return proposedXRight }
                if fitsLeft { return proposedXLeft }
                return max(spacing, min(targetFrame.midX - (menuSize.width / 2), containerSize.width - menuSize.width - spacing))
            }()

            let yPosition: CGFloat = {
                let centerY = targetFrame.midY - (menuSize.height / 2)
                return max(spacing, min(centerY, containerSize.height - menuSize.height - spacing))
            }()

            ZStack(alignment: .topLeading) {
                
                Color.clear
                    .frame(width: 1, height: 1)
                    .focusable(true)
                    .focused($menuFocusAnchor)
                    .allowsHitTesting(false)

                Color.black.opacity(0.45)
                    .ignoresSafeArea()
                    .onTapGesture { dismiss() }
                    .onExitCommand { dismiss() }

                VStack(spacing: Spacing.medium) {
                    VStack(spacing: Spacing.small) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            menuButton(for: item, isFirst: index == 0)
                        }
                    }
                }
                .padding(Spacing.large)
                .frame(width: menuSize.width, height: menuSize.height)
                .background(
                    RoundedRectangle(cornerRadius: CornerRadius.xLarge)
                        .fill(.ultraThinMaterial)
                        .overlay(
                            RoundedRectangle(cornerRadius: CornerRadius.xLarge)
                                .stroke(ZebraIPTVTheme.Colors.textPrimary.opacity(0.25), lineWidth: 1)
                        )
                        .shadow(color: Color.black.opacity(0.35), radius: 24, x: 0, y: 12)
                )
                .position(x: xPosition + menuSize.width / 2, y: yPosition + menuSize.height / 2)
            }
            .onAppear {
                
                if !hasInitializedFocus, let initialId = defaultFocusId ?? items.first?.id {
                    hasInitializedFocus = true
                    focusedItemId = initialId
                    lastFocusedItemId = initialId
                    
                }
            }
            .focusScope(focusNamespace)
            .focusSection()
            .prefersDefaultFocus(true, in: focusNamespace)
            .onChange(of: focusedItemId) { _, newValue in
                if let newValue {
                    lastFocusedItemId = newValue
                }
            }
            .onAppear {
                menuFocusAnchor = true
            }
        }
    }

    @ViewBuilder
    private func menuButton(for item: AnchoredContextMenuItem, isFirst: Bool) -> some View {
        let isFocused = focusedItemId == item.id
        let textColor = foregroundColor(for: item, isFocused: isFocused)
        let isDefaultFocus = item.id == defaultFocusId ? true : isFirst

        let buttonStyle: CustomButton<AnyView>.ButtonStyle = {
            switch item.style {
            case .primary: return .focused
            case .destructive: return .destructive
            case .plain: return .noBackground
            }
        }()

        CustomButton(style: .noBackground, action: {
            guard !item.isLoading else { return }
            
            if item.autoDismiss { dismiss() }
            item.action()
        }, alignment: .leadingTight) {
            AnyView(
                HStack(spacing: Spacing.small) {
                    if item.isLoading {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: isFocused ? .black : textColor))
                            .frame(width: 25, height: 25)
                    }
                    Text(item.title)
                        .foregroundColor(isFocused ? .black : textColor)

                    Spacer()
                    if !item.isLoading, let icon = item.systemIcon {
                        Image(systemName: icon)
                            .font(.system(size: 25, weight: .semibold))
                            .foregroundColor(isFocused ? .black : textColor)
                    }
                }
            )
        }
        .focused($focusedItemId, equals: item.id)
        .scaleEffect(isFocused ? 1.2 : 1.0)
        .frame(maxWidth: .infinity)
        .prefersDefaultFocus(isDefaultFocus, in: focusNamespace)
    }

    private func foregroundColor(for item: AnchoredContextMenuItem, isFocused: Bool) -> Color {
        switch item.style {
        case .destructive:
            return ZebraIPTVTheme.Colors.error90
        case .primary:
            return isFocused ? .black : ZebraIPTVTheme.Colors.textPrimary
        case .plain:
            return ZebraIPTVTheme.Colors.textPrimary
        }
    }

    private func dismiss() {
        
        onDismiss()
    }
}
