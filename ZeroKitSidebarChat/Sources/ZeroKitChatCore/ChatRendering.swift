import CoreGraphics
import Foundation
import ZeroKitCore

@MainActor
extension ChatScene {
    func clipped(_ r: CGRect, _ body: () -> Void) {
        let screen = CGRect(origin: .zero, size: viewport)
        let previous = clipStack.last ?? screen
        let intersection = previous.intersection(r)
        let c = intersection.isNull ? CGRect.zero : intersection
        clipStack.append(c)
        ctx.withClip(c, body)
        clipStack.removeLast()
    }

    func box(_ r: CGRect, _ color: Color, radius: CGFloat = 0, border: Color = .zero, borderWidth: Float = 0, layer: RenderLayer? = nil) {
        guard r.width > 0, r.height > 0 else { return }
        ctx.addRect(r, radiusPt: Float(radius), fill: color, border: border, borderWidthPt: borderWidth, continuous: true, layer: layer)
    }

    func width(_ text: String, _ size: CGFloat = 17, _ role: FontRole = .regular) -> CGFloat {
        ctx.measureWidth(text, role: role, sizePt: size * fontScale, applyTextScale: false)
    }

    func text(_ value: String, x: CGFloat, y: CGFloat, size: CGFloat = 17, role: FontRole = .regular,
              color: Color? = nil, maxWidth: CGFloat? = nil, layer: RenderLayer? = nil) {
        if let maxWidth, maxWidth <= 4 { return }
        ctx.drawText(value, xPt: Float(x), yPt: Float(y), role: role, sizePt: size * fontScale,
                     color: color ?? palette.label, maxWidthPt: maxWidth, isRTL: false, layer: layer, applyTextScale: false)
    }

    func centeredText(_ value: String, in r: CGRect, size: CGFloat = 17, role: FontRole = .regular,
                      color: Color? = nil, layer: RenderLayer? = nil) {
        let w = min(width(value, size, role), r.width)
        text(value, x: r.midX - w / 2, y: r.midY - size * fontScale * 0.6, size: size, role: role,
             color: color, maxWidth: r.width, layer: layer)
    }

    func symbol(_ name: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat = 20, color: Color? = nil, layer: RenderLayer? = nil) {
        _ = ctx.drawSymbol(name, centerXPt: Float(x), centerYPt: Float(y), pointSize: size, role: .medium,
                           color: color ?? palette.label, layer: layer)
    }

    func avatar(_ x: CGFloat, _ y: CGFloat, _ d: CGFloat, layer: RenderLayer? = nil) {
        box(rect(x, y, d, d), rgb(0x26636E), radius: d / 2, layer: layer)
        // Keep symbol raster sizes fixed and scale on the GPU.
        _ = ctx.drawSymbol("person.fill", centerXPt: Float(x + d / 2), centerYPt: Float(y + d / 2),
                           pointSize: 23, drawScale: Float(d / 44), role: .regular, color: rgb(0xFFFFFF), layer: layer)
    }

    func hit(_ id: String, _ r: CGRect, _ label: String = "", role: AXRole = .button, z: Int = 10,
             value: String? = nil, selected: Bool = false, enabled: Bool = true, interactive: Bool = true) {
        let c = (clipStack.last ?? CGRect(origin: .zero, size: viewport)).intersection(r)
        guard !c.isNull, c.width > 0, c.height > 0 else { return }
        // A dismissing menu remains visible briefly, but its controls no longer receive input.
        if drawingDismissedPopup { return }
        elements.append(Element(id: id, rect: c, z: z, interactive: interactive && enabled))
        ctx.registerHit(HitRegion(id: id, rectPt: c, zOrder: z, role: role, label: label, value: value,
                                  isSelected: selected, isEnabled: enabled, isInteractive: interactive,
                                  suppressDefaultFocusRing: true))
    }

    func glass(_ r: CGRect, radius: CGFloat? = nil, layer: RenderLayer = .glassChrome) {
        guard r.width > 1, r.height > 1 else { return }
        let corner = radius ?? min(r.width, r.height) / 2
        ctx.addLiquidGlass(r, radiusPt: Float(corner),
                           tint: palette.light ? rgb(0xFDFDFD, 0.72) : rgb(0x1F1F1F, 0.72),
                           border: palette.light ? rgb(0x000000, 0.08) : rgb(0xFFFFFF, 0.14),
                           layer: layer)
        ctx.withOrderedGroup(layer: layer) {
            box(r, palette.light ? rgb(0xFDFDFD, 0.90) : rgb(0x1F1F1F, 0.88), radius: corner,
                border: palette.light ? rgb(0x000000, 0.07) : rgb(0xFFFFFF, 0.12), borderWidth: 0.5, layer: layer)
        }
    }

