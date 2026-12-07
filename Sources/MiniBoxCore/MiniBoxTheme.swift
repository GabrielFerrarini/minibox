import SwiftUI

public enum MiniBoxTheme {
    public static let surfaceDark = Color(red: 0.10, green: 0.11, blue: 0.13)
    public static let surfaceElevated = Color(red: 0.15, green: 0.16, blue: 0.19)
    public static let accentGradient = LinearGradient(
        colors: [
            Color(red: 1.0, green: 0.34, blue: 0.25),
            Color(red: 1.0, green: 0.58, blue: 0.15)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}
