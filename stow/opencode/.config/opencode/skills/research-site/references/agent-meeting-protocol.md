# Agent meeting protocol

Use this protocol for the collaboration recorded in `meeting-log.html`.

## Purpose

Get genuinely independent perspectives, test the evidence, and leave the reader a useful record of how conclusions were reviewed. The log is meeting minutes, not a transcript of private reasoning.

## Before the meeting: independent first pass

Launch at least two fresh agent reviews in parallel when delegation is available. Give each the same research question, audience, and scope, but a distinct lens:

### Reviewer A — subject and sources

Ask for:

- the strongest concise answer to the question
- primary/authoritative sources that support key claims
- what is well-established versus uncertain or time-sensitive
- missing context and likely reader misconceptions

### Reviewer B — skeptical challenge

Ask for:

- counter-evidence and plausible alternative interpretations
- assumptions, scope gaps, risks, or claims that seem overconfident
- independent source URLs, especially primary sources
- what evidence would change the conclusion

Reviewers should not edit the output site. Do not expose one review to the other until both first-pass reports are available.

## Meeting: challenge and response

Share each agent with a short, neutral summary of the other report's material claims and evidence. Ask each to:

1. identify any important agreement or disagreement;
2. challenge or qualify claims with reasons and sources;
3. say whether their own recommendation changes and why; and
4. identify unresolved issues.

If agents make incompatible factual claims, inspect the sources directly. Do not settle a dispute by majority vote. Prefer the strongest directly relevant evidence and state remaining uncertainty.

## Synthesis and attribution

The primary agent owns the final synthesis and source checks. The output must distinguish:

- facts supported by cited sources;
- an agent's interpretation or recommendation;
- the primary agent's synthesis;
- unresolved questions or assumptions.

Use actual agent/model identities only when returned by the tool. A tool label such as `general` is a role/agent type, not proof of a separate model vendor. Never describe a simulated second persona as an independent agent.

If only one delegate is available, use it for an independent review and state that a second review was unavailable. If no delegation is available, state that the multi-agent review did not occur and ask whether the user wants a single-agent draft or wants to resume when delegation is available.

## Meeting-log content

`meeting-log.html` should include:

- research question, audience, scope, and meeting/review date;
- a participant list with actual agent handle/name (if available) and review lens;
- concise first-round findings and sources from each reviewer;
- a second-round challenge/response summary;
- a decision table or bullets showing issue, evidence, disposition, and rationale;
- unresolved questions and their impact on the final site;
- a note that these are summarized conclusions, not a verbatim transcript.

Do not include hidden chain-of-thought, internal scratchpad, private deliberation, or long raw agent responses. Quote only short excerpts when necessary and clearly attribute them.