    func iconButton(_ id: String, _ name: String, x: CGFloat, y: CGFloat? = nil, label: String,
                    z: Int = 30, layer: RenderLayer = .glassChrome, enabled: Bool = true, filled: Bool = false) {
        let r = rect(x, (y ?? headerCenter) - 24, 48, 48)
        if filled {
            box(r, palette.blue, radius: 24, layer: layer)
        } else {
            glass(r, layer: layer)
        }
        if pressed == id { box(r, alpha(palette.label, 0.10), radius: 24, layer: layer) }
        symbol(name, r.midX, r.midY, size: 20,
               color: filled ? rgb(0xFFFFFF) : (enabled ? palette.label : palette.secondary), layer: layer)
        hit(id, r, label, z: z, enabled: enabled)
    }

    func pillButton(_ id: String, _ title: String, rightEdge: CGFloat, y: CGFloat? = nil,
                    z: Int = 30, layer: RenderLayer = .glassChrome) -> CGRect {
        let w = max(64, width(title, 17) + 32)
        let r = rect(rightEdge - w, (y ?? headerCenter) - 24, w, 48)
        glass(r, layer: layer)
        if pressed == id { box(r, alpha(palette.label, 0.1), radius: 24, layer: layer) }
        centeredText(title, in: r, layer: layer)
        hit(id, r, title, z: z)
        return r
    }

    func topFade(_ r: CGRect, scrolled: CGFloat) {
        guard scrolled > 1 else { return }
        let h = top + 62
        let a = Float(min(1, scrolled / 28))
        ctx.addRect(rect(r.minX, 0, r.width, h), fill: alpha(palette.background, 0.96 * a),
                    fillBottom: alpha(palette.background, 0), layer: .glassChrome)
    }

    // MARK: Frame layout

    public func buildScene(ctx: RenderContext, input: ZeroKitFrameInput) {
        self.ctx = ctx
        atlas = ctx.atlas
        animationRecorder?.beginFrame()
        safe = input.safeArea
        reduceMotion = ctx.reduceMotion
        fontScale = CGFloat(ctx.textScale)
        configure(size: input.viewportPt)
        palette = Palette(light: input.isLightMode)
        ctx.backdrop.style = BackdropStyle.solid.rawValue
        ctx.backdrop.baseColor = palette.background
        ctx.clearColor = palette.background
        elements.removeAll(keepingCapacity: true)
        editors.removeAll(keepingCapacity: true)
        clipStack = [CGRect(origin: .zero, size: viewport)]
        dividerX = nil
        box(CGRect(origin: .zero, size: viewport), palette.background)

        let H = viewport.height
        let c = contact.value
        var side = usesSidebar ? sidebar.value : 0
        if isPad && !portraitPad && section == .chat {
            side *= (1 - c)
        }
        let sideX = sidebarWidth * side

        if section == .home {
            drawHome(sideX: sideX)
        } else {
            drawChat(sideX: sideX)
        }

        if usesSidebar && sideX > 0.5 {
            let r = rect(sideX - sidebarWidth, 0, sidebarWidth, H)
            sidebarRect = r
            clipped(rect(0, 0, sideX, H)) { drawSidebar(r, overlay: false) }
        } else {
            sidebarRect = .zero
        }

        if movesChatSidebarButton {
            iconButton("sidebar", "sidebar.left", x: movingChatSidebarButtonX,
                       label: "Toggle sidebar", z: 85, layer: .shellOverlay)
        }

        if !usesSidebar {
            let pushed = section == .home ? homePush.value : detail.value
            if pushed < 0.999 {
                drawTabs(opacity: Float(1 - pushed))
            }
        }

        if overlaySidebar.value > 0.001 {
            let p = overlaySidebar.value
            ctx.withLayer(.pageTransition) {
                box(CGRect(origin: .zero, size: viewport), rgb(0x000000, Float(0.25 * p)))
            }
            hit("overlayDismiss", CGRect(origin: .zero, size: viewport), "Close sidebar", z: 80)
            let r = rect(-sidebarWidth * (1 - p), 0, sidebarWidth, H)
            sidebarRect = r
            clipped(r) { drawSidebar(r, overlay: true) }
        }

        if let draw = deferredPromotedSearch {
            draw()
            deferredPromotedSearch = nil
        }
        if displayedPopup != nil { drawPopup() }
        animationRecorder?.afterFrame()
    }

