import SwiftUI

struct PersonListView: View {
    @EnvironmentObject private var container: DIContainer
    let event: Event

    @State private var sortOrder: PersonSortOrder = .most
    @State private var searchText = ""
    @State private var clusters: [PersonCluster] = []
    @State private var summary = PersonListSummary(median: 0, p10: 0, p90: 0)

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Picker("Sort", selection: $sortOrder) {
                    ForEach(PersonSortOrder.allCases) { order in
                        Text(order.title).tag(order)
                    }
                }
                .pickerStyle(.segmented)

                HStack(spacing: 12) {
                    summaryCard(title: "Median", value: summary.median)
                    summaryCard(title: "P10", value: summary.p10)
                    summaryCard(title: "P90", value: summary.p90)
                }

                List(clusters) { cluster in
                    NavigationLink {
                        PersonDetailView(event: event, clusterId: cluster.id)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(cluster.safeDisplayName)
                                    .font(.headline)
                                Text("\(cluster.faceCount) faces")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(cluster.photoCount) photos")
                                .font(.subheadline)
                                .monospacedDigit()
                        }
                    }
                }
                .listStyle(.plain)
            }
            .padding()
            .navigationTitle("People")
            .searchable(text: $searchText, prompt: "Search by display name")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        reload()
                    } label: {
                        Label("Reload", systemImage: "arrow.clockwise")
                    }
                }
            }
            .onAppear {
                reload()
            }
            .onChange(of: sortOrder) { _, _ in
                reload()
            }
            .onChange(of: searchText) { _, _ in
                reload()
            }
        }
    }

    private func reload() {
        do {
            clusters = try container.statsService.loadClusters(
                eventId: event.id,
                searchText: searchText,
                sortOrder: sortOrder
            )
            summary = try container.statsService.summary(eventId: event.id)
        } catch {
            print("Failed to load people: \(error)")
        }
    }

    @ViewBuilder
    private func summaryCard(title: String, value: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("\(value)")
                .font(.headline)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
    }
}
