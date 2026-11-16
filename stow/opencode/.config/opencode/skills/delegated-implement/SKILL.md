---
name: delegated-implement
description: delegated-implement orchestrates spec-ticket implementation by delegating each ticket to a fresh implement subagent, requiring TDD and tests per ticket, then batching review across the completed scope. Use after to-tickets when the user wants autonomous multi-ticket execution.
---

# Delegated Implement

## Purpose

Orchestrate settled ticket execution without reopening design. This skill is an alternative to `implement` for multi-ticket or long-running work where each implementation and review pass should happen in a fresh context.

Workflow position:

```text
grill-with-docs -> to-spec -> to-tickets -> delegated-implement -> code-review
```

`delegated-implement` coordinates the loop. It does not replace the existing implementation or review skills:

- Implementation subagents must load and follow `implement`.
- Review subagents must load and follow `code-review`.

## Inputs

Accept one of:

- A spec path under `${VAULT_AGENTS_ROOT}/<repo-name>/issues/<feature-slug>/spec.md`.
- A feature folder containing `spec.md`, `activity.md`, and `issues/` tickets.
- A ticket path when the user wants the orchestrator to continue from that ticket and its connected spec.

If the spec or ticket set is ambiguous, ask one short clarifying question before delegating.

## Approval Scope

Before mutating files for a feature/spec with multiple tickets, always offer the user these approval scopes:

- Approve one ticket: implement the next unblocked frontier ticket with TDD, run its tests, review it, then stop and report status.
- Approve all tickets for this spec: implement tickets sequentially with TDD and tests after each ticket, placing each verified ticket in `review`; once all tickets are in `review` or no further ticket can be implemented, run one aggregate review of the scope.

Use explicit approval tokens that name both the plan and scope, for example:

- `APPROVE: <PLAN_NAME>, Scope: one-ticket`
- `APPROVE: <PLAN_NAME>, Scope: all-tickets`

If the user approves without a scope, ask one short follow-up question instead of assuming. This approval scope does not permit parallel claims; claim only one ticket at a time unless the user separately approves parallel claims.

## Orchestration Loop

For `one-ticket` approval, implement and test the next unblocked frontier ticket, then review it before stopping. For `all-tickets` approval, implement tickets sequentially until every connected ticket is in `review` or no further ticket can be implemented; then review the accumulated changes once:

1. Read the spec, feature `activity.md`, and tickets under `issues/`.
2. Select the next frontier ticket whose blockers are complete enough for its implementation to proceed. A blocker already implemented and in `review` counts as implementation-complete for this purpose; do not wait for the aggregate review to continue downstream tickets.
3. Confirm only one ticket is being claimed in the active checkout unless the user explicitly approved parallel claims.
4. Delegate implementation to a fresh subagent context.
5. Require the implementation subagent to load and follow both `implement` and `tdd`. Use the TDD red-green-refactor loop for the ticket: establish a failing test for the behavior, implement the smallest change that makes it pass, refactor, and rerun relevant tests.
6. Require the implementation subagent to return:
   - Ticket handled.
   - Summary of behavior changed.
   - Files touched.
   - Verification commands and outcomes.
   - Ticket/activity updates made.
   - Risks, skipped checks, or blockers.
7. Confirm the TDD cycle and targeted tests passed. If they fail, resolve the failure or stop with the ticket blocked; do not mark it ready for review.
8. Update ticket metadata/status to `review` and record implementation, test results, and that review is deferred to the scope-level review in `activity.md`.
9. Continue with the next unblocked ticket. Do not run a review between tickets, including for high-risk tickets; preserve the individual ticket summaries and test results for the aggregate review.

After ticket implementation is complete (or no further ticket can be implemented), delegate one aggregate review to a fresh subagent context using `code-review`. Include all in-scope ticket paths, the connected spec, the full accumulated diff/fixed point, per-ticket implementation summaries, and test outcomes. The aggregate review must assess both repository standards and spec/ticket conformance across the combined changes.

After aggregate review, triage findings and apply required fixes. Rerun relevant tests after fixes. Run another review only if accepted fixes materially change the reviewed diff. Mark tickets `done` only when the aggregate review covers their changes and required fixes are complete. Keep tickets `review` if blocked or not covered, and report why. Once the review and required fixes are complete, follow `implement`'s Git Discipline: commit only verified in-scope changes on a confirmed non-default feature branch; never push. If the default branch cannot be determined, leave changes uncommitted.