    func listLimits(available: CGFloat) -> (CGFloat, CGFloat) {
        let minimum = min(280, available * 0.5)
        return (minimum, max(minimum, available / 2))
    }

    func preferredListWidth(available: CGFloat) -> CGFloat {
        let (lo, hi) = listLimits(available: available)
        if dividerDragging { return dividerDragWidth }
        if dividerReturn.isActive { return dividerReturn.value }
        return clamp(available * listFraction, lo, hi)
    }

    func drawChat(sideX: CGFloat) {
        let W = viewport.width
        let H = viewport.height
        let d = clamp(detail.value, 0, 1)
        let e = clamp(expansion.value, 0, 1)
        let c = clamp(contact.value, 0, 1)
        let start = sideX
        let available = W - start

        if !isSplit {
            let list = rect(-W * 0.25 * d, 0, W, H)
            let detailX = W * (1 - d)
            listRect = list
            let listClip = rect(0, 0, detailX, H)
            if d < 0.999 {
                clipped(listClip) { drawList(list) }
            }
            if d > 0.001, displayed != nil {
                let inspectorWidth = min(360, max(320, W * 0.42))
                let sheet = isContactSheet
                let detailWidth = sheet ? W : W - inspectorWidth * c
                detailRect = rect(detailX, 0, detailWidth, H)
                clipped(detailRect) { drawDetail(detailRect) }
                if c > 0.001 {
                    if sheet {
                        box(CGRect(origin: .zero, size: viewport), rgb(0, Float(0.28 * c)), layer: .pageTransition)
                        contactRect = rect(0, mix(H, max(safe.top + 10, 44), c), W, H - max(safe.top + 10, 44))
                    } else {
                        contactRect = rect(W - inspectorWidth * c, 0, inspectorWidth, H)
                    }
                    drawContact(contactRect, sheet: sheet)
                }
            }
            return
        }

        let listWidth = preferredListWidth(available: available)
        let inspectorWidth = min(max(320, W * 0.36), max(320, W - 300))
        // In portrait iPad and on Duo, the inspector replaces the conversation list.
        // In landscape iPad, the list remains beside the conversation.
        let hidesListForContact = !(isPad && !portraitPad)
        let contactHiding = hidesListForContact ? c : 0

        var boundary = mix(W, start + listWidth, d)
        var listX = start
        if e > 0 {
            listX = start - (listWidth + 1) * e
            boundary = mix(boundary, start, e)
        }
        if contactHiding > 0 {
            let before = boundary
            boundary = mix(before, start, contactHiding)
            listX = mix(listX, start - listWidth, contactHiding)
        }

        let inspector = inspectorWidth * c
        let detailEnd = W - inspector
        var dx: CGFloat
        var dw: CGFloat
        if d < 1 && e == 0 && c == 0 {
            // The conversation keeps its settled width while sliding in or out beside the sidebar.
            let settledWidth = isPad ? available : W
            let settledList = isPad ? listWidth : preferredListWidth(available: W)
            dw = max(0, settledWidth - settledList)
            dx = mix(W, start + listWidth, d)
        } else {
            dx = boundary
            dw = max(0, detailEnd - dx)
        }
        if selecting && d < 1 {
            dx = mix(W, start + listWidth, d)
        }

        listRect = rect(listX, 0, d > 0 ? mix(available, listWidth, d) : available, H)
        if e > 0 || contactHiding > 0 {
            listRect.size.width = listWidth
        }

        // Lay out a newly selected conversation at the screen edge before it slides in.
        let showDetail = (d > 0 || selected != nil) && (displayed != nil || selecting || selection.value > 0.001)
        let listVisibleEnd = showDetail ? min(W, dx) : W
        if listVisibleEnd > start + 0.5 {
            clipped(rect(start, 0, listVisibleEnd - start, H)) {
                drawList(listRect)
            }
        }

        if showDetail {
            detailRect = rect(dx, 0, dw, H)
            clipped(rect(dx, 0, max(0, min(dw, detailEnd - dx)), H)) {
                if selecting || (displayed == nil && selection.value > 0) {
                    drawSelectionSummary(detailRect)
                } else {
                    drawDetail(detailRect)
                }
            }
            if e < 0.001 && contactHiding < 0.999 {
                let x = dx
                let divider = rect(x - 1, 0, 1, H)
                box(divider, palette.separator, layer: .promotedCard)
                let grip = alpha(palette.label, 0.20)
                let capsule = rect(divider.midX - 3, H / 2 - 22, 6, 44)
                clipped(rect(capsule.minX, capsule.minY, x - capsule.minX, capsule.height)) {
                    box(capsule, grip, radius: 3, layer: .promotedCard)
                }
                clipped(rect(x, capsule.minY, capsule.maxX - x, capsule.height)) {
                    box(capsule, grip, radius: 3, layer: .promotedCard)
                }
                if let recorder = animationRecorder, recorder.samplesGeometry {
                    recorder.observe("divider", divider)
                    recorder.observe("grip.list", capsule)
                    recorder.observe("grip.detail", capsule)
                }
                if !expanded && (!contactOpen || !hidesListForContact) {
                    dividerX = x
                    hit("divider", rect(x - 22, 0, 44, H), "Resize conversation list", role: .slider, z: 25)
                }
            }
        }

        if c > 0.001, displayed != nil {
            contactRect = rect(W - inspector, 0, inspectorWidth, H)
            drawContact(contactRect, sheet: false)
        }
    }

