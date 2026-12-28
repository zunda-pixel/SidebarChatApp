import CoreGraphics
import Foundation
import ZeroKitCore

@MainActor
extension ChatScene {
    func drawSearch(_ r: CGRect, layer: RenderLayer = .glassChrome, z: Int = 32) {
        guard r.width > 0 else { return }
        animationRecorder?.observe("search", r)
        glass(r, layer: layer)
        symbol("magnifyingglass", r.minX + 22, r.midY, size: 17, color: palette.label, layer: layer)
        let clearWidth: CGFloat = search.text.isEmpty ? 0 : 36
        let area = rect(r.minX + 42, r.minY + 4, max(0, r.width - 54 - clearWidth), r.height - 8)
        drawEditor(.search, area: area, placeholder: "Search", multiline: false, layer: layer)
        hit("search", r, "Search", role: .searchField, z: z, value: search.text)
        if !search.text.isEmpty {
            let clear = rect(r.maxX - 40, r.minY, 40, r.height)
            symbol("xmark.circle.fill", clear.midX, clear.midY, size: 17, color: palette.secondary, layer: layer)
            hit("searchClear", clear, "Clear search", z: z + 1)
        }
    }

    func editorLayout(_ field: InputField, width: CGFloat, multiline: Bool) -> TextEditorLayout {
        TextEditorLayout.compute(text: editor(field).text, atlas: ctx.atlas, role: .regular,
                                 fontSizePt: 17 * fontScale, lineHeightPt: Float(21 * fontScale),
                                 maxWidthPt: Float(max(24, width)), multiline: multiline)
    }

    func drawEditor(_ field: InputField, area: CGRect, placeholder: String, multiline: Bool,
                    layer: RenderLayer = .glassChrome) {
        guard area.width > 0, area.height > 0 else { return }
        let layout = editorLayout(field, width: area.width, multiline: multiline)
        let isFocused = focused == field
        var e = editor(field)
        let caret = layout.caretPoint(forUTF16: e.caretUTF16, atlas: ctx.atlas)
        var scrollX: CGFloat = 0
        var scrollY: CGFloat = 0
        let lineH = CGFloat(layout.lineHeightPt)
        let total = CGFloat(layout.totalHeightPt)

        if multiline {
            let manual = editorManualScroll[fieldKey(field)]
            if let manual {
                scrollY = clamp(manual, 0, max(0, total - area.height))
            } else {
                scrollY = max(0, CGFloat(caret.yPt) + lineH - area.height)
                if !isFocused { scrollY = max(0, total - area.height) }
            }
        } else {
            scrollX = max(0, CGFloat(caret.xPt) - area.width + 3)
        }

        let vertical = multiline && total > area.height ? 0 : (area.height - min(total, area.height)) / 2
        let origin = CGPoint(x: area.minX - scrollX, y: area.minY + (multiline ? min(vertical, 0) : vertical) - scrollY)
        // Align single-line fields vertically; multiline fields start near the top when they fill the area.
        let alignedOrigin: CGPoint
        if multiline {
            let content = min(total, area.height)
            alignedOrigin = CGPoint(x: origin.x, y: area.minY + max(0, (area.height - content) / 2) - scrollY)
        } else {
            alignedOrigin = CGPoint(x: origin.x, y: area.midY - lineH / 2)
        }
        editors[fieldKey(field)] = EditorPlacement(layout: layout, origin: alignedOrigin, clip: area)

        clipped(area) {
            if e.text.isEmpty {
                text(placeholder, x: alignedOrigin.x, y: alignedOrigin.y, color: palette.secondary, maxWidth: area.width, layer: layer)
            }
            for line in layout.lines {
                let y = alignedOrigin.y + CGFloat(line.yPt)
                guard y + lineH >= area.minY - 1, y <= area.maxY + 1 else { continue }
                let ns = line.text as NSString
                let glyphAtlas = ctx.atlas
                let fontSize = 17 * fontScale
                func span(_ range: Range<Int>) -> (CGFloat, CGFloat)? {
                    let lo = max(range.lowerBound, line.utf16Range.lowerBound)
                    let hi = min(range.upperBound, line.utf16Range.upperBound)
                    guard hi > lo else { return nil }
                    let a = min(ns.length, lo - line.utf16Range.lowerBound)
                    let b = min(ns.length, hi - line.utf16Range.lowerBound)
                    let x1 = glyphAtlas.xOffset(in: line.text, utf16Index: a, role: .regular, sizePt: fontSize)
                    let x2 = glyphAtlas.xOffset(in: line.text, utf16Index: b, role: .regular, sizePt: fontSize)
                    return (alignedOrigin.x + min(x1, x2), abs(x2 - x1))
                }
                if isFocused, !e.selectionUTF16.isEmpty, let s = span(e.selectionUTF16) {
                    box(rect(s.0, y, s.1, lineH), alpha(palette.blue, 0.28), layer: layer)
                }
                text(line.text, x: alignedOrigin.x, y: y, layer: layer)
                if isFocused, let marked = e.markedRangeUTF16, let s = span(marked) {
                    box(rect(s.0, y + lineH - 2, s.1, 1), palette.label, layer: layer)
                }
            }
            if isFocused && e.selectionUTF16.isEmpty {
                box(rect(alignedOrigin.x + CGFloat(caret.xPt), alignedOrigin.y + CGFloat(caret.yPt), 1.5, lineH),
                    palette.blue, layer: layer)
            }
        }
        e.scrollY = Float(scrollY)
    }

