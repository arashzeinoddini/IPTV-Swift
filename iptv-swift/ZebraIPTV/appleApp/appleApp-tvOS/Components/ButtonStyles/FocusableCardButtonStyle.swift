import SwiftUI




struct FocusableCardButtonStyle: ButtonStyle {
    let contentType: Any?

    init(contentType: Any? = nil) {
        self.contentType = contentType
    }

    func makeBody(configuration: Configuration) -> some View {
        FocusableCardLabel(configuration: configuration, contentType: contentType)
    }
}



private struct FocusableCardLabel: View {
    let configuration: ButtonStyleConfiguration
    let contentType: Any?
    @Environment(\.isFocused) var isFocused

    
    private enum TileType {
        case person
        case wide
        case topTen
        case regular
    }

    private var tileType: TileType {
        guard let contentType = contentType else {
            return .regular
        }

        
        if let stringType = contentType as? String {
            if stringType == "PERSON" {
                return .person
            }
            if stringType == "LIVE_CHANNEL" || stringType == "GENRE" {
                return .wide
            }
            if stringType == "TOP10" {
                return .topTen
            }
        }

        
        let mirror = Mirror(reflecting: contentType)
        for child in mirror.children {
            if child.label == "name", let name = child.value as? String {
                if name == "PERSON" {
                    return .person
                }
                if name == "LIVE_CHANNEL" || name == "GENRE" {
                    return .wide
                }
                if name == "TOP10" {
                    return .topTen
                }
            }
        }

        
        if let enumValue = contentType as? (any RawRepresentable),
           let rawValue = enumValue.rawValue as? String {
            if rawValue == "PERSON" {
                return .person
            }
            if rawValue == "LIVE_CHANNEL" || rawValue == "GENRE" {
                return .wide
            }
            if rawValue == "TOP10" {
                return .topTen
            }
        }

        return .regular
    }

    private var normalWidth: CGFloat {
        switch tileType {
        case .person: return 220
        case .wide: return 380
        case .topTen: return 240 
        case .regular: return 240
        }
    }

    private var normalHeight: CGFloat {
        switch tileType {
        case .person: return 270
        case .wide: return 214
        case .topTen: return 360
        case .regular: return 360
        }
    }

    private var focusedWidth: CGFloat {
        switch tileType {
        case .person: return 280
        case .wide: return 430
        case .topTen: return 280
        case .regular: return 300
        }
    }

    private var focusedHeight: CGFloat {
        switch tileType {
        case .person: return 340
        case .wide: return 264
        case .topTen: return 400 
        case .regular: return 452
        }
    }

    var body: some View {
        if tileType == .person {
            
            configuration.label
                .frame(
                    width: isFocused ? focusedWidth : normalWidth,
                    height: isFocused ? focusedHeight : normalHeight
                )
                .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isFocused)
        } else if tileType == .topTen {
            
            configuration.label
                .overlay(
                    RoundedRectangle(cornerRadius: 20)
                        .stroke(
                            isFocused ?
                            ZebraIPTVTheme.Colors.textPrimary.opacity(0.1) :
                            ZebraIPTVTheme.Colors.textPrimary.opacity(0.1),
                            lineWidth: isFocused ? 4 : 1
                        )
                )
                .overlay(
                    
                    RoundedRectangle(cornerRadius: 20)
                        .stroke(
                            isFocused ? ZebraIPTVTheme.Colors.textPrimary : .clear,
                            lineWidth: isFocused ? 10 : 0
                        )
                        .blur(radius: isFocused ? 10.3 : 0)
                        .opacity(isFocused ? 0.7 : 0)
                )
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .frame(
                    width: isFocused ? focusedWidth : normalWidth,
                    height: isFocused ? focusedHeight : normalHeight
                )
                .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isFocused)
        } else {
            configuration.label
                .overlay(
                    RoundedRectangle(cornerRadius: 20)
                        .stroke(
                            isFocused ?
                                ZebraIPTVTheme.Colors.textPrimary.opacity(0.1) :
                                ZebraIPTVTheme.Colors.textPrimary.opacity(0.1),
                            lineWidth: isFocused ? 4 : 1
                        )
                )
                .overlay(
                    
                    RoundedRectangle(cornerRadius: 20)
                        .stroke(
                            isFocused ? ZebraIPTVTheme.Colors.textPrimary : .clear,
                            lineWidth: isFocused ? 10 : 0
                        )
                        .blur(radius: isFocused ? 10.3 : 0)
                        .opacity(isFocused ? 0.7 : 0)
                )
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .frame(
                    width: isFocused ? focusedWidth : normalWidth,
                    height: isFocused ? focusedHeight : normalHeight
                )
                .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isFocused)
        }
    }
}



extension ButtonStyle where Self == FocusableCardButtonStyle {
    static var card: FocusableCardButtonStyle {
        FocusableCardButtonStyle()
    }
}
