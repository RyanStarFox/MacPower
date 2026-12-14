import AppKit
import SwiftUI

struct StatusRingView: View {
    var percent: Double
    var fillLeft: Color
    var fillRight: Color
    var caption: String
    /// Name drawn above the value. Single-value rings use it, including Mac metrics.
    var title: String? = nil
    var accessibilityName: String
    var glyph: GlyphSlot
    var glyphTint: Color? = nil
    var accessibilityValue: String? = nil
    var chargeMarks: [RingChargeMark] = []
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.readmeGalleryCapture) private var readmeGalleryCapture
    /// The first layout often corrects the ring's position. Animating progress
    /// on that frame drags the whole ring into place.
    @State private var animateProgress = false

    static let diameter: CGFloat = 58
    static let lineWidth: CGFloat = 7
    static let glyphPointSize: CGFloat = 17
    static let glyphAssetSide: CGFloat = 20

    private var diameter: CGFloat { Self.diameter }
    private var lineWidth: CGFloat { Self.lineWidth }

    /// Match caption ink; hierarchical SF battery fills go white on glass.
    static func systemGlyphInk(colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? Color(white: 0.92) : Color(white: 0.14)
    }

    private var glyphInk: Color {
        glyphTint ?? Self.systemGlyphInk(colorScheme: colorScheme)
    }

    var body: some View {
        let clamped = min(100, max(0, percent))
        let progress = clamped / 100
        let scale = CGFloat(glyph.normalizedScale)
        VStack(spacing: 6) {
            ZStack {
                glassTrack

                progressStroke(progress: progress)

                GlyphSlotView(
                    slot: glyph,
                    systemPointSize: Self.glyphPointSize * scale,
                    assetSide: Self.glyphAssetSide * scale,
                    prefersMonochrome: true,
                    ink: glyphInk
                )
                chargeBadgeLayer(diameter: diameter, lineWidth: lineWidth, marks: chargeMarks)
            }
            .frame(width: diameter, height: diameter)

            ringCaption
        }
        .frame(maxWidth: .infinity, alignment: title == nil ? .center : .top)
        .onAppear { armProgressAnimation($animateProgress) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(accessibilityValue ?? "\(accessibilityName) \(Int(clamped.rounded()))%"))
    }

    @ViewBuilder
    private var ringCaption: some View {
        if let title, !title.isEmpty {
            VStack(spacing: 1) {
                Text(title)
                    .autoFittingCaption(minimumScale: 0.55)
                Text(caption)
                    .autoFittingCaption()
            }
            .font(.system(size: 9, weight: .semibold, design: .rounded).monospacedDigit())
            .foregroundStyle(.primary)
            .frame(height: 24, alignment: .top)
        } else {
            Text(caption)
                .font(.system(size: 10, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(.primary)
                .autoFittingCaption()
        }
    }

    /// Progress keeps its end where the percent says it is. When charging, the
    /// bolt punches a silhouette cutout out of the stroke at 12 o'clock instead
    /// of drawing a backing pill.
    @ViewBuilder
    private func progressStroke(progress: Double) -> some View {
        if chargeMarks.isEmpty {
            Circle()
                .trim(from: 0, to: progress)
                .stroke(
                    ringStroke(progress: progress),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
                )
                .rotationEffect(.degrees(-90))
                .frame(width: diameter - lineWidth, height: diameter - lineWidth)
                .animation(animateProgress ? .smooth(duration: 0.85) : nil, value: progress)
                .animation(animateProgress ? .smooth(duration: 0.85) : nil, value: fillLeft)
                .animation(animateProgress ? .smooth(duration: 0.85) : nil, value: fillRight)
        } else {
            ZStack {
                Group {
                    // Butt cap at 12 o'clock prevents a start round-cap from bleeding left of the bolt.
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(
                            ringStroke(progress: progress),
                            style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt, lineJoin: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .frame(width: diameter - lineWidth, height: diameter - lineWidth)
                    // Keep the native rounded tip at the live percentage end without crossing 12 o'clock at 100%.
                    Circle()
                        .trim(from: max(0, progress - 0.0005), to: progress)
                        .stroke(
                            ringStroke(progress: progress),
                            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .frame(width: diameter - lineWidth, height: diameter - lineWidth)
                        .opacity(progress > 0.001 && progress < 0.995 ? 1 : 0)
                }
                .animation(animateProgress ? .smooth(duration: 0.85) : nil, value: progress)
                .animation(animateProgress ? .smooth(duration: 0.85) : nil, value: fillLeft)
                .animation(animateProgress ? .smooth(duration: 0.85) : nil, value: fillRight)

                chargeCutoutLayer(diameter: diameter, lineWidth: lineWidth, marks: chargeMarks)
                    .blendMode(.destinationOut)
            }
            .frame(width: diameter, height: diameter)
            .compositingGroup()
        }
    }

    private func ringStroke(progress: Double) -> AnyShapeStyle {
        if fillLeft == fillRight {
            return AnyShapeStyle(fillLeft)
        }
        let sweep = max(progress, 0.002)
        return AnyShapeStyle(
            AngularGradient(
                colors: [fillLeft, fillRight],
                center: .center,
                startAngle: .degrees(0),
                endAngle: .degrees(360 * sweep)
            )
        )
    }

    @ViewBuilder
    private var glassTrack: some View {
        maskedGlassTrack(
            diameter: diameter,
            lineWidth: lineWidth,
            marks: chargeMarks,
            capture: readmeGalleryCapture
        )
    }
}

/// Left half is download, right half is upload. Each half grows from the top.
struct SpeedPairRingView: View {
    var downloadProgress: Double
    var uploadProgress: Double
    var downloadCaption: String
    var uploadCaption: String
    var accessibilityValue: String
    var downloadColor: Color
    var uploadColor: Color
    @Environment(\.readmeGalleryCapture) private var readmeGalleryCapture
    @State private var animateProgress = false

    private let diameter: CGFloat = 58
    private let lineWidth: CGFloat = 7

    var body: some View {
        let down = min(1, max(0, downloadProgress))
        let up = min(1, max(0, uploadProgress))
        VStack(spacing: 6) {
            ZStack {
                halfTrack(from: 0.5, to: 1)
                halfTrack(from: 0, to: 0.5)
                halfFill(from: 1 - 0.5 * down, to: 1, color: downloadColor)
                    .animation(animateProgress ? .smooth(duration: 0.85) : nil, value: down)
                halfFill(from: 0, to: 0.5 * up, color: uploadColor)
                    .animation(animateProgress ? .smooth(duration: 0.85) : nil, value: up)
                HStack(spacing: 0) {
                    Image(systemName: "arrow.down")
                        .foregroundStyle(downloadColor)
                        .frame(maxWidth: .infinity)
                    Image(systemName: "arrow.up")
                        .foregroundStyle(uploadColor)
                        .frame(maxWidth: .infinity)
                }
                .font(.system(size: 11, weight: .bold))
                .frame(width: diameter - lineWidth * 2 - 6)
            }
            .frame(width: diameter, height: diameter)

            VStack(spacing: 1) {
                Text("↓ \(downloadCaption)").autoFittingCaption(minimumScale: 0.7)
                Text("↑ \(uploadCaption)").autoFittingCaption(minimumScale: 0.7)
            }
            .font(.system(size: 9, weight: .semibold, design: .rounded).monospacedDigit())
            .foregroundStyle(.primary)
            // Two lines. A flexible text measurement can report one line, and the
            // second line then draws over the time estimate under the rings.
            .frame(height: 24, alignment: .top)
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .onAppear { armProgressAnimation($animateProgress) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(accessibilityValue))
    }

    private func halfFill(from: Double, to: Double, color: Color) -> some View {
        Circle()
            .trim(from: from, to: max(from, to))
            .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
            .rotationEffect(.degrees(-90))
            .frame(width: diameter - lineWidth, height: diameter - lineWidth)
    }

    @ViewBuilder
    private func halfTrack(from: Double, to: Double) -> some View {
        let arc = Circle()
            .trim(from: from, to: to)
            .stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
            .rotationEffect(.degrees(-90))
            .frame(width: diameter - lineWidth, height: diameter - lineWidth)
        if readmeGalleryCapture {
            Color(white: 0.88)
                .frame(width: diameter, height: diameter)
                .mask { arc }
        } else if #available(macOS 26.0, *) {
            Color.clear
                .frame(width: diameter, height: diameter)
                .macPowerGlassEffect(.regular, in: Circle())
                .mask { arc }
        } else {
            Circle()
                .trim(from: from, to: to)
                .stroke(.ultraThinMaterial, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
                .rotationEffect(.degrees(-90))
                .frame(width: diameter - lineWidth, height: diameter - lineWidth)
        }
    }
}

/// Two halves, each with its own icon and color, matching the upload/download ring.
struct PairRingView: View {
    var leftProgress: Double
    var rightProgress: Double
    var leftColor: Color
    var rightColor: Color
    var leftGlyph: GlyphSlot
    var rightGlyph: GlyphSlot
    /// One icon in the middle. AirPods use this instead of a bud on each half.
    var centerGlyph: GlyphSlot? = nil
    var leftCaption: String
    var rightCaption: String
    var accessibilityValue: String
    var chargeMarks: [RingChargeMark] = []
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.readmeGalleryCapture) private var readmeGalleryCapture
    @State private var animateProgress = false

    private let diameter: CGFloat = StatusRingView.diameter
    private let lineWidth: CGFloat = StatusRingView.lineWidth

    var body: some View {
        let left = min(1, max(0, leftProgress))
        let right = min(1, max(0, rightProgress))
        VStack(spacing: 6) {
            ZStack {
                ringTracks
                ringFills(left: left, right: right)
                if let centerGlyph {
                    GlyphSlotView(
                        slot: centerGlyph,
                        systemPointSize: StatusRingView.glyphPointSize,
                        assetSide: StatusRingView.glyphAssetSide,
                        prefersMonochrome: true,
                        ink: StatusRingView.systemGlyphInk(colorScheme: colorScheme)
                    )
                } else {
                    HStack(spacing: 2) {
                        GlyphSlotView(
                            slot: leftGlyph,
                            systemPointSize: 13,
                            assetSide: 15,
                            prefersMonochrome: true,
                            ink: StatusRingView.systemGlyphInk(colorScheme: colorScheme)
                        )
                        GlyphSlotView(
                            slot: rightGlyph,
                            systemPointSize: 13,
                            assetSide: 15,
                            prefersMonochrome: true,
                            ink: StatusRingView.systemGlyphInk(colorScheme: colorScheme)
                        )
                    }
                }
                chargeBadgeLayer(diameter: diameter, lineWidth: lineWidth, marks: chargeMarks)
            }
            .frame(width: diameter, height: diameter)

            VStack(spacing: 1) {
                Text(leftCaption).autoFittingCaption(minimumScale: 0.7)
                Text(rightCaption).autoFittingCaption(minimumScale: 0.7)
            }
            .font(.system(size: 9, weight: .semibold, design: .rounded).monospacedDigit())
            .foregroundStyle(.primary)
            .frame(height: 24, alignment: .top)
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .onAppear { armProgressAnimation($animateProgress) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(accessibilityValue))
    }

    @ViewBuilder
    private var ringTracks: some View {
        if chargeMarks.isEmpty {
            halfTrack(from: 0.5, to: 1)
            halfTrack(from: 0, to: 0.5)
        } else {
            maskedGlassTrack(
                diameter: diameter,
                lineWidth: lineWidth,
                marks: chargeMarks,
                capture: readmeGalleryCapture
            )
        }
    }

    @ViewBuilder
    private func ringFills(left: Double, right: Double) -> some View {
        if chargeMarks.isEmpty {
            halfFill(from: 1 - 0.5 * left, to: 1, color: leftColor)
                .animation(animateProgress ? .smooth(duration: 0.85) : nil, value: left)
            halfFill(from: 0, to: 0.5 * right, color: rightColor)
                .animation(animateProgress ? .smooth(duration: 0.85) : nil, value: right)
        } else {
            ZStack {
                topAnchoredHalfFill(from: 1 - 0.5 * left, to: 1, freeEnd: 1 - 0.5 * left, progress: left, color: leftColor)
                    .animation(animateProgress ? .smooth(duration: 0.85) : nil, value: left)
                topAnchoredHalfFill(from: 0, to: 0.5 * right, freeEnd: 0.5 * right, progress: right, color: rightColor)
                    .animation(animateProgress ? .smooth(duration: 0.85) : nil, value: right)
                chargeCutoutLayer(diameter: diameter, lineWidth: lineWidth, marks: chargeMarks)
                    .blendMode(.destinationOut)
            }
            .frame(width: diameter, height: diameter)
            .compositingGroup()
        }
    }

    private func halfFill(from: Double, to: Double, color: Color) -> some View {
        Circle()
            .trim(from: from, to: max(from, to))
            .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
            .rotationEffect(.degrees(-90))
            .frame(width: diameter - lineWidth, height: diameter - lineWidth)
    }

    private func topAnchoredHalfFill(
        from: Double,
        to: Double,
        freeEnd: Double,
        progress: Double,
        color: Color
    ) -> some View {
        let capStart = freeEnd == from ? freeEnd : max(from, freeEnd - 0.0005)
        let capEnd = freeEnd == from ? min(to, freeEnd + 0.0005) : freeEnd
        return ZStack {
            Circle()
                .trim(from: from, to: max(from, to))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt, lineJoin: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: diameter - lineWidth, height: diameter - lineWidth)
            Circle()
                .trim(from: capStart, to: max(capStart, capEnd))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: diameter - lineWidth, height: diameter - lineWidth)
                .opacity(progress > 0.001 ? 1 : 0)
        }
    }

    @ViewBuilder
    private func halfTrack(from: Double, to: Double) -> some View {
        let arc = Circle()
            .trim(from: from, to: to)
            .stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
            .rotationEffect(.degrees(-90))
            .frame(width: diameter - lineWidth, height: diameter - lineWidth)
        if readmeGalleryCapture {
            Color(white: 0.88)
                .frame(width: diameter, height: diameter)
                .mask { arc }
        } else if #available(macOS 26.0, *) {
            Color.clear
                .frame(width: diameter, height: diameter)
                .macPowerGlassEffect(.regular, in: Circle())
                .mask { arc }
        } else {
            Circle()
                .trim(from: from, to: to)
                .stroke(.ultraThinMaterial, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
                .rotationEffect(.degrees(-90))
                .frame(width: diameter - lineWidth, height: diameter - lineWidth)
        }
    }
}

/// Three equal arcs. Each one grows from its own center toward both ends.
struct MeterRingView: View {
    var segments: [MeterSegment]
    var glyph: GlyphSlot
    var glyphTint: Color?
    var accessibilityValue: String
    var chargeMarks: [RingChargeMark] = []
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.readmeGalleryCapture) private var readmeGalleryCapture
    @State private var animateProgress = false

    struct MeterSegment: Equatable {
        var progress: Double
        var color: Color
        var caption: String
    }

    private let diameter: CGFloat = StatusRingView.diameter
    private let lineWidth: CGFloat = StatusRingView.lineWidth
    private var glyphInk: Color {
        glyphTint ?? StatusRingView.systemGlyphInk(colorScheme: colorScheme)
    }

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                if chargeMarks.isEmpty {
                    ForEach(segments.indices, id: \.self) { index in
                        arcTrack(index: index)
                    }
                    ForEach(segments.indices, id: \.self) { index in
                        arcFill(index: index, segment: segments[index])
                    }
                } else {
                    maskedGlassTrack(
                        diameter: diameter,
                        lineWidth: lineWidth,
                        marks: chargeMarks,
                        capture: readmeGalleryCapture
                    )
                    ZStack {
                        ForEach(segments.indices, id: \.self) { index in
                            arcFill(index: index, segment: segments[index])
                        }
                        chargeCutoutLayer(diameter: diameter, lineWidth: lineWidth, marks: chargeMarks)
                            .blendMode(.destinationOut)
                    }
                    .frame(width: diameter, height: diameter)
                    .compositingGroup()
                }
                GlyphSlotView(
                    slot: glyph,
                    systemPointSize: StatusRingView.glyphPointSize * CGFloat(glyph.normalizedScale),
                    assetSide: StatusRingView.glyphAssetSide * CGFloat(glyph.normalizedScale),
                    prefersMonochrome: true,
                    ink: glyphInk
                )
                chargeBadgeLayer(diameter: diameter, lineWidth: lineWidth, marks: chargeMarks)
            }
            .frame(width: diameter, height: diameter)

            VStack(spacing: 1) {
                HStack(spacing: 4) {
                    Text(segments.count > 2 ? segments[2].caption : "")
                        .autoFittingCaption(minimumScale: 0.65)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    Text(segments.first?.caption ?? "")
                        .autoFittingCaption(minimumScale: 0.65)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Text(segments.count > 1 ? segments[1].caption : "")
                    .autoFittingCaption(minimumScale: 0.65)
            }
            .font(.system(size: 9, weight: .semibold, design: .rounded).monospacedDigit())
            .foregroundStyle(.primary)
            .frame(height: 24, alignment: .top)
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .onAppear { armProgressAnimation($animateProgress) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(accessibilityValue))
    }

    /// Half of one arc. The three arcs meet, so the track is one ring.
    private var halfSpan: Double {
        1.0 / 6.0
    }

    private func centerTrim(index: Int) -> Double {
        let centers = RingChargeLayout.meterCenters
        return centers[index % centers.count] / 360
    }

    @ViewBuilder
    private func arcFill(index: Int, segment: MeterSegment) -> some View {
        let amount = min(1, max(0, segment.progress))
        let reach = halfSpan * amount
        let center = centerTrim(index: index)
        Circle()
            .trim(from: max(0, center - reach), to: min(1, center + max(reach, 0.001)))
            .stroke(segment.color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            .rotationEffect(.degrees(-90))
            .frame(width: diameter - lineWidth, height: diameter - lineWidth)
            .opacity(amount > 0.001 ? 1 : 0)
            .animation(animateProgress ? .smooth(duration: 0.85) : nil, value: amount)
    }

    @ViewBuilder
    private func arcTrack(index: Int) -> some View {
        let center = centerTrim(index: index)
        let arc = Circle()
            .trim(from: center - halfSpan, to: center + halfSpan)
            .stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
            .rotationEffect(.degrees(-90))
            .frame(width: diameter - lineWidth, height: diameter - lineWidth)
        if readmeGalleryCapture {
            Color(white: 0.88)
                .frame(width: diameter, height: diameter)
                .mask { arc }
        } else if #available(macOS 26.0, *) {
            Color.clear
                .frame(width: diameter, height: diameter)
                .macPowerGlassEffect(.regular, in: Circle())
                .mask { arc }
        } else {
            Circle()
                .trim(from: center - halfSpan, to: center + halfSpan)
                .stroke(.ultraThinMaterial, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
                .rotationEffect(.degrees(-90))
                .frame(width: diameter - lineWidth, height: diameter - lineWidth)
        }
    }
}

struct RingChargeMark: Equatable {
    /// Bolt tint. Ignored when `eraseOnly` punches the shape out and leaves the panel showing through.
    var color: Color
    /// -1, 0, and 1 spread bolts along the top when a ring has no per-segment angle.
    var slot: Int
    /// Cut the bolt out of the ring and do not paint a fill, so light and dark panels show through.
    var eraseOnly: Bool = false
    /// Clockwise degrees from 12 o'clock. A split ring puts the bolt in the middle of that part's arc.
    var angle: Double? = nil

    static func placed(_ colors: [Color], eraseOnly: Bool = false) -> [RingChargeMark] {
        func mark(_ color: Color, slot: Int) -> RingChargeMark {
            RingChargeMark(color: color, slot: slot, eraseOnly: eraseOnly)
        }
        switch colors.count {
        case 0: return []
        case 1: return [mark(colors[0], slot: 0)]
        case 2:
            return [mark(colors[0], slot: -1), mark(colors[1], slot: 1)]
        default:
            return colors.enumerated().map { index, color in
                let slot = index == 0 ? -1 : (index == colors.count - 1 ? 1 : 0)
                return mark(color, slot: slot)
            }
        }
    }
}

enum RingChargeLayout {
    /// Asset box of `batterywidget.bolt` (14×19). The ink inside is shorter than this box.
    static let loneBoltHeight: CGFloat = 18
    /// Slightly more compact when two or three bolts share one ring.
    static let groupedBoltHeight: CGFloat = 15.75
    /// Width ÷ height of the system battery-widget bolt asset.
    static let boltAspectRatio: CGFloat = 14.0 / 19.0
    /// Center-to-center spacing along the top arc so adjacent bolts and cutouts stay clear.
    static let slotSpacing: CGFloat = 11.5
    /// Clockwise from 12 o'clock: right ear, case, left ear. Each is the middle of a 120° arc.
    static let meterCenters = [60.0, 180.0, 300.0]

    struct Placement: Equatable {
        var x: CGFloat
        var y: CGFloat
        /// Clockwise degrees. The upright bolt's tip aims at the ring center.
        var rotation: Double = 0
    }

    static func boltSize(alone: Bool) -> CGSize {
        let height = alone ? loneBoltHeight : groupedBoltHeight
        return CGSize(width: height * boltAspectRatio, height: height)
    }

    static func cutoutPadding(alone: Bool) -> CGFloat {
        // The system knockout strokes the same path with a 4 pt line in the 19 pt asset.
        let height = alone ? loneBoltHeight : groupedBoltHeight
        return 2 / 19 * height
    }

    static func placement(slot: Int, radius: CGFloat, alone: Bool, angle: Double? = nil) -> Placement {
        if let angle, radius > 1 {
            let radians = angle * .pi / 180
            let rotation = (angle + 180).truncatingRemainder(dividingBy: 360)
            return Placement(
                x: radius * sin(radians),
                y: -radius * cos(radians),
                rotation: rotation < 0 ? rotation + 360 : rotation
            )
        }
        if alone || slot == 0 || radius <= 1 {
            return Placement(x: 0, y: -radius)
        }
        let dx = max(-radius * 0.82, min(radius * 0.82, CGFloat(slot) * slotSpacing))
        let theta = asin(dx / radius)
        return Placement(x: radius * sin(theta), y: -radius * cos(theta))
    }

    /// Parts in the order `MeterRingView` draws them: right, case, left, then anything else in the spare slots.
    static func meterParts(_ parts: [BluetoothBatteryPart]) -> [BluetoothBatteryPart] {
        var placed: [BluetoothBatteryPart?] = [nil, nil, nil]
        var rest: [BluetoothBatteryPart] = []
        for part in parts {
            switch part {
            case .right: placed[0] = part
            case .box: placed[1] = part
            case .left: placed[2] = part
            default: rest.append(part)
            }
        }
        for part in rest {
            if let index = placed.firstIndex(where: { $0 == nil }) {
                placed[index] = part
            }
        }
        return placed.compactMap { $0 }
    }

    /// Middle of this part's arc on a two- or three-part ring. A single ring stays at 12 o'clock.
    static func segmentAngle(part: BluetoothBatteryPart, parts: [BluetoothBatteryPart]) -> Double? {
        if parts.count == 2 {
            if part == parts[0] { return 270 }
            if part == parts[1] { return 90 }
            return nil
        }
        guard parts.count > 2, let index = meterParts(parts).firstIndex(of: part) else { return nil }
        return meterCenters[index]
    }
}

/// System battery-widget bolt (`batterywidget.bolt`, 14×19, y up).
struct RingChargeBoltShape: Shape {
    func path(in rect: CGRect) -> Path {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(
                x: rect.minX + x / 14 * rect.width,
                y: rect.minY + (19 - y) / 19 * rect.height
            )
        }
        var path = Path()
        path.move(to: point(5.550674, 2.306386))
        path.addLine(to: point(11.59618, 9.841106))
        path.addCurve(to: point(11.7912, 10.31092), control1: point(11.72028, 10.00066), control2: point(11.7912, 10.14249))
        path.addCurve(to: point(11.2416, 10.82505), control1: point(11.7912, 10.61231), control2: point(11.55186, 10.82505))
        path.addLine(to: point(7.509702, 10.82505))
        path.addLine(to: point(9.468729, 16.14368))
        path.addCurve(to: point(8.449326, 16.69327), control1: point(9.761253, 16.90601), control2: point(8.954595, 17.32264))
        path.addLine(to: point(2.394957, 9.158549))
        path.addCurve(to: point(2.208805, 8.697601), control1: point(2.270855, 9.007854), control2: point(2.208805, 8.85716))
        path.addCurve(to: point(2.749532, 8.174603), control1: point(2.208805, 8.396212), control2: point(2.439278, 8.174603))
        path.addLine(to: point(6.481434, 8.174603))
        path.addLine(to: point(4.522407, 2.864842))
        path.addCurve(to: point(5.550674, 2.306386), control1: point(4.238747, 2.093641), control2: point(5.036541, 1.677015))
        path.closeSubpath()
        return path
    }
}

