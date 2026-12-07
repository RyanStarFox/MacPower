import AppKit
import SwiftUI

/// One cell of the panel's ring grid, drawn from live readings. The panel and
/// the settings preview both use it, so the preview always matches the panel.
struct RingItemCell: View {
    @Bindable var appState: AppState
    var item: RingItem

    var body: some View {
        if let commandID = item.commandID {
            commandRing(commandID)
        } else if let slot = item.slot {
            ringCell(slot)
        } else {
            bluetoothRing(item)
        }
    }

    @ViewBuilder
    private func commandRing(_ id: UUID) -> some View {
        let ring = appState.settings.commandRings.first { $0.id == id }
        let value = appState.commandReadings[id]
        let percent = value.map { ring?.percent(for: $0) ?? 0 } ?? 0
        let colors = appState.settings.ringTint.scheme(for: .battery).colors(percent: percent)
        let caption: String = {
            guard let value else { return "—" }
            if value.rounded() == value { return String(Int(value)) }
            return String(format: "%.1f", value)
        }()
        let name = ring?.name ?? ""
        StatusRingView(
            percent: percent,
            fillLeft: colors.left,
            fillRight: colors.right,
            caption: caption,
            accessibilityName: name.isEmpty ? caption : "\(name) \(caption)",
            glyph: .system("terminal")
        )
    }

    @ViewBuilder
    private func bluetoothRing(_ item: RingItem) -> some View {
        let language = appState.settings.language
        let devices = appState.settings.bluetoothRingDevices
        let ring = RingBoard.resolve(item, devices: devices)
        let reading = appState.bluetoothDevices.first { $0.address == item.address }
        let face = ring.flatMap {
            RingBoard.face(
                ring: $0,
                connected: reading?.connected == true,
                levels: reading?.levels ?? [:],
                charging: reading?.charging ?? []
            )
        }
        if let ring, let face {
            let device = devices.first { $0.address == item.address }
            let model = device?.model ?? .generic
            let name = device?.name ?? item.address ?? ""
            let captions = bluetoothCaptions(face: face, language: language)
            let title = ([name] + captions).joined(separator: " ")
            let tint = appState.settings.ringTint
            if face.parts.count == 2, let left = face.parts.first, let right = face.parts.last {
                let leftPercent = Double(face.levels[left] ?? 0)
                let rightPercent = Double(face.levels[right] ?? 0)
                let leftScheme = tint.scheme(colorID: ring.partColorIDs[left] ?? ring.colorID)
                let rightScheme = tint.scheme(colorID: ring.partColorIDs[right] ?? ring.colorID)
                PairRingView(
                    leftProgress: face.isPlaceholder ? 0 : leftPercent / 100,
                    rightProgress: face.isPlaceholder ? 0 : rightPercent / 100,
                    leftColor: ring.sideColors[left]?.color ?? leftScheme.colors(percent: leftPercent).left,
                    rightColor: ring.sideColors[right]?.color ?? rightScheme.colors(percent: rightPercent).left,
                    leftGlyph: ring.shownGlyph(model: model, part: left),
                    rightGlyph: ring.shownGlyph(model: model, part: right),
                    leftCaption: bluetoothCaption(part: left, face: face, language: language),
                    rightCaption: bluetoothCaption(part: right, face: face, language: language),
                    accessibilityValue: chargingAccessibility(title, charging: !chargeMarks(face: face, ring: ring, address: item.address ?? "", ringID: ring.id).isEmpty),
                    chargeMarks: chargeMarks(face: face, ring: ring, address: item.address ?? "", ringID: ring.id)
                )
            } else if face.parts.count <= 1 {
                let percent = face.parts.first.flatMap { face.levels[$0] }
                let shown = Double(percent ?? 0)
                let colors = tint.scheme(colorID: ring.colorID).colors(percent: shown)
                let marks = chargeMarks(face: face, ring: ring, address: item.address ?? "", ringID: ring.id)
                StatusRingView(
                    percent: shown,
                    fillLeft: colors.left,
                    fillRight: colors.right,
                    caption: face.isPlaceholder ? "—" : "\(percent ?? 0)%",
                    accessibilityName: title,
                    glyph: ring.shownGlyph(model: model, parts: face.parts),
                    glyphTint: ring.iconColor?.color,
                    accessibilityValue: marks.isEmpty ? nil : chargingAccessibility(title, charging: true),
                    chargeMarks: marks
                )
            } else {
                MeterRingView(
                    segments: meterSegments(face: face, ring: ring),
                    glyph: ring.shownGlyph(model: model, parts: ring.parts),
                    glyphTint: ring.iconColor?.color,
                    accessibilityValue: chargingAccessibility(
                        title,
                        charging: !chargeMarks(face: face, ring: ring, address: item.address ?? "", ringID: ring.id).isEmpty
                    ),
                    chargeMarks: chargeMarks(face: face, ring: ring, address: item.address ?? "", ringID: ring.id)
                )
            }
        }
    }

