import SwiftUI



struct MyButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ButtonBody(configuration: configuration)
    }

    private struct ButtonBody: View {
        @Environment(\.isFocused) private var isFocused
        let configuration: Configuration

        var body: some View {
            configuration.label
                .compositingGroup()
                .padding(6)
                .multilineTextAlignment(.center)
                .focusable(true)
                .background(
                    RoundedRectangle(cornerRadius: 20)
                        .fill(isFocused ? Color.blue : Color.gray)
                        .opacity(0.7)
                )
                .foregroundColor(.white)
                .scaleEffect(isFocused ? 1.06 : 1.0)
                .shadow(color: isFocused ? Color.black.opacity(0.35) : .clear,
                        radius: isFocused ? 12 : 0,
                        x: 0,
                        y: isFocused ? 6 : 0)
                .animation(.easeInOut(duration: 0.15), value: isFocused)
                .onTapGesture {
                    configuration.trigger()
                }
        }
    }
}
