---
inclusion: manual
---

<!------------------------------------------------------------------------------------
   This file is included only when invoked as a slash command (`/<filename>`)
   in chat. Use it for prompts and instructions you want to run on demand —
   the manual replacement for user-triggered hooks.

   Learn about inclusion modes: https://kiro.dev/docs/steering/#inclusion-modes
------------------------------------------------------------------------------------->

# Workflow: writeup-issue

## Trigger

Use this workflow when multiple parsed or formatted source files (policy PDFs, email threads, memoranda, pay stubs) must be consolidated into a single issue writeup that the user can read for full situational awareness and then execute as a tracked checklist.

## Prerequisites

> [!IMPORTANT] **Strict Structural & Processing Rules**
>
> 1. **Time & MCP Utilization:** You must take a significant amount of time and heavily utilize MCP tools to process context files. There are usually very large files (e.g., parsed PDFs, emails). Process them in multiple batches to ensure complete, sophisticated documentation.
> 2. **1-to-1 Event/Issue Mapping:** At the specific directory (`career\revature-corp`), multiple events will happen. Each event is a prefixed subdirectory (e.g. `event01-offer`) that acts as the source. Each event must correspond completely 1-to-1 with an issue file, using the exact same number and suffix with an `issue` prefix in the `issues` subdirectory (e.g. `issue01-offer.md`).
> 3. **issueNN-suffix-done Subdirectory:** All completed attachments and email drafts related to an issue must be stored in an `issueNN-<suffix>-done` subdirectory within `issues` (e.g. `issue01-offer-done`). When there are multiple email interactions required, `email-draft` files must be organized with a number suffix (e.g. `email-draft-1.md`, `email-draft-2.md`).
> 4. **Dynamic Index Tracking:** The `index.md` file at the root must not be overly simplistic. It must accurately reflect the status (`initialized`, `on-process`, `completed`) based on the actual `- [ ]` checkboxes in the issue files. If an issue is `on-process`, its entry in `index.md` must concisely list the specific pending tasks that are holding it back from completion.
>
> **Example Directory Structure:**
>
> ```text
> career/revature-corp/
> ├── index.md                      # Tracks all issues and statuses
> ├── event01-offer/                # Raw source files (PDFs, emails) for event 01
> │   ├── OfferLetter.pdf
> │   └── Thread.eml
> └── issues/
>     ├── issue01-offer.md          # Synthesized writeup for event 01, same suffix
>     └── issue01-offer-done/       # Completed attachments & email drafts
>         ├── email-draft-1.md      # Number suffix for multiple interactions
>         ├── email-draft-2.md
>         └── signed_offer.pdf
> ```

- Identify all source files in the corresponding `event` directory. These may be pre-parsed Markdown renderings of PDFs, raw `.eml` email threads, or other formatted documents.
- Read every source file in full using `read_large_file_chunk` or `read_multiple_files`. Do not summarize from memory or partial reads.
- Confirm the issue file path and name with the user. Issue files strictly follow the pattern `issues/issueNN-<suffix>.md` mapping to `eventNN-<suffix>`.

## Output Structure

The output is a single Markdown file divided into two major sections separated by a horizontal rule (`---`):

1. **Key Context & Facts Overview** -- a numbered sequence of subsections that distill the source documents into plain-language explanations.
2. **Action Checklists** -- grouped into Required Actions and Optional Actions, each containing numbered subsections with sequential checklist items.

## Key Context & Facts Overview

### Principles

> [!IMPORTANT] **Comprehensiveness over brevity.** Every policy, obligation, rate, date, restriction, and contact must appear explicitly. The reader should never need to open the original PDFs after reading this section.

> [!IMPORTANT] **No assumptions.** Only facts that appear verbatim in the source files or are confirmed by the user (e.g., from a pay stub or email) may be stated. When a figure is calculated, the formula must be shown. When a figure is estimated, the word "approximately" must precede it.

> [!IMPORTANT] **Explain, do not just label.** Each policy or term must be described in enough detail that someone unfamiliar with it would understand what it is and why it matters, even if the policy does not apply to the user. State clearly whether it applies or not, and why.

### Formatting Rules

- Each numbered subsection corresponds to one logical domain (placement, pay, relocation, time off, legal, etc.).
- Within a subsection, use bullet points for key-value facts (bold label, colon, value).
- When a subsection involves monetary amounts, rates, or calculations, place a **Calculation Breakdown** table directly after the bullet points. Tables use four columns that describe the component, its rate or conditions, the explicit calculation method (using full words, not abbreviations), and the final result.
  - All units must be written out in full (e.g., "per hour", "per year", not "/hr", "/yr").
  - All shorthand must be expanded (e.g., "deducted from each of your next 8 paychecks", not "$125/check").
  - When an actual pay stub or confirmed record exists, use the real figures (gross, taxes, deductions, net) rather than estimated ones.
- When a subsection involves a list of specific dated items (holidays, deadlines, milestones), place a table listing each item with its general rule and upcoming concrete date.
- Notes and caveats are placed as italic `_(Note: ...)_` bullet points at the end of the bullet list, before any table.

