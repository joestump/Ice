//
//  NerdFont.swift
//  Ice
//

import Cocoa

/// A namespace for working with installed Nerd Fonts.
///
/// Nerd Fonts patch thousands of icon glyphs into the Unicode Private Use Areas of
/// a font, and name each glyph in the font itself (for example, `md-ghost`). This
/// means the full, searchable glyph catalog can be read straight from whichever
/// Nerd Font the user has installed, without bundling a glyph list in the app.
enum NerdFont {
    /// A single glyph in a Nerd Font.
    struct Glyph: Hashable, Identifiable {
        /// The character that renders the glyph.
        let character: String
        /// The Unicode code point of the glyph.
        let codePoint: UInt32
        /// The glyph's name, as listed on the Nerd Fonts cheat sheet (for example, `nf-md-ghost`).
        let name: String

        var id: UInt32 { codePoint }

        /// The glyph's code point as an uppercase hexadecimal string (for example, `F02A0`).
        var hexCode: String { String(codePoint, radix: 16, uppercase: true) }

        /// Returns a Boolean value indicating whether the glyph matches the given search query.
        ///
        /// The query matches if it appears in the glyph's name, or if it equals the glyph's
        /// hexadecimal code point (with or without a `U+` or `0x` prefix).
        func matches(_ query: String) -> Bool {
            let query = query.trimmingCharacters(in: .whitespaces).lowercased()
            guard !query.isEmpty else {
                return true
            }
            if name.lowercased().contains(query) {
                return true
            }
            var hexQuery = Substring(query)
            for prefix in ["u+", "0x"] where hexQuery.hasPrefix(prefix) {
                hexQuery = hexQuery.dropFirst(prefix.count)
            }
            return hexCode.lowercased() == hexQuery
        }
    }

    /// The Unicode ranges where Nerd Fonts place their icon glyphs.
    private static let privateUseRanges: [ClosedRange<UInt32>] = [
        0xE000...0xF8FF, // Private Use Area
        0xF0000...0xFFFFD, // Supplementary Private Use Area-A
    ]

    /// Preferred font families, in order. The "Symbols" families contain only icons;
    /// "Mono" variants give every glyph a consistent advance width.
    private static let preferredFamilies = [
        "Symbols Nerd Font Mono",
        "Symbols Nerd Font",
    ]

    /// The names of all installed font families that are Nerd Fonts.
    static var installedFamilies: [String] {
        NSFontManager.shared.availableFontFamilies.filter { family in
            family.localizedCaseInsensitiveContains("Nerd Font")
        }
    }

    /// A Boolean value indicating whether at least one Nerd Font is installed.
    static var isInstalled: Bool {
        !installedFamilies.isEmpty
    }

    /// The PostScript name of the best available Nerd Font, or `nil` if none is installed.
    static var preferredFontName: String? {
        let families = installedFamilies
        let family = preferredFamilies.first(where: families.contains)
            ?? families.first { $0.localizedCaseInsensitiveContains("Nerd Font Mono") }
            ?? families.first
        guard let family else {
            return nil
        }
        return regularMemberName(ofFamily: family)
    }

    /// Returns the PostScript name of the regular (non-bold, non-italic) member of a font
    /// family, falling back to the family's first member.
    private static func regularMemberName(ofFamily family: String) -> String? {
        guard let members = NSFontManager.shared.availableMembers(ofFontFamily: family) else {
            return nil
        }
        // Each member is [PostScript name, style name, weight, traits].
        let regular = members.first { member in
            guard member.count >= 4, let traits = member[3] as? UInt else {
                return false
            }
            let styleTraits = NSFontTraitMask(rawValue: traits)
            return !styleTraits.contains(.boldFontMask) && !styleTraits.contains(.italicFontMask)
        }
        return (regular ?? members.first)?.first as? String
    }

    /// Returns a font with the given PostScript name, falling back to the best available
    /// Nerd Font if that font is no longer installed.
    static func font(named fontName: String, size: CGFloat) -> NSFont? {
        if let font = NSFont(name: fontName, size: size) {
            return font
        }
        guard let fallbackName = preferredFontName else {
            return nil
        }
        return NSFont(name: fallbackName, size: size)
    }

    /// Cache of glyph lists, keyed by font name.
    @MainActor private static var glyphCache = [String: [Glyph]]()

    /// Returns every named icon glyph in the font with the given PostScript name.
    @MainActor
    static func glyphs(fontName: String) -> [Glyph] {
        if let cached = glyphCache[fontName] {
            return cached
        }
        guard let font = NSFont(name: fontName, size: 16) else {
            return []
        }
        let glyphs = readGlyphs(from: font)
        glyphCache[fontName] = glyphs
        return glyphs
    }

