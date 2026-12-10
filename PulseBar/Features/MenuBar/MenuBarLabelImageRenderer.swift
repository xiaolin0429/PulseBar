import AppKit

/// `MenuBarExtra` flattens SwiftUI `HStack` spacing/sizing and ignores multiline `Text` fonts,
/// so both two-line and compact labels render as bounded template `NSImage`s backed by a cached `CGImage`.
@MainActor
enum MenuBarLabelImageRenderer {
    struct ColumnSpec: Equatable {
        let top: String
        let bottom: String
        let prototypeTop: String
        let prototypeBottom: String
        let isAlerting: Bool
    }

    struct CompactItemSpec: Equatable {
        let text: String
        let prototypeText: String
        let isAlerting: Bool
    }

    private struct TwoLineCacheKey: Equatable {
        let columns: [ColumnSpec]
        let severity: MenuBarSummary.Severity
        let isPaused: Bool
    }

    private struct CompactCacheKey: Equatable {
        let items: [CompactItemSpec]
        let severity: MenuBarSummary.Severity
        let isPaused: Bool
    }

    private static let twoLineFont = NSFont.monospacedSystemFont(ofSize: 8, weight: .semibold)
    private static let compactFont: NSFont = {
        let base = NSFont.systemFont(ofSize: 11, weight: .medium)
        let descriptor = base.fontDescriptor
            .withDesign(.rounded)?
            .addingAttributes([
                .featureSettings: [
                    [
                        NSFontDescriptor.FeatureKey.typeIdentifier: kNumberSpacingType,
                        NSFontDescriptor.FeatureKey.selectorIdentifier: kMonospacedNumbersSelector
                    ]
                ]
            ])
        if let descriptor, let font = NSFont(descriptor: descriptor, size: 11) {
            return font
        }
        return NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
    }()

    private static let canvasHeight: CGFloat = 20
    private static let backingScale: CGFloat = 2
    private static let horizontalInset: CGFloat = 2
    private static let itemSpacing: CGFloat = 4
    private static let statusSymbolWidth: CGFloat = 11
    private static let separatorText = "·"

    private static let twoLineLineHeight = ceil(("0" as NSString).size(withAttributes: [.font: twoLineFont]).height)
    private static let compactTextHeight = ("0" as NSString).size(withAttributes: [.font: compactFont]).height
    private static let compactSeparatorWidth = ceil((separatorText as NSString).size(withAttributes: [.font: compactFont]).width)

    private static var widthCache: [String: CGFloat] = [:]
    private static var symbolCache: [String: NSImage] = [:]
    private static var lastTwoLineEntry: (key: TwoLineCacheKey, image: NSImage)?
    private static var lastCompactEntry: (key: CompactCacheKey, image: NSImage)?

