import LibraryCore
import SwiftUI

/// What the on-device index holds for this library, and the only place a rebuild
/// range is chosen.
///
/// A rebuild never runs on its own: the range is explicit, the count is shown
/// before it starts, and clearing the index never touches the originals.
struct LibraryIndexStatusSheet: View {
    @ObservedObject var viewModel: LibraryViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var scope: LibraryRebuildScope = .thisLibrary
    @State private var isConfirmingClear = false

    private var status: LibraryIndexStatus { viewModel.derived.status }

    private var targetItems: [LibraryCore.LibraryItem] {
        scope.items(in: viewModel.derivedCorpus, selection: viewModel.selection)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s12) {
            Text("Index status")
                .font(DS.Typography.title)

            VStack(alignment: .leading, spacing: DS.Space.s4) {
                Text(status.coverageText)
                    .font(DS.Typography.bodyStrong)
                if let pending = status.pendingText {
                    Text(pending)
                        .font(DS.Typography.caption)
                        .foregroundStyle(.secondary)
                }
                if let failure = status.failureText {
                    Text(failure)
                        .font(DS.Typography.caption)
                        .foregroundStyle(.orange)
                }
                if let exclusion = status.exclusionText {
                    Text(exclusion)
                        .font(DS.Typography.caption)
                        .foregroundStyle(.secondary)
                }
                if let rebuild = status.rebuildText {
                    Text(rebuild)
                        .font(DS.Typography.caption)
                        .foregroundStyle(.secondary)
                }
                Text(
                    """
                    Only what this Mac has already read can be found here. The library never queries the internet, \
                    and a match you cannot see is not a proof that it never happened.
                    """
                )
                .font(DS.Typography.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, DS.Space.s2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Divider()

            Text("Rebuild range")
                .font(DS.Typography.captionStrong)
                .foregroundStyle(.secondary)

            Picker("Rebuild range", selection: $scope) {
                ForEach(LibraryRebuildScope.allCases) { option in
                    Text(option.label)
                        .tag(option)
                        .disabled(!option.isAvailable(selection: viewModel.selection))
                }
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()

            Text(
                AppLocalization.string(
                    "%@ items will be processed again. Items outside this range keep what they already have.",
                    String(targetItems.count)
                )
            )
            .font(DS.Typography.caption)
            .foregroundStyle(.secondary)

            HStack {
                // The label matches what actually disappears: search data,
                // including the suggested names this Mac built. Nothing in the
                // library itself is touched.
                Button("Clear search data", role: .destructive) {
                    isConfirmingClear = true
                }
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Rebuild now") {
                    viewModel.rebuildIndex(scope: scope)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(targetItems.isEmpty)
            }

            Text(
                """
                Clearing removes the searchable text and suggested names this Mac built, including names you kept \
                from suggestions. Your screenshots, recordings, and names you typed in the library stay.
                """
            )
            .font(DS.Typography.caption)
            .foregroundStyle(.tertiary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(DS.Space.s20)
        .frame(width: 460)
        .task { viewModel.refreshIndexStatus() }
        .confirmationDialog(
            "Clear search data?",
            isPresented: $isConfirmingClear,
            titleVisibility: .visible
        ) {
            Button("Clear search data", role: .destructive) {
                viewModel.clearContentIndex()
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            // Repeated here on purpose: the destructive button is reachable
            // without reading the caption above it.
            Text(
                """
                Screenshots and recordings are not deleted. Suggested names this Mac built, including names you \
                kept from suggestions, are removed. Names you typed in the library stay. You can build search data \
                again for any range.
                """
            )
        }
    }
}
