---
inclusion: manual
---

<!------------------------------------------------------------------------------------
   This file is included only when invoked as a slash command (`/<filename>`)
   in chat. Use it for prompts and instructions you want to run on demand —
   the manual replacement for user-triggered hooks.

   Learn about inclusion modes: https://kiro.dev/docs/steering/#inclusion-modes
------------------------------------------------------------------------------------->

# Markdown Documentation Generation

Use this when generating formatted, per-topic **Markdown** documents (`.md` files) from mixed source material or from scratch. The goal is clean, classified, per-topic Markdown: source material is grouped into a concept tree, seeded from authoritative bases, enriched with normalized context, and formatted to the house standards below. This targets Markdown output specifically, not LaTeX, code documentation, or other formats.

## Guiding Principles

Two principles govern every run.

> [!IMPORTANT] **Normalize, never dump.** Additional input is arbitrary and unformatted. Rewrite it into the target document's structure and voice. Raw, unformatted, or randomly ordered context must never appear verbatim in the output.

Classification then decides where each normalized fact belongs.

> [!IMPORTANT] **Classify before composing.** Determine the correct concept tree first, decoupled from any incidental grouping in the sources. Never inherit an existing split just because it exists. Analyze concept relationships, build the tree, and confirm the structure before writing large bodies of prose.

## When to Use

- **Resource-backed initialization.** Mixed source material — template or standard documents (the base layer) plus arbitrary notes, summaries, emails, raw text, or research (the enrichment layer) — must become clean, formatted, per-topic Markdown.
- **From-scratch research.** No initial resources exist. The user gives a subject, and the docs are researched entirely through search tools and built from the ground up.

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

Use structured reasoning to build a **concept tree** that governs both file-level grouping and intra-document heading hierarchy, organized by concept relationships rather than source order.

- **Root-level grouping.** Each top-level concept domain becomes one output file. Root groups must be mutually exclusive and collectively exhaustive.
- **Horizontal growth (sequential).** When concept B needs concept A as prior knowledge, place A and B as siblings at the same level with A first; this sets the reading flow (e.g. GitHub before GitHub CLI).
- **Vertical growth (containment).** When concept C is a constituent of concept B, C becomes a child of B; this sets depth (e.g. OAuth as a subsection under GitHub CLI).
- **Reconcile coverage:** map every inventoried section to exactly one node, none orphaned or duplicated.
- **Naming:** one file per root group, named by topic per project convention (e.g. `{topic}.md`). Do not add numbering unless the project already numbers files.

### 3. Seed (Base Layer)

- **Resource-backed mode:** For each group, lay down base content from the template files to establish the authoritative skeleton and baseline terminology.
- **From-scratch mode:** For each group, lay down base content from the most authoritative research, building the skeleton and baseline terminology from first principles.

### 4. Enrich (Additional Layer)

- Weave the additional information into the seeded skeleton, normalizing it into the document's structure and voice per the Normalize principle, filling only genuine gaps and never repeating the base layer.
- **Mandatory abbreviation research:** research every term flagged in Gather via the tiered search strategy, prioritizing accuracy over token cost. Do not guess.
- **Consolidate:** regroup scattered source information by topic (all platforms, all benefits, all policies) before writing, so the document flows without random categorization.

### 5. Format (House Standards)

- **Core takeaway:** Each document must open with a paragraph, in passive voice and third person, summarizing the topic so the reader grasps its scope and significance from the first paragraph alone.
- **Structure:** one H1 title (root group name) with the core-takeaway paragraph, H2 sections for horizontal siblings, and H3 subsections for vertical children, mirroring the concept tree. Apply the formatting and content-composition standards below throughout.

### 6. Verify

- **Coverage audit:** every section in the Gather inventory appears in exactly one tree node.
- **Tree-structure audit:** each document's heading hierarchy mirrors the concept tree (horizontal siblings as sequential H2 sections in learning order, vertical children as H3 subsections), with no concept at a level that contradicts its relationship.
- **Abbreviation audit:** every domain abbreviation got first-occurrence treatment (bold, expansion, researched definition) and later uses are plain text.
- **Scannability audit:** paragraph-versus-list choices follow the three-pattern categorization below.
- Confirm each document opens with a core takeaway, no raw unformatted context remains, and no inter-document links were introduced.

