import SwiftData
import SwiftUI

struct SharedLinksView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ShareLinkRecord.createdAt, order: .reverse) private var links: [ShareLinkRecord]

    var embeddedInStack: Bool = false
    @State private var errorMessage: String?

    private var activeLinks: [ShareLinkRecord] {
        links.filter { !$0.revoked && $0.expiresAt > Date() }
    }

    var body: some View {
        if embeddedInStack {
            listContent
        } else {
            NavigationStack {
                listContent
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { dismiss() }
                        }
                    }
            }
        }
    }

    private var listContent: some View {
        List {
            if let errorMessage {
                Section {
                    Text(errorMessage).font(.caption).foregroundStyle(.red)
                }
            }

            if activeLinks.isEmpty {
                ContentUnavailableView(
                    "No Active Share Links",
                    systemImage: "link.badge.plus",
                    description: Text("Links you create from reviewed meetings appear here so you can copy or revoke them anytime.")
                )
            } else {
                ForEach(activeLinks) { link in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(link.meeting?.title ?? "Shared Meeting")
                            .font(.headline)

                        Text("Expires \(link.expiresAt.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Text("Snapshot as of \(link.asOf.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)

                        HStack(spacing: 12) {
                            if let url = URL(string: link.shareURLString) {
                                ShareLink(item: url) {
                                    Label("Share", systemImage: "square.and.arrow.up")
                                        .font(.caption.weight(.semibold))
                                }
                                .buttonStyle(.bordered)
                            }

                            Button("Revoke", role: .destructive) {
                                revoke(link)
                            }
                            .buttonStyle(.bordered)
                        }
                        .padding(.top, 2)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .navigationTitle("Shared Links")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func revoke(_ link: ShareLinkRecord) {
        errorMessage = nil
        Task {
            do {
                try await BackendClient.shared.revokeShare(token: link.token)
                link.revoked = true
                try? modelContext.save()
                EaseHaptics.done()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

#if DEBUG
#Preview("Shared Links") {
    SharedLinksView()
        .modelContainer(EasePreviewData.container)
}
#endif