    func paneTrailing(_ r: CGRect) -> CGFloat {
        let contactBeside = contact.value > 0 && !isContactSheet
        let inset = contactBeside ? safe.trailing * (1 - clamp(contact.value, 0, 1)) : safe.trailing
        return r.maxX - inset
    }

    func drawSelectionSummary(_ r: CGRect) {
        box(r, palette.background)
        hit("summary", r, "Selection", role: .group, z: 5)
        let count = checked.count
        let title = count == 0 ? "Select Conversations" : (count == 1 ? "1 Conversation Selected" : "\(count) Conversations Selected")
        let area = rect(r.minX, 0, max(0, paneTrailing(r) - r.minX), viewport.height)
        centeredText(title, in: area, size: 22, color: palette.secondary)
        hit("summaryCount", rect(area.minX, area.midY - 20, area.width, 40), title, role: .staticText, z: 6, interactive: false)
    }

    func drawDetail(_ r: CGRect) {
        guard let i = index(displayed) else { return }
        let H = viewport.height
        animationRecorder?.observe("detail", r)
        box(r, palette.background)
        hit("messages", r, "Messages", role: .scrollArea, z: 5)

        let contentLeft = r.minX + 20 + clamp(safe.leading - r.minX, 0, safe.leading)
        let contentRight = paneTrailing(r) - 20
        let contentWidth = max(40, contentRight - contentLeft)

        let c = conversations[i]
        let hasDraft = canSend(c.id)
        let inputWidth = max(24, contentWidth - 32 - (hasDraft ? 44 : 0))
        let draftLayout = editorLayout(.composer(c.id), width: inputWidth, multiline: true)
        let lineCount = max(1, draftLayout.lines.count)
        let maxComposer = max(41, min(21 * fontScale * 5 + 20, H * 0.35))
        let composerHeight = min(maxComposer, 41 + CGFloat(lineCount - 1) * 21 * fontScale)
        var bottom = H - bottomGap
        if focused == .composer(c.id), keyboard.value > 0 {
            bottom = min(bottom, H - keyboard.value - 8)
        }
        let composer = rect(contentLeft, bottom - composerHeight, contentWidth, composerHeight)
        composerRect = composer

        messagePaneWidth = contentWidth + 40
        let placements = messagePlacements(c, paneWidth: messagePaneWidth)
        lastPlacements = placements
        lastPlacementConversation = c.id
        let spacing: CGFloat = 12
        var positions: [CGFloat] = []
        var total: CGFloat = 0
        for (j, p) in placements.enumerated() {
            positions.append(total)
            let m = c.messages[j]
            let fraction = m.deleted ? 1 - clamp(m.removal.value, 0, 1) : 1
            total += (p.height + spacing) * fraction
        }
        if !c.messages.isEmpty {
            let last = c.messages[c.messages.count - 1]
            total -= spacing * (last.deleted ? 1 - clamp(last.removal.value, 0, 1) : 1)
        }
        total = max(0, total)

        let topLimit = top + 48 + 39.7
        let messageBottom = composer.minY - 16
        let maximum = max(0, total - max(0, messageBottom - topLimit))
        conversations[i].scroll.maximum = maximum

        if let anchor = historyBottomAnchor,
           let j = c.messages.firstIndex(where: { $0.id == anchor }) {
            if c.scroll.dragging || c.scroll.velocity != 0 {
                historyBottomAnchor = nil
            } else {
                // Keep the bottom of the reading row 10 pt above the composer.
                conversations[i].reading = .history(
                    id: anchor,
                    distanceFromBottom: placements[j].height - 6
                )
            }
        }
        let reading = conversations[i].reading

        switch reading {
        case .latest:
            if conversations[i].scroll.offset > 0 { conversations[i].scroll.offset = 0 }
        case .oldest:
            if !c.scroll.dragging && abs(c.scroll.velocity) < 8 {
                conversations[i].scroll.offset = maximum
            }
        case .history(let id, let distance):
            if let j = c.messages.firstIndex(where: { $0.id == id }), !c.scroll.dragging {
                // Keep the reading anchor at the same distance above the composer.
                let desiredStart = messageBottom - distance - positions[j]
                let baseStart = messageBottom - total
                conversations[i].scroll.offset = clamp(desiredStart - baseStart, 0, maximum)
            } else if !c.scroll.dragging {
                conversations[i].scroll.offset = clamp(conversations[i].scroll.offset, 0, maximum)
            }
        }

        let offset = conversations[i].scroll.offset
        let startY: CGFloat
        if maximum == 0 && offset <= 0 {
            startY = topLimit - offset
        } else {
            startY = messageBottom - total + offset
        }

        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        let timeProgress = clamp(timestamps.value, 0, 1)
        let meetingProgress = clamp(meeting.value, 0, 1)
        let meetingX = r.minX + r.width * (1 - meetingProgress)

        messageRects.removeAll(keepingCapacity: true)
        let visibleMessageArea = rect(r.minX, 0, max(0, meetingX - r.minX), H)
        clipped(visibleMessageArea) {
            for (j, p) in placements.enumerated() {
                let m = c.messages[j]
                let removal = m.deleted ? clamp(m.removal.value, 0, 1) : 0
                var y = startY + positions[j]
                if c.sending[m.id] == nil {
                    y += c.sendShift.value
                }
                let timeShift = m.outgoing ? -72 * timeProgress : 0
                let x = m.outgoing ? contentRight - p.width + timeShift : contentLeft
                let bubble = rect(x, y, p.width, p.height)

                if let flight = c.sending[m.id] {
                    let source = c.sendSources[m.id] ?? composer
                    let t = flight.value
                    let startCenter = CGPoint(x: min(source.maxX - p.width / 2, source.minX + 16 + p.width / 2),
                                              y: source.midY)
                    let center = CGPoint(x: mix(startCenter.x, bubble.midX, t), y: mix(startCenter.y, bubble.midY, t))
                    let scale = 1.15 - 0.15 * t
                    ctx.withLayer(.promotedCard) {
                        ctx.withRigidBody(offsetPt: CGPoint(x: center.x - bubble.midX, y: center.y - bubble.midY),
                                          pivotPt: CGPoint(x: bubble.midX, y: bubble.midY), scale: Float(scale)) {
                            drawBubble(p, in: bubble, layer: .promotedCard)
                        }
                    }
                    messageRects[m.id] = bubble
                    if let recorder = animationRecorder, recorder.samplesGeometry {
                        let transformed = rect(center.x - bubble.width * scale / 2,
                                               center.y - bubble.height * scale / 2,
                                               bubble.width * scale, bubble.height * scale)
                        recorder.observe("message.\(j)", transformed)
                        recorder.observe("text.\(j)", rect(transformed.minX + 14 * scale,
                                                           transformed.minY + 9 * scale,
                                                           max(0, (bubble.width - 28) * scale),
                                                           CGFloat(p.lines.count) * 21 * fontScale * scale))
                    }
                    continue
                }

                guard bubble.maxY >= 0, bubble.minY <= H else { continue }
                messageRects[m.id] = bubble
                var hidden = false
                if case .message(_, let mid) = popup, mid == m.id { hidden = true }
                if let recorder = animationRecorder, recorder.samplesGeometry {
                    let textRect = rect(bubble.minX + 14, bubble.minY + bubbleTextInset(p, height: bubble.height),
                                        max(0, bubble.width - 28),
                                        CGFloat(max(1, p.lines.count)) * 21 * fontScale)
                    recorder.observe("message.\(j)", bubble, opacity: Double(1 - removal), hidden: hidden)
                    recorder.observe("text.\(j)", textRect, opacity: Double(1 - removal), hidden: hidden)
                    if !hidden && !m.deleted {
                        let widest = p.lines.map { width($0, 17) }.max() ?? 0
                        if widest > bubble.width - 28 + 1 || textRect.maxY > bubble.maxY + 1 {
                            recorder.event("message.text.clipped", "instant", [
                                "element": "message.\(j)",
                                "textWidth": "\(Double(widest))",
                                "bubbleWidth": "\(Double(bubble.width))",
                                "textHeight": "\(Double(textRect.height))",
                                "bubbleHeight": "\(Double(bubble.height))",
                            ])
                        }
                    }
                }
                ctx.withOpacity(Float(1 - removal)) {
                    if !hidden {
                        drawBubble(p, in: bubble)
                    }
                    if timeProgress > 0.001 {
                        let time = formatter.string(from: m.sentAt)
                        let tw = width(time, 12)
                        ctx.withOpacity(Float(timeProgress)) {
                            text(time, x: contentRight - tw + 72 * (1 - timeProgress), y: bubble.midY - 7,
                                 size: 12, color: palette.secondary)
                        }
                    }
                }
                if !m.deleted {
                    hit("message:\(m.id)", bubble, m.text, role: m.meeting ? .link : .staticText, z: 10,
                        value: formatter.string(from: m.sentAt))
                }
            }
            drawScrollbar(conversations[i].scroll, r: r, reversed: true)
        }

        // Update the history anchor after rendering so subsequent resizes preserve it.
        if case .history = conversations[i].reading, historyBottomAnchor == nil {
            if let j = placements.indices.first(where: { j in
                !c.messages[j].deleted && startY + positions[j] + placements[j].height >= topLimit
            }) {
                conversations[i].reading = .history(id: c.messages[j].id,
                                                    distanceFromBottom: messageBottom - (startY + positions[j]))
            }
        }

        if meetingProgress < 0.999 {
            clipped(visibleMessageArea) {
                glass(composer)
                animationRecorder?.observe("composer", composer)
                let area = rect(composer.minX + 16, composer.minY + 8,
                                inputWidth, composer.height - 16)
                drawEditor(.composer(c.id), area: area, placeholder: "Message", multiline: true)
                hit("composer", composer, "Message", role: .textArea, z: 32, value: c.draft.text)
                if hasDraft {
                    let send = rect(composer.maxX - 44, composer.maxY - 34.5, 38, 28)
                    box(send, palette.blue, radius: 14, layer: .glassChrome)
                    symbol("arrow.up", send.midX, send.midY, size: 15, color: rgb(0xFFFFFF), layer: .glassChrome)
                    hit("send", rect(send.midX - 22, send.midY - 22, 44, 44), "Send", z: 34)
                }

                var titleX = contentLeft
                if !isSplit {
                    iconButton("back", "chevron.left", x: contentLeft - 4, label: "Back")
                    titleX = contentLeft + 56
                }
                let expandAvailable = isSplit && !contactOpen
                let reservedRight: CGFloat = expandAvailable ? 60 : 0
                let maxTitle = max(80, contentRight - titleX - reservedRight)
                let titleWidth = min(maxTitle, 6 + 36 + 10 + width(c.name, 17, .semibold) + 30)
                let title = rect(titleX, top, titleWidth, 48)
                glass(title)
                avatar(title.minX + 6, title.minY + 6, 36, layer: .glassChrome)
                if let recorder = animationRecorder, recorder.samplesGeometry {
                    recorder.observe("title.detail", title)
                    recorder.observe("title.content", rect(title.minX + 6, title.minY + 6,
                                                           max(0, title.width - 12), 36))
                }
                text(c.name, x: title.minX + 52, y: title.midY - 10 * fontScale, role: .semibold,
                     maxWidth: max(0, title.width - 76), layer: .glassChrome)
                symbol("chevron.right", title.maxX - 16, title.midY, size: 12, color: palette.secondary, layer: .glassChrome)
                hit("title", title, c.name, role: .button, z: 32)

                if expandAvailable {
                    iconButton("expand", expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                               x: contentRight - 48, label: expanded ? "Show Conversations" : "Expand Conversation")
                }
            }
        }

        if meetingProgress > 0.001 {
            let mr = rect(meetingX, 0, r.width, H)
            clipped(mr) {
                ctx.withOrderedGroup(layer: .baseChrome) {
                    box(mr, palette.background)
                }
                hit("meeting", mr, "Meeting Place", role: .group, z: 20)
                text("2 p.m. at the station entrance", x: mr.minX + 20 + (mr.minX < safe.leading ? safe.leading - mr.minX : 0),
                     y: top + 68, maxWidth: max(0, mr.width - 40))
                let backX = mr.minX + 16 + (mr.minX <= 0 ? safe.leading : 0)
                iconButton("back", "chevron.left", x: backX, label: "Back", z: 35)
                text("Meeting Place", x: backX + 60, y: headerCenter - 10 * fontScale, role: .semibold,
                     maxWidth: max(0, paneTrailing(mr) - backX - 76), layer: .glassChrome)
            }
        }
    }

