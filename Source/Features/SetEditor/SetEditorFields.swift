import NextBagKit
import SwiftUI

/// The editor's text fields, in the order Return moves through them.
enum SetEditorField: Hashable { case name, setNumber, theme, pieces, storageSpot, bags }

/// The editor's first section: set number (with Fill from Catalog and Scan
/// Box), name, theme and pieces, and the save and catalog messages.
struct SetDetailsFields: View {
  @Binding var draft: SetDetailsDraft
  var focusedField: FocusState<SetEditorField?>.Binding
  let themeChoices: [String]
  let saveFailed: Bool
  let isFillingFromCatalog: Bool
  let catalogMessage: String?
  var onSubmitNumber: () -> Void
  var onFillFromCatalog: () -> Void
  var onScanBox: () -> Void

  var body: some View {
    Section {
      // The number comes first: with a catalog key, Return fills in the rest.
      LabeledContent("Set number") {
        TextField("Set number", text: $draft.setNumber, prompt: Text("e.g. 75316"))
          .labelsHidden()
          .focused(focusedField, equals: .setNumber)
          .autocorrectionDisabled()
          #if os(iOS)
          .keyboardType(.numbersAndPunctuation)
          .textInputAutocapitalization(.never)
          #endif
          .submitLabel(.next)
          .onSubmit(onSubmitNumber)
        Button("Fill from Catalog", systemImage: "text.magnifyingglass", action: onFillFromCatalog)
          .labelStyle(.iconOnly)
          .buttonStyle(.borderless)
          .disabled(draft.cleaned.setNumber.isEmpty || isFillingFromCatalog)
          .help("Fill in the name, theme and pieces from the catalog")
        if BoxNumberScanner.isAvailable {
          Button("Scan Box", systemImage: "camera.viewfinder") { onScanBox() }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help("Read the set number from the box with the camera")
        }
      }
      LabeledContent("Name") {
        TextField("Name", text: $draft.name, prompt: Text("Required"))
          .labelsHidden()
          .focused(focusedField, equals: .name)
          .submitLabel(.next)
          .onSubmit { focusedField.wrappedValue = .theme }
      }
      LabeledContent("Theme") {
        HStack(spacing: 8) {
          TextField("Theme", text: $draft.theme, prompt: Text("e.g. Star Wars"))
            .labelsHidden()
            .focused(focusedField, equals: .theme)
            .submitLabel(.next)
            .onSubmit { focusedField.wrappedValue = .pieces }
          if !themeChoices.isEmpty {
            Menu {
              Picker("Theme", selection: $draft.theme) {
                ForEach(themeChoices, id: \.self) { Text($0).tag($0) }
              }
              .pickerStyle(.inline)
            } label: {
              Label("Pick a theme", systemImage: "chevron.up.chevron.down")
                .labelStyle(.iconOnly)
            }
            .menuIndicator(.hidden)
            .fixedSize()
          }
        }
      }
      LabeledContent("Pieces") {
        TextField("Pieces", value: $draft.pieceCount, format: .number, prompt: Text("Optional"))
          .labelsHidden()
          .focused(focusedField, equals: .pieces)
          #if os(iOS)
          .keyboardType(.numberPad)
          #endif
      }
    } footer: {
      VStack(alignment: .leading, spacing: 6) {
        if saveFailed {
          Text("Couldn't save. Try again.")
            .foregroundStyle(BrickPalette.danger)
        }
        if isFillingFromCatalog {
          Text("Looking up the set…")
        } else if let catalogMessage {
          Text(catalogMessage)
        }
        if !draft.cleaned.theme.isEmpty {
          // Shows the brick color the theme gets across the app.
          HStack(spacing: 8) {
            Text("Theme brick")
            BrickTag(theme: draft.cleaned.theme)
          }
        }
      }
      .multilineTextAlignment(.leading)
      .padding(.top, 4)
    }
    .multilineTextAlignment(.trailing)
  }
}

/// The editor's collection section: kind of set, bags and where it's stored.
struct SetCollectionFields: View {
  @Binding var draft: SetDetailsDraft
  var focusedField: FocusState<SetEditorField?>.Binding

  var body: some View {
    Section {
      Picker("Kind of set", selection: $draft.kind) {
        ForEach(SetKind.allCases) { kind in
          Text(kind.title).tag(kind)
        }
      }
      .pickerStyle(.segmented)
      .labelsHidden()
      if draft.kind.tracksBags {
        LabeledContent("Bags") {
          TextField("Bags", value: $draft.bagCount, format: .number, prompt: Text("e.g. 8"))
            .labelsHidden()
            .focused(focusedField, equals: .bags)
            #if os(iOS)
            .keyboardType(.numberPad)
            #endif
        }
      }
      LabeledContent("Stored in") {
        TextField("Stored in", text: $draft.storageSpot, prompt: Text("e.g. Blue bin 3"))
          .labelsHidden()
          .focused(focusedField, equals: .storageSpot)
      }
    } header: {
      Text("Collection")
    } footer: {
      Text(draft.kind.explanation)
    }
  }
}

/// Offered once on the add form: set up the Rebrickable key so a set
/// number fills in the rest.
struct CatalogKeyTip: View {
  var onDismiss: () -> Void

  var body: some View {
    Section {
      VStack(alignment: .leading, spacing: 6) {
        Text("Fill in sets from the catalog")
          .font(.brick(.headline))
          .foregroundStyle(BrickPalette.ink)
        Text("Add a free Rebrickable key once, and typing a set number fills in its name, theme and pieces. Finding a set from a photo of pieces needs it too.")
          .font(.callout)
          .foregroundStyle(BrickPalette.inkSecondary)
      }
      .multilineTextAlignment(.leading)
      .padding(.vertical, 4)
      NavigationLink("Add Rebrickable Key") { ServiceKeyForm(.rebrickable) }
      Button("Not Now", action: onDismiss)
    }
  }
}
