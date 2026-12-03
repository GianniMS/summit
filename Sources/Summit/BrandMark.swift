import AppKit
import SwiftUI

/// "$UMMIT" in the ink colour (black in light mode, white in dark): the dollar sign from dollarsign.svg stands in for the S.
/// Drawn as one template image so the $ and the letters share a baseline and cap height exactly.
struct Wordmark: View {
    var size: CGFloat = 26

    var body: some View {
        Image(nsImage: BrandMark.wordmark(size: size, outline: false))
            .renderingMode(.template)
            .foregroundStyle(Palette.ink)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Summit")
    }
}

enum BrandMark {
    private static let black = NSColor(srgbRed: 0x0A / 255, green: 0x0A / 255, blue: 0x0B / 255, alpha: 1)
    private static var cache: [String: NSImage] = [:]

    // Measured from dollarsign.svg (11 × 17): the S body runs from y 1.85 to 14.5; the bar sticks out above and below.
    private static let glyphW: CGFloat = 11, glyphH: CGFloat = 17, bodyTop: CGFloat = 1.85, bodyBottom: CGFloat = 14.5

    static func wordmark(size: CGFloat, outline: Bool) -> NSImage {
        let key = "\(size)-\(outline)"
        if let hit = cache[key] { return hit }

        let font = NSFont.systemFont(ofSize: size, weight: .black)
        let (letters, lettersW) = textPath("UMMIT", font: font, kern: -size * 0.04)
        // Outline is drawn under the fill, so half of it shows.
        let stroke = outline ? max(1.5, size * 0.11) : 0

        // Scale the glyph so the S body is exactly one capital high, sitting on the baseline.
        let unit = font.capHeight / (bodyBottom - bodyTop)
        let dollarW = glyphW * unit, dollarH = glyphH * unit
        let gap = size * 0.035
        let pad = stroke / 2 + 1
        let baseline = pad + (glyphH - bodyBottom) * unit
        let width = pad + dollarW + gap + lettersW + pad
        let height = baseline + bodyBottom * unit + pad

        let dollarRect = NSRect(x: pad, y: baseline - (glyphH - bodyBottom) * unit, width: dollarW, height: dollarH)
        let dollarFill = dollarImage(fill: "#0A0A0B", strokeUnits: 0)
        let dollarBack = dollarImage(fill: "#0A0A0B", strokeUnits: stroke / unit)
        let img = NSImage(size: NSSize(width: ceil(width), height: ceil(height)), flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            if outline {
                let h = stroke / 2
                dollarBack.draw(in: dollarRect.insetBy(dx: -h, dy: -h))
            }
            dollarFill.draw(in: dollarRect)
            ctx.saveGState()
            ctx.translateBy(x: pad + dollarW + gap, y: baseline)
            if outline {
                ctx.addPath(letters)
                ctx.setLineWidth(stroke); ctx.setLineJoin(.round); ctx.setLineCap(.round)
                ctx.setStrokeColor(black.cgColor); ctx.strokePath()
            }
            ctx.addPath(letters)
            ctx.setFillColor(black.cgColor); ctx.fillPath()
            ctx.restoreGState()
            return true
        }
        img.isTemplate = true
        cache[key] = img
        return img
    }

