import AppKit
import SwiftUI

/// One cell of the panel's ring grid, drawn from the readings at render time.
/// The panel uses it live. Settings draws the same cells once, into a picture.
struct RingItemCell: View {
    @Bindable var appState: AppState
    var item: RingItem
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if let mobileID = item.mobileID {
            mobileRing(mobileID)
        } else if let commandID = item.commandID {
            commandRing(commandID)
        } else if let slot = item.slot {
            ringCell(slot)
        } else {
            bluetoothRing(item)
        }
    }

    @ViewBuilder
    private func mobileRing(_ id: String) -> some View {
        if let device = appState.mobileDevices.first(where: { $0.id == id }) {
            let percent = Double(device.percent)
            let record = appState.settings.mobileRings.first { $0.id == id }
            let colorID = record?.colorID
            let colors = appState.settings.ringTint.scheme(colorID: colorID).colors(percent: percent)
            let name = record?.displayName ?? device.displayName
            let caption = "\(device.percent)%"
            let lines = captionLines(
                key: AppSettings.captionLayoutKey(mobileID: id),
                name: name,
                value: caption,
                inline: namedInline(name: name, value: caption)
            )
            let badge = appState.settings.chargeBadgeStyle(key: AppSettings.chargeBadgeKey(mobileID: id))
            let marks = device.showsChargeBolt && badge.enabled
                ? chargeBoltMarks(percent: device.fullyCharged ? 100 : device.percent, badge: badge)
                : []
            let spoken = marks.isEmpty
                ? "\(name) \(caption)"
                : chargingAccessibility("\(name) \(caption)", charging: true)
            StatusRingView(
                percent: percent,
                fillLeft: colors.left,
                fillRight: colors.right,
                caption: lines.caption,
                title: lines.title,
                accessibilityName: name,
                glyph: .system(device.symbolName),
                accessibilityValue: spoken,
                chargeMarks: marks
            )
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
        let lines = captionLines(
            key: ring.map { AppSettings.captionLayoutKey(commandID: $0.id) } ?? "command",
            name: name,
            value: caption,
            inline: namedInline(name: name, value: caption)
        )
        StatusRingView(
            percent: percent,
            fillLeft: colors.left,
            fillRight: colors.right,
            caption: lines.caption,
            title: lines.title,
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
            let name = device?.displayName ?? item.address ?? ""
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
                    centerGlyph: model.usesAirPodsBudIcons ? ring.shownGlyph(model: model, parts: face.parts) : nil,
                    leftCaption: bluetoothCaption(part: left, face: face, language: language),
                    rightCaption: bluetoothCaption(part: right, face: face, language: language),
                    accessibilityValue: chargingAccessibility(title, charging: !chargeMarks(face: face, address: item.address ?? "", ringID: ring.id).isEmpty),
                    chargeMarks: chargeMarks(face: face, address: item.address ?? "", ringID: ring.id)
                )
            } else if face.parts.count <= 1 {
                let percent = face.parts.first.flatMap { face.levels[$0] }
                let shown = Double(percent ?? 0)
                let colors = tint.scheme(colorID: ring.colorID).colors(percent: shown)
                let marks = chargeMarks(face: face, address: item.address ?? "", ringID: ring.id)
                let value = face.isPlaceholder ? "—" : "\(percent ?? 0)%"
                let lines = captionLines(
                    key: AppSettings.captionLayoutKey(ringID: ring.id),
                    name: name,
                    value: value,
                    inline: namedInline(name: name, value: value)
                )
                StatusRingView(
                    percent: shown,
                    fillLeft: colors.left,
                    fillRight: colors.right,
                    caption: lines.caption,
                    title: lines.title,
                    accessibilityName: title,
                    glyph: ring.shownGlyph(model: model, parts: face.parts),
                    glyphTint: ring.iconColor?.color,
                    accessibilityValue: marks.isEmpty ? nil : chargingAccessibility(title, charging: true),
                    chargeMarks: marks
                )
            } else {
                MeterRingView(
                    segments: meterSegments(face: face, ring: ring),
                    glyph: ring.shownGlyph(
                        model: model,
                        parts: model.usesAirPodsBudIcons ? face.parts : ring.parts
                    ),
                    glyphTint: ring.iconColor?.color,
                    accessibilityValue: chargingAccessibility(
                        title,
                        charging: !chargeMarks(face: face, address: item.address ?? "", ringID: ring.id).isEmpty
                    ),
                    chargeMarks: chargeMarks(face: face, address: item.address ?? "", ringID: ring.id)
                )
            }
        }
    }

    /// Index 0 is 60° (right ear), 1 is 180° (case), 2 is 300° (left ear).
    private func meterSegments(face: BluetoothRingFace, ring: BluetoothDisplayRing) -> [MeterRingView.MeterSegment] {
        let language = appState.settings.language
        return RingChargeLayout.meterParts(face.parts).map { part in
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
        let name = Localization.string("settings.rings.batteryTemperature", language: language)
        let lines = captionLines(
            key: AppSettings.captionLayoutKey(slot: .batteryTemperature),
            name: name,
            value: value,
            inline: Localization.string("ring.caption.batteryTemperature %@", language: language, value)
        )
        return StatusRingView(
            percent: percent,
            fillLeft: colors.left,
            fillRight: colors.right,
            caption: lines.caption,
            title: lines.title,
            accessibilityName: name,
            glyph: appState.settings.ringIcons.slot(for: .batteryTemperature),
            glyphTint: appState.settings.slotIconColors[RingSlot.batteryTemperature.rawValue]?.color,
            accessibilityValue: "\(name) \(value)"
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
        let lines = captionLines(
            key: AppSettings.captionLayoutKey(slot: .thermalState),
            name: name,
            value: caption,
            inline: namedInline(name: name, value: caption)
        )
        return StatusRingView(
            percent: percent,
            fillLeft: colors.left,
            fillRight: colors.right,
            caption: lines.caption,
            title: lines.title,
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
        let caption = metricValue(kind, percent: percent)
        let lines = captionLines(
            key: AppSettings.captionLayoutKey(slot: RingSlot(rawValue: kind.rawValue) ?? .battery),
            name: name,
            value: caption,
            inline: metricInline(kind, percent: percent, language: language)
        )
        let marks = kind == .battery ? macBatteryChargeMarks() : []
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
            caption: lines.caption,
            title: lines.title,
            accessibilityName: name,
            glyph: appState.settings.ringIcons.slot(for: kind),
            accessibilityValue: spoken,
            chargeMarks: marks
        )
    }

    private func macBatteryChargeMarks() -> [RingChargeMark] {
        let snapshot = appState.snapshot
        guard snapshot.externalConnected || snapshot.isCharging else { return [] }
        let style = appState.settings.chargeBadgeStyle(key: AppSettings.chargeBadgeKey(slot: .battery))
        guard style.enabled else { return [] }
        let percent = snapshot.fullyCharged ? 100 : Int(snapshot.percent.rounded())
        return chargeBoltMarks(percent: percent, badge: style)
    }

    /// One bolt per charging part. A split ring puts each bolt in the middle of that part's arc.
    private func chargeMarks(face: BluetoothRingFace, address: String, ringID: UUID) -> [RingChargeMark] {
        guard !face.isPlaceholder else { return [] }
        var marks: [RingChargeMark] = []
        for part in face.parts {
            guard face.charging.contains(part) else { continue }
            let style = appState.settings.chargeBadgeStyle(
                key: AppSettings.chargeBadgeKey(address: address, ringID: ringID, part: part)
            )
            guard style.enabled else { continue }
            guard var mark = chargeBoltMark(percent: face.levels[part] ?? 0, badge: style) else { continue }
            if face.parts.count >= 2 {
                guard let angle = RingChargeLayout.segmentAngle(part: part, parts: face.parts) else { continue }
                mark.angle = angle
            }
            marks.append(mark)
        }
        return marks
    }

    /// Charging and full each use the style chosen for this badge, or the shared choice when the part has none.
    private func chargeBoltMark(percent: Int, badge: RingChargeBadgeStyle) -> RingChargeMark? {
        let resolved = appState.settings.resolvedChargeBolt(for: badge)
        let green = appState.settings.ringTint.scheme(for: .battery).colors(percent: 100).left
        guard let color = ChargeBoltPaint.color(
            percent: percent,
            chargingStyle: resolved.charging,
            fullStyle: resolved.full,
            chargingCustom: resolved.chargingCustom,
            fullCustom: resolved.fullCustom,
            colorScheme: colorScheme,
            fullGreen: green
        ) else { return nil }
        return RingChargeMark(color: color, slot: 0)
    }

    private func chargeBoltMarks(percent: Int, badge: RingChargeBadgeStyle) -> [RingChargeMark] {
        guard let mark = chargeBoltMark(percent: percent, badge: badge) else { return [] }
        return [mark]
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
        let slot: RingSlot = segment == .upload ? .upload : .download
        let lines = captionLines(
            key: AppSettings.captionLayoutKey(slot: slot),
            name: name,
            value: rate,
            inline: namedInline(name: name, value: rate)
        )
        return StatusRingView(
            percent: percent,
            fillLeft: colors.left,
            fillRight: colors.right,
            caption: lines.caption,
            title: lines.title,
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

    private func captionLines(key: String, name: String, value: String, inline: String) -> RingCaptionPresentation {
        RingCaptionPresentation.make(
            layout: appState.settings.captionLayout(key: key),
            name: name,
            value: value,
            inline: inline
        )
    }

    private func namedInline(name: String, value: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return value }
        return Localization.string("ring.caption.inline %@ %@", language: appState.settings.language, trimmed, value)
    }

    /// Second line under the ring name. The name itself is the title.
    private func metricValue(_ kind: RingKind, percent: Double) -> String {
        switch kind {
        case .swap:
            return SwapUsageFormat.string(bytes: appState.metrics.swapUsedBytes)
        case .compressor:
            return SwapUsageFormat.string(bytes: appState.metrics.compressorUsedBytes)
        case .overflow:
            return SwapUsageFormat.string(bytes: appState.metrics.overflowUsedBytes)
        default:
            return "\(Int(percent.rounded()))%"
        }
    }

    private func metricInline(_ kind: RingKind, percent: Double, language: AppLanguage) -> String {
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
