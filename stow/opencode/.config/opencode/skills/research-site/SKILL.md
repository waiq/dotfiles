---
name: research-site
description: Research any topic with independent agent reviews and produce a polished, source-backed, multi-page HTML mini-site with a meeting log and HTTP source manifest in its own OS Downloads folder.
license: MIT
compatibility: opencode
metadata:
  audience: curious readers, researchers, decision-makers
  role: research-site-builder
---

# Research Site

Turn a research question into a concise, well-sourced mini-site that can be opened locally or served as static files. Use this skill when the user asks to research a topic, compare options, explain a subject, or produce a polished HTML research package.

## Required outcome

Every run produces a new topic-named folder under the user's operating-system Downloads folder. A normal site contains:

```text
<Downloads>/<topic-slug>/
├── index.html
├── style.css
├── references.html
├── meeting-log.html
├── sources.http
└── <topic-specific-pages>.html
```

- `index.html` is the landing page and reading guide.
- Topic-specific pages are linked and each has one clear purpose. Select page names and number based on the subject; do not force unrelated subjects into one fixed outline.
- `style.css` is shared by all pages and uses the clean, sharp, responsive visual language in `templates/style.css`.
- `references.html` lists sources with descriptive titles, source type, relevance, and the date checked.
- `meeting-log.html` records the independent reviewers' findings, challenges, responses, decisions, and unresolved questions.
- `sources.http` is a companion HTTP-client request file, not the website. Include one labeled `GET <URL>` request per cited web source when the source supports GET. Do not put credentials, cookies, or private headers in it.

Include additional deliverables (for example a proposal, comparison, implementation roadmap, glossary, or downloadable data) when the user asks or the research question clearly needs them. Keep them inside the same topic folder.

## Workflow

### 1. Frame the research

Extract or ask for:

- topic / central question
- intended audience and desired outcome
- scope, geography, date range, constraints, or preferred depth
- whether a decision, comparison, or proposal is required

Ask a brief clarifying question only when the missing answer would materially change the research or deliverables. Otherwise state reasonable assumptions in the site.

### 2. Research from sources

- Search for primary and authoritative sources first: official documentation, standards, original research, legislation, datasets, or first-party statements as appropriate to the topic.
- Use reputable secondary sources for context and independent analysis; label their role.
- Capture source title, publisher/author if available, URL, publication/update date if available, and date checked.
- Cite material claims close to where they appear and link them to the references page or source directly.
- Separate established facts, interpretation, estimates, and open questions. Make material disagreements and missing evidence visible.
- Verify current or time-sensitive claims against current sources. Never claim a link was checked unless it was actually fetched or checked during this run.
- Do not invent citations, numbers, quotations, source checks, or consensus. Avoid reproducing long copyrighted passages.

### 3. Convene independent reviewers

Follow `references/agent-meeting-protocol.md`.

- Use the available agent/subagent delegation mechanism to request at least two fresh, independent reviews in parallel when the runtime supports it.
- Assign distinct lenses, normally:
  1. subject-matter and primary-source reviewer
  2. skeptical reviewer covering alternatives, omissions, risks, and counter-evidence
- Give each reviewer the topic, scope, audience, and an instruction to return concise conclusions, supporting URLs, confidence/uncertainty, and questions—not edits.
- Do not tell reviewers the other reviewer's conclusions before their independent first pass.
- In a second round, share a concise factual summary of the other review's claims and sources; ask reviewers to challenge, qualify, or confirm material points.
- Synthesize the results yourself and verify important claims against their sources.
- Record the agent handles/names and model/role only if actually available from the delegation result. Never invent identities.
- If independent agents cannot be used, say so plainly in `meeting-log.html`; do not present self-generated alternate viewpoints as independent reviews.

### 4. Design and write the site

- Choose a useful page map for the particular question. Usually use a landing page, a core explanation/findings page, one or more focused deep dives, references, and the meeting log.
- Share navigation and one stylesheet across pages. Use only relative links for local pages/assets so the folder works from `file://`.
- Every substantive page states its audience and purpose/outcome in visible prose.
- Use one H1, descriptive title, semantic landmarks, clear heading hierarchy, short sections, descriptive links, and diagrams only when they genuinely clarify.
- Use the page shell in `templates/page-shell.html` as a structural reference, not as content to paste unchanged.
- Use `references/site-quality-checklist.md` before finalizing.
- Keep the design legible on mobile and desktop, with visible keyboard focus, a skip link, reduced-motion support, adequate contrast, and a text alternative for diagrams.

### 5. Resolve and create the output folder

Resolve the OS default Downloads folder instead of assuming a fixed username or location:

- Linux: prefer the existing directory returned by `xdg-user-dir DOWNLOAD`. If unavailable or invalid, use a configured `XDG_DOWNLOAD_DIR` if it is an existing directory, otherwise `$HOME/Downloads`.
- macOS: use the user's `~/Downloads` directory unless the OS exposes a different Downloads location.
- Windows: use the user's Downloads known folder (for example the Shell `Downloads` known folder), not a hard-coded `C:\Users\...` path.
- If the OS-specific location cannot be resolved, ask the user where to save rather than silently writing into the current working directory.

Derive a lowercase, filesystem-safe slug from the topic. Strip path separators, `..`, control characters, and unsafe punctuation; do not accept an absolute path or user-provided traversal as a folder name.

Target `<Downloads>/<topic-slug>/`. Never overwrite, empty, or delete an existing folder. If it already exists, create a unique suffix such as the current date/time; if a safe unique destination cannot be determined, ask the user before writing. Keep every generated artifact for this run inside that one folder.

### 6. Validate and report

Before reporting completion:

- Confirm all required files exist in the selected topic folder.
- Check every internal relative link and asset path resolves.
- Check each page has a title, one H1, a main landmark, and shared navigation/style.
- Check `sources.http` has a labeled request for each cited source URL and no secrets.
- Check references identify sources and accurately distinguish checked and unchecked links.
- Review the meeting log for correct attribution, meaningful disagreement, response/disposition, and no private chain-of-thought.
- Report the exact output path, page list, key conclusions, validation performed, link-check date, and any limitations.

## Defaults

- Default depth: concise but substantive, usually 4–8 pages including references and meeting log.
- Default visual style: use the shared template in `templates/style.css`; adapt accent labels and diagrams to the topic without losing readability.
- Default behavior: preserve uncertainty, make assumptions visible, use authoritative citations, and avoid unsupported certainty.
- The skill invocation authorizes creating that run's new output folder and files. It does not authorize overwriting existing folders, publishing/hosting the site, sending it to third parties, or making external account changes.