    // MARK: Sidebar and tabs

    var chatSidebarProgress: CGFloat {
        var side = usesSidebar ? sidebar.value : 0
        if isPad && !portraitPad && section == .chat {
            side *= 1 - contact.value
        }
        return clamp(side, 0, 1)
    }

    /// One sidebar button travels between the list header and the open sidebar.
    var movesChatSidebarButton: Bool {
        guard section == .chat, usesSidebar, isSplit else { return false }
        let p = chatSidebarProgress
        return p > 0.001 && p < 0.999 && expansion.value <= 0.001
    }

    var movingChatSidebarButtonX: CGFloat {
        mix(max(0, safe.leading) + 20, sidebarWidth - 64, chatSidebarProgress)
    }

    func drawSidebar(_ r: CGRect, overlay: Bool) {
        let base: RenderLayer = overlay ? .pageTransition : .baseChrome
        let controls: RenderLayer = overlay ? .shellOverlay : .glassChrome
        let z = overlay ? 85 : 30
        ctx.withOrderedGroup(layer: base) {
            box(r, palette.sidebar, layer: base)
            box(rect(r.maxX - 0.5, 0, 0.5, r.height), palette.separator, layer: base)
        }
        if overlay || !movesChatSidebarButton {
            iconButton("sidebar", "sidebar.left", x: r.maxX - 64, label: "Toggle sidebar", z: z, layer: controls)
        }
        let items: [(String, String, String, AppSection)] = [
            ("nav:home", "house", "Home", .home),
            ("nav:chat", "bubble.left", "Chat", .chat)
        ]
        for (i, item) in items.enumerated() {
            let row = rect(r.minX + 16, top + 68 + CGFloat(i) * 52, r.width - 32, 46)
            if section == item.3 {
                box(row, alpha(palette.label, palette.light ? 0.09 : 0.14), radius: 23, layer: base)
            } else if pressed == item.0 {
                box(row, alpha(palette.label, 0.06), radius: 23, layer: base)
            }
            symbol(item.1, row.minX + 28, row.midY, size: 21, color: palette.blue, layer: base)
            text(item.2, x: row.minX + 54, y: row.midY - 10 * fontScale, layer: base)
            hit(item.0, row, item.2, role: .tab, z: z, selected: section == item.3)
        }
    }

