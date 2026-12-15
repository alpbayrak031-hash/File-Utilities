import AppKit
import Combine
import PDFKit
import SwiftUI

enum AnnotationTool: String, CaseIterable, Identifiable {
    case select, editText, text, note, rectangle, ellipse, line, arrow, pen, highlight, underline, strikeout, eraser
    var id: Self { self }

    var title: String {
        switch self {
        case .select: "Select / Move"
        case .editText: "Edit Existing Text"
        case .text: "Text"
        case .note: "Sticky Note"
        case .rectangle: "Rectangle"
        case .ellipse: "Ellipse"
        case .line: "Line"
        case .arrow: "Arrow"
        case .pen: "Pen"
        case .highlight: "Highlight Text"
        case .underline: "Underline Text"
        case .strikeout: "Strike Through Text"
        case .eraser: "Eraser (click an annotation)"
        }
    }

    var icon: String {
        switch self {
        case .select: "cursorarrow"
        case .editText: "character.cursor.ibeam"
        case .text: "textformat"
        case .note: "note.text"
        case .rectangle: "rectangle"
        case .ellipse: "circle"
        case .line: "line.diagonal"
        case .arrow: "arrow.up.right"
        case .pen: "scribble"
        case .highlight: "highlighter"
        case .underline: "underline"
        case .strikeout: "strikethrough"
        case .eraser: "eraser"
        }
    }

    var isTextMarkup: Bool { [.highlight, .underline, .strikeout].contains(self) }

    /// A one-line hint shown under the toolbar while the tool is active.
    var hint: String {
        switch self {
        case .select: "Click an item to select it, drag to move it, double-click text to edit."
        case .editText: "Click a line of the document's own text to rewrite it."
        case .text: "Click where the text should start."
        case .note: "Click to drop a note."
        case .rectangle, .ellipse: "Drag to draw. Hold ⇧ to keep it square."
        case .line, .arrow: "Drag from start to end. Hold ⇧ for straight angles."
        case .pen: "Draw freehand."
        case .highlight, .underline, .strikeout: "Select text in the document to mark it."
        case .eraser: "Click anything you've added to remove it."
        }
    }
    var isDrawing: Bool { [.rectangle, .ellipse, .line, .arrow, .pen].contains(self) }
}

struct TextEditRequest: Identifiable {
    let id = UUID()
    var annotation: PDFAnnotation?
    var page: PDFPage
    var point: CGPoint
    var isNote: Bool
    var text: String
}

@MainActor
final class PDFEditorModel: ObservableObject {
    @Published var document: PDFDocument?
    @Published var fileURL: URL?
    @Published var tool: AnnotationTool = .select
    @Published var strokeColor: Color = .red
    @Published var fillEnabled = false
    @Published var fillColor: Color = .yellow.opacity(0.35)
    @Published var highlightColor: Color = .yellow
    @Published var lineWidth: Double = 3
    @Published var fontSize: Double = 18
    @Published var fontName = "Helvetica"
    @Published var showThumbnails = true
    @Published var isDirty = false
    @Published var textEdit: TextEditRequest?
    @Published var errorMessage: String?
    /// White-out boxes that sit under replacement text, so the two move and vanish together.
    var coverForText: [ObjectIdentifier: PDFAnnotation] = [:]
    /// Bumped whenever the selected annotation or its properties change, so the inspector refreshes.
    @Published var revision = 0
    @Published private(set) var selected: PDFAnnotation?

    weak var pdfView: AnnotatingPDFView?

    var title: String { fileURL?.lastPathComponent ?? "Untitled" }

    // MARK: Files

    func open(_ url: URL) {
        guard let doc = PDFDocument(url: url) else {
            errorMessage = "Couldn't open \(url.lastPathComponent)"
            return
        }
        if doc.isLocked {
            errorMessage = "\(url.lastPathComponent) is password-protected. Unlock it in Preview first."
            return
        }
        document = doc
        fileURL = url
        isDirty = false
        select(nil)
        pdfView?.undoManager?.removeAllActions()
    }