/// Bare lightning bolt with no pill or backing chip.
struct RingChargeBolt: View {
    var color: Color
    var size: CGSize

    var body: some View {
        RingChargeBoltShape()
            .fill(color)
            .frame(width: size.width, height: size.height)
            .accessibilityHidden(true)
    }
}

/// Expanded bolt silhouette punched out of the ring strokes via `.destinationOut`.
private struct RingChargeCutout: View {
    var size: CGSize
    var padding: CGFloat

    var body: some View {
        ZStack {
            RingChargeBoltShape()
                .fill(.black)
            RingChargeBoltShape()
                .stroke(
                    .black,
                    style: StrokeStyle(
                        lineWidth: padding * 2,
                        lineCap: .round,
                        lineJoin: .round
                    )
                )
        }
        .frame(width: size.width, height: size.height)
    }
}

enum ChargeBoltPaint {
    /// Nil hides the bolt. The appearance is the one drawing this ring, so a light panel and a dark menu bar do not share a color.
    static func color(
        percent: Int,
        chargingStyle: ChargeBoltStyle,
        fullStyle: ChargeBoltStyle,
        chargingCustom: ChargeBoltCustomColors,
        fullCustom: ChargeBoltCustomColors,
        colorScheme: ColorScheme,
        fullGreen: Color
    ) -> Color? {
        let style = ChargeBoltPolicy.style(
            percent: percent,
            charging: true,
            chargingStyle: chargingStyle,
            fullStyle: fullStyle
        )
        let custom = percent >= 100 ? fullCustom : chargingCustom
        return color(style: style, colorScheme: colorScheme, custom: custom, fullGreen: fullGreen)
    }