    func drawTabs(opacity: Float) {
        let minimized = tabMinimize.value
        let w = mix(min(250, viewport.width - 64), 150, minimized)
        let h = mix(60, 44, minimized)
        let r = rect((viewport.width - w) / 2, viewport.height - max(safe.bottom, 12) - h - 4, w, h)
        ctx.withOpacity(opacity) {
            glass(r)
            let items: [(String, String, String, AppSection)] = [
                ("nav:home", section == .home ? "house.fill" : "house", "Home", .home),
                ("nav:chat", section == .chat ? "bubble.left.fill" : "bubble.left", "Chat", .chat)
            ]
            for (i, item) in items.enumerated() {
                let cell = rect(r.minX + 4 + CGFloat(i) * (w - 8) / 2, r.minY + 4, (w - 8) / 2, h - 8)
                if section == item.3 { box(cell, alpha(palette.label, 0.08), radius: cell.height / 2, layer: .glassChrome) }
                let color = section == item.3 ? palette.blue : palette.label
                symbol(item.1, cell.midX, cell.midY - (minimized > 0.5 ? 0 : 7), size: 21, color: color, layer: .glassChrome)
                if minimized < 0.5 {
                    centeredText(item.2, in: rect(cell.minX, cell.maxY - 17, cell.width, 14), size: 10, role: .semibold,
                                 color: color, layer: .glassChrome)
                }
                hit(item.0, cell, item.2, role: .tab, z: 40, selected: section == item.3)
            }
        }
    }

    // MARK: Home

    func drawHome(sideX: CGFloat) {
        let W = viewport.width, H = viewport.height
        let r = rect(sideX, 0, W - sideX, H)
        let p = clamp(homePush.value, 0, 1)
        let rowH = 52 * max(1, fontScale)
        homeScroll.maximum = max(0, top + 68 + CGFloat(homeItems.count) * rowH + 110 - H)

        let zoom: CGRect
        if homeSource.width > 0 {
            zoom = rect(mix(homeSource.minX, r.minX, p), mix(homeSource.minY, 0, p),
                        mix(homeSource.width, r.width, p), mix(homeSource.height, H, p))
        } else {
            zoom = r
        }

        if p < 0.999 {
            // Clip the underlying list around the zooming detail so its controls cannot cover it.
            let drawHomeList = {
                self.box(r, self.palette.background)
                self.hit("home", r, "Home", role: .scrollArea, z: 0)
                for (i, item) in self.homeItems.enumerated() {
                    let y = self.top + 68 + CGFloat(i) * rowH - self.homeScroll.offset
                    guard y + rowH >= 0, y <= H else { continue }
                    let row = rect(r.minX, y, r.width, rowH)
                    let id = "homeRow:\(item)"
                    if self.pressed == id { self.box(row, alpha(self.palette.label, 0.07)) }
                    if i == 0 { self.box(rect(row.minX + 20, y, row.width - 20, 0.5), self.palette.separator) }
                    self.text("Item \(item)", x: row.minX + max(20, self.safe.leading - r.minX + 20), y: y + rowH / 2 - 10 * self.fontScale)
                    self.box(rect(row.minX + 20, y + rowH - 0.5, row.width - 20, 0.5), self.palette.separator)
                    self.hit(id, row, "Item \(item)", role: .row)
                }
                self.topFade(r, scrolled: self.homeScroll.offset)
                var x = r.minX + 20 + (r.minX < self.safe.leading ? self.safe.leading - r.minX : 0)
                if self.usesSidebar && !self.sidebarOpen || (self.usesSidebar && self.sidebar.value < 0.99) {
                    let progress = 1 - self.sidebar.value
                    self.ctx.withOpacity(Float(progress)) {
                        self.iconButton("sidebar", "sidebar.left", x: x, label: "Toggle sidebar")
                    }
                    x += 60 * progress
                }
                self.text("Home", x: x, y: self.headerCenter - 10 * self.fontScale, role: .semibold, layer: .glassChrome)
                self.hit("homeTitle", rect(x, self.top, 120, 48), "Home", role: .heading, z: 30, interactive: false)
                self.iconButton("homeAdd", "plus", x: self.right - 64, label: "Add Item")
                self.drawScrollbar(self.homeScroll, r: r)
            }
            if p > 0.001 {
                // Four non-overlapping regions surround the zoom rectangle.
                let regions = [
                    rect(r.minX, 0, r.width, zoom.minY),
                    rect(r.minX, zoom.maxY, r.width, H - zoom.maxY),
                    rect(r.minX, zoom.minY, zoom.minX - r.minX, zoom.height),
                    rect(zoom.maxX, zoom.minY, r.maxX - zoom.maxX, zoom.height)
                ]
                for region in regions where region.width > 0 && region.height > 0 {
                    clipped(region) { drawHomeList() }
                }
            } else {
                clipped(r) { drawHomeList() }
            }
        }

        if p > 0.001, let item = homeDisplayed {
            clipped(zoom) {
                ctx.withOrderedGroup(layer: .baseChrome) {
                    box(zoom, palette.background, radius: 16 * (1 - p))
                }
                ctx.withOpacity(Float(p)) {
                    hit("homeDetail", zoom, "Item \(item)", role: .group, z: 20)
                    iconButton("back", "chevron.left", x: zoom.minX + 16 + safe.leading, label: "Back", z: 35)
                    centeredText("Item \(item)", in: rect(zoom.minX + 76, top, max(0, zoom.width - 152), 48),
                                 role: .semibold, layer: .glassChrome)
                }
            }
        }
    }