## Action Checklists

### Principles

> [!IMPORTANT] **Actions are behavioral sequences.** Each numbered action group represents a logically complete task. Within it, each checklist item (`- [ ]`) is a single, concrete behavior the user must perform, ordered sequentially.

> [!IMPORTANT] **Separate required from optional.** Required actions are tasks the user must complete. Optional actions are tasks the user may complete if a condition applies. The two groups are separated by a horizontal rule and clearly labeled.

### Formatting Rules

- Each action group is an H3 subsection with a sequential number and a descriptive title that includes a parenthetical timing hint (e.g., "(Immediate)", "(During Project)", "(As needed)").
- Checklist items use `- [ ]` for pending and `- [x]` for completed tasks.
- Conditional items are prefixed with an italic condition (e.g., `_If you need an apartment lease_:`).
- File references are placed in parentheses next to the document name using the PDF filename (e.g., "Project Deployment Memo (ProjectPlacementMemorandum-JaehoonSong.pdf)").

### Progress Tracking

When the user confirms a task is completed:

1. Change `- [ ]` to `- [x]`.
2. Append a **boldfaced** italic completion note: `**_(Completed on MM/DD/YYYY)_**`.
3. If additional context exists (e.g., an HR case number), include it: `**_(Completed on MM/DD/YYYY: Approved by HR in CASE-NNNNNN)_**`.

When the user confirms a task is skipped:

1. Keep the checkbox as `- [ ]`.
2. Append a **boldfaced** italic skip note with the reason: `**_(Skipped: reason provided by user)_**`.

When a task is partially complete or blocked:

1. Keep the checkbox as `- [ ]`.
2. Append a **boldfaced** italic note explaining the current state: `**_(Note: description of current state)_**`.

Do not backdate or estimate completion dates. Use only dates the user explicitly provides or that appear in source documents.

## Steps

Pipeline: **Gather -> Classify -> Draft Context -> Draft Actions -> Cross-check -> Mark Progress**

### 1. Gather

- Read every source file in full.
- Build a **source inventory** listing each file and its key sections or topics.
- Build a **fact inventory** of every concrete number, date, rate, name, contact, restriction, and deadline found across all sources.
- Flag any facts that conflict across sources for resolution with the user.

### 2. Classify

- Invoke `sequentialthinking` to determine the logical domain groupings for the Key Context section and the action groupings for the checklists.
- Context domains should be ordered from most immediately relevant (placement, pay) to least (peripheral policies).
- Actions should be ordered by urgency: immediate one-time tasks first, ongoing recurring tasks second, optional or conditional tasks last.
- Map every item in the fact inventory to exactly one context domain. Map every actionable obligation to exactly one action group. No fact or obligation should be orphaned or duplicated.

### 3. Draft Context

- Write each context subsection following the Formatting Rules above.
- For every monetary figure, verify the arithmetic and show the explicit calculation in a table.
- For every policy, explain what it is, who it applies to, and whether it applies to the user.
- Do not use abbreviations or shorthand in tables. Write all units and phrases in full.

### 4. Draft Actions

- Write each action group following the Formatting Rules above.
- Each checklist item must be a single concrete behavior (e.g., "Log in to XcelHR", not "Handle your HR stuff").
- Include file references, email addresses, and phone numbers inline where the user will need them.

### 5. Cross-check

- Verify that every fact from the source inventory appears in the Key Context section.
- Verify that every actionable obligation from the source files appears in the Action Checklists.
- Verify that no figure is assumed or estimated without being labeled as such.
- Verify that all tables use full words and no shorthand.

### 6. Mark Progress

- If the user provides evidence of completed tasks (emails, pay stubs, verbal confirmation), update the checklist items with boldfaced completion notes including the date and any reference numbers.
- If the user provides evidence that a task does not apply, mark it with a boldfaced skip note and the reason.

## Required MCP Servers

| Server | Key Functions Used |
| --- | --- |
| `large-file` | `read_large_file_chunk`, `get_file_structure`, `search_in_large_file` |
| `local-filesystem` | `read_multiple_files`, `write_file`, `list_directory` |
| `sequential-thinking` | `sequentialthinking` |

## Verification Checklist

- [ ] Every source file was read in full before drafting.
- [ ] The Key Context section covers every domain present in the source material.
- [ ] Every monetary figure includes an explicit, fully worded calculation in a table.
- [ ] No abbreviations or shorthand appear in table cells.
- [ ] Policies are explained comprehensively, not just labeled.
- [ ] Inapplicable policies are still explained, with a clear statement of why they do not apply.
- [ ] Required and Optional action groups are separated by a horizontal rule.
- [ ] Every checklist item is a single, concrete, sequential behavior.
- [ ] Conditional items are prefixed with an italic condition.
- [ ] Completed tasks have a boldfaced italic note with the date.
- [ ] Skipped tasks have a boldfaced italic note with the reason.
- [ ] No completion dates were assumed or estimated.
- [ ] File references use the actual PDF filename in parentheses.
