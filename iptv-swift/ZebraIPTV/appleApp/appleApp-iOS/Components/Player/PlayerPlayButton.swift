import SwiftUI

struct PlayerPlayButton: View {
    let isPlaying: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 60, height: 60)
                .foregroundColor(.white)
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    HStack(spacing: 20) {
        PlayerPlayButton(isPlaying: false) {
            print("Play tapped")
        }
        
        PlayerPlayButton(isPlaying: true) {
            print("Pause tapped")
        }
    }
    .padding()
    .background(Color.black)
}