    func drawBubble(_ p: MessagePlacement, in r: CGRect, layer: RenderLayer? = nil, lifted: Bool = false) {
        let m = p.message
        var fill = m.outgoing ? palette.blue : palette.incoming
        if lifted && !palette.light && !m.outgoing { fill = rgb(0x333335) }
        box(r, fill, radius: min(18, r.height / 2), layer: layer)
        let color = m.outgoing ? rgb(0xFFFFFF) : (m.meeting ? palette.blue : palette.label)
        let inset = bubbleTextInset(p, height: r.height)
        for (j, line) in p.lines.enumerated() {
            text(line, x: r.minX + 14, y: r.minY + inset + CGFloat(j) * 21 * fontScale,
                 color: color, maxWidth: max(5, r.width - 26), layer: layer)
        }
    }

    func bubbleTextInset(_ p: MessagePlacement, height: CGFloat) -> CGFloat {
        let textHeight = CGFloat(max(1, p.lines.count)) * 21 * fontScale
        return min(9, max(0, (height - textHeight) / 2))
    }

    func drawScrollbar(_ s: Scroll, r: CGRect, reversed: Bool = false) {
        guard s.indicator > 0, s.maximum > 0 else { return }
        let trackTop = top + 56
        let trackHeight = max(20, viewport.height - trackTop - 80)
        let thumb = max(32, trackHeight * trackHeight / (trackHeight + s.maximum))
        var progress = clamp(s.offset / s.maximum, 0, 1)
        if reversed { progress = 1 - progress }
        let a = Float(min(1, s.indicator / 0.3))
        box(rect(r.maxX - 6, trackTop + (trackHeight - thumb) * progress, 3, thumb),
            alpha(palette.label, 0.35 * a), radius: 1.5, layer: .promotedCard)
    }