    // MARK: Conversation list

    func drawList(_ r: CGRect) {
        let H = viewport.height
        box(r, palette.background)
        animationRecorder?.observe("list", r)
        hit("list", r, "Conversations", role: .list, z: 0)
        let results = searchResults()
        let sel = clamp(selection.value, 0, 1)
        let rowH: CGFloat = 76 + 44 * (fontScale - 1)
        let showingScope = !selecting && (focused == .search || !query.isEmpty || (!isSplit && compactSearchVisible))
        let compactInlineSearch = !isSplit && !selecting && focused != .search && (compactSearchVisible || !query.isEmpty)
        let scopeHeight: CGFloat = showingScope ? 56 : 0
        let contentTop = top + 68 + scopeHeight + (compactInlineSearch ? 52 : 0)
        var leading = max(r.minX, safe.leading)
        var trailing = min(r.maxX, right)
        let splitOpen = isSplit && detail.value > 0.001
        let slidingList = isSplit && (
            expansion.value > 0 || (contact.value > 0 && !(isPad && !portraitPad))
        )
        if slidingList {
            // Keep the list's content at its settled layout and move it with the list.
            let start = usesSidebar ? sidebarWidth * chatSidebarProgress : 0
            leading = r.minX + max(0, safe.leading - start)
            trailing = r.maxX - max(0, start + r.width - right)
        }

        listScroll.maximum = max(0, contentTop + CGFloat(results.count) * rowH + 120 - H)

        for (i, result) in results.enumerated() {
            let c = result.conversation
            let y = contentTop + CGFloat(i) * rowH - listScroll.offset
            guard y + rowH >= 0, y <= H else { continue }
            let row = rect(r.minX, y, r.width, rowH)
            let id = "row:\(c.id)"
            let isSelected = !selecting && isSplit && selected == c.id
            let isChecked = selecting && checked.contains(c.id)
            let swipe = swipedRow == c.id ? rowSwipe.value : 0

            if swipe < -0.5 {
                let action = rect(trailing + swipe, y, -swipe, rowH)
                box(action, palette.red)
                if -swipe > 36 {
                    symbol("trash", action.midX, action.midY, size: 20, color: rgb(0xFFFFFF))
                }
                hit("swipeDelete:\(c.id)", action, "Delete \(c.name)", z: 15)
            }

            let hidden: Bool = {
                if case .conversation(let cid) = popup { return cid == c.id }
                return false
            }()

            let drawRow = {
                let content = row.offsetBy(dx: swipe, dy: 0)
                if swipe < 0 { self.box(content, self.palette.background) }
                let compactPhone = self.viewport.width < 600
                if isSelected {
                    self.box(rect(content.minX + 20, y + 1, content.width - 40, rowH - 2), self.palette.blue, radius: 26)
                } else if isChecked {
                    if compactPhone {
                        self.box(content, self.palette.light ? rgb(0xD1D1D6) : rgb(0x3A3A3C))
                    } else {
                        let previous = i > 0 && self.checked.contains(results[i - 1].conversation.id)
                        let next = i + 1 < results.count && self.checked.contains(results[i + 1].conversation.id)
                        let bg = rect(content.minX + 20, y, content.width - 40, rowH)
                        self.box(bg, self.palette.blue, radius: 26)
                        if previous { self.box(rect(bg.minX, y, bg.width, 28), self.palette.blue) }
                        if next { self.box(rect(bg.minX, y + rowH - 28, bg.width, 28), self.palette.blue) }
                    }
                } else if self.pressed == id {
                    self.box(rect(content.minX + 20, y + 1, content.width - 40, rowH - 2), alpha(self.palette.label, 0.06), radius: 26)
                }

                if sel > 0.001 {
                    let cx = leading + swipe + 40 - 32 * (1 - sel)
                    let circle = rect(cx - 12, y + rowH / 2 - 12, 24, 24)
                    self.ctx.withOpacity(Float(sel)) {
                        if isChecked {
                            self.box(circle, compactPhone ? self.palette.blue : rgb(0xFFFFFF), radius: 12)
                            self.symbol("checkmark", circle.midX, circle.midY, size: 12,
                                        color: compactPhone ? rgb(0xFFFFFF) : self.palette.blue)
                        } else {
                            self.box(circle, .zero, radius: 12, border: self.palette.secondary, borderWidth: 1.2)
                        }
                    }
                }

                let avatarInset: CGFloat = splitOpen ? 26 : 26
                let ax = leading + swipe + avatarInset + 32 * sel
                self.avatar(ax, y + 14, 44)
                let tx = ax + 56
                let white = isSelected || (isChecked && !compactPhone)
                let maxText = max(0, trailing + swipe - 20 - tx)
                self.text(c.name, x: tx, y: y + 14, size: 17, role: .semibold,
                          color: white ? rgb(0xFFFFFF) : self.palette.label, maxWidth: maxText)
                let preview = result.preview.replacingOccurrences(of: "\n", with: " ")
                let lines = self.ctx.atlas.wrapLines(text: preview, role: .regular, sizePt: 15 * self.fontScale,
                                                     maxWidthPt: max(16, maxText), maxLines: 2)
                for (j, line) in lines.prefix(2).enumerated() {
                    self.text(line.text, x: tx, y: y + 14 + 22 * self.fontScale + CGFloat(j) * 18 * self.fontScale,
                              size: 15, color: white ? rgb(0xFFFFFF, 0.9) : self.palette.secondary, maxWidth: maxText)
                }
                if !isSelected && !isChecked {
                    let end = splitOpen ? r.maxX - 36 : r.maxX
                    self.box(rect(tx, y + rowH - 0.5, max(0, end - tx), 0.5), self.palette.separator)
                }
            }

            animationRecorder?.row(c, preview: result.preview, selected: isSelected || isChecked)
            clipped(row) {
                if !hidden { drawRow() }
            }
            hit(id, rect(row.minX, row.minY, max(0, row.width + swipe), row.height), c.name,
                role: .button, z: 10, value: result.preview, selected: isSelected || isChecked)
        }

        if results.isEmpty {
            let message = conversations.isEmpty ? "No Conversations" : "No Results"
            centeredText(message, in: rect(leading + 16, H * 0.36, max(0, trailing - leading - 32), 32), size: 22, role: .bold)
            if !conversations.isEmpty {
                centeredText("Check the spelling or try a new search.",
                             in: rect(leading + 16, H * 0.36 + 34, max(0, trailing - leading - 32), 28),
                             size: 15, color: palette.secondary)
            }
        }

        topFade(r, scrolled: listScroll.offset)

        var x = leading + 20
        if usesSidebar {
            var visibleSidebar = clamp(sidebar.value, 0, 1)
            if isPad && !portraitPad && section == .chat {
                visibleSidebar *= 1 - clamp(contact.value, 0, 1)
            }
            let hiddenAmount = 1 - visibleSidebar
            if hiddenAmount > 0.001 {
                if !movesChatSidebarButton {
                    ctx.withOpacity(Float(hiddenAmount)) {
                        iconButton("sidebar", "sidebar.left", x: x, label: "Toggle sidebar")
                    }
                }
                x += 60 * hiddenAmount
            }
            if movesChatSidebarButton {
                x = max(x, movingChatSidebarButtonX + 60)
            }
        }

        let compactFocusedSearch = !isSplit && focused == .search
        if !compactFocusedSearch {
            var actionLeft: CGFloat
            if selecting {
                if isSplit {
                    iconButton("done", "checkmark", x: trailing - 68, label: "Done", filled: true)
                    actionLeft = trailing - 68
                } else {
                    let done = pillButton("done", "Done", rightEdge: trailing - 16)
                    iconButton("trash", "trash", x: done.minX - 56, label: "Delete selected conversations", enabled: !checked.isEmpty)
                    actionLeft = done.minX - 56
                }
            } else {
                let b = pillButton("select", "Select", rightEdge: trailing - 20)
                actionLeft = b.minX
                if let recorder = animationRecorder, recorder.samplesGeometry {
                    recorder.observe("select", b)
                    let w = width("Select", 17)
                    recorder.observe("select.label", rect(b.midX - w / 2, b.midY - 10 * fontScale, w, 21 * fontScale))
                }
            }
            let titleWidth = max(0, actionLeft - x - 8)
            text("Conversations", x: x, y: headerCenter - 10 * fontScale, size: 17, role: .semibold,
                 maxWidth: titleWidth, layer: .glassChrome)
            if let recorder = animationRecorder, recorder.samplesGeometry, titleWidth > 4 {
                recorder.observe("title.list", rect(x, headerCenter - 10 * fontScale,
                                                    min(titleWidth, width("Conversations", 17, .semibold)),
                                                    21 * fontScale))
            }
            hit("listTitle", rect(x, top, max(1, actionLeft - x - 8), 48), "Conversations",
                role: .heading, z: 30, interactive: false)
        }

        if compactInlineSearch {
            drawSearch(rect(leading + 20, top + 60, max(0, trailing - leading - 40), 44))
        }

        if showingScope {
            let scopeRect = rect(leading + 20, top + 60 + (compactInlineSearch ? 52 : 0), max(0, trailing - leading - 40), 44)
            box(scopeRect, palette.light ? rgb(0xEEEEF0) : rgb(0x1C1C1E), radius: 12, layer: .glassChrome)
            for (i, s) in [SearchScope.userName, .messages].enumerated() {
                let cell = rect(scopeRect.minX + 2 + CGFloat(i) * (scopeRect.width - 4) / 2,
                                scopeRect.minY + 2, (scopeRect.width - 4) / 2, 40)
                if scope == s {
                    box(cell, palette.light ? rgb(0xFFFFFF) : rgb(0x3A3A3C), radius: 10, layer: .glassChrome)
                }
                let title = s == .userName ? "User Name" : "Messages"
                centeredText(title, in: cell, size: 15, role: scope == s ? .semibold : .regular, layer: .glassChrome)
                hit(s == .userName ? "scope:user" : "scope:messages", cell, title, role: .radioButton, z: 32, selected: scope == s)
            }
        }

        if !selecting {
            drawScrollbar(listScroll, r: r)
        }

        let searchBottom = viewport.height - bottomGap
        if selecting {
            if isSplit {
                iconButton("trash", "trash", x: trailing - 68, y: searchBottom - 24,
                           label: "Delete selected conversations", enabled: !checked.isEmpty)
            }
        } else if focused == .search && (isSplit && (selected != nil) || !isSplit) {
            // Draw the promoted search field after all panes.
            drawPromotedSearch()
        } else {
            let keyboardOffset = focused == .search ? keyboard.value : 0
            let bottom = keyboardOffset > 0 ? min(searchBottom, H - keyboardOffset - 8) : searchBottom
            var sr = rect(leading + 20, bottom - 44, max(0, trailing - leading - 40), 44)
            if focused == .search {
                let close = rect(sr.maxX - 44, sr.minY, 44, 44)
                sr.size.width -= 52
                glass(close)
                symbol("xmark", close.midX, close.midY, size: 16, layer: .glassChrome)
                hit("searchClose", close, "Close search", z: 35)
            }
            if isSplit {
                drawSearch(sr)
            }
        }
    }

