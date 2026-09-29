---
inclusion: manual
---

<!------------------------------------------------------------------------------------
   This file is included only when invoked as a slash command (`/<filename>`)
   in chat. Use it for prompts and instructions you want to run on demand —
   the manual replacement for user-triggered hooks.

   Learn about inclusion modes: https://kiro.dev/docs/steering/#inclusion-modes
------------------------------------------------------------------------------------->

# Architecture Documentation Organization

Use this when reorganizing or refactoring arbitrary Markdown into a rigorous architecture document structured by the **C4 model** (System Context, Container, Component, Code) and cross-referenced to the **4+1 architectural view model** ([Kruchten, IEEE Software, 1995](https://en.wikipedia.org/wiki/4%2B1_architectural_view_model)) under **ISO/IEC/IEEE 42010**. The input is raw: a file that mixes UML fragments, diagrams, and prose at inconsistent abstraction tiers in arbitrary order. The output is one document whose table of contents forms a strict containment hierarchy from the System Context tier down to the Code tier, built by defining the system from the Code tier upward so every higher abstraction rests on concrete foundations.

This steering owns **structure and ordering only**. Diagram styling is delegated to `/doc-md02-visualization`, and per-topic Markdown formatting to `/doc-md01-documentation`; both are applied to the content after this steering has decided where each fragment belongs.

## Terminology

The four tiers are named by their C4 abstraction, never by bare codes such as "L1" in prose. The short **tier name** (Context, Container, Component, Code) is the canonical shorthand. Each tier maps to one or more 4+1 views, which fixes the notation used to describe it. This mapping is the authority sourced from the [C4 model](https://c4model.com/diagrams) and the [4+1 view model](https://en.wikipedia.org/wiki/4%2B1_architectural_view_model). Content was rephrased for compliance with licensing restrictions.

| Tier | C4 Abstraction | 4+1 View(s) | Governing Question | Scope of Concern |
| --- | --- | --- | --- | --- |
| 1 | System Context | Scenarios (Use Case) | Who and what does the system interact with across the enterprise? | Whole system as a black box among actors and neighboring systems |
| 2 | Container | Physical (Deployment) + Process | What separately deployable units exist and how do they communicate at runtime? | One product or repository cluster and its runtime topology |
| 3 | Component | Development (Implementation) | How is a single deployable unit decomposed into modules and their responsibilities? | One codebase, its packages, and internal boundaries |
| 4 | Code | Logical | How are individual types, contracts, and state models implemented? | Classes, interfaces, schemas, and state machines |

> [!NOTE] Tier numbers exist only for describing nesting depth and adjacency. In headings and prose the tier is always written by name (for example "Container tier"), not as "L2".

## Guiding Principles

Four invariants govern every run.

> [!IMPORTANT] **Define bottom-up, present top-down.** Understanding is built from the Code tier upward, because a container cannot be described honestly without knowing the components inside it, and a component cannot be described without its classes. Once the tiers are understood from the bottom, the finished document is _presented_ top-down, opening at the System Context tier so a reader descends from context into detail.

Understanding order settles how content is composed; containment then settles how it is nested.

> [!IMPORTANT] **The table of contents is a containment tree, not a flat list.** Every tier is nested inside its parent. A Code section belongs to exactly one Component, each Component to exactly one Container, each Container to exactly one System Context. Heading depth encodes this containment. Four tiers laid out as sequential peer sections is incorrect.

Containment holds only when the chain is unbroken, which the third invariant enforces.

> [!IMPORTANT] **No tier may skip its intermediate.** A branch with a missing middle is invalid. If a Container and a Code section are present but the Component that would contain that Code is undefined, the document is incomplete. A missing intermediate tier is a trigger for clarification, never a gap to bridge by invention.

Nesting is one-to-many downward, which the fourth invariant makes explicit.

> [!IMPORTANT] **A parent fans out to many children.** The single-parent rule constrains only the upward direction; downward, one node normally contains several. One System Context holds many Containers, one Container many Components, one Component many Code sections, so a single high-tier section is typically backed by a whole subtree of lower-tier diagrams rather than one. A Container documented with one Component and one Class is usually under-decomposed: expect the fan-out to widen as the tier descends, and treat a higher-tier section that resolves to only a single leaf as a prompt to check whether siblings were missed. Breadth is expected and correct; it is not duplication to be collapsed.

## Diagram Placement Matrix

Each diagram type has exactly one home tier, decided by the abstraction it depicts. When a source fragment is a diagram, this table classifies it directly. When a tier needs a diagram that the source lacks, this table names the correct one to author. This set is **closed**: it lists exactly the diagram types the tier reference authorizes, and it mirrors the worked examples in `/doc-md02-visualization`, which is the authority for how each of these is drawn and styled. No diagram type outside this table is introduced.

| Tier | Primary Diagram | Supporting Diagrams | Depicts |
| --- | --- | --- | --- |
| System Context | C4 System Context | Enterprise Integration / Topology, high-level UML Deployment | Actors, external systems, enterprise-level integration boundaries |
| Container | C4 Container | UML Deployment, system-level UML Sequence | Deployable units, data stores, brokers, runtime nodes, end-to-end flows |
| Component | C4 Component | UML Component, UML Package, service-internal UML Sequence | Modules, layers, ports and adapters, intra-service call paths |
| Code | UML Class | UML State Machine, Entity-Relationship Diagram | Type hierarchies, interfaces, schemas, lifecycle state transitions |

> [!NOTE] A fragment is classified by what it depicts, not by the label the source gave it. A sequence diagram tracing calls between deployable services is a Container-tier artifact, whereas a sequence diagram tracing method calls inside one service is a Component-tier artifact; `/doc-md02-visualization` demonstrates both, once per tier. Detail variants that emphasize a specific interaction dimension, such as a payload-focused sequence exchange, classify under their parent diagram type rather than forming a separate entry.

## Target Table of Contents

The finished table of contents is a containment tree. Heading depth equals tier depth. The example below is a realistic outline for a checkout platform, showing how named sections nest and where each diagram lands.

```text
# Checkout Platform - Architecture                     (System Context tier, H1)
  ## Order Management Service                           (Container tier, H2)
    ### Ordering API Layer                              (Component tier, H3)
      #### Order Aggregate                              (Code tier, H4)
      #### Checkout State Machine                       (Code tier, H4)
    ### Inventory Reservation Module                    (Component tier, H3)
      #### Reservation Entity                           (Code tier, H4)
  ## Payment Service                                    (Container tier, H2)
    ### Charge Processing Component                     (Component tier, H3)
      #### Payment Ledger Schema                         (Code tier, H4)
    ### Gateway Adapter Component                       (Component tier, H3)
      #### Stripe Adapter Interface                     (Code tier, H4)
  ## Notification Service                               (Container tier, H2)
    ### Event Listener Component                        (Component tier, H3)
      #### Delivery Status Enum                         (Code tier, H4)
      #### Template Renderer Class                      (Code tier, H4)
```

Diagrams attach to the section at their home tier: the C4 System Context diagram sits under the H1, a C4 Container and Deployment diagram under the platform's container overview, a C4 Component diagram under each Container section, and a UML Class, State Machine, or ERD under each Code section. Because nesting fans out downward, the counts are not one-to-one: one Container section may carry several Component diagrams, and each Component several Code-tier diagrams (a class model, a state machine, and a schema can all describe one component), so the single System Context diagram at the top sits above dozens of lower-tier diagrams. Every diagram placed or newly authored is drawn and styled per `/doc-md02-visualization`; this steering decides placement, that steering fixes appearance.

Three rules make the tree valid.

- **Single parent.** Each section has exactly one parent one tier above it. A Code section is never a direct child of a Container section.
- **Contiguous depth.** Heading depth descends by exactly one tier at a time and only jumps back up to an existing ancestor. Container directly to Code with no Component between is forbidden.
- **Sibling ordering.** Sections sharing a parent are ordered so prerequisites precede dependents, matching the reading-flow rule in `/doc-md01-documentation`.

## Permitted Tier Windows

A document need not span all four tiers. It may cover a contiguous **window**, and the window is chosen by what the source actually defines.

- **Valid windows are contiguous:** Context alone; Context through Container; Container through Component; Component through Code; Context through Component; Container through Code; or the full Context through Code.
- **A window has one top and one bottom, with everything between present.** Context through Component is valid. Context plus Component with no Container between them is not.
- **A gap inside the window triggers clarification, never assumption.** If the material implies a Code section exists but names no Component to contain it, stop and ask which component owns it rather than fabricating one.

> [!NOTE] The bottom of the window is decided first, because it anchors the bottom-up definition pass. The window may be narrower than the full four tiers, but within it the containment invariant is absolute.

## Pipeline

The run proceeds Inventory, Classify, Anchor, Build, Reconcile, Present, Verify. A phase loops back when it exposes a gap in an earlier one.

### 1. Inventory

- Read the entire source in full. Do not skim.
- List every discrete fragment (each diagram, UML block, table, prose section, stray definition) and record the abstraction cue it carries.
- This inventory is the checklist reconciled in Reconcile. Nothing may be dropped.

### 2. Classify

- Assign each fragment to exactly one tier using the Terminology table and the Diagram Placement Matrix, ignoring the heading the source gave it. Sources mislabel tiers routinely; reclassify by what the fragment depicts.
- Record each result as a `(tier, fragment)` pair. Flag any fragment that resists a single tier for the Clarification Protocol.

### 3. Anchor (Bottom-Up Definition)

- Identify the lowest tier present and begin there, since it defines the vocabulary every higher tier reuses.
- Work upward one tier at a time. For each Code group, name the Component that contains it; for each Component, name the Container that hosts it; for each Container, name the System Context it belongs to.
- Whenever an upward step names a parent with no supporting fragment, record a **missing intermediate** and prepare a clarification question. Do not invent the parent.

### 4. Build (The Tree)

- Assemble the containment tree from the anchored pairs, attaching each section to its single parent.
- Enforce the three tree rules: single parent, contiguous depth, ordered siblings. Reject any edge that skips a tier.
- Confirm the window is contiguous. If a gap survives Anchor's clarifications, halt rather than emit a broken tree.

### 5. Reconcile

- **Coverage:** every inventoried fragment maps to exactly one section.
- **Containment:** every section has exactly one parent at the tier immediately above it.
- **No skips:** no parent-child edge crosses more than one tier.
- On any failure, loop back to Classify or Anchor rather than patching output.

### 6. Present (Top-Down)

- Emit top-down: System Context first, then its Container children, each Container's Component children, each Component's Code children, depth-first in sibling order.
- Map tier to heading depth consistently. The window's top tier becomes the H1 title and each descending tier takes the next heading level, so a Container-through-Code window makes the Container the H1.
- Attach each diagram to its home-tier section per the Diagram Placement Matrix, then apply `/doc-md01-documentation` formatting and `/doc-md02-visualization` styling. This steering places sections; those two dress them.

### 7. Verify

Run the Verification Checklist before declaring the document organized.

## Clarification Protocol

When a missing intermediate or an ambiguous classification appears, pause and ask a targeted question rather than guessing. Frame each question around the specific gap.

- **Missing intermediate:** "The material defines the `{Code section}` type but names no component that contains it. Which component owns it, or should the Component tier be documented?"
- **Ambiguous classification:** "`{fragment}` could sit at the Container or the Component tier depending on whether it is separately deployable. Is it deployed on its own?"
- **Undefined bottom:** "The document describes containers but never their internal components or classes. Should the lower tiers be authored, or is the Container tier the intended bottom of scope?"

Proceed only once the answer restores a contiguous window with no internal gaps.

## Zero-Destructive Reorganization

- **Reorder, do not discard.** Reorganization relocates fragments into the tree; it never deletes source content. Every inventoried fragment must survive into the output at its correct section.
- **Preserve corrected legacy.** A misleveled or outdated fragment is relocated and annotated, not dropped, consistent with the legacy-handling rule in `/doc-md01-documentation`.
- **Idempotency.** Running this on an already-organized document produces the same tree; a document that already satisfies the invariant is left structurally unchanged.

## Verification Checklist

- [ ] Every source fragment is inventoried and classified to exactly one tier.
- [ ] Classification follows the Terminology table and Diagram Placement Matrix, not the source's original headings.
- [ ] Each diagram sits at its home tier per the Diagram Placement Matrix.
- [ ] Every placed or authored diagram is drawn and styled per `/doc-md02-visualization`.
- [ ] Downward fan-out is preserved: a parent with only one child was checked for missed siblings, not treated as complete by default.
- [ ] The lowest present tier was anchored first and definitions were built bottom-up.
- [ ] The document is presented top-down, with heading depth equal to tier depth.
- [ ] Every section has exactly one parent at the tier immediately above it.
- [ ] No parent-child edge skips a tier; the tier window is contiguous.
- [ ] Every missing intermediate tier was raised as a clarification, never invented.
- [ ] Siblings are ordered so prerequisites precede dependents.
- [ ] No source content was discarded during reorganization.