    // MARK: Contact

    func drawContact(_ r: CGRect, sheet: Bool) {
        guard let c = conversation(displayed) else { return }
        let base: RenderLayer = sheet ? .shellGlassChrome : .baseChrome
        let controls: RenderLayer = sheet ? .shellOverlay : .glassChrome
        let z = sheet ? 72 : 30
        let H = viewport.height
        let contactTop = sheet ? r.minY + 12 : top

        clipped(r) {
            ctx.withOrderedGroup(layer: base) {
                box(r, palette.grouped, radius: sheet ? 28 : 0, layer: base)
                box(rect(r.minX, 0, 0.5, H), palette.separator, layer: base)
                hit("contact", r, "Contact details", role: .scrollArea, z: sheet ? 70 : z - 5)

                let end = r.maxX - safe.trailing
                let x = r.minX + 20
                let w = max(0, end - r.minX - 40)
                var y = contactTop + 64 - contactScroll.offset
                let initialY = y
                avatar(x + w / 2 - 42, y, 84, layer: base)
                y += 92
                if case .contactName(let id) = focused, id == c.id {
                    let field = rect(x, y, w, 44)
                    box(field, palette.groupedRow, radius: 12, layer: base)
                    drawEditor(.contactName(id), area: field.insetBy(dx: 12, dy: 4), placeholder: "Name",
                               multiline: false, layer: base)
                    hit("contactName", field, "Contact name", role: .textField, z: z + 1, value: contactEditor.text)
                    y += 52
                    let cancel = rect(x + w / 2 - 104, y, 100, 40)
                    let save = rect(x + w / 2 + 4, y, 100, 40)
                    centeredText("Cancel", in: cancel, color: palette.blue, layer: base)
                    centeredText("Save", in: save, role: .semibold, color: palette.blue, layer: base)
                    hit("contactCancel", cancel, "Cancel", z: z + 1)
                    hit("contactSave", save, "Save", z: z + 1)
                    y += 68
                } else {
                    centeredText(c.name, in: rect(x, y, w, 36), size: 28, role: .bold, layer: base)
                    hit("contactDisplayName", rect(x, y, w, 36), c.name, role: .heading, z: z, interactive: false)
                    y += 52
                    let actions = [("call", "phone.fill", "Call"), ("video", "video.fill", "FaceTime"), ("mail", "envelope.fill", "Mail")]
                    for (j, action) in actions.enumerated() {
                        let b = rect(x + w / 2 - 94 + CGFloat(j) * 68, y, 52, 52)
                        box(b, palette.groupedRow, radius: 26, layer: base)
                        symbol(action.1, b.midX, b.midY, size: 21, layer: base)
                        hit(action.0, b, action.2, z: z)
                    }
                    y += 84
                }

                let values = [
                    ("call", "mobile", c.phone, "phone.fill"),
                    ("mail", "email", c.email, "envelope.fill")
                ]
                for (j, v) in values.enumerated() {
                    let row = rect(x, y, w, 68)
                    box(row, palette.groupedRow, radius: 24, layer: base)
                    text(v.1, x: x + 18, y: y + 12, size: 13, color: palette.secondary, layer: base)
                    text(v.2, x: x + 18, y: y + 32, maxWidth: max(0, w - 76), layer: base)
                    symbol(v.3, row.maxX - 30, row.midY, size: 18, color: palette.blue, layer: base)
                    hit(j == 0 ? "call:phone" : "mail:email", row, "\(v.1), \(v.2)", z: z)
                    y += 92
                }

                let groups = [
                    [(0, "Hide Alerts"), (1, "Send Read Receipts"), (2, "Show in Shared with You"), (3, "Share Focus Status")],
                    [(4, "Automatically Translate")]
                ]
                let rowHeight = 52 * max(1, fontScale)
                for group in groups {
                    let groupRect = rect(x, y, w, CGFloat(group.count) * rowHeight)
                    box(groupRect, palette.groupedRow, radius: 24, layer: base)
                    for (j, item) in group.enumerated() {
                        let row = rect(x, y + CGFloat(j) * rowHeight, w, rowHeight)
                        text(item.1, x: x + 18, y: row.midY - 10 * fontScale, maxWidth: max(0, w - 100), layer: base)
                        let on = c.settings[item.0]
                        let toggle = rect(row.maxX - 68, row.midY - 15, 50, 30)
                        box(toggle, on ? rgb(0x34C759) : (palette.light ? rgb(0xD1D1D6) : rgb(0x55585C)), radius: 15, layer: base)
                        box(rect(on ? toggle.maxX - 28 : toggle.minX + 2, toggle.minY + 2, 26, 26), rgb(0xFFFFFF), radius: 13, layer: base)
                        if j < group.count - 1 {
                            box(rect(x + 18, row.maxY - 0.5, w - 36, 0.5), palette.separator, layer: base)
                        }
                        hit("contactToggle:\(item.0)", row, item.1, role: .toggle, z: z, value: on ? "On" : "Off", selected: on)
                    }
                    y += groupRect.height + 24
                }
                let copy = rect(x, y, w, rowHeight)
                box(copy, palette.groupedRow, radius: 24, layer: base)
                text("Copy Email Address", x: x + 18, y: copy.midY - 10 * fontScale, color: palette.blue, layer: base)
                hit("showContacts", copy, "Copy Email Address", z: z)
                y += rowHeight + 32
                contactScroll.maximum = max(0, (y - initialY) + contactTop + 64 - H)

                let fadeHeight = contactTop + 60
                ctx.addRect(rect(r.minX, r.minY, r.width, fadeHeight - r.minY),
                            fill: palette.grouped, fillBottom: alpha(palette.grouped, 0), layer: controls)
            }
            iconButton("contactClose", "xmark", x: r.minX + 20, y: contactTop + 24, label: "Close", z: z + 2, layer: controls)
            if case .contactName = focused {
                // Save and cancel controls are beside the name field.
            } else {
                _ = pillButton("contactEdit", "Edit", rightEdge: r.maxX - safe.trailing - 20,
                               y: contactTop + 24, z: z + 2, layer: controls)
            }
        }
    }