    func drawPromotedSearch() {
        let H = viewport.height
        let W = viewport.width
        let bottom = keyboard.value > 0 ? H - keyboard.value - 8 : H - bottomGap
        let y: CGFloat
        let x: CGFloat
        let w: CGFloat
        if isSplit {
            w = min(W - left - safe.trailing - 40, 720)
            x = (W - w) / 2
            y = bottom - 44
        } else {
            x = left + 16
            w = right - left - 32
            y = top + 2
        }
        let target = rect(x, y, w - 52, 44)
        let p = clamp(searchFocus.value, 0, 1)
        let resting = rect(listRect.minX + 20, H - bottomGap - 44, max(0, min(listRect.maxX, right) - listRect.minX - 40), 44)
        let sr = isSplit ? rect(mix(resting.minX, target.minX, p), mix(resting.minY, target.minY, p),
                                mix(resting.width, target.width, p), 44) : target

        // Render the promoted field after leaving the list's clipping region.
        deferredPromotedSearch = { [unowned self] in
            self.drawSearch(sr, layer: .overlay, z: 60)
            let close = rect(x + w - 44, y, 44, 44)
            self.glass(close, layer: .overlay)
            self.symbol("xmark", close.midX, close.midY, size: 16, layer: .overlay)
            self.hit("searchClose", close, "Close search", z: 61)
        }
    }
}
