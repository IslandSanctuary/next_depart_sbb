import SwiftUI

struct AboutView: View {
    @Environment(\.dismiss) private var dismiss

    private var version: String? {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 8) {
                        Image(systemName: "tram.fill")
                            .font(.system(size: 44))
                            .foregroundStyle(.tint)
                        Text("Next Depart")
                            .font(.title2.weight(.semibold))
                        if let version {
                            Text("Version \(version)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }

                Section("Data") {
                    Text(
                        "Timetable data comes from transport.opendata.ch and opentransportdata.swiss, the Swiss public transport open-data platform. No API key is required."
                    )
                    if let url = URL(string: "https://transport.opendata.ch") {
                        Link("transport.opendata.ch", destination: url)
                    }
                    if let url = URL(string: "https://opentransportdata.swiss") {
                        Link("opentransportdata.swiss", destination: url)
                    }
                }

                Section("Widgets") {
                    Text(
                        "Add a Next Depart widget to the Home Screen or Lock Screen, then choose one of your saved stations in the widget configuration."
                    )
                }
            }
            .navigationTitle("About")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }
}

#Preview {
    AboutView()
}
