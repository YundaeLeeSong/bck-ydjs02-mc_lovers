---
inclusion: manual
---

<!------------------------------------------------------------------------------------
   This file is included only when invoked as a slash command (`/<filename>`)
   in chat. Use it for prompts and instructions you want to run on demand —
   the manual replacement for user-triggered hooks.

   Learn about inclusion modes: https://kiro.dev/docs/steering/#inclusion-modes
------------------------------------------------------------------------------------->

# LaTeX Documentation Generation

Use this when generating formatted, per-topic **LaTeX** documents (`.tex` files) from mixed source material or from scratch. The goal is clean, classified, per-topic LaTeX: source material is grouped into a concept tree, seeded from authoritative bases, enriched with normalized context, and typeset to the LaTeX standards below. This targets LaTeX output specifically, not Markdown, code documentation, or other formats.

## Guiding Principles

Two principles govern every run.

> [!IMPORTANT] **Normalize, never dump.** Additional input is arbitrary and unformatted. Rewrite it into the target document's structure and voice. Raw, unformatted, or randomly ordered context must never appear verbatim in the output.

Classification then decides where each normalized fact belongs.

> [!IMPORTANT] **Classify before composing.** Determine the correct concept tree first, decoupled from any incidental grouping in the sources. Never inherit an existing split just because it exists. Analyze concept relationships, build the tree, and confirm the structure before writing large bodies of prose.

## When to Use

- **Resource-backed initialization.** Mixed source material — template or standard documents (the base layer) plus arbitrary notes, summaries, emails, raw text, or research (the enrichment layer) — must become clean, formatted, per-topic LaTeX.
- **From-scratch research.** No initial resources exist. The user gives a subject, and the documents are researched entirely through search tools and built from the ground up.

## Prerequisites

- **Resource-backed mode:** Identify the template source files (base layer) and the additional context sources (enrichment layer). If the base templates cannot be located, stop and ask the user.
- **From-scratch mode:** Confirm the subject with the user, then fix the scope and intended depth before researching.
- Determine the primary technology or language, if any, since it governs the explanation order in the Format step.
- Scan the source material (or stated topic) for domain abbreviations and specialized terms needing research.

## Pipeline: Gather -> Classify -> Seed -> Enrich -> Format -> Verify

### 1. Gather

- **Resource-backed mode:** Read every base template, every additional source, and any existing target documents (so nothing is clobbered) in full.
- **From-scratch mode:** Research via a tiered search strategy (web search, then broader discovery, then source verification), pulling authoritative docs in full, until the corpus can seed and enrich the outputs.
- Build a **source inventory** of each file (or research result) and its sections; this is the checklist reconciled in Verify.
- Build a **term inventory** of technical terms and abbreviations needing definition, flagging any that lack a confident definition for mandatory research in Enrich.

### 2. Classify (Concept Tree)

Use structured reasoning to build a **concept tree** that governs both file-level grouping and intra-document sectioning, organized by concept relationships rather than source order.

- **Root-level grouping.** Each top-level concept domain becomes one output file. Root groups must be mutually exclusive and collectively exhaustive.
- **Horizontal growth (sequential).** When concept B needs concept A as prior knowledge, place A and B as siblings at the same level with A first; this sets the reading flow (e.g. GitHub before GitHub CLI).
- **Vertical growth (containment).** When concept C is a constituent of concept B, C becomes a child of B; this sets depth (e.g. OAuth as a subsection under GitHub CLI).
- **Reconcile coverage:** map every inventoried section to exactly one node, none orphaned or duplicated.
- **Naming:** one file per root group, named by topic per project convention (e.g. `{topic}.tex`). Do not add numbering unless the project already numbers files.

### 3. Seed (Base Layer)

- **Resource-backed mode:** For each group, lay down base content from the template files to establish the authoritative skeleton and baseline terminology.
- **From-scratch mode:** For each group, lay down base content from the most authoritative research, building the skeleton and baseline terminology from first principles.

### 4. Enrich (Additional Layer)

- Weave the additional information into the seeded skeleton, normalizing it into the document's structure and voice per the Normalize principle, filling only genuine gaps and never repeating the base layer.
- **Mandatory abbreviation research:** research every term flagged in Gather via the tiered search strategy, prioritizing accuracy over token cost. Do not guess.
- **Consolidate:** regroup scattered source information by topic (all platforms, all benefits, all policies) before writing, so the document flows without random categorization.

### 5. Format (LaTeX House Standards)

- **Core takeaway:** Each document must open with a paragraph, in passive voice and third person, summarizing the topic so the reader grasps its scope and significance from the first paragraph alone.
- **Structure:** mirror the concept tree onto LaTeX sectioning — the root group as the top level, horizontal siblings as `\section`, vertical children as `\subsection`. Apply the LaTeX standards below throughout.

### 6. Verify

- **Coverage audit:** every section in the Gather inventory appears in exactly one tree node.
- **Tree-structure audit:** each document's sectioning hierarchy mirrors the concept tree (horizontal siblings as sequential `\section`s in learning order, vertical children as `\subsection`s), with no concept at a level that contradicts its relationship.
- **Abbreviation audit:** every domain abbreviation got first-occurrence treatment (defined with `\textbf{}`, expanded, researched) and later uses are plain text.
- Confirm each document opens with a core takeaway, no raw unformatted context remains, no inter-document links were introduced, and the document compiles.

