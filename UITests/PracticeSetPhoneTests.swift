// covers: Sources/Study/{BankPractise,BankSetView,PracticeRun,BankTabs,BankStem,BankView,MistakesView}.swift, NC/PracticeSets.swift
import XCTest

/// PracticeSetTests on the iPhone: the letters and the green button under the thumb, the markscheme under the question, its board full
/// screen. Screenshots: "phone-practise-…", "phone-set-…".
final class PracticeSetPhoneTests: PracticeSetTests {
    override class var forPhone: Bool { true }
}
