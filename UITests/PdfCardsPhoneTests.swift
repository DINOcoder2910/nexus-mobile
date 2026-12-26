// covers: Sources/Pdf/PdfCards.swift, Sources/Pdf/PdfCardsViews.swift, Sources/Pdf/PdfSide.swift, Sources/Common/TestHooks+PdfCards.swift, NC/PdfHighlight.swift, NC/CardDrag.swift, NC/CardCalls.swift
import XCTest

/// The same on the iPhone, where Comments is a sheet over the PDF.
final class PdfCardsPhoneTests: PdfCardsPadTests {
    override class var forPhone: Bool { true }
}