## LaTeX Standards

The following are the house standards applied in Format. They also apply when modifying an existing `.tex` document.

### Zero-Destructive Editing

- Document or migrate every source item. Do not silently discard content or formatting; preserve existing material unless the user requests removal.
- Before keeping legacy material, verify it via search; if provably wrong, correct it or annotate it as deprecated rather than blindly preserving it.
- **Idempotency:** before adding divider comments, labels, or annotations, check for existing ones and update in place. A re-run must yield the same structure as the first run.

### Markdown-to-LaTeX Emphasis Mapping

When converting `.md` prose to `.tex`, preserve highlighting with this map:

| Markdown Source | Role | LaTeX |
| --- | --- | --- |
| `**bold**` | Key definitions, vocabulary, abbreviations | `\textbf{}` |
| `***bold italics***` | Short defining phrase of a bold term | `\uline{}` |
| `*italics*` | Action/directive keywords | `\emph{}` |
| `> [!NOTE]` | Supplementary detail | `\footnote{}` |

**Restraint:** few bold terms per section, at most a couple of underlines, italic only on rare pivotal words. Never stack all three on one phrase, never emphasize a full sentence, and never emphasize structural labels, filler, or restatement.

### LaTeX Hygiene

- Math, units, variables, and equations go in math mode. Units use `\mathrm{}` (e.g. `$10 \mathrm{~m/s}$`). Never leave number+unit as plain text.
- Escape literal `%` as `\%`. Use TeX quotes ``term''. Prefer ASCII punctuation.
- Code uses styled `\lstinline[style=...]|...|` (inline) or `\begin{lstlisting}[style=...]` (block) only; bare `\lstinline` without a style is forbidden. Never leave code, keywords, or function names as plain text. Pick a `[style=...]` from `preamble-code.tex` and match styles already used in the target document; if a needed style is missing, stop and ask. If the snippet contains `|`, use another delimiter (e.g. `!...!`). Do not invent custom listing environments.
- Sequential items use list environments (`enumerate`, `itemize`). Roman numerals: `\renewcommand{\labelenumi}{\Roman{enumi}.}` inside the list, not hardcoded labels.
- Images live under the target module, not a shared hub. No `\begin{figure}`, `\caption`, or `\captionsetup`; wrap with `\begin{center}...\end{center}` and use `\includegraphics[width=0.70\textwidth]{module/.../images/...}` with a path relative to the project root.
- Match the target document's indentation. Wrap prose lines near 80 characters.

### Table Standards (tabularx and booktabs)

- All structured data and multi-column metadata must use `\begin{tabularx}{\textwidth}{...}` paired with `booktabs` rule macros (`\toprule`, `\midrule`, `\bottomrule`, and `\cmidrule(lr){...}`). Raw, unconstrained `tabular` environments that risk margin overflows are forbidden.
- At least one column containing narrative prose, descriptions, or variable-length text must use the auto-wrapping `X` column type (or `>{\raggedright\arraybackslash}X` to prevent awkward justification hyphenation). This guarantees that tables mathematically fit the full text block without producing overfull `\hbox` warnings.
- Explicit alignment conventions: identifiers, codes, and short keys are left-aligned (`l` or fixed `p{...}`); numeric counts, metrics, and dates are right-aligned (`r`) or centered (`c`); prose and multi-line descriptions use `X`.
- Vertical rules (`|`) are strictly prohibited in accordance with professional typographic and IEEE publication standards. Visual hierarchy is achieved exclusively through whitespace and horizontal rules.

### Cross-References (when `hyperref` is loaded)

- `\label{...}` on the defining occurrence; later references use `\hyperref` (or the project's `\conceptref` macro when present) naming the concept, replacing "as defined above".
- Run `pdflatex` twice so labels and the table of contents resolve.

### Output Contract

If the project uses a modular structure where bodies are included by a wrapper `main.tex`, module files contain no `\documentclass`, package imports, or `\begin{document}` / `\end{document}`; follow the sibling module pattern (header comment and the project's structural macros). For a standalone document, include a complete, compilable preamble. Match whichever pattern the target project already uses; do not mix the two.

## Verification Checklist

- [ ] Concept tree has mutually exclusive root groups, sequential siblings ordered by learning flow, and prerequisite children nested under parents.
- [ ] Sectioning hierarchy mirrors the concept tree (`\section` horizontal, `\subsection` vertical).
- [ ] Every inventoried source section maps to exactly one document.
- [ ] Each document is seeded from the template (or authoritative research), then enriched.
- [ ] Additional information is normalized into house format and voice, no raw dumps.
- [ ] Each document opens with a core takeaway paragraph.
- [ ] Every domain abbreviation is researched and given first-occurrence treatment only.
- [ ] Markdown emphasis is mapped to the correct LaTeX macros with restraint.
- [ ] Math, units, and code use math mode and styled listings; no plain-text units or code.
- [ ] Tables use `tabularx` with `\textwidth`, `booktabs` horizontal rules, dynamic `X` columns for prose, and zero vertical rules.
- [ ] The document compiles (`pdflatex` run twice when cross-references or a table of contents are present).
