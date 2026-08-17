import SwiftUI
import ZebraDesignSystem











struct PlaylistTileContent: View {
    let item: PlaylistItemUIModel
    let tileSize: CGFloat
    let cornerRadius: CGFloat
    
    @Environment(\.isFocused) private var isFocused
    
    
    
    
    private var borderColor: Color {
        if item.isAddAction {
            return Color.clear
        }
        if item.isExpired {
            return ZebraIPTVTheme.Colors.error90
        }
        if item.isSelected {
            return ZebraIPTVTheme.Colors.white100
        }
        return Color.clear
    }
    
    
    private var selectionStatusColor: Color {
        item.isExpired ? ZebraIPTVTheme.Colors.error90 : ZebraIPTVTheme.Colors.textPrimary
    }
    
    var body: some View {
        let systemName = "plus"
        
        VStack(spacing: Spacing.xSmall) {
            Spacer()
            if item.isAddAction {
                
                Image(systemName: systemName)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 80, height: 80)
                    .foregroundColor(
                        isFocused ? ZebraIPTVTheme.Colors.background : ZebraIPTVTheme.Colors.white100
                    )
                    .opacity(isFocused ? 1.0 : 0.9)
            }
            
            if item.id == "playlists-add-tile" {
                Text(item.name)
                    .font(Font.sfPro(size: 25, weight: .bold))
                    .foregroundColor(isFocused ? ZebraIPTVTheme.Colors.background : (item.isExpired ? Color(hex: "5e5e5e").opacity(0.45) : ZebraIPTVTheme.Colors.textPrimary))
                    .multilineTextAlignment(.center)
                    .lineLimit(1)

            } else {
                Text(item.name)
                    .font(Font.sfPro(size: 38, weight: .bold))
                    .foregroundColor(isFocused ? ZebraIPTVTheme.Colors.background : (item.isExpired ? Color(hex: "5e5e5e").opacity(0.45) : ZebraIPTVTheme.Colors.textPrimary))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.9)

            }
            
            
            if !item.isAddAction && item.isSelected {
                let iconColor = item.isExpired 
                    ? ZebraIPTVTheme.Colors.error90 
                    : (ZebraIPTVTheme.Colors.vibrant)
                
                HStack(spacing: Spacing.small) {

                    Text("Selected playlist")
                        .font(Font.sfPro(size: 23, weight: .bold))
                        .foregroundColor(
                            isFocused 
                            ? .black.opacity(0.7)
                            : .white.opacity(0.8)
                        )

                    Image(systemName: item.isExpired ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(.system(size: 25, weight: .semibold))
                        .foregroundColor(item.isExpired ? iconColor : (isFocused ? .black : .white))

                }
            }
            
            Spacer()
            
            
            if !item.isAddAction, let daysUntilExpiration = item.daysUntilExpiration {
                expirationLabel(daysUntilExpiration: daysUntilExpiration)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(Spacing.medium)
        .frame(width: tileSize, height: tileSize)
        .background(
            RoundedRectangle(cornerRadius: cornerRadius)
                .fill(isFocused ? ZebraIPTVTheme.Colors.white100 : (!item.isExpired ? .white.opacity(0.04) : .white.opacity(0.2)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius)
                .stroke(borderColor, lineWidth: borderColor == Color.clear ? 0 : 2)
        )
        .aspectRatio(1, contentMode: .fit)
        .clipped()
    }
    
    
    
    @ViewBuilder
    private func expirationLabel(daysUntilExpiration: Int) -> some View {
        let (text, color): (String, Color) = {
            if daysUntilExpiration < 0 {
                let daysAgo = abs(daysUntilExpiration)
                let text = daysAgo == 1 ? "Expired 1 day ago" : "Expired \(daysAgo) days ago"
                return (text, ZebraIPTVTheme.Colors.error90)
            } else if daysUntilExpiration == 0 {
                return ("Expires today", ZebraIPTVTheme.Colors.error90)
            } else if daysUntilExpiration <= 3 {
                let text = daysUntilExpiration == 1 ? "Expires in 1 day" : "Expires in \(daysUntilExpiration) days"
                return (text, ZebraIPTVTheme.Colors.warning)
            } else {
                return ("Expires in \(daysUntilExpiration) days", .green)
            }
        }()
        
        Text(text)
            .font(Font.sfPro(size: 23, weight: .bold))
            .foregroundColor(color)
            .multilineTextAlignment(.center)
            .lineLimit(1)
    }
}