    /// Index 0 is 60° (right ear), 1 is 180° (case), 2 is 300° (left ear).
    private func meterSegments(face: BluetoothRingFace, ring: BluetoothDisplayRing) -> [MeterRingView.MeterSegment] {
        let language = appState.settings.language
        var placed: [BluetoothBatteryPart?] = [nil, nil, nil]
        var rest: [BluetoothBatteryPart] = []
        for part in face.parts {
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
        return placed.compactMap { part in
            guard let part else { return nil }
            let percent = Double(face.levels[part] ?? 0)
            let scheme = appState.settings.ringTint.scheme(colorID: ring.partColorIDs[part] ?? ring.colorID)
            return MeterRingView.MeterSegment(
                progress: face.isPlaceholder ? 0 : percent / 100,
                color: ring.sideColors[part]?.color ?? scheme.colors(percent: percent).left,
                caption: bluetoothCaption(part: part, face: face, language: language)
            )
        }
    }

    private func bluetoothCaptions(face: BluetoothRingFace, language: AppLanguage) -> [String] {
        if face.isPlaceholder { return ["—"] }
        if face.parts.count <= 1 { return ["\(face.parts.first.flatMap { face.levels[$0] } ?? 0)%"] }
        return face.parts.map { bluetoothCaption(part: $0, face: face, language: language) }
    }

    private func bluetoothCaption(part: BluetoothBatteryPart, face: BluetoothRingFace, language: AppLanguage) -> String {
        if face.isPlaceholder { return "—" }
        let name = Localization.string(part.shortLocalizationKey, language: language)
        return "\(name) \(face.levels[part] ?? 0)%"
    }

    @ViewBuilder
    private func ringCell(_ slot: RingSlot) -> some View {
        switch slot {
        case .download:
            speedRing(
                segment: .download,
                bytesPerSecond: appState.metrics.downloadBytesPerSecond,
                glyph: appState.settings.ringIcons.slot(for: .download),
                nameKey: "settings.rings.download"
            )
        case .upload:
            speedRing(
                segment: .upload,
                bytesPerSecond: appState.metrics.uploadBytesPerSecond,
                glyph: appState.settings.ringIcons.slot(for: .upload),
                nameKey: "settings.rings.upload"
            )
        case .speedPair:
            speedPairRing
        case .batteryTemperature:
            temperatureRing
        case .thermalState:
            thermalRing
        default:
            if let kind = slot.metric {
                metricRing(kind)
            }
        }
    }

    private var temperatureRing: some View {
        let language = appState.settings.language
        let celsius = appState.snapshot.batteryTemperatureCelsius
        let percent = celsius.map {
            BatteryTemperatureFormat.ringPercent(
                celsius: $0,
                centerCelsius: Double(appState.settings.temperatureHalfCelsius)
            )
        } ?? 0
        let colors = appState.settings.ringTint.scheme(forSegment: .batteryTemperature).colors(percent: percent)
        let unit = appState.settings.temperatureUnit
        let value = celsius.map { BatteryTemperatureFormat.caption(celsius: $0, unit: unit) } ?? "—"
        let caption = Localization.string("ring.caption.batteryTemperature %@", language: language, value)
        let name = Localization.string("settings.rings.batteryTemperature", language: language)
        return StatusRingView(
            percent: percent,
            fillLeft: colors.left,
            fillRight: colors.right,
            caption: caption,
            accessibilityName: name,
            glyph: appState.settings.ringIcons.slot(for: .batteryTemperature),
            glyphTint: appState.settings.slotIconColors[RingSlot.batteryTemperature.rawValue]?.color,
            accessibilityValue: "\(name) \(caption)"
        )
    }

    private var thermalRing: some View {
        let language = appState.settings.language
        let level = appState.snapshot.thermalState
        let percent = level?.ringPercent(
            nominal: appState.settings.thermalNominalPercent,
            fair: appState.settings.thermalFairPercent,
            serious: appState.settings.thermalSeriousPercent,
            critical: appState.settings.thermalCriticalPercent
        ) ?? 0
        let colors = appState.settings.ringTint.scheme(forSegment: .thermalState).colors(percent: percent)
        let caption = level.map { Localization.string($0.captionKey, language: language) } ?? "—"
        let name = Localization.string("settings.rings.thermalState", language: language)
        return StatusRingView(
            percent: percent,
            fillLeft: colors.left,
            fillRight: colors.right,
            caption: caption,
            accessibilityName: name,
            glyph: appState.settings.ringIcons.slot(for: .thermalState),
            glyphTint: appState.settings.slotIconColors[RingSlot.thermalState.rawValue]?.color,
            accessibilityValue: "\(name) \(caption)"
        )
    }

    private func metricRing(_ kind: RingKind) -> some View {
        let language = appState.settings.language
        let percent = percent(for: kind)
        let colors = appState.settings.ringTint.scheme(for: kind).colors(percent: percent)
        let name = Localization.string(kind.localizationKey, language: language)
        let caption = metricCaption(kind, percent: percent, language: language)
        let marks = kind == .battery ? macBatteryChargeMarks(colors: colors) : []
        let chargingNote = Localization.string("ring.charging", language: language)
        let spoken: String? = {
            if kind == .swap || kind == .compressor || kind == .overflow {
                return marks.isEmpty ? "\(name) \(caption)" : "\(name) \(caption), \(chargingNote)"
            }
            return marks.isEmpty ? nil : "\(name) \(Int(percent.rounded()))%, \(chargingNote)"
        }()
        return StatusRingView(
            percent: percent,
            fillLeft: colors.left,
            fillRight: colors.right,
            caption: caption,
            accessibilityName: name,
            glyph: appState.settings.ringIcons.slot(for: kind),
            accessibilityValue: spoken,
            chargeMarks: marks
        )
    }

    private func macBatteryChargeMarks(colors: (left: Color, right: Color)) -> [RingChargeMark] {
        guard appState.snapshot.isCharging else { return [] }
        let style = appState.settings.chargeBadgeStyle(key: AppSettings.chargeBadgeKey(slot: .battery))
        guard style.enabled else { return [] }
        let color = RingChargeBadgePaint.color(
            mode: style.mode,
            left: colors.left,
            right: colors.right,
            samplePercent: style.samplePercent
        )
        return [RingChargeMark(color: color, slot: 0)]
    }

    /// One bolt per charging part on this ring. Multi-part strokes are a single color.
    private func chargeMarks(face: BluetoothRingFace, ring: BluetoothDisplayRing, address: String, ringID: UUID) -> [RingChargeMark] {
        guard !face.isPlaceholder else { return [] }
        var colors: [Color] = []
        for part in face.parts {
            guard face.charging.contains(part) else { continue }
            let style = appState.settings.chargeBadgeStyle(
                key: AppSettings.chargeBadgeKey(address: address, ringID: ringID, part: part)
            )
            guard style.enabled else { continue }
            let pair = bluetoothStrokeColors(ring: ring, part: part, level: Double(face.levels[part] ?? 0), multi: face.parts.count > 1)
            colors.append(
                RingChargeBadgePaint.color(
                    mode: style.mode,
                    left: pair.left,
                    right: pair.right,
                    samplePercent: style.samplePercent
                )
            )
        }
        return RingChargeMark.placed(colors)
    }

    private func bluetoothStrokeColors(
        ring: BluetoothDisplayRing,
        part: BluetoothBatteryPart,
        level: Double,
        multi: Bool
    ) -> (left: Color, right: Color) {
        let scheme = appState.settings.ringTint.scheme(colorID: ring.partColorIDs[part] ?? ring.colorID)
        if multi {
            let color = ring.sideColors[part]?.color ?? scheme.colors(percent: level).left
            return (color, color)
        }
        return scheme.colors(percent: level)
    }

    private func chargingAccessibility(_ title: String, charging: Bool) -> String {
        guard charging else { return title }
        let note = Localization.string("ring.charging", language: appState.settings.language)
        return "\(title), \(note)"
    }

    private func networkPercent(bytesPerSecond: Double, segment: RingColorSegment) -> Double {
        let kilobytes = segment == .upload
            ? appState.settings.uploadHalfKilobytes
            : appState.settings.downloadHalfKilobytes
        return NetworkRateFormat.ringPercent(
            bytesPerSecond: bytesPerSecond,
            centerBytesPerSecond: Double(kilobytes) * 1024
        )
    }

    private func speedRing(
        segment: RingColorSegment,
        bytesPerSecond: Double,
        glyph: GlyphSlot,
        nameKey: String
    ) -> some View {
        let language = appState.settings.language
        let percent = networkPercent(bytesPerSecond: bytesPerSecond, segment: segment)
        let colors = appState.settings.ringTint.scheme(forSegment: segment).colors(percent: percent)
        let rate = NetworkRateFormat.string(bytesPerSecond: bytesPerSecond)
        let name = Localization.string(nameKey, language: language)
        return StatusRingView(
            percent: percent,
            fillLeft: colors.left,
            fillRight: colors.right,
            caption: rate,
            accessibilityName: name,
            glyph: glyph,
            glyphTint: colors.left,
            accessibilityValue: "\(name) \(rate)"
        )
    }

    private var speedPairRing: some View {
        let language = appState.settings.language
        let downBytes = appState.metrics.downloadBytesPerSecond
        let upBytes = appState.metrics.uploadBytesPerSecond
        let down = NetworkRateFormat.string(bytesPerSecond: downBytes)
        let up = NetworkRateFormat.string(bytesPerSecond: upBytes)
        let name = Localization.string("settings.rings.speedPair", language: language)
        let downloadPercent = networkPercent(bytesPerSecond: downBytes, segment: .download)
        let uploadPercent = networkPercent(bytesPerSecond: upBytes, segment: .upload)
        let downloadColor = appState.settings.ringTint.scheme(forSegment: .download)
            .colors(percent: downloadPercent).left
        let uploadColor = appState.settings.ringTint.scheme(forSegment: .upload)
            .colors(percent: uploadPercent).left
        return SpeedPairRingView(
            downloadProgress: downloadPercent / 100,
            uploadProgress: uploadPercent / 100,
            downloadCaption: down,
            uploadCaption: up,
            accessibilityValue: "\(name) ↓ \(down) ↑ \(up)",
            downloadColor: downloadColor,
            uploadColor: uploadColor
        )
    }

    private func metricCaption(_ kind: RingKind, percent: Double, language: AppLanguage) -> String {
        switch kind {
        case .swap:
            return Localization.string(
                kind.captionKey,
                language: language,
                SwapUsageFormat.string(bytes: appState.metrics.swapUsedBytes)
            )
        case .compressor:
            return Localization.string(
                kind.captionKey,
                language: language,
                SwapUsageFormat.string(bytes: appState.metrics.compressorUsedBytes)
            )
        case .overflow:
            return Localization.string(
                kind.captionKey,
                language: language,
                SwapUsageFormat.string(bytes: appState.metrics.overflowUsedBytes)
            )
        default:
            return Localization.string(kind.captionKey, language: language, Int64(percent.rounded()))
        }
    }

    private func percent(for kind: RingKind) -> Double {
        switch kind {
        case .battery: appState.snapshot.percent
        case .cpu: appState.metrics.cpuPercent
        case .gpu: appState.metrics.gpuPercent
        case .memory: appState.metrics.memoryPercent
        case .disk: appState.metrics.diskPercent
        case .memoryPressure: appState.metrics.memoryPressurePercent
        case .swap:
            SwapUsageFormat.ringPercent(
                usedBytes: appState.metrics.swapUsedBytes,
                halfBytes: Double(appState.settings.swapHalfMegabytes) * 1_048_576,
                memoryBytes: SwapUsageFormat.physicalMemoryBytes()
            )
        case .compressor:
            SwapUsageFormat.ringPercent(
                usedBytes: appState.metrics.compressorUsedBytes,
                halfBytes: Double(appState.settings.compressorHalfMegabytes) * 1_048_576,
                memoryBytes: SwapUsageFormat.physicalMemoryBytes()
            )
        case .overflow:
            SwapUsageFormat.ringPercent(
                usedBytes: appState.metrics.overflowUsedBytes,
                halfBytes: Double(appState.settings.overflowHalfMegabytes) * 1_048_576,
                memoryBytes: SwapUsageFormat.physicalMemoryBytes()
            )
        }
    }
}
