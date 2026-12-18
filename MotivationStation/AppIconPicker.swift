import SwiftUI
import UIKit

/// The home screen icon: the original one or one of the numbered alternates (AppIcon-1 … AppIcon-30).
enum AppIconChoice {
    static let count = 30

    /// 0 is the original icon.
    @MainActor static var current: Int {
        guard let name = UIApplication.shared.alternateIconName,
              let number = Int(name.replacingOccurrences(of: "AppIcon-", with: ""))
        else { return 0 }
        return number
    }

    static func thumbnail(_ number: Int) -> Image {
        Image("IconThumb-\(number)")
    }

    @MainActor static func choose(_ number: Int) async -> Bool {
        let name = number == 0 ? nil : "AppIcon-\(number)"
        guard UIApplication.shared.supportsAlternateIcons,
              UIApplication.shared.alternateIconName != name
        else { return false }
        do {
            try await UIApplication.shared.setAlternateIconName(name)
            return true
        } catch {
            return false
        }
    }
}

/// The settings row that opens the icon grid.
struct AppIconRow: View {
    @State private var current = AppIconChoice.current

    var body: some View {
        NavigationLink {
            AppIconGrid(current: $current)
        } label: {
            HStack(spacing: 14) {
                AppIconChoice.thumbnail(current)
                    .resizable()
                    .frame(width: 28, height: 28)
                    .clipShape(.rect(cornerRadius: 6.3, style: .continuous))
                Text("App icon").foregroundStyle(.primary)
                Spacer()
                if current > 0 {
                    Text("\(current)").foregroundStyle(.secondary).monospacedDigit()
                }
            }
        }
        .accessibilityIdentifier("app-icon")
    }
}

private struct AppIconGrid: View {
    @Binding var current: Int

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 14), count: 5)

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 18) {
                ForEach(0...AppIconChoice.count, id: \.self) { number in
                    Button {
                        Task {
                            if await AppIconChoice.choose(number) { current = number }
                        }
                    } label: {
                        VStack(spacing: 6) {
                            AppIconChoice.thumbnail(number)
                                .resizable()
                                .aspectRatio(1, contentMode: .fit)
                                .clipShape(.rect(cornerRadius: 13, style: .continuous))
                                .overlay {
                                    if current == number {
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .stroke(Color.stationAccent, lineWidth: 3)
                                            .padding(-4)
                                    }
                                }
                            Text(number == 0 ? " " : "\(number)")
                                .font(.caption2)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(number == 0 ? "Original icon" : "Icon \(number)")
                    .accessibilityAddTraits(current == number ? .isSelected : [])
                    .accessibilityIdentifier("icon-\(number)")
                }
            }
            .padding(20)
        }
        .navigationTitle("App icon")
        .navigationBarTitleDisplayMode(.inline)
    }
}
