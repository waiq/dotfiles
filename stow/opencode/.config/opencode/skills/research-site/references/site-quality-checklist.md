# Research site quality checklist

## Research integrity

- [ ] Central question, audience, scope, and outcome are clear.
- [ ] Important claims have nearby citations to relevant sources.
- [ ] Primary/authoritative sources are prioritized where available.
- [ ] Facts, estimates, interpretations, and assumptions are distinguished.
- [ ] Current claims are checked against current sources; check dates are truthful.
- [ ] Disagreements, caveats, and material unknowns are retained.
- [ ] No fabricated sources, reviewer identities, consensus, numbers, or quotes.

## Agent collaboration

- [ ] Independent first-pass reviews were requested before sharing findings.
- [ ] Reviewer lenses are meaningfully distinct.
- [ ] A challenge/response round was attempted.
- [ ] Final meeting log records evidence and disposition, not private reasoning.
- [ ] Any unavailable delegate/review is disclosed honestly.

## Site content and design

- [ ] Site has an `index.html`, `style.css`, `references.html`, `meeting-log.html`, and `sources.http`.
- [ ] Topic-specific pages have a focused purpose and visible audience/outcome.
- [ ] Pages have unique descriptive titles, one H1, and logical heading hierarchy.
- [ ] Pages share navigation and stylesheet; active page is indicated accessibly.
- [ ] Relative links and assets work from the output folder, including `file://`.
- [ ] A skip link, semantic landmarks, keyboard focus indicator, responsive layout, and diagram text alternatives are present where applicable.
- [ ] Language is concise and scannable; page count is proportional to topic complexity.

## Output safety and validation

- [ ] Destination is the OS Downloads folder or an explicit user-approved alternative.
- [ ] Topic folder name is safe; no traversal or absolute-path behavior.
- [ ] Existing folders/files were not overwritten or removed.
- [ ] All outputs for this run are inside its own folder.
- [ ] `sources.http` contains labeled GET requests for the cited web sources, without credentials or cookies.
- [ ] Internal links, expected files, and basic document structure were checked.
- [ ] Final response reports the output path and verification limits.