    func openPanel() {
        if let url = Panels.openFiles(types: [.pdf], folders: false, multiple: false).first { open(url) }
    }

    func save() {
        guard let document else { return }
        guard let url = fileURL else { return saveAs() }
        let temp = url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).pdf")
        guard document.write(to: temp) else {
            errorMessage = "Couldn't save the PDF"
            return
        }
        do {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: temp)
            isDirty = false
        } catch {
            try? FileManager.default.removeItem(at: temp)
            errorMessage = error.localizedDescription
        }
    }

    func saveAs() {
        guard let document else { return }
        let name = fileURL.map { "\($0.baseName) edited.pdf" } ?? "Document.pdf"
        guard let url = Panels.save(name: name, type: .pdf, directory: fileURL?.deletingLastPathComponent()) else { return }
        if document.write(to: url) {
            // Reopen from the new location so later saves go there.
            fileURL = url
            isDirty = false
        } else {
            errorMessage = "Couldn't save the PDF"
        }
    }

    func exportFlattened() {
        guard let document else { return }
        let name = fileURL.map { "\($0.baseName) flattened.pdf" } ?? "Flattened.pdf"
        guard let url = Panels.save(name: name, type: .pdf, directory: fileURL?.deletingLastPathComponent()) else { return }
        do {
            try PDFTools.flatten(document, to: url)
            Panels.reveal([url])
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: Selection & edits

    func select(_ annotation: PDFAnnotation?) {
        selected = annotation
        revision += 1
        pdfView?.refreshOverlay()
    }

    private var undo: UndoManager? { pdfView?.undoManager }

    func add(_ annotation: PDFAnnotation, to page: PDFPage, actionName: String = "Add Annotation") {
        page.addAnnotation(annotation)
        changed(page)
        undo?.registerUndo(withTarget: self) { $0.remove(annotation, from: page) }
        undo?.setActionName(actionName)
    }

    /// The white-out box underneath a replacement text box, if this is one.
    func cover(of annotation: PDFAnnotation) -> PDFAnnotation? { coverForText[ObjectIdentifier(annotation)] }

    func remove(_ annotation: PDFAnnotation, from page: PDFPage) {
        page.removeAnnotation(annotation)
        if selected === annotation { select(nil) }
        changed(page)
        undo?.registerUndo(withTarget: self) { $0.add(annotation, to: page) }
        undo?.setActionName("Delete Annotation")
    }

    func setBounds(_ annotation: PDFAnnotation, to bounds: CGRect, from old: CGRect) {
        if let cover = cover(of: annotation) {
            cover.bounds = cover.bounds.offsetBy(dx: bounds.minX - old.minX, dy: bounds.minY - old.minY)
        }
        annotation.bounds = bounds
        if let page = annotation.page { changed(page) }
        undo?.registerUndo(withTarget: self) { $0.setBounds(annotation, to: old, from: bounds) }
        undo?.setActionName("Move Annotation")
    }

    func deleteSelected() {
        guard let annotation = selected, let page = annotation.page else { return }
        remove(annotation, from: page)
    }

    func changed(_ page: PDFPage?) {
        isDirty = true
        revision += 1
        if let page { pdfView?.annotationsChanged(on: page) }
        pdfView?.refreshOverlay()
    }

    // MARK: Text

    func commitText(_ request: TextEditRequest, text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let annotation = request.annotation {
            annotation.contents = text
            if annotation.type == "FreeText" { fit(annotation) }
            changed(annotation.page)
            return
        }
        guard !trimmed.isEmpty else { return }
        let annotation: PDFAnnotation
        if request.isNote {
            annotation = PDFAnnotation(bounds: CGRect(x: request.point.x, y: request.point.y - 24, width: 24, height: 24),
                                       forType: .text, withProperties: nil)
            annotation.iconType = .comment
            annotation.color = NSColor(highlightColor)
            annotation.contents = text
        } else {
            annotation = PDFAnnotation(bounds: CGRect(x: request.point.x, y: request.point.y - 20, width: 100, height: 20),
                                       forType: .freeText, withProperties: nil)
            annotation.contents = text
            annotation.font = NSFont(name: fontName, size: fontSize) ?? .systemFont(ofSize: fontSize)
            annotation.fontColor = NSColor(strokeColor)
            annotation.color = fillEnabled ? NSColor(fillColor) : .clear
            let border = PDFBorder()
            border.lineWidth = 0
            annotation.border = border
            fit(annotation)
        }
        add(annotation, to: request.page, actionName: request.isNote ? "Add Note" : "Add Text")
        select(annotation)
    }

    /// Resizes a text box to its contents, keeping the top-left corner fixed.
    func fit(_ annotation: PDFAnnotation) {
        let font = annotation.font ?? .systemFont(ofSize: fontSize)
        let text = (annotation.contents?.isEmpty ?? true) ? " " : annotation.contents!
        let size = NSAttributedString(string: text, attributes: [.font: font])
            .boundingRect(with: CGSize(width: 600, height: 10_000), options: [.usesLineFragmentOrigin, .usesFontLeading]).size
        let top = annotation.bounds.maxY
        annotation.bounds = CGRect(x: annotation.bounds.minX, y: top - ceil(size.height) - 6,
                                   width: ceil(size.width) + 14, height: ceil(size.height) + 6)
    }

    // MARK: Inspector helpers

    func applyStroke(_ color: Color) {
        guard let a = selected else { return }
        if a.type == "FreeText" { a.fontColor = NSColor(color) } else { a.color = NSColor(color) }
        changed(a.page)
    }

    func applyFill(_ color: Color?) {
        guard let a = selected else { return }
        if a.type == "FreeText" { a.color = color.map { NSColor($0) } ?? .clear } else { a.interiorColor = color.map { NSColor($0) } }
        changed(a.page)
    }

    func applyLineWidth(_ width: Double) {
        guard let a = selected else { return }
        let border = PDFBorder()
        border.lineWidth = width
        a.border = border
        changed(a.page)
    }

    func applyFontSize(_ size: Double) {
        guard let a = selected, a.type == "FreeText" else { return }
        a.font = NSFont(name: a.font?.fontName ?? fontName, size: size) ?? .systemFont(ofSize: size)
        fit(a)
        changed(a.page)
    }

    /// Replaces a line of the document's own text with an editable copy: the original is covered
    /// with a box matching the paper, and a text box with the same wording is laid on top.
    func editExistingText(at point: CGPoint, on page: PDFPage) {
        guard let selection = page.selectionForLine(at: point),
              let text = selection.string, !text.trimmingCharacters(in: .whitespaces).isEmpty else {
            errorMessage = "No text there. This works on the document's own text — click directly on a line."
            return
        }
        let bounds = selection.bounds(for: page)
        guard bounds.width > 1, bounds.height > 1 else { return }

        var font = NSFont.systemFont(ofSize: bounds.height * 0.8)
        var color = NSColor.black
        if let attributes = selection.attributedString?.attributes(at: 0, effectiveRange: nil) {
            if let f = attributes[.font] as? NSFont { font = f }
            if let c = attributes[.foregroundColor] as? NSColor { color = c }
        }
        let paper = paperColor(around: bounds, on: page)

        // Cover first so it sits underneath, then the replacement text.
        let cover = PDFAnnotation(bounds: bounds.insetBy(dx: -2, dy: -2), forType: .square, withProperties: nil)
        cover.color = .clear
        cover.interiorColor = paper
        let noBorder = PDFBorder()
        noBorder.lineWidth = 0
        cover.border = noBorder

        let replacement = PDFAnnotation(bounds: bounds.insetBy(dx: -3, dy: -3), forType: .freeText, withProperties: nil)
        replacement.contents = text
        replacement.font = font
        replacement.fontColor = color
        replacement.color = .clear
        replacement.border = noBorder
        replacement.alignment = .left

        undo?.beginUndoGrouping()
        add(cover, to: page, actionName: "Edit Text")
        add(replacement, to: page, actionName: "Edit Text")
        undo?.endUndoGrouping()
        coverForText[ObjectIdentifier(replacement)] = cover
        select(replacement)
        textEdit = TextEditRequest(annotation: replacement, page: page, point: bounds.origin, isNote: false, text: text)
    }

    /// Samples the page just outside a line of text to find the colour behind it.
    private func paperColor(around bounds: CGRect, on page: PDFPage) -> NSColor {
        let strip = CGRect(x: bounds.minX, y: bounds.maxY + 1, width: max(bounds.width, 4), height: 3)
        guard let image = PDFTools.render(page, dpi: 72) else { return .white }
        let scale = CGFloat(image.width) / PDFTools.displaySize(of: page).width
        let rect = CGRect(x: strip.minX * scale,
                          y: (PDFTools.displaySize(of: page).height - strip.maxY) * scale,
                          width: max(1, strip.width * scale), height: max(1, strip.height * scale))
        guard let cropped = image.cropping(to: rect.integral) else { return .white }
        let rep = NSBitmapImageRep(cgImage: cropped)
        var counts: [String: (NSColor, Int)] = [:]
        for x in stride(from: 0, to: rep.pixelsWide, by: max(1, rep.pixelsWide / 12)) {
            for y in 0..<rep.pixelsHigh {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                let key = String(format: "%.1f-%.1f-%.1f", c.redComponent, c.greenComponent, c.blueComponent)
                counts[key, default: (c, 0)].1 += 1
            }
        }
        return counts.values.max { $0.1 < $1.1 }?.0 ?? .white
    }

    // MARK: Finding text

    @Published var findText = "" {
        didSet { if findText != oldValue { findMatches() } }
    }
    @Published var matchCount = 0
    @Published var matchIndex = 0
    private var matches: [PDFSelection] = []

    func findMatches() {
        guard let document, !findText.isEmpty else {
            matches = []; matchCount = 0; matchIndex = 0
            pdfView?.highlightedSelections = nil
            pdfView?.clearSelection()
            return
        }
        matches = document.findString(findText, withOptions: [.caseInsensitive])
        matchCount = matches.count
        matchIndex = matches.isEmpty ? 0 : 1
        for match in matches { match.color = .systemYellow }
        pdfView?.highlightedSelections = matches.isEmpty ? nil : matches
        showMatch()
    }

    func stepMatch(_ delta: Int) {
        guard !matches.isEmpty else { return }
        matchIndex = ((matchIndex - 1 + delta) % matches.count + matches.count) % matches.count + 1
        showMatch()
    }

    private func showMatch() {
        guard matchIndex > 0, matchIndex <= matches.count, let view = pdfView else { return }
        let match = matches[matchIndex - 1]
        view.setCurrentSelection(match, animate: true)
        view.scrollSelectionToVisible(nil)
    }

    // MARK: Pages & zoom

    var pageCount: Int { document?.pageCount ?? 0 }
    var currentPage: Int {
        guard let view = pdfView, let page = view.currentPage, let document else { return 0 }
        return document.index(for: page) + 1
    }

    func goToPage(_ number: Int) {
        guard let document, let page = document.page(at: max(0, min(document.pageCount - 1, number - 1))) else { return }
        pdfView?.go(to: page)
        revision += 1
    }

    func zoom(_ factor: CGFloat) {
        guard let view = pdfView else { return }
        view.autoScales = false
        view.scaleFactor = min(max(view.scaleFactor * factor, 0.1), 8)
        revision += 1
    }

    func zoomToFit() {
        pdfView?.autoScales = true
        revision += 1
    }

    var zoomPercent: Int { Int(((pdfView?.scaleFactor ?? 1) * 100).rounded()) }

    func duplicateSelected() {
        guard let annotation = selected, let page = annotation.page,
              let copy = copyOf(annotation) else { return }
        copy.bounds = annotation.bounds.offsetBy(dx: 12, dy: -12)
        add(copy, to: page, actionName: "Duplicate")
        select(copy)
    }

    private func copyOf(_ annotation: PDFAnnotation) -> PDFAnnotation? {
        guard let type = annotation.type else { return nil }
        let copy = PDFAnnotation(bounds: annotation.bounds, forType: PDFAnnotationSubtype(rawValue: "/" + type), withProperties: nil)
        copy.color = annotation.color
        copy.interiorColor = annotation.interiorColor
        copy.border = annotation.border
        copy.contents = annotation.contents
        copy.font = annotation.font
        copy.fontColor = annotation.fontColor
        copy.startPoint = annotation.startPoint
        copy.endPoint = annotation.endPoint
        copy.startLineStyle = annotation.startLineStyle
        copy.endLineStyle = annotation.endLineStyle
        copy.quadrilateralPoints = annotation.quadrilateralPoints
        if let paths = annotation.paths { for path in paths { copy.add(path) } }
        return copy
    }

    func applyFontName(_ name: String) {
        guard let a = selected, a.type == "FreeText" else { return }
        a.font = NSFont(name: name, size: a.font?.pointSize ?? CGFloat(fontSize)) ?? a.font
        fit(a)
        changed(a.page)
    }

    func editSelectedText() {
        guard let a = selected, let page = a.page, a.type == "FreeText" || a.type == "Text" else { return }
        textEdit = TextEditRequest(annotation: a, page: page, point: a.bounds.origin, isNote: a.type == "Text", text: a.contents ?? "")
    }
}

// MARK: - PDF view with drawing tools

final class AnnotatingPDFView: PDFView {
    weak var model: PDFEditorModel?
    private let overlay = OverlayView()
    private var observers: [NSObjectProtocol] = []
    private var observingScroll = false

    private var dragPage: PDFPage?
    private var dragStart = CGPoint.zero
    private var dragCurrent = CGPoint.zero
    private var inkPoints: [CGPoint] = []
    private var moving: PDFAnnotation?
    private var moveOrigin = CGRect.zero
    private var moveStart = CGPoint.zero

    override init(frame: NSRect) {
        super.init(frame: frame)
        overlay.host = self
        overlay.frame = bounds
        overlay.autoresizingMask = [.width, .height]
        addSubview(overlay)
        for name in [Notification.Name.PDFViewScaleChanged, .PDFViewPageChanged, .PDFViewDocumentChanged, .PDFViewDisplayModeChanged] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: self, queue: .main) { [weak self] _ in
                self?.refreshOverlay()
            })
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    override func layout() {
        super.layout()
        if subviews.last !== overlay { addSubview(overlay, positioned: .above, relativeTo: nil) }
        overlay.frame = bounds
        if !observingScroll, let clip = documentView?.enclosingScrollView?.contentView {
            observingScroll = true
            clip.postsBoundsChangedNotifications = true
            observers.append(NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: clip, queue: .main) { [weak self] _ in
                self?.refreshOverlay()
            })
        }
    }

    func refreshOverlay() { overlay.needsDisplay = true }

    override var acceptsFirstResponder: Bool { true }

    // MARK: Mouse

    private func pageAndPoint(_ event: NSEvent) -> (PDFPage, CGPoint)? {
        let viewPoint = convert(event.locationInWindow, from: nil)
        guard let page = page(for: viewPoint, nearest: true) else { return nil }
        return (page, convert(viewPoint, to: page))
    }

    private func hitAnnotation(_ page: PDFPage, _ point: CGPoint) -> PDFAnnotation? {
        page.annotations.reversed().first { $0.type != "Widget" && $0.type != "Popup" && $0.bounds.insetBy(dx: -3, dy: -3).contains(point) }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard let model, document != nil, let (page, point) = pageAndPoint(event) else { return super.mouseDown(with: event) }
        switch model.tool {
        case .select:
            if let annotation = hitAnnotation(page, point) {
                model.select(annotation)
                if event.clickCount == 2 { model.editSelectedText(); return }
                moving = annotation
                moveOrigin = annotation.bounds
                moveStart = point
                dragPage = page
            } else {
                model.select(nil)
                super.mouseDown(with: event)
            }
        case .highlight, .underline, .strikeout:
            super.mouseDown(with: event)
        case .eraser:
            if let annotation = hitAnnotation(page, point) { model.remove(annotation, from: page) }
        case .editText:
            // An earlier replacement is edited again rather than stacked on top of itself.
            if let annotation = hitAnnotation(page, point), annotation.type == "FreeText" {
                model.select(annotation)
                model.editSelectedText()
            } else {
                model.editExistingText(at: point, on: page)
            }
        case .text, .note:
            if let annotation = hitAnnotation(page, point), annotation.type == "FreeText" || annotation.type == "Text" {
                model.select(annotation)
                model.editSelectedText()
            } else {
                model.textEdit = TextEditRequest(annotation: nil, page: page, point: point, isNote: model.tool == .note, text: "")
            }
        case .rectangle, .ellipse, .line, .arrow, .pen:
            dragPage = page
            dragStart = point
            dragCurrent = point
            inkPoints = [point]
            refreshOverlay()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let model else { return super.mouseDragged(with: event) }
        if model.tool == .select {
            guard let annotation = moving, let page = dragPage else { return super.mouseDragged(with: event) }
            let point = convert(convert(event.locationInWindow, from: nil), to: page)
            annotation.bounds = moveOrigin.offsetBy(dx: point.x - moveStart.x, dy: point.y - moveStart.y)
            annotationsChanged(on: page)
            refreshOverlay()
            return
        }
        guard model.tool.isDrawing, let page = dragPage else { return super.mouseDragged(with: event) }
        var point = convert(convert(event.locationInWindow, from: nil), to: page)
        if event.modifierFlags.contains(.shift) { point = constrained(point) }
        dragCurrent = point
        if model.tool == .pen { inkPoints.append(point) }
        refreshOverlay()
    }

    override func mouseUp(with event: NSEvent) {
        guard let model else { return super.mouseUp(with: event) }
        switch model.tool {
        case .select:
            if let annotation = moving {
                if annotation.bounds != moveOrigin { model.setBounds(annotation, to: annotation.bounds, from: moveOrigin) }
                moving = nil
                dragPage = nil
            } else {
                super.mouseUp(with: event)
            }
        case .highlight, .underline, .strikeout:
            super.mouseUp(with: event)
            addTextMarkup(model)
        case .rectangle, .ellipse, .line, .arrow, .pen:
            if let page = dragPage, let annotation = makeShape(model) {
                model.add(annotation, to: page, actionName: "Add \(model.tool.title)")
            }
            dragPage = nil
            inkPoints = []
            refreshOverlay()
        default:
            super.mouseUp(with: event)
        }
    }

    override func keyDown(with event: NSEvent) {
        guard let model else { return super.keyDown(with: event) }
        if event.keyCode == 51 || event.keyCode == 117, model.selected != nil {
            model.deleteSelected()
        } else if event.keyCode == 53 {
            model.select(nil)
        } else {
            super.keyDown(with: event)
        }
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        guard let tool = model?.tool else { return }
        if tool.isDrawing { addCursorRect(bounds, cursor: .crosshair) }
        if tool == .text || tool == .editText { addCursorRect(bounds, cursor: .iBeam) }
        if tool == .note || tool == .eraser { addCursorRect(bounds, cursor: .pointingHand) }
    }

    private func constrained(_ point: CGPoint) -> CGPoint {
        let dx = point.x - dragStart.x, dy = point.y - dragStart.y
        switch model?.tool {
        case .rectangle, .ellipse:
            let side = max(abs(dx), abs(dy))
            return CGPoint(x: dragStart.x + (dx < 0 ? -side : side), y: dragStart.y + (dy < 0 ? -side : side))
        case .line, .arrow:
            let angle = (atan2(dy, dx) / (.pi / 4)).rounded() * (.pi / 4)
            let length = hypot(dx, dy)
            return CGPoint(x: dragStart.x + cos(angle) * length, y: dragStart.y + sin(angle) * length)
        default:
            return point
        }
    }

    // MARK: Building annotations

    private func makeShape(_ model: PDFEditorModel) -> PDFAnnotation? {
        let width = CGFloat(model.lineWidth)
        let rect = CGRect(x: min(dragStart.x, dragCurrent.x), y: min(dragStart.y, dragCurrent.y),
                          width: abs(dragCurrent.x - dragStart.x), height: abs(dragCurrent.y - dragStart.y))
        let border = PDFBorder()
        border.lineWidth = width
        let stroke = NSColor(model.strokeColor)

        switch model.tool {
        case .rectangle, .ellipse:
            guard rect.width > 3, rect.height > 3 else { return nil }
            let a = PDFAnnotation(bounds: rect.insetBy(dx: -width / 2, dy: -width / 2),
                                  forType: model.tool == .rectangle ? .square : .circle, withProperties: nil)
            a.color = stroke
            a.interiorColor = model.fillEnabled ? NSColor(model.fillColor) : nil
            a.border = border
            return a
        case .line, .arrow:
            guard hypot(rect.width, rect.height) > 4 else { return nil }
            let padded = rect.insetBy(dx: -(width * 4 + 6), dy: -(width * 4 + 6))
            let a = PDFAnnotation(bounds: padded, forType: .line, withProperties: nil)
            a.startPoint = CGPoint(x: dragStart.x - padded.minX, y: dragStart.y - padded.minY)
            a.endPoint = CGPoint(x: dragCurrent.x - padded.minX, y: dragCurrent.y - padded.minY)
            a.startLineStyle = .none
            a.endLineStyle = model.tool == .arrow ? .closedArrow : .none
            a.color = stroke
            a.interiorColor = stroke
            a.border = border
            return a
        case .pen:
            guard inkPoints.count > 1 else { return nil }
            let xs = inkPoints.map(\.x), ys = inkPoints.map(\.y)
            let box = CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
                .insetBy(dx: -width * 2, dy: -width * 2)
            let path = NSBezierPath()
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.move(to: CGPoint(x: inkPoints[0].x - box.minX, y: inkPoints[0].y - box.minY))
            for p in inkPoints.dropFirst() { path.line(to: CGPoint(x: p.x - box.minX, y: p.y - box.minY)) }
            let a = PDFAnnotation(bounds: box, forType: .ink, withProperties: nil)
            a.add(path)
            a.color = stroke
            a.border = border
            return a
        default:
            return nil
        }
    }

    func addTextMarkup(_ model: PDFEditorModel) {
        guard let selection = currentSelection, !(selection.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let subtype: PDFAnnotationSubtype = model.tool == .highlight ? .highlight : (model.tool == .underline ? .underline : .strikeOut)
        let color = model.tool == .highlight ? NSColor(model.highlightColor).withAlphaComponent(0.45) : NSColor(model.strokeColor)
        var added: [(PDFAnnotation, PDFPage)] = []
        for line in selection.selectionsByLine() {
            for page in line.pages {
                let b = line.bounds(for: page)
                guard b.width > 0, b.height > 0 else { continue }
                let a = PDFAnnotation(bounds: b, forType: subtype, withProperties: nil)
                a.color = color
                a.quadrilateralPoints = [
                    NSValue(point: CGPoint(x: 0, y: b.height)), NSValue(point: CGPoint(x: b.width, y: b.height)),
                    NSValue(point: .zero), NSValue(point: CGPoint(x: b.width, y: 0)),
                ]
                added.append((a, page))
            }
        }
        undoManager?.beginUndoGrouping()
        for (a, page) in added { model.add(a, to: page, actionName: model.tool.title) }
        undoManager?.endUndoGrouping()
        clearSelection()
    }

    // MARK: Overlay drawing

    fileprivate func drawOverlay(in view: NSView) {
        guard let model else { return }
        func toOverlay(_ rect: CGRect, _ page: PDFPage) -> CGRect { view.convert(convert(rect, from: page), from: self) }
        func toOverlay(_ point: CGPoint, _ page: PDFPage) -> CGPoint { view.convert(convert(point, from: page), from: self) }

        if let annotation = model.selected, let page = annotation.page, page.document === document {
            let rect = toOverlay(annotation.bounds, page).insetBy(dx: -3, dy: -3)
            let path = NSBezierPath(rect: rect)
            path.lineWidth = 1.5
            path.setLineDash([5, 3], count: 2, phase: 0)
            NSColor.controlAccentColor.setStroke()
            path.stroke()
        }

        guard let page = dragPage, model.tool.isDrawing else { return }
        let scale = scaleFactor
        let path = NSBezierPath()
        path.lineWidth = CGFloat(model.lineWidth) * scale
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        let a = toOverlay(dragStart, page), b = toOverlay(dragCurrent, page)
        let rect = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
        switch model.tool {
        case .rectangle: path.appendRect(rect)
        case .ellipse: path.appendOval(in: rect)
        case .line, .arrow:
            path.move(to: a)
            path.line(to: b)
            if model.tool == .arrow {
                let angle = atan2(b.y - a.y, b.x - a.x), size = max(10, path.lineWidth * 4)
                path.move(to: b)
                path.line(to: CGPoint(x: b.x - size * cos(angle - .pi / 7), y: b.y - size * sin(angle - .pi / 7)))
                path.move(to: b)
                path.line(to: CGPoint(x: b.x - size * cos(angle + .pi / 7), y: b.y - size * sin(angle + .pi / 7)))
            }
        case .pen:
            if let first = inkPoints.first {
                path.move(to: toOverlay(first, page))
                for p in inkPoints.dropFirst() { path.line(to: toOverlay(p, page)) }
            }
        default: break
        }
        if model.fillEnabled, model.tool == .rectangle || model.tool == .ellipse {
            NSColor(model.fillColor).setFill()
            path.fill()
        }
        NSColor(model.strokeColor).setStroke()
        path.stroke()
    }

    private final class OverlayView: NSView {
        weak var host: AnnotatingPDFView?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func draw(_ dirtyRect: NSRect) { host?.drawOverlay(in: self) }
    }
}

// MARK: - SwiftUI wrapper

struct PDFKitEditor: NSViewRepresentable {
    let model: PDFEditorModel

    final class Coordinator {
        var thumbWidth: NSLayoutConstraint?
        var thumbnails: PDFThumbnailView?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        let pdfView = AnnotatingPDFView(frame: .zero)
        pdfView.model = model
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displaysPageBreaks = true
        pdfView.backgroundColor = .underPageBackgroundColor
        pdfView.document = model.document
        model.pdfView = pdfView

        let thumbnails = PDFThumbnailView()
        thumbnails.pdfView = pdfView
        thumbnails.thumbnailSize = NSSize(width: 96, height: 128)
        thumbnails.backgroundColor = .windowBackgroundColor

        for view in [thumbnails, pdfView] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(view)
        }
        let width = thumbnails.widthAnchor.constraint(equalToConstant: model.showThumbnails ? 130 : 0)
        NSLayoutConstraint.activate([
            thumbnails.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            thumbnails.topAnchor.constraint(equalTo: container.topAnchor),
            thumbnails.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            width,
            pdfView.leadingAnchor.constraint(equalTo: thumbnails.trailingAnchor),
            pdfView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            pdfView.topAnchor.constraint(equalTo: container.topAnchor),
            pdfView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        context.coordinator.thumbWidth = width
        context.coordinator.thumbnails = thumbnails
        return container
    }

    func updateNSView(_ view: NSView, context: Context) {
        guard let pdfView = model.pdfView else { return }
        if pdfView.document !== model.document { pdfView.document = model.document }
        context.coordinator.thumbWidth?.constant = model.showThumbnails ? 130 : 0
        context.coordinator.thumbnails?.isHidden = !model.showThumbnails
        _ = model.tool
        pdfView.window?.invalidateCursorRects(for: pdfView)
    }
}
