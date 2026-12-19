import AnkiKit
import Testing
@testable import DecksFeature

struct SearchPickerTests {
    private let tags = [
        "Marrow_ED8::Medicine::Endocrinology::18_Thyrotoxicosis_and_thyroiditis",
        "Marrow_ED8::Medicine::Endocrinology::02_Physiology_of_adrenal_cortex",
        "Marrow_ED8::Medicine::Cardiology::04_Valvular_heart_disease",
        "PYQ::NEET_PG::2022",
        "PYQ::not_in_notes",
    ]

    @Test func tagsFoldIntoSubjectSystemChapterTree() throws {
        let tree = SearchPicker.tagTree(tags)
        #expect(tree.map(\.title) == ["Marrow ED8", "PYQ"])
        let medicine = try #require(tree[0].children?.first)
        #expect(medicine.title == "Medicine")
        #expect(medicine.children?.map(\.title) == ["Cardiology", "Endocrinology"])
        let endo = try #require(medicine.children?.last)
        #expect(endo.path == "Marrow_ED8::Medicine::Endocrinology")
        // Numeric-aware ordering keeps chapters in book order.
        #expect(endo.children?.map(\.title) == ["02 Physiology of adrenal cortex", "18 Thyrotoxicosis and thyroiditis"])
        #expect(endo.children?.first?.children == nil, "leaves have no disclosure arrow")
    }

    @Test func queryOrsIncludesAndNegatesExcludes() throws {
        let tree = SearchPicker.tagTree(tags)
        let endo = try #require(tree[0].children?[0].children?[1])
        let pyq2022 = try #require(tree[1].children?.first?.children?.first)
        let notInNotes = try #require(tree[1].children?.last)
        let query = SearchPicker.query([endo: .include, pyq2022: .include, notInNotes: .exclude])
        #expect(query == "(tag:Marrow_ED8::Medicine::Endocrinology OR tag:PYQ::NEET_PG::2022) -tag:PYQ::not_in_notes")
        #expect(SearchPicker.query([endo: .include]) == "tag:Marrow_ED8::Medicine::Endocrinology")
    }

    @Test func decksSkipFilteredAndUseQuotedDeckTerms() {
        let tree = SearchPicker.deckTree([
            DeckTreeNode(id: DeckID(1), name: "MangoMedic", fullName: "MangoMedic", children: [
                DeckTreeNode(id: DeckID(2), name: "10 Endocrinology", fullName: "MangoMedic::10 Endocrinology"),
            ]),
            DeckTreeNode(id: DeckID(3), name: "Cram", fullName: "Cram", isFiltered: true),
        ])
        #expect(tree.count == 1)
        let endo = tree[0].children?.first
        #expect(endo?.searchTerm == "deck:\"MangoMedic::10 Endocrinology\"")
    }

    @Test func suggestedNameDropsNumbering() throws {
        let tree = SearchPicker.tagTree(tags)
        let thyro = try #require(tree[0].children?[0].children?[1].children?.last)
        #expect(SearchPicker.suggestedName([thyro: .include]) == "Thyrotoxicosis and thyroiditis")
        #expect(SearchPicker.suggestedName([thyro: .exclude]) == nil)
    }

    @Test func searchFindsNestedNodesByTitleOrPath() {
        let hits = SearchPicker.matches("thyro", in: SearchPicker.tagTree(tags))
        #expect(hits.map(\.title) == ["18 Thyrotoxicosis and thyroiditis"])
    }

    @Test func tagsWithSpacesAreQuoted() {
        #expect(SearchPicker.tagTerm("a b") == "\"tag:a b\"")
        #expect(SearchPicker.tagTerm("plain::tag") == "tag:plain::tag")
    }