    static func color(
        style: ChargeBoltStyle,
        colorScheme: ColorScheme,
        custom: ChargeBoltCustomColors,
        fullGreen: Color
    ) -> Color? {
        switch style {
        case .hidden:
            return nil
        case .systemBlack:
            return .black
        case .systemWhite:
            return .white
        case .systemErase:
            return colorScheme == .dark ? .black : .white
        case .oppositeSystem:
            return colorScheme == .dark ? .white : .black
        case .fullGreen:
            return fullGreen
        case .custom:
            let rgb = colorScheme == .dark ? custom.dark : custom.light
            return rgb.color
        }
    }
}

enum RingChargeBadgePaint {
    static func color(mode: RingChargeBadgeMode, left: Color, right: Color, samplePercent: Int) -> Color {
        switch mode {
        case .systemWhite:
            // The system bolt matches the ring stroke at the badge (green when full).
            let t = Double(min(100, max(0, samplePercent))) / 100
            return mix(left, right, t: t)
        case .ringColor:
            let t = Double(min(100, max(0, samplePercent))) / 100
            return mix(left, right, t: t)
        }
    }

    static func isGradient(left: Color, right: Color) -> Bool {
        let a = components(left)
        let b = components(right)
        return abs(a.0 - b.0) > 0.02 || abs(a.1 - b.1) > 0.02 || abs(a.2 - b.2) > 0.02
    }

