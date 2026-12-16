import Testing
@testable import NextBag

struct SetKindTests {
  @Test func newSetsAreProjects() {
    #expect(LegoSet(setNumber: "21324", name: "123 Sesame Street", theme: "Ideas").kind == .project)
  }

  @Test func switchingKindsKeepsTheRebuildProgress() {
    let set = LegoSet(setNumber: "76994", name: "Green Hill Zone", theme: "Sonic the Hedgehog", buildProgress: 0.4)

    set.kind = .built
    #expect(set.kindRawValue == "built")
    #expect(set.buildProgress == 0.4)

    set.kind = .project
    #expect(set.buildProgress == 0.4)
  }

  @Test func unknownStoredTextReadsAsAProject() {
    #expect(SetKind(storedValue: "forParts") == .project)
    #expect(SetKind(storedValue: "built") == .built)
  }

  @Test func filterTitlesAndMatches() {
    #expect(SetKindFilter.project.title == "Project Sets")
    #expect(SetKindFilter.built.title == "Built Sets")
    #expect(SetKindFilter.all.includes(.built))
    #expect(!SetKindFilter.project.includes(.built))
    #expect(SetKindFilter.built.includes(.built))
  }
}
