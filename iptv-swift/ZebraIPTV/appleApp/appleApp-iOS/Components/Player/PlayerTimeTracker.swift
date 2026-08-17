import SwiftUI

struct PlayerTimeTracker: View {
    let currentTime: String
    let totalTime: String
    
    var body: some View {
        HStack(spacing: 8) {
            Text(currentTime)
                .zebraiptvTypography(.labelMedium)
                .foregroundColor(ZebraIPTVTheme.Colors.textPrimary)
            
            Text("/")
                .zebraiptvTypography(.labelMedium)
                .foregroundColor(ZebraIPTVTheme.Colors.textSecondary)
            
            Text(totalTime)
                .zebraiptvTypography(.labelMedium)
                .foregroundColor(ZebraIPTVTheme.Colors.textSecondary)
        }
    }
}

#Preview {
    PlayerTimeTracker(
        currentTime: "1:23",
        totalTime: "2:45"
    )
    .padding()
    .background(Color.black)
}