    private static func mix(_ left: Color, _ right: Color, t: Double) -> Color {
        let a = components(left)
        let b = components(right)
        let clamped = min(1, max(0, t))
        return Color(
            red: a.0 + (b.0 - a.0) * clamped,
            green: a.1 + (b.1 - a.1) * clamped,
            blue: a.2 + (b.2 - a.2) * clamped
        )
    }

    private static func components(_ color: Color) -> (Double, Double, Double) {
        let converted = NSColor(color).usingColorSpace(.sRGB)
        return (
            Double(converted?.redComponent ?? 1),
            Double(converted?.greenComponent ?? 1),
            Double(converted?.blueComponent ?? 1)
        )
    }
}

@MainActor
private func chargeBadgeLayer(diameter: CGFloat, lineWidth: CGFloat, marks: [RingChargeMark]) -> some View {
    let radius = (diameter - lineWidth) / 2
    let alone = marks.count == 1
    let size = RingChargeLayout.boltSize(alone: alone)
    return ForEach(Array(marks.enumerated()), id: \.offset) { _, mark in
        let place = RingChargeLayout.placement(slot: mark.slot, radius: radius, alone: alone, angle: mark.angle)
        Group {
            if !mark.eraseOnly {
                RingChargeBolt(color: mark.color, size: size)
            }
        }
        .rotationEffect(.degrees(place.rotation))
        .offset(x: place.x, y: place.y)
    }
}

