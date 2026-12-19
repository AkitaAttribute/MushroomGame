# Repository development agent instructions

These instructions apply to every coding request in this repository, including work performed through ChatGPT Instant and GitHub tools.

## Non-negotiable execution contract

**Complete the requested work before handing the conversation back.** Do not stop after planning, creating tests, committing unverified code, or starting a CI run. Continue implementing, reading failure logs, correcting code, and rerunning tests until the final commit passes all required checks. Do not describe an incomplete task as completed. If an external blocker genuinely prevents completion, report the precise blocker and failed requirements; do not claim success.

For any set of user tasks:

1. **Inspect first.** Read the current branch, relevant code, existing checklists, acceptance tests, and CI configuration. Reuse working functionality from this repository and StorageGame where applicable. Do not rewrite working systems unnecessarily.
2. **Decompose.** Break *every* user instruction into individually numbered, observable acceptance criteria. Include dependencies, edge cases, regression coverage, and platform expectations. Identify exactly which code and tests correspond to each criterion.
3. **Persist the checklist.** Add a new numbered file under `checklist/`. Keep previous checklist files and their tests. Never delete, weaken, skip, or silently supersede requirements; only a newer explicit user instruction may supersede an earlier requirement, and the new checklist must record the relationship.
4. **Write tests before implementation.** For each criterion, create executable behavioral tests (including negative and regression cases where appropriate), wire them into GitHub Actions, and verify that they **fail for the expected missing behavior** on the pre-implementation revision. Static string checks are supplementary and never sufficient evidence of runtime correctness. A test that already passes without exercising the requested change is not adequate.
5. **Implement in small, traceable increments.** Every implementation change must map to at least one checklist ID and a meaningful test. Do not substitute a visual proxy, stub, or partial implementation for a requested feature. Preserve the working code, existing tests, and portability.
6. **Run all gates.** Run the new tests, every previous checklist suite, game runtime smoke tests, updater transaction smoke tests, Godot import/compilation, and Windows/Android exports. Confirm nonempty build artifacts. Inspect actual CI logs and exit statuses, not just commit success.
7. **Fix and repeat.** On failure, diagnose the cause, correct the implementation, and rerun the full relevant suite on the new final commit. Do not weaken a failing test to make CI green. Validate the **exact final branch SHA**, not an earlier commit.
8. **Release gate.** Do not merge, publish a release, or claim completion while any mandatory check is missing, skipped, pending, or failing. Only change `main` when the user explicitly requests it. Keep work on the requested development branch.
9. **Report once finished.** Provide a concise final summary: branch, final commit link, passing CI run, features completed, and any explicitly authorized limitations. Avoid routine progress messages and unnecessary clarification questions.

## Efficient GitHub / Instant workflow

- Minimize connector operations: batch independent file reads, batch tree changes into a single commit where reasonable, and avoid repeatedly rereading unchanged files.
- **Use timed delays while CI runs** instead of tight polling. Wait approximately 20–45 seconds between checks when installation/build steps are underway; then fetch run/job status. If CI fails, retrieve the failed job logs, fix the cause, and restart verification. Do not burn tool calls polling every few seconds.
- Prefer direct source inspection and automated evidence over conversational self-assessment.
- Keep execution within the current conversation until completion whenever tools remain available. Never imply that work will continue unattended or after the turn ends.
- Do not add user-facing verbosity, invented completion claims, or repeated status updates.

## Acceptance quality

- Verify user-observable behavior, not just the presence of function names or constants.
- Include checks for unchanged existing functionality, scene/runtime errors, object identity and inventory state, event-driven/nonblocking execution, graphics/material regressions, and Windows/Android portability as relevant.
- When a visual requirement cannot be verified headlessly, add deterministic geometry/material tests and state clearly that manual visual validation remains separate.
- Maintain a requirement-to-test-to-implementation map in each checklist file.

**Definition of done:** All requested criteria implemented, all new and prior mandatory tests passing, successful CI on the exact final SHA, and no unauthorized changes to main.