    static func renderTwoLine(
        columns: [ColumnSpec],
        severity: MenuBarSummary.Severity,
        isPaused: Bool
    ) -> NSImage {
        let key = TwoLineCacheKey(columns: columns, severity: severity, isPaused: isPaused)
        if let cached = lastTwoLineEntry, cached.key == key {
            return cached.image
        }

        let statusSymbol = statusSymbolName(severity: severity, isPaused: isPaused)
        let alpha: CGFloat = isPaused ? 0.6 : 1.0

        var columnWidths: [CGFloat] = []
        var topWidths: [CGFloat] = []
        var bottomWidths: [CGFloat] = []
        columnWidths.reserveCapacity(columns.count)
        topWidths.reserveCapacity(columns.count)
        bottomWidths.reserveCapacity(columns.count)

        for column in columns {
            let protoWidth = max(
                cachedWidth(column.prototypeTop, font: twoLineFont, prefix: "2:"),
                cachedWidth(column.prototypeBottom, font: twoLineFont, prefix: "2:")
            )
            let topWidth = measureWidth(column.top, font: twoLineFont)
            let bottomWidth = measureWidth(column.bottom, font: twoLineFont)
            topWidths.append(topWidth)
            bottomWidths.append(bottomWidth)
            columnWidths.append(ceil(max(protoWidth, topWidth, bottomWidth)))
        }

        let symbolBlockWidth = statusSymbol == nil ? 0 : statusSymbolWidth + itemSpacing
        let columnsTotalWidth = columnWidths.reduce(0, +)
            + CGFloat(max(columns.count - 1, 0)) * itemSpacing
        let canvasWidth = horizontalInset * 2 + symbolBlockWidth + columnsTotalWidth
        let canvasSize = NSSize(width: max(1, canvasWidth), height: canvasHeight)

        let lineHeight = twoLineLineHeight
        let lineGap: CGFloat = -1
        let blockHeight = lineHeight * 2 + lineGap
        let topY = max(0, (canvasHeight - blockHeight) / 2)
        let bottomY = topY + lineHeight + lineGap

        let image = renderTemplateCGImage(size: canvasSize) {
            var cursorX = horizontalInset
            if let statusSymbol {
                drawSymbol(
                    named: statusSymbol,
                    pointSize: 9.5,
                    weight: .semibold,
                    in: NSRect(
                        x: cursorX,
                        y: (canvasHeight - statusSymbolWidth) / 2,
                        width: statusSymbolWidth,
                        height: statusSymbolWidth
                    ),
                    alpha: alpha
                )
                cursorX += statusSymbolWidth + itemSpacing
            }

            let textColor = NSColor.black.withAlphaComponent(alpha)
            for (index, column) in columns.enumerated() {
                let width = columnWidths[index]
                drawCenteredText(
                    column.top,
                    font: twoLineFont,
                    color: textColor,
                    textWidth: topWidths[index],
                    x: cursorX,
                    y: topY,
                    width: width
                )

                if !isPaused && severity != .normal && column.isAlerting {
                    let pillRect = NSRect(
                        x: cursorX - 1.5,
                        y: bottomY,
                        width: width + 3,
                        height: min(lineHeight, canvasHeight - bottomY)
                    )
                    drawKnockoutPillText(
                        column.bottom,
                        font: twoLineFont,
                        textWidth: bottomWidths[index],
                        in: pillRect,
                        textY: bottomY
                    )
                } else {
                    drawCenteredText(
                        column.bottom,
                        font: twoLineFont,
                        color: textColor,
                        textWidth: bottomWidths[index],
                        x: cursorX,
                        y: bottomY,
                        width: width
                    )
                }

                cursorX += width + itemSpacing
            }
        }
        lastTwoLineEntry = (key, image)
        return image
    }

    static func renderCompact(
        items: [CompactItemSpec],
        severity: MenuBarSummary.Severity,
        isPaused: Bool
    ) -> NSImage {
        let key = CompactCacheKey(items: items, severity: severity, isPaused: isPaused)
        if let cached = lastCompactEntry, cached.key == key {
            return cached.image
        }

        let statusSymbol = statusSymbolName(severity: severity, isPaused: isPaused)
        let alpha: CGFloat = isPaused ? 0.6 : 1.0
        let itemWidths = items.map { item in
            ceil(
                max(
                    cachedWidth(item.prototypeText, font: compactFont, prefix: "1:"),
                    measureWidth(item.text, font: compactFont)
                )
            )
        }
        let separatorWidth = compactSeparatorWidth

        let symbolBlockWidth = statusSymbol == nil ? 0 : statusSymbolWidth + itemSpacing
        let itemsTotalWidth = itemWidths.reduce(0, +)
            + CGFloat(max(items.count - 1, 0)) * (separatorWidth + itemSpacing * 2)
        let canvasWidth = horizontalInset * 2 + symbolBlockWidth + itemsTotalWidth
        let canvasSize = NSSize(width: max(1, canvasWidth), height: canvasHeight)

        let textY = max(0, (canvasHeight - compactTextHeight) / 2)

        let image = renderTemplateCGImage(size: canvasSize) {
            var cursorX = horizontalInset
            if let statusSymbol {
                drawSymbol(
                    named: statusSymbol,
                    pointSize: 10.5,
                    weight: .medium,
                    in: NSRect(
                        x: cursorX,
                        y: (canvasHeight - statusSymbolWidth) / 2,
                        width: statusSymbolWidth,
                        height: statusSymbolWidth
                    ),
                    alpha: alpha
                )
                cursorX += statusSymbolWidth + itemSpacing
            }

            let textColor = NSColor.black.withAlphaComponent(alpha)
            for (index, item) in items.enumerated() {
                if index > 0 {
                    drawText(
                        separatorText,
                        font: compactFont,
                        color: textColor,
                        at: NSPoint(x: cursorX, y: textY)
                    )
                    cursorX += separatorWidth + itemSpacing
                }
                drawText(
                    item.text,
                    font: compactFont,
                    color: textColor,
                    at: NSPoint(x: cursorX, y: textY)
                )
                cursorX += itemWidths[index] + itemSpacing
            }
        }
        lastCompactEntry = (key, image)
        return image
    }

