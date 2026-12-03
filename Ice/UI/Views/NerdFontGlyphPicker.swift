//
//  NerdFontGlyphPicker.swift
//  Ice
//

import SwiftUI

/// A searchable grid of the glyphs in an installed Nerd Font.
///
/// The user picks one glyph for both states of the Ice icon, or optionally a
/// separate glyph for when menu bar items are hidden and when they are shown.
struct NerdFontGlyphPicker: View {
    /// The state of the Ice icon that a glyph is being chosen for.
    private enum Slot: String, CaseIterable, Identifiable {
        case hidden = "Items hidden"
        case visible = "Items shown"

        var id: Self { self }
    }

    private let fontName: String
    private let onCommit: (_ hidden: String, _ visible: String) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var glyphs = [NerdFont.Glyph]()
    @State private var query = ""
    @State private var hiddenCharacter: String?
    @State private var visibleCharacter: String?
    @State private var usesSeparateGlyphs: Bool
    @State private var activeSlot = Slot.hidden

    /// Creates a glyph picker.
    ///
    /// - Parameters:
    ///   - fontName: The PostScript name of the Nerd Font to pick glyphs from.
    ///   - initialHidden: The glyph initially selected for when items are hidden.
    ///   - initialVisible: The glyph initially selected for when items are shown.
    ///   - onCommit: Called with the chosen glyphs when the user clicks Done.
    init(
        fontName: String,
        initialHidden: String? = nil,
        initialVisible: String? = nil,
        onCommit: @escaping (_ hidden: String, _ visible: String) -> Void
    ) {
        self.fontName = fontName
        self.onCommit = onCommit
        self._hiddenCharacter = State(initialValue: initialHidden)
        self._visibleCharacter = State(initialValue: initialVisible ?? initialHidden)
        self._usesSeparateGlyphs = State(initialValue: initialHidden != nil && initialVisible != nil && initialHidden != initialVisible)
    }

    private var filteredGlyphs: [NerdFont.Glyph] {
        glyphs.filter { $0.matches(query) }
    }

    private var selectedCharacter: String? {
        switch activeSlot {
        case .hidden: hiddenCharacter
        case .visible: visibleCharacter
        }
    }

    private var selectedGlyph: NerdFont.Glyph? {
        glyphs.first { $0.character == selectedCharacter }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            glyphGrid
            footer
        }
        .padding(20)
        .frame(width: 560, height: 560)
        .task {
            glyphs = NerdFont.glyphs(fontName: fontName)
        }
    }

    @ViewBuilder
    private var header: some View {
        Text("Choose a Nerd Font glyph")
            .font(.headline)
        TextField("Search", text: $query, prompt: Text("Search by name or code, e.g. ghost or F02A0"))
            .textFieldStyle(.roundedBorder)
    }

    @ViewBuilder
    private var glyphGrid: some View {
        let filteredGlyphs = filteredGlyphs
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 40), spacing: 6)], spacing: 6) {
                ForEach(filteredGlyphs) { glyph in
                    glyphCell(for: glyph)
                }
            }
            .padding(6)
        }
        .background {
            RoundedRectangle(cornerRadius: 6, style: .circular)
                .fill(.quinary)
        }
        .overlay {
            if glyphs.isEmpty {
                ProgressView()
            } else if filteredGlyphs.isEmpty {
                Text("No glyphs match “\(query)”")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func glyphCell(for glyph: NerdFont.Glyph) -> some View {
        let isSelected = glyph.character == selectedCharacter
        return Button {
            select(glyph)
        } label: {
            Text(glyph.character)
                .font(.custom(fontName, size: 20))
                .frame(width: 40, height: 40)
                .contentShape(Rectangle())
                .background {
                    RoundedRectangle(cornerRadius: 6, style: .circular)
                        .fill(isSelected ? AnyShapeStyle(.tint.opacity(0.35)) : AnyShapeStyle(.clear))
                }
        }
        .buttonStyle(.plain)
        .help("\(glyph.name)  U+\(glyph.hexCode)")
        .accessibilityLabel(glyph.name)
    }

    @ViewBuilder
    private var footer: some View {
        Toggle("Use a different glyph when items are shown", isOn: $usesSeparateGlyphs)
            .onChange(of: usesSeparateGlyphs) { _, usesSeparateGlyphs in
                if !usesSeparateGlyphs {
                    activeSlot = .hidden
                    visibleCharacter = hiddenCharacter
                }
            }
        HStack(alignment: .center, spacing: 12) {
            if usesSeparateGlyphs {
                Picker("Editing", selection: $activeSlot) {
                    ForEach(Slot.allCases) { slot in
                        Text(slot.rawValue).tag(slot)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            selectedGlyphPreview
            Spacer()
            Button("Cancel", role: .cancel) {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
            Button("Done") {
                commit()
            }
            .keyboardShortcut(.defaultAction)
            .disabled(hiddenCharacter == nil)
        }
    }

    /// The selected glyph, drawn as it will appear in the menu bar.
    @ViewBuilder
    private var selectedGlyphPreview: some View {
        if let selectedGlyph {
            glyphPreviewContents(for: selectedGlyph)
                .frame(width: 40, height: 24)
                .background {
                    RoundedRectangle(cornerRadius: 6, style: .circular)
                        .fill(.quinary)
                }
                .help("\(selectedGlyph.name)  U+\(selectedGlyph.hexCode)")
                .accessibilityLabel(selectedGlyph.name)
        } else {
            Text("No glyph selected")
                .foregroundStyle(.secondary)
        }
    }

    /// The image of a glyph, or a clear placeholder if the glyph has no visible ink.
    ///
    /// Glyphs such as `nf-cod-blank` are intentionally empty, so a selection that
    /// draws nothing must still read as a selection rather than as nothing chosen.
    @ViewBuilder
    private func glyphPreviewContents(for glyph: NerdFont.Glyph) -> some View {
        if let image = NerdFont.image(character: glyph.character, fontName: fontName) {
            Image(nsImage: image)
        } else {
            Color.clear
        }
    }

    private func select(_ glyph: NerdFont.Glyph) {
        switch activeSlot {
        case .hidden:
            hiddenCharacter = glyph.character
            if !usesSeparateGlyphs {
                visibleCharacter = glyph.character
            }
        case .visible:
            visibleCharacter = glyph.character
        }
    }

    private func commit() {
        guard let hiddenCharacter else {
            return
        }
        onCommit(hiddenCharacter, visibleCharacter ?? hiddenCharacter)
        dismiss()
    }
}