    /// Outline path of a string with its baseline at y = 0, plus its advance width.
    private static func textPath(_ string: String, font: NSFont, kern: CGFloat) -> (CGPath, CGFloat) {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: [.font: font, .kern: kern]))
        let path = CGMutablePath()
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let n = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: n), pos = [CGPoint](repeating: .zero, count: n)
            CTRunGetGlyphs(run, CFRange(), &glyphs)
            CTRunGetPositions(run, CFRange(), &pos)
            let runFont = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
            for i in 0..<n {
                if let g = CTFontCreatePathForGlyph(runFont, glyphs[i], nil) {
                    path.addPath(g, transform: CGAffineTransform(translationX: pos[i].x, y: pos[i].y))
                }
            }
        }
        // Drop the trailing kern so the right edge is the T, not empty space.
        return (path, CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) - kern)
    }

    /// The glyph in one colour; with a stroke it becomes a slightly fatter silhouette (viewBox grows by half the stroke).
    private static func dollarImage(fill: String, strokeUnits sw: CGFloat) -> NSImage {
        let h = sw / 2
        let strokeAttr = sw > 0 ? "stroke=\"\(fill)\" stroke-width=\"\(sw)\" stroke-linejoin=\"round\"" : ""
        let svg = """
        <svg width="\(glyphW + sw)" height="\(glyphH + sw)" viewBox="\(-h) \(-h) \(glyphW + sw) \(glyphH + sw)" xmlns="http://www.w3.org/2000/svg">
        <path d="M5.33203 14.7437C4.57031 14.7437 3.81104 14.6509 3.0542 14.4653C2.30225 14.2847 1.6626 13.9624 1.13525 13.4985C0.861816 13.2593 0.625 12.9834 0.424805 12.6709C0.224609 12.3535 0.124512 12.0239 0.124512 11.6821C0.124512 11.2231 0.275879 10.8691 0.578613 10.6201C0.881348 10.3662 1.26953 10.2393 1.74316 10.2393C2.42188 10.2393 2.95166 10.5737 3.33252 11.2427C3.43506 11.4429 3.58154 11.6089 3.77197 11.7407C3.9624 11.8677 4.19189 11.9653 4.46045 12.0337C4.73389 12.0972 5.04639 12.1289 5.39795 12.1289C5.60791 12.1289 5.8374 12.1143 6.08643 12.085C6.33545 12.0557 6.56982 12.002 6.78955 11.9238C7.01416 11.8457 7.19727 11.7358 7.33887 11.5942C7.48047 11.4478 7.55127 11.2622 7.55127 11.0376C7.55127 10.813 7.49023 10.6299 7.36816 10.4883C7.25098 10.3467 7.03369 10.2222 6.71631 10.1147C6.40381 10.0073 5.95703 9.89258 5.37598 9.77051L3.97705 9.47754C3.23486 9.32129 2.56348 9.09668 1.96289 8.80371C1.3623 8.50586 0.883789 8.10547 0.527344 7.60254C0.175781 7.09473 0 6.44775 0 5.66162C0 4.99268 0.146484 4.40674 0.439453 3.90381C0.732422 3.40088 1.12793 2.9834 1.62598 2.65137C2.12891 2.31445 2.69775 2.06543 3.33252 1.9043C3.97217 1.73828 4.63623 1.65527 5.32471 1.65527C5.92041 1.65527 6.48926 1.70654 7.03125 1.80908C7.57324 1.90674 8.09326 2.08008 8.59131 2.3291C9.1333 2.59277 9.59717 2.93945 9.98291 3.36914C10.3735 3.79395 10.5688 4.29199 10.5688 4.86328C10.5688 5.2832 10.4224 5.5957 10.1294 5.80078C9.83643 6.00098 9.47998 6.10107 9.06006 6.10107C8.68408 6.10107 8.3667 6.02051 8.10791 5.85938C7.84912 5.69824 7.60986 5.46387 7.39014 5.15625C7.27783 4.99023 7.14844 4.85107 7.00195 4.73877C6.86035 4.62646 6.70166 4.53613 6.52588 4.46777C6.35498 4.39941 6.17188 4.35059 5.97656 4.32129C5.78613 4.29199 5.58838 4.27734 5.3833 4.27734C5.08545 4.27734 4.81689 4.30176 4.57764 4.35059C4.34326 4.39453 4.14307 4.46045 3.97705 4.54834C3.81104 4.63623 3.68408 4.74609 3.59619 4.87793C3.5083 5.00488 3.46436 5.15137 3.46436 5.31738C3.46436 5.53223 3.53516 5.71777 3.67676 5.87402C3.82324 6.03027 4.05029 6.16943 4.35791 6.2915C4.66553 6.40869 5.06592 6.51855 5.55908 6.62109L6.96533 6.91406C7.52197 7.03125 8.04443 7.18018 8.53271 7.36084C9.021 7.5415 9.45068 7.77344 9.82178 8.05664C10.1929 8.33496 10.481 8.68408 10.686 9.104C10.896 9.51904 11.001 10.0244 11.001 10.6201C11.001 11.3281 10.8472 11.9434 10.5396 12.4658C10.2319 12.9834 9.81201 13.4106 9.27979 13.7476C8.75244 14.0845 8.14941 14.3335 7.4707 14.4946C6.79199 14.6606 6.0791 14.7437 5.33203 14.7437ZM5.47119 16.355C5.36377 16.355 5.271 16.3159 5.19287 16.2378C5.11475 16.1646 5.07568 16.0742 5.07568 15.9668V0.388184C5.07568 0.280762 5.11475 0.19043 5.19287 0.117188C5.271 0.0390625 5.36377 0 5.47119 0C5.57861 0 5.66895 0.0390625 5.74219 0.117188C5.82031 0.19043 5.85938 0.280762 5.85938 0.388184V15.9668C5.85938 16.0742 5.82031 16.1646 5.74219 16.2378C5.66895 16.3159 5.57861 16.355 5.47119 16.355Z" fill="\(fill)" \(strokeAttr)/>
        </svg>
        """
        return NSImage(data: Data(svg.utf8)) ?? NSImage(systemSymbolName: "dollarsign", accessibilityDescription: nil)!
    }
}