If review still has material findings after the second pass, continue fix-review cycles when the path is clear. Stop and ask the user when a finding conflicts with the spec, requires product judgment, or would expand scope.

## Review Cadence

For all-ticket scope, review is batched: one review subagent is required after all implementable tickets are in `review`, or when no further ticket can be implemented. Do not review per ticket based on risk; the batched review covers every ticket in scope together.

For one-ticket scope, review that ticket before stopping. If implementation is blocked before all tickets reach `review`, review the completed changes in the scope before ending, and clearly report tickets that remain blocked or unimplemented.

Passing tests are required after each ticket, regardless of risk. If tests cannot run, document the blocker and keep the ticket out of `review` until the implementation is verified or explicitly stopped as blocked. TDD test-first progression is required unless the applicable `tdd` skill explicitly identifies a case where a test-first slice is not feasible; document any such exception and the substitute verification.

## Implementation Delegation Prompt

When delegating implementation, include:

```text
Load and follow both the `implement` and `tdd` skills. You are in a fresh context. Implement exactly this ticket against the connected spec without redesigning the plan. Use a test-first red-green-refactor cycle, then run targeted tests before reporting completion.

Inputs:
- Spec: <path>
- Ticket: <path>
- Feature activity log: <path>
- Repo root: <path>

Rules:
- Preserve unrelated worktree changes.
- Claim only this ticket.
- Update ticket metadata, acceptance criteria, and activity log as required by `implement`.
- Write or adapt a behavior test first and run it to confirm it fails for the intended reason; implement the change; refactor; rerun the focused test and relevant ticket-level test suite.
- Report exact test commands and outcomes. If test-first work or tests cannot be completed, explain the blocker and do not mark the ticket ready for review.
- Mark the ticket `review` after implementation and tests pass. Record in `activity.md` that review is deferred to the aggregate review for this scope.
- Do not commit before aggregate review; afterward follow `implement`'s Git Discipline. Never push.

Return only:
- Ticket handled.
- Change summary.
- Files touched.
- Verification run and outcomes.
- Ticket/activity updates.
- Risks, blockers, skipped checks.
```

## Review Delegation Prompt

When delegating review, include:

```text
Load and follow the `code-review` skill. You are in a fresh context. Review all accumulated implementation changes in this approved scope against repository standards and the connected spec/tickets. This is one aggregate review, not a per-ticket review.

Inputs:
- Fixed point/ref for the diff: <ref>
- Spec: <path>
- Tickets: <all in-scope ticket paths>
- Per-ticket implementation summaries and test outcomes: <summaries>
- Scope: <one-ticket or all-tickets>
- Repo root: <path>

Rules:
- Keep Standards and Spec findings separate.
- Cite file/line and spec/ticket references.
- Review the combined diff for interactions across ticket boundaries as well as each ticket's acceptance criteria.
- Do not modify files.
- Do not spawn recursive review calls.

Return the normal `code-review` output shape plus a short required-fixes list.
```

## Fix Triage

Classify review findings before changing code:

- Required: correctness bugs, spec misses, broken tests, regressions, unsafe behavior, or clear repo-standard violations.
- Optional: naming, style, minor refactors, or broader cleanup that does not affect acceptance.
- Reject: suggestions that conflict with the spec, expand scope, or churn unrelated code.

Apply required fixes. Apply optional fixes only when cheap and clearly beneficial. Record rejected or deferred findings in the ticket or final summary when material.

## Guardrails

- Do not redesign the spec or tickets.
- Do not create new tickets unless the spec is blocked and the user approves the split.
- Do not claim multiple tickets concurrently in one checkout unless explicitly approved.
- Preserve unrelated user or agent changes.
- Stop for user input on merge conflicts, ambiguous blockers, unclear product choices, or review findings that change scope.
- Do not push or create PRs. Commit only under `implement`'s Git Discipline after aggregate review and required fixes; stage only intended changes.

## Completion

When the loop ends, report:

- Tickets implemented and tested, and their final status.
- Tickets blocked, skipped, or left in `review`, with reasons.
- Aggregate review findings, required fixes completed, and any remaining material findings.
- Verification commands run.
- Remaining risks.

If all connected tickets are complete, update the feature `activity.md` with the final outcome, including the aggregate review scope and test verification. If changes were made to this skill, tell the user to quit and restart opencode for the updated skill to load.
