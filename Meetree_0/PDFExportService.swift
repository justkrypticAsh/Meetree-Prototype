import Foundation
import UIKit

enum PDFExportService {
    @MainActor
    static func renderMoMPDF(for meeting: Meeting) throws -> URL {
        let pageRect = CGRect(x: 0, y: 0, width: 612, height: 792) // US Letter
        let margin: CGFloat = 44
        let contentWidth = pageRect.width - margin * 2
        let renderer = UIGraphicsPDFRenderer(bounds: pageRect)

        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 22, weight: .bold),
            .foregroundColor: UIColor.label,
        ]
        let metaAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 11, weight: .medium),
            .foregroundColor: UIColor.secondaryLabel,
        ]
        let headingAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 13, weight: .bold),
            .foregroundColor: UIColor(red: 0.941, green: 0.392, blue: 0.353, alpha: 1.0),
        ]
        let bodyAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 11.5, weight: .regular),
            .foregroundColor: UIColor.label,
        ]

        let pdfData = renderer.pdfData { ctx in
            var y: CGFloat = margin

            func ensureSpace(_ heightNeeded: CGFloat) {
                if y + heightNeeded > pageRect.height - margin {
                    ctx.beginPage()
                    y = margin
                }
            }

            func drawBlock(_ text: String, attrs: [NSAttributedString.Key: Any], spacingAfter: CGFloat = 8) {
                let attributed = NSAttributedString(string: text, attributes: attrs)
                let rect = attributed.boundingRect(
                    with: CGSize(width: contentWidth, height: .greatestFiniteMagnitude),
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    context: nil
                )
                ensureSpace(ceil(rect.height) + spacingAfter)
                attributed.draw(in: CGRect(x: margin, y: y, width: contentWidth, height: ceil(rect.height) + 4))
                y += ceil(rect.height) + spacingAfter
            }

            ctx.beginPage()
            drawBlock(meeting.title, attrs: titleAttrs, spacingAfter: 4)
            let groupPart = meeting.group.map { "Group: \($0.name) · " } ?? ""
            drawBlock(
                "\(groupPart)\(meeting.createdAt.formatted(date: .abbreviated, time: .shortened))",
                attrs: metaAttrs,
                spacingAfter: 16
            )

            drawBlock("SUMMARY", attrs: headingAttrs, spacingAfter: 4)
            drawBlock(meeting.summary.isEmpty ? "No summary." : meeting.summary, attrs: bodyAttrs, spacingAfter: 14)

            if !meeting.keyPoints.isEmpty {
                drawBlock("KEY POINTS", attrs: headingAttrs, spacingAfter: 4)
                for kp in meeting.keyPoints {
                    drawBlock("• \(kp)", attrs: bodyAttrs, spacingAfter: 4)
                }
                y += 8
            }

            if !meeting.decisions.isEmpty {
                drawBlock("DECISIONS", attrs: headingAttrs, spacingAfter: 4)
                for d in meeting.decisions {
                    drawBlock("• \(d.text)\n  \"\(d.evidence)\"", attrs: bodyAttrs, spacingAfter: 6)
                }
                y += 8
            }

            if !meeting.openQuestions.isEmpty {
                drawBlock("OPEN QUESTIONS", attrs: headingAttrs, spacingAfter: 4)
                for q in meeting.openQuestions {
                    drawBlock("• \(q.text)", attrs: bodyAttrs, spacingAfter: 4)
                }
                y += 8
            }

            if !meeting.actionItems.isEmpty {
                drawBlock("ACTION ITEMS", attrs: headingAttrs, spacingAfter: 4)
                for a in meeting.actionItems {
                    drawBlock("[\(a.status.uppercased())] \(a.text)", attrs: bodyAttrs, spacingAfter: 4)
                }
                y += 8
            }

            if !meeting.typedNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                drawBlock("NOTES", attrs: headingAttrs, spacingAfter: 4)
                drawBlock(meeting.typedNotes, attrs: bodyAttrs, spacingAfter: 8)
            }
        }

        let safeTitle = meeting.title
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "_")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safeTitle.isEmpty ? "Meeting" : safeTitle)_MoM.pdf")
        try pdfData.write(to: url, options: .atomic)
        return url
    }
}
