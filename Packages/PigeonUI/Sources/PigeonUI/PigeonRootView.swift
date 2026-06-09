import SwiftUI

/// The root view exposed by PigeonUI. Currently a stub; the real
/// three-column layout is built in Plan F.
public struct PigeonRootView: View {
    public init() {}

    public var body: some View {
        VStack(spacing: 12) {
            Text("Pigeon")
                .font(.largeTitle)
                .fontWeight(.semibold)
            Text("Scaffolding complete. Real UI lands in Plan F.")
                .foregroundStyle(.secondary)
        }
        .frame(minWidth: 600, minHeight: 400)
        .padding()
    }
}