## Formatting House Standards

- **Structure:** One H1 title with an introductory paragraph, then H2 and H3 sections. Use GitHub-flavored tables, fenced code blocks for diagrams and snippets, blank lines around every heading, list, table, and fence, plain ASCII punctuation, and prose wrapped near 80 characters.
- **Primary technology first:** When the subject has a primary language or technology, explain the concept and that technology in prose first, then place an equivalents table for other stacks after the explanation flow, not before it.
- **Fold cross-cutting context inline:** When a relationship or mapping applies per unit (per level, per component, per stage), embed that context inside each unit rather than creating a separate mapping section.
- **Self-contained files:** Do not add cross-references or links between generated documents. Give each introduction enough scope-setting context that a reader can infer the correct reading order naturally.

## Content Composition Standards

- **Scannability by context.** Base the paragraph-versus-list choice on the content's pattern, focus, and length.
  - **Disconnected facts** (e.g. job title, salary, location) become a bullet or numbered list, never one block paragraph.
  - **Closely related items** (all technical requirements, all soft skills) merge into one cohesive paragraph within a single list item, unless the result grows excessively long, dense, or contains enumerable measures.
  - **Dense sub-concepts or enumerable measures** (tiered compensation across years, sequential steps) get an introductory transition sentence, then unpack into a nested list.
- **Dense abbreviations:** When a run of abbreviations lacks natural sentence context, do not clump them. Unpack into a nested list, define each with a complete sentence, and emphasize the 1-3 core defining words.
- **Key definitions and abbreviations:** Use **bold** for key definitions. For an abbreviation, bold the abbreviation then expand with initial letters bolded, e.g. **PSM** (**P**rivileged **S**ession **M**anager). Expand and boldface once, at first occurrence only; later uses are plain text. Never invent abbreviations absent from the source; leave already-full terms in full; skip globally known abbreviations (IT, HR, CEO). Research every domain abbreviation before defining — do not guess.
- **Inline definitions:** Use _**bold italics**_ sparingly, strictly for very short phrases (1-3 words) that define a **bold** keyword. Merge conceptual definitions into the sentence rather than parentheses, e.g. "**Term**, which involves _**definition**_, ...". Standard abbreviation expansions still use parentheses.
- **Action keywords:** Italicize single directive words that signal the reader to act (e.g. _required_, _expected_, _preferred_, _recommended_, _mandatory_) — the directive word only, never surrounding phrases. Do not italicize generic verbs that merely describe a state (supported, documented, gained).
- **Links:** Convert URLs into `[text](url)` and emails into `[email@example.com](mailto:email@example.com)`.
- **Supplementary notes:** Place useful but non-essential detail in GitHub-style blockquote alerts (`> [!NOTE]`). Do not duplicate information already stated.

## Zero-Destructive Editing

- **On initialization:** every fact from source templates and additional contexts must land in exactly one output document. Do not drop, summarize away, or silently discard source context.
- **On modification:** minimize deletion of existing content. Do not outright delete legacy or pre-existing explanations; preserve or encapsulate them under "Legacy" headings or warning blocks. Before preserving legacy information, cross-check it against official sources; if provably false, correct it or annotate it as deprecated rather than blindly preserving it.
- **Idempotency:** running this once or multiple times on the same file must produce the same structural result. Before appending any annotation (a `> [!NOTE]`, a "Legacy/Deprecated" heading), check whether an equivalent one already exists in that section and update it in place rather than duplicating.

## Verification Checklist

- [ ] Concept tree has mutually exclusive root groups, sequential siblings ordered by learning flow, and prerequisite children nested under parents.
- [ ] Heading hierarchy mirrors the concept tree (H2 horizontal, H3 vertical).
- [ ] Every inventoried source section maps to exactly one document.
- [ ] Each document is seeded from the template (or authoritative research), then enriched.
- [ ] Additional information is normalized into house format and voice, no raw dumps.
- [ ] Each document opens with a core takeaway paragraph.
- [ ] Every domain abbreviation is researched and given first-occurrence treatment only.
- [ ] Paragraph-versus-list choices follow the three-pattern categorization.