    @Test func stateNodesIncludeAllCardStates() {
        #expect(SearchPicker.stateNodes.map(\.path) == [
            "is:due",
            "is:new",
            "is:learn",
            "is:review",
            "is:suspended",
            "is:buried",
            "is:leech",
            "tag:marked",
        ])
        #expect(SearchPicker.stateNodes.allSatisfy { $0.kind == .state && $0.systemImage != nil })
    }

    @Test func queryAndsStatesWithTagsAndNegatesExcludes() throws {
        let tree = SearchPicker.tagTree(tags)
        let endo = try #require(tree[0].children?[0].children?[1])
        let pyq2022 = try #require(tree[1].children?.first?.children?.first)
        let stateNew = try #require(SearchPicker.stateNodes.first { $0.path == "is:new" })
        let stateDue = try #require(SearchPicker.stateNodes.first { $0.path == "is:due" })
        let stateSuspended = try #require(SearchPicker.stateNodes.first { $0.path == "is:suspended" })

        #expect(SearchPicker.query([stateNew: .include, endo: .include, pyq2022: .include])
            == "is:new (tag:Marrow_ED8::Medicine::Endocrinology OR tag:PYQ::NEET_PG::2022)")
        #expect(SearchPicker.query([stateDue: .include, stateNew: .include, endo: .include])
            == "(is:due OR is:new) tag:Marrow_ED8::Medicine::Endocrinology")
        #expect(SearchPicker.query([endo: .include, stateSuspended: .exclude])
            == "tag:Marrow_ED8::Medicine::Endocrinology -is:suspended")
    }

    @Test func parseRecognizesExistingTagsDecksAndStates() throws {
        let tagTree = SearchPicker.tagTree(tags + ["Topic With Spaces"])
        let deckTree = SearchPicker.deckTree([
            DeckTreeNode(id: DeckID(1), name: "MangoMedic", fullName: "MangoMedic", children: [
                DeckTreeNode(id: DeckID(2), name: "10 Endocrinology", fullName: "MangoMedic::10 Endocrinology"),
            ]),
        ])
        let endo = try #require(tagTree[0].children?[0].children?[1])
        let spaced = try #require(tagTree.first { $0.path == "Topic With Spaces" })
        let notInNotes = try #require(tagTree.first { $0.path == "PYQ" }?.children?.last)
        let deckEndo = try #require(deckTree[0].children?.first)
        let stateNew = try #require(SearchPicker.stateNodes.first { $0.path == "is:new" })
        let stateSuspended = try #require(SearchPicker.stateNodes.first { $0.path == "is:suspended" })
        let stateMarked = try #require(SearchPicker.stateNodes.first { $0.path == "tag:marked" })

        let parsed = SearchPicker.parse(
            #"is:new (tag:Marrow_ED8::Medicine::Endocrinology OR "tag:Topic With Spaces") deck:"MangoMedic::10 Endocrinology" -tag:PYQ::not_in_notes -is:suspended tag:marked"#,
            tags: tagTree,
            decks: deckTree
        )

        #expect(parsed.remainder == "")
        #expect(parsed.selection == [
            stateNew: .include,
            endo: .include,
            spaced: .include,
            deckEndo: .include,
            notInNotes: .exclude,
            stateSuspended: .exclude,
            stateMarked: .include,
        ])
    }

    @Test func parsePreservesUnmatchedTokensAndCleansDanglingSyntax() throws {
        let tagTree = SearchPicker.tagTree(tags)
        let parsed = SearchPicker.parse(
            "is:new\n(tag:PYQ::NEET_PG::2022 OR tag:PYQ::not_in_notes OR",
            tags: tagTree,
            decks: []
        )
        #expect(parsed.selection.count == 3)
        #expect(parsed.remainder == "")

        let withCustom = SearchPicker.parse(
            "(tag:PYQ::NEET_PG::2022 OR rated:7) prop:d>0.7 flag:1 tag:PYQ::*",
            tags: tagTree,
            decks: []
        )
        #expect(withCustom.selection.count == 1)
        #expect(withCustom.remainder == "rated:7 prop:d>0.7 flag:1 tag:PYQ::*")

        let unmatchedParen = SearchPicker.parse(
            "tag:PYQ::NEET_PG::2022 ) OR rated:7",
            tags: tagTree,
            decks: []
        )
        #expect(unmatchedParen.selection.count == 1)
        #expect(unmatchedParen.remainder == "rated:7")
    }

    @Test func combineRoundTripsEditsAndPreservesRemainder() throws {
        let tagTree = SearchPicker.tagTree(tags)
        let pyq2022 = try #require(tagTree[1].children?.first?.children?.first)
        let notInNotes = try #require(tagTree[1].children?.last)

        let parsed = SearchPicker.parse("tag:PYQ::NEET_PG::2022 rated:7", tags: tagTree, decks: [])
        var edited = parsed.selection
        edited[pyq2022] = .exclude
        edited[notInNotes] = .include
        #expect(SearchPicker.combine(selection: edited, remainder: parsed.remainder)
            == "tag:PYQ::not_in_notes -tag:PYQ::NEET_PG::2022 rated:7")

        edited.removeAll()
        #expect(SearchPicker.combine(selection: edited, remainder: parsed.remainder) == "rated:7")
    }

    @Test func selectedDescendantCountAndSuggestedNamePreferNonStates() throws {
        let tagTree = SearchPicker.tagTree(tags)
        let marrow = tagTree[0]
        let thyro = try #require(marrow.children?[0].children?[1].children?.last)
        let stateNew = try #require(SearchPicker.stateNodes.first { $0.path == "is:new" })

        #expect(SearchPicker.selectedDescendantCount(in: marrow, selection: [thyro: .include]) == 1)
        #expect(SearchPicker.selectedDescendantCount(in: marrow, selection: [marrow: .include]) == 0)
        let counts = SearchPicker.selectedDescendantCounts(for: [thyro: .include, stateNew: .include])
        #expect(counts[marrow.id] == 1)
        #expect(counts[thyro.id] == nil)
        #expect(counts[stateNew.id] == nil)
        #expect(SearchPicker.suggestedName([stateNew: .include, thyro: .include]) == "Thyrotoxicosis and thyroiditis")
        #expect(SearchPicker.suggestedName([stateNew: .include]) == "New")
    }
}