    /// Reads every named glyph in the Private Use Areas of a font.
    private static func readGlyphs(from font: NSFont) -> [Glyph] {
        let ctFont = font as CTFont
        let cgFont = CTFontCopyGraphicsFont(ctFont, nil)
        let characterSet = CTFontCopyCharacterSet(ctFont) as CharacterSet

        var glyphs = [Glyph]()
        for range in privateUseRanges {
            for codePoint in range {
                guard
                    let scalar = Unicode.Scalar(codePoint),
                    characterSet.contains(scalar)
                else {
                    continue
                }
                let character = String(scalar)
                var units = Array(character.utf16)
                var cgGlyphs = [CGGlyph](repeating: 0, count: units.count)
                guard
                    CTFontGetGlyphsForCharacters(ctFont, &units, &cgGlyphs, units.count),
                    let name = cgFont.name(for: cgGlyphs[0]) as String?,
                    !name.isEmpty,
                    name != ".notdef"
                else {
                    continue
                }
                glyphs.append(Glyph(character: character, codePoint: codePoint, name: "nf-" + name))
            }
        }
        return glyphs
    }

    /// The size of the box that a glyph's visible bounds are scaled to fit in the menu bar.
    ///
    /// Glyphs are scaled up or down to fill this box, so that icons from different sets
    /// (whose natural sizes vary widely within a font) appear at the same size as the
    /// system's own menu bar icons, which are about 13 points tall.
    static let menuBarGlyphSize = CGSize(width: 20, height: 13)

    /// Draws a glyph as a template image, scaled so that its visible bounds fill the
    /// given size without exceeding it.
    ///
    /// The glyph is centered on its visible bounds rather than its typographic box,
    /// since Nerd Font icons often sit off-center relative to the font's baseline and
    /// advance width.
    static func image(
        character: String,
        fontName: String,
        glyphSize: CGSize = menuBarGlyphSize
    ) -> NSImage? {
        let baseSize: CGFloat = 16
        guard
            let baseFont = font(named: fontName, size: baseSize),
            let baseBounds = glyphBounds(of: character, in: baseFont),
            baseBounds.width > 0,
            baseBounds.height > 0
        else {
            return nil
        }

        let scale = min(glyphSize.width / baseBounds.width, glyphSize.height / baseBounds.height)
        guard
            let font = font(named: fontName, size: baseSize * scale),
            let bounds = glyphBounds(of: character, in: font)
        else {
            return nil
        }

        guard let glyph = cgGlyph(for: character, in: font) else {
            return nil
        }

        // Leave a point of padding on every side, so anti-aliased edges are not cut
        // off by the image bounds.
        let padding: CGFloat = 1
        let imageSize = CGSize(
            width: ceil(bounds.width) + padding * 2,
            height: ceil(glyphSize.height) + padding * 2
        )
        let image = NSImage(size: imageSize, flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else {
                return false
            }
            // Draw the glyph at an explicit baseline position, so that its visible
            // bounds are centered. (NSAttributedString.draw(at:) would treat the
            // point as the corner of the line box, shifting the glyph up by the
            // font's descent and clipping its top.)
            var position = CGPoint(
                x: (rect.width - bounds.width) / 2 - bounds.minX,
                y: (rect.height - bounds.height) / 2 - bounds.minY
            )
            var glyph = glyph
            context.setFillColor(NSColor.black.cgColor)
            CTFontDrawGlyphs(font as CTFont, &glyph, &position, 1, context)
            return true
        }
        image.isTemplate = true
        return image
    }

    /// Returns the visible bounds of a single-character string's glyph, relative to its
    /// baseline origin.
    private static func glyphBounds(of character: String, in font: NSFont) -> CGRect? {
        guard var glyph = cgGlyph(for: character, in: font) else {
            return nil
        }
        var rect = CGRect.zero
        CTFontGetBoundingRectsForGlyphs(font as CTFont, .horizontal, &glyph, &rect, 1)
        return rect
    }

    /// Returns the font's glyph for a single-character string.
    private static func cgGlyph(for character: String, in font: NSFont) -> CGGlyph? {
        var units = Array(character.utf16)
        var glyphs = [CGGlyph](repeating: 0, count: units.count)
        guard CTFontGetGlyphsForCharacters(font as CTFont, &units, &glyphs, units.count) else {
            return nil
        }
        return glyphs[0]
    }
}