    // MARK: Menus and confirmation

    func drawPopup() {
        guard let p = displayedPopup ?? popup else { return }
        let progress = clamp(popupAnimation.value, 0, 1)
        let screen = CGRect(origin: .zero, size: viewport)
        let active = popup != nil

        let body = {
            self.box(screen, rgb(0x000000, Float(0.18 * progress)), layer: .menuOverlay)
            self.hit("popup.dismiss", screen, "Dismiss menu", z: 100)

            var anchor = self.popupAnchor
            let bottom = self.keyboard.value > 0
                ? min(self.viewport.height - self.safe.bottom, self.viewport.height - self.keyboard.value)
                : self.viewport.height - self.safe.bottom
            var items: [(String, String, String, Bool)] = []
            switch p {
            case .message(let cid, let mid):
                items = [("copy", "Copy", "doc.on.doc", false), ("delete", "Delete", "trash", true)]
                if let c = self.conversation(cid), let m = c.messages.first(where: { $0.id == mid }) {
                    let measured = self.measure(m, paneWidth: max(120, self.messagePaneWidth))
                    let menuHeight: CGFloat = 100
                    anchor.size = CGSize(width: measured.width, height: min(measured.height, self.viewport.height * 0.55))
                    anchor.origin.y = clamp(anchor.minY, self.top, bottom - menuHeight - anchor.height - 20)
                    self.ctx.withOrderedGroup(layer: .shellGlassChrome) {
                        self.clipped(measured.height > anchor.height ? anchor : anchor.insetBy(dx: -2, dy: -2)) {
                            self.drawBubble(measured, in: anchor, layer: .shellGlassChrome, lifted: true)
                        }
                    }
                }
            case .conversation(let cid):
                items = [("delete", "Delete", "trash", true)]
                if let c = self.conversation(cid) {
                    let row = rect(anchor.minX + 20, anchor.minY, max(0, anchor.width - 40), anchor.height)
                    self.ctx.withOrderedGroup(layer: .shellGlassChrome) {
                        self.box(row, self.palette.light ? rgb(0xFFFFFF) : rgb(0x1C1C1E), radius: 26, layer: .shellGlassChrome)
                        self.avatar(row.minX + 6, row.minY + 14, 44, layer: .shellGlassChrome)
                        self.text(c.name, x: row.minX + 62, y: row.minY + 14, role: .semibold,
                                  maxWidth: max(0, row.width - 76), layer: .shellGlassChrome)
                        self.text(c.latest, x: row.minX + 62, y: row.minY + 14 + 22 * self.fontScale, size: 15,
                                  color: self.palette.secondary, maxWidth: max(0, row.width - 76), layer: .shellGlassChrome)
                    }
                }
            case .confirmDeletion(let ids):
                items = [
                    ("delete", ids.count == 1 ? "Delete Conversation" : "Delete \(ids.count) Conversations", "trash", true),
                    ("cancel", "Cancel", "xmark", false)
                ]
            case .editInput:
                items = [
                    ("copy", "Copy", "doc.on.doc", false),
                    ("paste", "Paste", "doc.on.clipboard", false),
                    ("all", "Select All", "selection.pin.in.out", false)
                ]
            }

            let menuWidth = min(250, self.viewport.width - 32)
            let itemHeight: CGFloat = 48
            let menuHeight = CGFloat(items.count) * itemHeight + 8
            let minX = self.left + 12
            let maxX = self.right - 12 - menuWidth
            let preferredX: CGFloat
            if case .message(let cid, let mid) = p,
               self.conversation(cid)?.messages.first(where: { $0.id == mid })?.outgoing == true {
                preferredX = anchor.maxX - menuWidth
            } else {
                preferredX = anchor.minX + (anchor.width > menuWidth ? 12 : 0)
            }
            if case .editInput = p, let focused = self.focused, self.keyboard.value > 0,
               let current = self.elements.last(where: { $0.id == self.fieldKey(focused) }) {
                anchor = current.rect
            }
            var menuY = anchor.maxY + 8
            if case .message = p {
                // Message actions always appear below the lifted bubble.
            } else if menuY + menuHeight > bottom - 8 {
                menuY = anchor.minY - menuHeight - 8
            }
            menuY = clamp(menuY, self.safe.top + 8, bottom - menuHeight - 8)
            let menu = rect(clamp(preferredX, minX, maxX), menuY, menuWidth, menuHeight)

            self.ctx.withOpacity(Float(progress)) {
                self.ctx.withOrderedGroup(layer: .shellMenuOverlay) {
                    self.glass(menu, radius: 22, layer: .shellMenuOverlay)
                    for (j, item) in items.enumerated() {
                        let row = rect(menu.minX + 4, menu.minY + 4 + CGFloat(j) * itemHeight, menu.width - 8, itemHeight)
                        let id = "popup:\(item.0)"
                        if self.pressed == id { self.box(row, alpha(self.palette.label, 0.08), radius: 16, layer: .shellMenuOverlay) }
                        let color = item.3 ? self.palette.red : self.palette.label
                        self.text(item.1, x: row.minX + 14, y: row.midY - 10 * self.fontScale, color: color,
                                  maxWidth: row.width - 52, layer: .shellMenuOverlay)
                        self.symbol(item.2, row.maxX - 22, row.midY, size: 17, color: color, layer: .shellMenuOverlay)
                        if j > 0 {
                            self.box(rect(row.minX + 12, row.minY, row.width - 24, 0.5), self.palette.separator, layer: .shellMenuOverlay)
                        }
                        self.hit(id, row, item.1, role: .menuItem, z: 110)
                    }
                }
            }
        }
        if active {
            body()
        } else {
            drawingDismissedPopup = true
            defer { drawingDismissedPopup = false }
            ctx.withHitsDisabled { body() }
        }
    }
}