@MainActor
private func chargeCutoutLayer(diameter: CGFloat, lineWidth: CGFloat, marks: [RingChargeMark]) -> some View {
    let radius = (diameter - lineWidth) / 2
    let alone = marks.count == 1
    let size = RingChargeLayout.boltSize(alone: alone)
    let padding = RingChargeLayout.cutoutPadding(alone: alone)
    return ZStack {
        ForEach(Array(marks.enumerated()), id: \.offset) { _, mark in
            let place = RingChargeLayout.placement(slot: mark.slot, radius: radius, alone: alone, angle: mark.angle)
            RingChargeCutout(size: size, padding: padding)
                .rotationEffect(.degrees(place.rotation))
                .offset(x: place.x, y: place.y)
        }
    }
}

@MainActor
@ViewBuilder
private func maskedGlassTrack(
    diameter: CGFloat,
    lineWidth: CGFloat,
    marks: [RingChargeMark],
    capture: Bool
) -> some View {
    let track = Circle()
        .stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
        .frame(width: diameter - lineWidth, height: diameter - lineWidth)
    let maskView = Group {
        if marks.isEmpty {
            track
        } else {
            ZStack {
                track
                chargeCutoutLayer(diameter: diameter, lineWidth: lineWidth, marks: marks)
                    .blendMode(.destinationOut)
            }
            .frame(width: diameter, height: diameter)
            .compositingGroup()
        }
    }
    if capture {
        // Bitmap capture cannot sample Liquid Glass; keep a light track.
        Color(white: 0.88)
            .frame(width: diameter, height: diameter)
            .mask { maskView }
    } else if #available(macOS 26.0, *) {
        // Real glass + stroke mask; cutout lives inside the mask so Liquid Glass stays live.
        Color.clear
            .frame(width: diameter, height: diameter)
            .macPowerGlassEffect(.regular, in: Circle())
            .mask { maskView }
    } else {
        // Material-in-background + mask often goes fully transparent on 14/15;
        // stroke the material directly and mask out only the bolt silhouette.
        let stroke = Circle()
            .stroke(.ultraThinMaterial, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
            .frame(width: diameter - lineWidth, height: diameter - lineWidth)
        if marks.isEmpty {
            stroke
        } else {
            stroke.mask {
                ZStack {
                    Rectangle().fill(.white)
                    chargeCutoutLayer(diameter: diameter, lineWidth: lineWidth, marks: marks)
                        .blendMode(.destinationOut)
                }
                .frame(width: diameter, height: diameter)
                .compositingGroup()
            }
        }
    }
}

extension RingIconRGB {
    var color: Color {
        Color(red: red, green: green, blue: blue)
    }

    init(color: Color) {
        let converted = NSColor(color).usingColorSpace(.sRGB)
        self.init(
            red: Double(converted?.redComponent ?? 0),
            green: Double(converted?.greenComponent ?? 0),
            blue: Double(converted?.blueComponent ?? 0)
        )
    }
}

private func armProgressAnimation(_ flag: Binding<Bool>) {
    // One turn is not enough: the popover's second layout still moves the
    // ring after the first appear. Arming .smooth on that frame eases the
    // whole ring up into its slot. Wait until that placement has committed.
    DispatchQueue.main.async {
        DispatchQueue.main.async {
            flag.wrappedValue = true
        }
    }
}

extension View {
    func autoFittingCaption(minimumScale: CGFloat = 0.6) -> some View {
        self
            .lineLimit(1)
            .minimumScaleFactor(minimumScale)
            .allowsTightening(true)
    }
}
