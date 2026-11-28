import Foundation
import OmniCore
import OmniModels
import Testing
@testable import GlacierWorkspace

@Test(arguments: [
    "/stance 📩 Mira: I’ll forward your reply.\nCould you review the figures?",
    "📩 Mira: I’ll forward your reply.\nCould you review the figures? /stance",
    "/offline /stance 📩 Mira: I’ll forward your reply.\nCould you review the figures?",
    "📩 Mira: I’ll forward your reply.\nCould you review the figures? /stance /offline",
])
func stancePickKeepsSourceAndAnnotationsInTheDraftMaterial(raw: String) throws {
    let source = "📩 Mira: I’ll forward your reply.\nCould you review the figures?"
    let span = OmniTextAnnotation(range: (raw as NSString).range(of: "the figures"), guidance: "Keep the scope")
    let position = StancePosition(title: "Decline the review", approach: "Avoid inventing a reason.", kind: .decline)
    let picked = OmniNativeWorkspaceController.pickedRequest(fromStanceText: raw, annotations: [span], replacement: "/email ✗")
    let pickNote = OmniNativeWorkspaceController.pickNote(for: position, drafting: true, usesV2Contract: true)
    let input = ModuleInput(canonicalText: picked.text, rawText: picked.text, payloadText: SlashTokenSyntax.payloadText(from: picked.text),
                            modes: raw.contains("/offline") ? ["/offline"] : [], markers: ["✗"])
    let draft = DraftingRequest(input: input, workflow: .email, annotations: picked.annotations + [pickNote], materialSource: "Mail")
    #expect(draft.suppliedMaterial == source)
    #expect(draft.userRequest.isEmpty)
    let draftSpan = try #require(draft.annotations.first(where: { $0.scope == "span" }))
    #expect(draftSpan.field == "supplied_material")
    #expect(draftSpan.selectedText == "the figures")
    #expect(draftSpan.range == (source as NSString).range(of: "the figures"))
    #expect(pickNote.guidance.contains("First-person statements in the received message belong to its sender."))
    #expect(!pickNote.guidance.contains(position.approach))
    #expect(picked.text.contains("/offline") == raw.contains("/offline"))
}

@Test func stanceTicksCarryExactGuidanceOnceAndRequireEvidence() {
    let raw = "Mira wrote that the report was sloppy. It was sloppy. /msg"
    let items: [StanceConsideration] = [
        .init(instruction: "Address the work without echoing the criticism", quote: "was sloppy"),
        .init(instruction: "Keep the discussion about the report", quote: "the report"),
        .init(instruction: "Mention approval from the board", quote: "the board approved"),
        .init(instruction: "Preserve the heading", quote: "Mira wrote")
    ]
    let stance = StanceResult(positions: [], considerations: items)
    let ticks = OmniNativeWorkspaceController.tickNotes(for: [0, 1, 2, 0, 9], in: stance, rawText: raw, existing: [])
    #expect(ticks.map(\.guidance) == [items[0].instruction, items[1].instruction])
    #expect(ticks.first?.isRequestScoped == true)
    #expect(ticks.last?.isRequestScoped == false)
    #expect(ticks.allSatisfy { $0.origin == .proposed })
    #expect(OmniNativeWorkspaceController.tickNotes(for: [0, 1], in: stance, rawText: raw, existing: ticks).isEmpty)

    let legacy = StanceResult(positions: [], noticed: [.init(type: "context", note: "A legacy observation")])
    let oldTicks = OmniNativeWorkspaceController.tickNotes(for: [0], in: legacy, rawText: raw, existing: [])
    #expect(oldTicks.first?.guidance == "context: A legacy observation — take this into account in the response.")
    #expect(OmniNativeWorkspaceController.linkedDraftWorkflowSelection(for: legacy, draftToken: "/msg") == nil)
    #expect(OmniNativeWorkspaceController.linkedDraftWorkflowSelection(for: stance, draftToken: nil) == nil)
}