    /// Pre-renders into an offscreen 2x `CGImage` so AppKit never re-invokes drawing closures on menu bar compositing passes.
    private static func renderTemplateCGImage(size: NSSize, draw: () -> Void) -> NSImage {
        let pixelWidth = max(1, Int(ceil(size.width * backingScale)))
        let pixelHeight = max(1, Int(ceil(size.height * backingScale)))
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let cgContext = CGContext(
            data: nil,
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            let fallback = NSImage(size: size)
            fallback.isTemplate = true
            return fallback
        }

        cgContext.scaleBy(x: backingScale, y: backingScale)
        cgContext.translateBy(x: 0, y: size.height)
        cgContext.scaleBy(x: 1, y: -1)

        let nsContext = NSGraphicsContext(cgContext: cgContext, flipped: true)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsContext
        draw()
        NSGraphicsContext.restoreGraphicsState()

        guard let cgImage = cgContext.makeImage() else {
            let fallback = NSImage(size: size)
            fallback.isTemplate = true
            return fallback
        }
        let image = NSImage(cgImage: cgImage, size: size)
        image.isTemplate = true
        return image
    }

    private static func statusSymbolName(
        severity: MenuBarSummary.Severity,
        isPaused: Bool
    ) -> String? {
        if isPaused {
            return "pause.fill"
        }
        switch severity {
        case .normal: return nil
        case .warning: return "exclamationmark.triangle.fill"
        case .critical: return "exclamationmark.octagon.fill"
        }
    }

    private static func cachedWidth(_ text: String, font: NSFont, prefix: String) -> CGFloat {
        let key = prefix + text
        if let hit = widthCache[key] {
            return hit
        }
        let width = measureWidth(text, font: font)
        if widthCache.count < 64 {
            widthCache[key] = width
        }
        return width
    }

    private static func measureWidth(_ text: String, font: NSFont) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: font]).width
    }

    private static func drawText(
        _ text: String,
        font: NSFont,
        color: NSColor,
        at origin: NSPoint
    ) {
        (text as NSString).draw(
            at: origin,
            withAttributes: [
                .font: font,
                .foregroundColor: color
            ]
        )
    }

    private static func drawCenteredText(
        _ text: String,
        font: NSFont,
        color: NSColor,
        textWidth: CGFloat,
        x: CGFloat,
        y: CGFloat,
        width: CGFloat
    ) {
        let originX = x + max(0, (width - textWidth) / 2)
        drawText(text, font: font, color: color, at: NSPoint(x: originX, y: y))
    }

    private static func drawKnockoutPillText(
        _ text: String,
        font: NSFont,
        textWidth: CGFloat,
        in pillRect: NSRect,
        textY: CGFloat
    ) {
        NSColor.black.setFill()
        NSBezierPath(roundedRect: pillRect, xRadius: 2.5, yRadius: 2.5).fill()

        guard let cgContext = NSGraphicsContext.current?.cgContext else { return }
        cgContext.saveGState()
        cgContext.setBlendMode(.destinationOut)
        drawCenteredText(
            text,
            font: font,
            color: .black,
            textWidth: textWidth,
            x: pillRect.minX,
            y: textY,
            width: pillRect.width
        )
        cgContext.restoreGState()
    }

    private static func drawSymbol(
        named name: String,
        pointSize: CGFloat,
        weight: NSFont.Weight,
        in rect: NSRect,
        alpha: CGFloat
    ) {
        let cacheKey = "\(name)-\(pointSize)-\(weight.rawValue)"
        let symbol: NSImage?
        if let cached = symbolCache[cacheKey] {
            symbol = cached
        } else {
            let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
                .applying(NSImage.SymbolConfiguration(paletteColors: [.black]))
            let created = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                .withSymbolConfiguration(config)
            if let created {
                symbolCache[cacheKey] = created
            }
            symbol = created
        }
        guard let symbol else { return }

        let symbolSize = symbol.size
        let scale = min(
            rect.width / max(symbolSize.width, 1),
            rect.height / max(symbolSize.height, 1)
        )
        let targetSize = NSSize(
            width: symbolSize.width * scale,
            height: symbolSize.height * scale
        )
        let targetRect = NSRect(
            x: rect.minX + (rect.width - targetSize.width) / 2,
            y: rect.minY + (rect.height - targetSize.height) / 2,
            width: targetSize.width,
            height: targetSize.height
        )
        symbol.draw(
            in: targetRect,
            from: .zero,
            operation: .sourceOver,
            fraction: alpha,
            respectFlipped: true,
            hints: nil
        )
    }
}
