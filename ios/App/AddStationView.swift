import SharedKit
import SwiftUI

struct AddStationView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var results: [StationMatch] = []
    @State private var isSearching = false
    @State private var errorMessage: String?

    private let api = SBBAPI()

    var body: some View {
        NavigationStack {
            List {
                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                }

                if isSearching && results.isEmpty {
                    Section {
                        HStack {
                            Spacer()
                            ProgressView()
                            Spacer()
                        }
                    }
                } else if results.isEmpty {
                    Section {
                        if trimmedQuery.isEmpty {
                            ContentUnavailableView(
                                "Search Stations",
                                systemImage: "magnifyingglass",
                                description: Text(
                                    "Type a station name, then tap a match to save it."
                                )
                            )
                        } else if errorMessage == nil {
                            ContentUnavailableView.search(text: trimmedQuery)
                        }
                    }
                    .listRowBackground(Color.clear)
                } else {
                    Section("Matches") {
                        ForEach(results) { match in
                            Button {
                                add(match)
                            } label: {
                                row(for: match)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Add Station")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(
                text: $query,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Station name"
            )
            .autocorrectionDisabled()
            .textInputAutocapitalization(.words)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
            .task(id: query) {
                await search()
            }
        }
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func search() async {
        let term = trimmedQuery
        guard !term.isEmpty else {
            results = []
            errorMessage = nil
            isSearching = false
            return
        }

        isSearching = true
        errorMessage = nil
        do {
            // Debounce keystrokes before hitting the locations endpoint.
            try await Task.sleep(for: .milliseconds(350))
            let matches = try await api.stations(matching: term)
            try Task.checkCancellation()
            results = matches
            isSearching = false
        } catch is CancellationError {
            // A newer query owns the state now.
        } catch {
            guard !Task.isCancelled else {
                return
            }
            results = []
            errorMessage = error.localizedDescription
            isSearching = false
        }
    }

    private func add(_ match: StationMatch) {
        Task {
            await model.add(match)
        }
    }

    private func row(for match: StationMatch) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(match.name)
                    .foregroundStyle(.primary)
                Text("Station \(match.id)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            if model.isSaved(match.id) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .accessibilityLabel("Saved")
            } else {
                Image(systemName: "plus.circle")
                    .foregroundStyle(.tint)
                    .accessibilityLabel("Add")
            }
        }
    }
}

#Preview {
    AddStationView()
        .environment(AppModel())
}
