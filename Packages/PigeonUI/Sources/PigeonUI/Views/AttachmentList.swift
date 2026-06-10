import SwiftUI
import PigeonCore

struct AttachmentList: View {
    let attachments: [Attachment]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Attachments")
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)
            ForEach(attachments) { att in
                HStack {
                    Image(systemName: "paperclip")
                    Text(att.filename ?? "(unnamed)")
                    if let size = att.sizeBytes {
                        Text(byteCountFormatter.string(fromByteCount: Int64(size)))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    // Click-to-download is wired up in Plan G polish; placeholder for now.
                    Image(systemName: "arrow.down.circle")
                        .foregroundStyle(.tertiary)
                }
                .padding(.vertical, 2)
            }
        }
        .padding(.top, 8)
    }
}

// nonisolated(unsafe) is correct here: the formatter is effectively immutable
// after initialisation (only allowedUnits/countStyle are set, then never touched).
nonisolated(unsafe) private let byteCountFormatter: ByteCountFormatter = {
    let f = ByteCountFormatter()
    f.allowedUnits = [.useKB, .useMB]
    f.countStyle = .file
    return f
}()
