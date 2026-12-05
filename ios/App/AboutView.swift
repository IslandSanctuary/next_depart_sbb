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
                        "Timetable data: opentransportdata.swiss, published as open data and subject to its terms of use. Delivered through the transport.opendata.ch API by Opendata.ch. No API key is required."
                    )
                    if let url = URL(string: "https://transport.opendata.ch") {
                        Link("transport.opendata.ch", destination: url)
                    }
                    if let url = URL(string: "https://opentransportdata.swiss") {
                        Link("opentransportdata.swiss", destination: url)
                    }
                    if let url = URL(
                        string: "https://opentransportdata.swiss/en/terms-of-use"
                    ) {
                        Link("Data terms of use", destination: url)
                    }
                }

                Section("License") {
                    Text(
                        "This app's code is released under the MIT license. The timetable data it displays is subject to the open-data terms of opentransportdata.swiss."
                    )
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
