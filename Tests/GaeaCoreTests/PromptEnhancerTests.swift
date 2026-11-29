import GaeaProtocol
import PixelAgencyNormalizer
import Testing
@testable import GaeaCore

/// Gaea's copy of prompt-enhance-kit's decision (`PromptEnhancer.decision`, 0.8.0), over the facts a plugin lists: the
/// cases the kit's own tests pin.
@Suite struct PromptEnhancerTests {
    static func facts(_ policy: PluginManifest.PromptProfile.Policy, words: Int? = 60, structured: Bool = false) -> PluginManifest.PromptProfile {
        PluginManifest.PromptProfile(id: "p", version: 1, title: "P", models: ["m"], policy: policy, tasks: ["textToImage"],
                                     structured: false, suggestsSize: false, laysOutCanvas: false, large: false,
                                     passThroughStructured: structured, detailedAtWords: words)
    }

    @Test func autoFollowsThePolicyAndTheDetailedLength() {
        let short = "a fox in the snow"
        let long = Array(repeating: "word", count: 60).joined(separator: " ")
        #expect(GaeaPromptEnhancer.decision(short, facts: Self.facts(.recommended), task: .textToImage, always: false) == nil)
        #expect(GaeaPromptEnhancer.decision(long, facts: Self.facts(.recommended), task: .textToImage, always: false) == .passedThrough)
        #expect(GaeaPromptEnhancer.decision(short, facts: Self.facts(.optional), task: .textToImage, always: false) == .notRecommended)
        #expect(GaeaPromptEnhancer.decision(long, facts: Self.facts(.required), task: .textToImage, always: false) == nil)
    }

    @Test func alwaysStillRespectsTasksVisionAndStructuredPrompts() {
        #expect(GaeaPromptEnhancer.decision("x", facts: Self.facts(.optional), task: .textToImage, always: true) == nil)
        #expect(GaeaPromptEnhancer.decision("x", facts: Self.facts(.optional), task: .imageEdit, always: true) == .noInstruction)
        let json = #"{"subjects": []}"#
        #expect(GaeaPromptEnhancer.decision(json, facts: Self.facts(.recommended, structured: true), task: .textToImage,
                                            always: true) == .passedThrough)
        #expect(GaeaPromptEnhancer.decision(json, facts: Self.facts(.recommended), task: .textToImage, always: true) == nil)
    }

    /// An edit goes as typed unless the profile rewrites it from the words alone (Fibo 2.0's `text_only_tasks`).
    @Test func anEditRunsOnlyWhereTheProfileRewritesItFromTheWords() {
        var fibo = Self.facts(.recommended, words: nil, structured: true)
        fibo.tasks = ["imageEdit", "textToImage"]
        #expect(GaeaPromptEnhancer.decision("make the sky red", facts: fibo, task: .imageEdit, always: false) == .needsVision)
        #expect(GaeaPromptEnhancer.decision("make the sky red", facts: fibo, task: .imageEdit, always: true) == .needsVision)
        fibo.textOnlyTasks = ["imageEdit"]
        #expect(GaeaPromptEnhancer.decision("make the sky red", facts: fibo, task: .imageEdit, always: false) == nil)
        #expect(GaeaPromptEnhancer.decision("make the sky red", facts: fibo, task: .textToImage, always: false) == nil)
        // An instruction that is already JSON still goes as typed, and a task the profile lacks is still no instruction.
        #expect(GaeaPromptEnhancer.decision(#"{"edit_instruction": "Make the sky red."}"#, facts: fibo, task: .imageEdit,
                                            always: true) == .passedThrough)
        var generateOnly = fibo
        generateOnly.tasks = ["textToImage"]
        #expect(GaeaPromptEnhancer.decision("make the sky red", facts: generateOnly, task: .imageEdit, always: true) == .noInstruction)
    }

    /// pixel-agency-normalizer 0.5.0 asks the enhancer whether a profile rewrites edits at all, with a probe: the text
    /// "edit", `always`. Anything but needs_vision or no_instruction means it does, and then `image.edit` declares
    /// `prompt_enhance`. So the answer has to come from the profile's facts, whatever the text is (AB-A-0303).
    @Test func theNormalizersEditProbeIsAnsweredFromTheProfileAlone() {
        var fibo = Self.facts(.recommended, words: nil, structured: true)
        fibo.tasks = ["imageEdit", "textToImage"]
        fibo.textOnlyTasks = ["imageEdit"]
        #expect(GaeaPromptEnhancer.decision("edit", facts: fibo, task: .imageEdit, always: true) == nil)                 // rewrites edits
        var klein = Self.facts(.recommended)
        klein.tasks = ["imageEdit", "textToImage"]                                                                       // an edit task that needs the picture
        #expect(GaeaPromptEnhancer.decision("edit", facts: klein, task: .imageEdit, always: true) == .needsVision)
        #expect(GaeaPromptEnhancer.decision("edit", facts: Self.facts(.recommended), task: .imageEdit, always: true) == .noInstruction)
        // prompt-enhance 0.1.x states no text_only_tasks: every edit still goes as typed, as before the normalizer asked.
        fibo.textOnlyTasks = nil
        #expect(GaeaPromptEnhancer.decision("edit", facts: fibo, task: .imageEdit, always: true) == .needsVision)
        // A profile no plugin states any more: an edit goes as typed, a prompt is left to the helper.
        #expect(GaeaPromptEnhancer.decision(unknownProfile: .imageEdit) == .needsVision)
        #expect(GaeaPromptEnhancer.decision(unknownProfile: .textToImage) == nil)
    }

    @Test func wordsCountIdeographsTwoToAWord() {
        #expect(GaeaPromptEnhancer.wordCount("a red fox") == 3)
        #expect(GaeaPromptEnhancer.wordCount("一只红狐狸") == 3)
        #expect(GaeaPromptEnhancer.wordCount("a fox 狐狸") == 3)
    }
}
