// covers: Sources/Cards/{CardChips,CardStore}.swift, Sources/Writing/{RichEditor,RichEditor+Cards,WrittenLine,BlockStyler,MDLayoutManager}.swift, Resources/RichText/**, NC/CardNames.swift, Sources/Common/TestHooks+CardMentions.swift
import XCTest

/// CardMentionTests on an iPhone.
final class CardMentionPhoneTests: CardMentionTests {
    override class var forPhone: Bool { true }
}
