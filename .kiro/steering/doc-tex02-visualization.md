---
inclusion: manual
---

<!------------------------------------------------------------------------------------
   This file is included only when invoked as a slash command (`/<filename>`)
   in chat. Use it for prompts and instructions you want to run on demand —
   the manual replacement for user-triggered hooks.

   Learn about inclusion modes: https://kiro.dev/docs/steering/#inclusion-modes
------------------------------------------------------------------------------------->

# Architecture Diagram Visualization (LaTeX / tikz-uml Edition)

When producing architecture diagrams for LaTeX documents, this specification is followed. It establishes all visual and structural standards with respect to the official public reference of the `tikz-uml` package (authored by Nicolas Kielbasiewicz) alongside standard PGF/TikZ libraries (`positioning`, `fit`, `calc`, `arrows.meta`, `shapes.geometric`, `shapes.misc`, `backgrounds`).

Authority is split in two. **Rules** are absolute invariants that every diagram must satisfy. **Conventions** are project-adjustable defaults: verify each by prompt before generating; if no preference is stated, the default is applied automatically.

> [!IMPORTANT] **Mandatory Physical Package Prerequisite (`tikz-uml.sty`):** Because `tikz-uml` is not bundled in standard CTAN repositories (TeX Live, MiKTeX), `tikz-uml.sty` must physically reside alongside the `.tex` files or within the active `TEXINPUTS` search path. Without `tikz-uml.sty` present in the working compilation directory, LaTeX cannot resolve `\usepackage{tikz-uml}` and terminates immediately with `! LaTeX Error: File 'tikz-uml.sty' not found.`. Ensure the style file is copied into the document folder before invoking LaTeX compilers.

> [!NOTE] **Official Standard Grounding:** All diagram styling adheres to the publication-grade minimal coloring standard native to `tikz-uml`. Identity and structural classifications are conveyed strictly by official UML constructs and stereotypes rather than ad-hoc color overloading. Global styling is managed centrally via `\tikzumlset`.

---

## Rules (Absolute)

These rules are non-negotiable. A diagram that violates any rule is incorrect.

- **R1. Authoritative UML 2.0 Semantic Modeling.** Identity, structure, and architectural roles are conveyed strictly by official UML constructs rather than ad-hoc color overloading:
  - Classes and Interfaces use `\umlclass` and `\umlinterface`. Memberless nodes use the `simple` option.
  - Packages and Namespaces use `\begin{umlpackage}` with tabbed-folder headers.
  - Components use `\begin{umlcomponent}` or `\umlbasiccomponent`.
  - Sequence diagrams use official lifeline macros: `\begin{umlseqdiag}`, `\umlobject`, `\umldatabase`, and `\umlactor`.
  - Official stereotypes (`type=database`, `«SaaS»`, `«repository»`, `«service»`) natively convey architectural classifications.
- **R2. Minimal Coloring Standard.** Diagram styling adheres to publication-grade minimal coloring:
  - Crisp black strokes (`draw=black`) and high-legibility black typography (`text=black`) are maintained across all elements and arrows.
  - Internal application elements adopt the official `tikz-uml` light pastel palette: `yellow!15` for classes, components, and objects; `blue!12` for packages; `white` for execution activations; and `green!12` for notes.
  - External systems, message brokers, and source control repositories adopt clean neutral tones (`fill=black!5` or `white`), providing subtle visual separation without color bloat.
  - Arbitrary multi-color palettes (such as distinct strokes and fills for each scope tier and node type) are strictly eliminated.
- **R3. Centralized Configuration via `\tikzumlset`.** Global typography, padding, borders, and default fills are defined centrally in the preamble via `\tikzumlset`. Individual diagrams avoid repetitive per-element color declarations.
- **R4. Official Relationship Macros.** All relationships use official non-deprecated `tikz-uml` macros: `\umluniassociate`, `\umldepend`, `\umlunicompose`, `\umlimplement`, `\umlimport`, and `\umlinherit`. Deprecated aliases (`\umluniassoc`, `\umlcompo`, `\umldep`, `\umlimpl`) are prohibited.
- **R5. Codebases Never Live Inside a Runtime Domain.** A domain is a runtime host where code executes, not where code is pushed. Repositories belong strictly in the Source Control (VCS) boundary outside all domains. The repository-to-runtime link crosses inward as a bold CI/CD deployment association (`line width=1.3pt`).
- **R6. Edge Semantics and Explicit Naming.** Synchronous calls are solid arrows; asynchronous delivery and broker ingestion are dashed or dotted arrows; CI/CD deploys are bold arrows. Every call edge explicitly names initiator and callee, stating the operation and protocol (e.g., `REST POST /orders`, `gRPC Charge`, `SQL R/W`).
- **R7. Sequence Diagram Precision.** Lifelines use `no ddots` on `\umlobject` to eliminate spurious trailing colons and guarantee baseline alignment. Interactions use nested `\begin{umlcall}` blocks; asynchronous calls specify `type=asynchron`.
- **R8. Show Raw Data, Not Prose, for API Exchanges.** When documenting an API exchange in detail, actual verbatim JSON payloads are shown in dedicated note cards positioned cleanly below sequence lifelines.
- **R9. Boundary Labels State Identity Only.** Boundary labels lead with the opaque identifier and place human-readable names in parentheses, e.g., `ca7832 (Payments Domain)`. Redundant scope tags (such as `(Physical Host)`) are forbidden.
- **R10. Flowcharts via Pure TikZ.** Because UML 2.0 standardizes Activity diagrams rather than flowcharts, algorithmic logic is drawn with pure TikZ nodes aligned with the minimal publication palette.

---

## Conventions (Project-Adjustable)

Each convention is a decision point verified by prompt before generation. If the user gives no answer, the stated **default** applies automatically.

- **C1. Project and domain naming.** Service repos are named `{project-name}-{domain-id}`, where the domain id is a short opaque token (e.g., `ca2451`). Default project: `ydjs`.
- **C2. Infra repo suffix.** The infrastructure repo is the service-repo name plus an `-infra` suffix (for example, `ydjs-ca2451-infra`). The monorepo infrastructure repo follows the same rule.
- **C3. Infra-repo cardinality.** Default is one `-infra` repo per service repo, holding all environments (prod, staging) as branches or folders. Alternative: one infra repo per environment.
- **C4. Session cardinality.** Default is one service repo deployed to multiple sessions (namespaces) per domain. Alternative: one repo per single session.
- **C5. Message broker.** Default async ingestion path is **Amazon MQ**, the managed broker for Apache ActiveMQ and RabbitMQ. Swap per project.
- **C6. External vendors.** Example diagrams use Auth0 (identity) and Stripe (payments) as SaaS placeholders; replace with the project's actual vendors.
- **C7. Boundary label: id first, name in parentheses.** A boundary label leads with the id and puts the human name in parentheses, e.g., `ca7832 (Payments Domain)`. Service nodes carry only their own name (`order-svc`).
- **C8. Service and data tiers are separate domains.** The application tier and the data tier run on different hosts in different domains, so a database is not drawn inside the service's domain. Each datastore gets its own data domain: MongoDB NoSQL domain (`db5590`) and PostgreSQL SQL domain (`db6120`).
- **C9. Raw payload format.** Default is compact JSON shown verbatim in dedicated payload cards below sequence diagrams.
- **C10. Participant styling.** In sequence diagrams, `\umlobject` is invoked with `no ddots` for clean, compact headers aligned to the minimal publication palette.

---

## Centralized Configuration Template

Global `tikz-uml` and PGF/TikZ styles are defined centrally in the LaTeX preamble:

```latex
% --- Required Preamble Packages -------------------------------------------
\usepackage[T1]{fontenc}
\usepackage[utf8]{inputenc}
\usepackage[svgnames,dvipsnames]{xcolor}
\usepackage{tikz-uml}
\usetikzlibrary{shapes.geometric, shapes.misc, positioning, fit, arrows.meta, calc, backgrounds}

% =========================================================================
% Official tikz-uml Configuration: Minimal Coloring Standard
% =========================================================================
\tikzumlset{
  font=\footnotesize,
  draw=black,
  text=black,
  package draw=black,
  package fill=blue!12,
  class draw=black,
  class fill=yellow!15,
  component draw=black,
  component fill=yellow!15,
  object draw=black,
  object fill=yellow!15,
  call draw=black,
  call fill=white,
  call padding=3,
  call dt=5,
  note draw=black!70,
  note fill=green!12
}

% --- Non-UML Flowchart & Topology styles (Pure TikZ, minimal palette) ----
\tikzset{
  fcproc/.style={rounded rectangle, draw=black, fill=white, thick,
    text=black, font=\footnotesize, minimum height=2.5em, inner xsep=2.0ex, align=center},
  fcdec/.style={diamond, aspect=1.8, draw=black, fill=yellow!10, thick,
    text=black, font=\footnotesize, inner sep=0.9ex, align=center},
  fcterm/.style={draw=black!70, fill=black!5, thick, text=black,
    font=\footnotesize, minimum height=2.3em, inner xsep=2.0ex, align=center},
  fcedge/.style={-{Stealth[length=2.2mm]}, thick, font=\scriptsize},
  edgeBadge/.style={fill=white, inner sep=1.5pt, font=\scriptsize, text=black},
  physbox/.style={draw=black, line width=1.4pt, rounded corners=3mm, inner sep=4.5mm},
  logbox/.style={draw=black!70, dashed, line width=0.9pt, rounded corners=2.5mm, inner sep=3.5mm},
  % Deployment styles
  depRepo/.style={draw=black, fill=black!5, thick, font=\footnotesize, minimum height=2.2em, inner xsep=1.6ex, align=center},
  depPod/.style={rounded rectangle, draw=black, fill=yellow!15, thick, font=\footnotesize, minimum height=2.2em, inner xsep=1.8ex, align=center},
  depDb/.style={cylinder, shape aspect=0.4, draw=black, fill=yellow!15, thick, font=\footnotesize, shape border rotate=90, minimum height=3.0em, minimum width=3.0em, align=center},
  depSaaS/.style={draw=black, fill=black!5, thick, font=\footnotesize, minimum height=2.2em, inner xsep=1.8ex, align=center},
  depCicd/.style={-{Stealth[length=2.5mm]}, line width=1.3pt, draw=black},
  depCall/.style={-{Stealth[length=2.2mm]}, thick, draw=black, font=\scriptsize},
  depDotted/.style={-{Stealth[length=2mm]}, thick, dashed, draw=black, font=\scriptsize},
  % Payload card
  payloadCard/.style={draw=black!70, fill=black!2, rounded corners=2mm, thick, inner sep=2.5mm, align=left}
}
```

---

## Worked Examples (Thirteen Architectural Views)

Thirteen views represent the microservice architecture (MSA): two app domains (Orders `ca2451`, Payments `ca7832`), two heterogeneous data domains (MongoDB `db5590`, PostgreSQL `db6120`) per C8, logical sessions inside the app domains, a Source Control boundary holding the repos (per R5), and black-boxed upstream domains that publish into Amazon MQ (per C5). Together they exercise every architectural construct in pure `tikz-uml` style with minimal coloring.

The examples are ordered **bottom-up by C4 abstraction tier**, Code first and System Context last, mirroring the definition order in `/doc-tex03-organization`: a tier can only be drawn honestly once the tier beneath it is understood, so the reader climbs from a single class model up to the whole enterprise landscape.

Scale is the axis that separates the tiers, so each diagram is scoped to make its abstraction level visible. A Code-tier diagram stays inside one type or one aggregate; a Component-tier diagram stays inside one deployable unit; a Container-tier diagram spans several deployable units across domains; a System-Context diagram collapses the whole platform into one box. Two diagram types deliberately recur at more than one tier, and the pair shows the scale shift explicitly: the **sequence diagram** appears once at the Component tier (calls between objects inside `order-svc`) and once at the Container tier (calls across services and domains).

Nesting also fans out downward: one System Context holds many Containers, one Container many Components, one Component many Code artifacts, so a single high-tier view normally sits above a whole subtree of lower-tier diagrams rather than one. The thirteen views below are one illustrative slice through that tree, not a one-to-one census.

### Tier 4 -- Code and Design (Logical View)

The implementation tier. Scope is a single class model, one aggregate, or one schema; nothing here crosses a service boundary. Class-type nodes adopt the `yellow!15` fill; data models use the `type=database` node type.

#### View 1: Class Diagram (order-svc Domain Model)

The internal object model of `order-svc`. Rendered in official `tikz-uml` style with explicit member compartments, barycentric relationship anchors, and complete realization notation.

```latex
\begin{center}
\begin{tikzpicture}[scale=0.82, transform shape]
\begin{umlpackage}[name=ordersPkg]{orders}
  \umlclass[x=0, y=0, width=5.0cm]{OrderService}{
    -- repo : OrderRepository
  }{
    + createOrder(cmd : CreateOrderCmd) : Order \\
    + confirm(id : UUID) : void
  }

  \umlclass[x=7.5, y=0, width=5.0cm]{Order}{
    + id : UUID \\
    + status : OrderStatus
  }{
    + total() : Money
  }

  \umlclass[x=7.5, y=-4.8, width=5.0cm]{LineItem}{
    + sku : UUID \\
    + qty : int \\
    + price : Money
  }{
    + subtotal() : Money
  }

  \umlinterface[x=0, y=-4.8, width=5.0cm]{InventoryPort}{}{
    + reserve(sku : UUID, qty : int) : bool
  }

  \umlclass[x=0, y=-8.8, width=5.0cm]{InventoryAdapter}{
    -- client : StockServiceClient
  }{
    + reserve(sku : UUID, qty : int) : bool
  }
\end{umlpackage}

\umluniassociate[name=relCreate, geometry=--, arg={creates}, pos=0.5, style={edgeBadge}]{OrderService}{Order}
\umlunicompose[name=relContains, geometry=--, mult2={*}, pos2=0.85, style={right=3pt}]{Order}{LineItem}
\node[right=3pt, edgeBadge] at (relContains-middle) {contains};

\umldepend[name=relPort, geometry=--]{OrderService}{InventoryPort}
\node[right=3pt, edgeBadge] at (relPort-middle) {\guillemotleft uses\guillemotright};

\umlimplement[geometry=--]{InventoryAdapter}{InventoryPort}
\end{tikzpicture}
\end{center}
```

#### View 2: State Machine Diagram (Order Lifecycle)

A Code-tier lifecycle model for the `Order` aggregate, drawn with native `tikz-uml` state macros: `\umlstateinitial` and `\umlstatefinal` for the pseudostates, `\umlbasicstate` for each concrete state, and `\umltransition` for the trigger-labeled transitions (R1, R4). Concrete states take the class fill (`yellow!15`) so the diagram sits visually in the Code tier; the initial and final pseudostates keep their default `tikz-uml` glyphs.

```latex
\begin{center}
\begin{tikzpicture}[scale=0.86, transform shape]
  \umlstateinitial[x=0, y=0, name=start]

  \umlbasicstate[x=0, y=-1.8, name=draft, fill=yellow!15]{Draft}
  \umlbasicstate[x=0, y=-4.2, name=review, fill=yellow!15]{UnderReview}
  \umlbasicstate[x=0, y=-6.6, name=approved, fill=yellow!15]{Approved}
  \umlbasicstate[x=0, y=-9.0, name=confirmed, fill=yellow!15]{Confirmed}
  \umlbasicstate[x=0, y=-11.4, name=shipped, fill=yellow!15]{Shipped}

  \umlbasicstate[x=3.8, y=-1.8, name=expired, fill=yellow!15]{Expired}
  \umlbasicstate[x=-3.8, y=-4.2, name=rejected, fill=yellow!15]{Rejected}

  \umlstatefinal[x=0, y=-13.8, name=done]

  \umltransition{start}{draft}
  \umltransition[arg={submit}, pos=0.5]{draft}{review}
  \umltransition[arg={authorize payment}, pos=0.5]{review}{approved}
  \umltransition[arg={reserve inventory}, pos=0.5]{approved}{confirmed}
  \umltransition[arg={dispatch}, pos=0.5]{confirmed}{shipped}
  \umltransition{shipped}{done}

  \umltransition[arg={timeout}, pos=0.5]{draft}{expired}
  \umltransition[arg={decline}, pos=0.5]{review}{rejected}

  \umlVHtransition{expired}{done}
  \umlVHtransition{rejected}{done}
\end{tikzpicture}
\end{center}
```

#### View 3: Entity-Relationship Diagram (Orders Schema)

A Code-tier data model for the orders datastore. `tikz-uml` has no native ER construct, so entities are drawn as `\umlclass` nodes carrying their attribute compartments (with `PK`, `FK`, `UK` markers) and associations carry crow's-foot multiplicity (`1`, `*`, `0..1`), consistent with R10's rule that constructs UML lacks are rendered in disciplined pure style rather than invented. Entities take the `type=database` classification because a schema models persisted tables.

```latex
\begin{center}
\begin{tikzpicture}[scale=0.74, transform shape]
  \umlclass[x=0, y=0, type=database, width=3.8cm]{CUSTOMER}{
    + id : uuid \quad PK \\
    + email : string \quad UK \\
    + display\_name : string
  }{}

  \umlclass[x=6.2, y=0, type=database, width=3.8cm]{ORDER}{
    + id : uuid \quad PK \\
    + customer\_id : uuid \quad FK \\
    + status : string \\
    + total\_cents : int
  }{}

  \umlclass[x=12.4, y=0, type=database, width=3.8cm]{PAYMENT}{
    + id : uuid \quad PK \\
    + order\_id : uuid \quad FK \\
    + charge\_ref : string
  }{}

  \umlclass[x=0, y=-5.2, type=database, width=3.8cm]{PRODUCT}{
    + id : uuid \quad PK \\
    + sku : string \quad UK \\
    + price\_cents : int
  }{}

  \umlclass[x=6.2, y=-5.2, type=database, width=3.8cm]{LINE\_ITEM}{
    + id : uuid \quad PK \\
    + order\_id : uuid \quad FK \\
    + product\_id : uuid \quad FK \\
    + qty : int
  }{}

  \umlassociate[arg={places}, mult1={1}, mult2={*}, pos=0.5, pos1=0.2, pos2=0.8, style={above=2pt, edgeBadge}]{CUSTOMER}{ORDER}
  \umlassociate[arg={contains}, mult1={1}, mult2={1..*}, pos=0.5, pos1=0.2, pos2=0.8, style={right=2pt, edgeBadge}]{ORDER}{LINE\_ITEM}
  \umlassociate[arg={settled by}, mult1={1}, mult2={0..1}, pos=0.5, pos1=0.2, pos2=0.8, style={above=2pt, edgeBadge}]{ORDER}{PAYMENT}
  \umlassociate[arg={listed in}, mult1={1}, mult2={*}, pos=0.5, pos1=0.2, pos2=0.8, style={above=2pt, edgeBadge}]{PRODUCT}{LINE\_ITEM}
\end{tikzpicture}
\end{center}
```

### Tier 3 -- Component (Development View)

The module tier. Scope is the inside of a single deployable unit; the view stops at that service's own boundary and never spans two services. Internal layers take the component fill; the sequence diagram here traces calls between those layers, not between services.

#### View 4: Component Diagram (Inside order-svc)

The decomposition of the single `order-svc` container into its internal layers, staying entirely within that one deployable unit (contrast the Container-tier integration view below, which spans several). The Clean Architecture port and adapter appear as an interface and its realizing class; the outbound datastore call names its protocol (R6).

```latex
\begin{center}
\begin{tikzpicture}[scale=0.82, transform shape]
  \begin{umlpackage}[x=0, y=0, name=svc]{order-svc}
    \umlbasiccomponent[x=0, y=1.6, name=ctrl]{OrderController}
    \umlbasiccomponent[x=0, y=-1.4, name=appsvc]{OrderService}
    \umlinterface[x=-3.2, y=-4.4, name=port, simple]{InventoryPort}{}{}
    \umlbasiccomponent[x=-3.2, y=-6.8, name=adapter]{InventoryAdapter}
    \umlbasiccomponent[x=3.2, y=-4.4, name=repo]{OrderRepository}
  \end{umlpackage}

  \umlclass[x=0, y=-9.8, simple, type=database, name=mongo, fill=white]{MongoDB}{}{}

  \umluniassociate[geometry=--, arg={REST POST /checkout}, pos=0.5, style={edgeBadge}]{ctrl}{appsvc}
  \umluniassociate[geometry=--, arg={reserve}, pos=0.5, style={edgeBadge}]{appsvc}{port}
  \umluniassociate[geometry=--, arg={save order}, pos=0.5, style={edgeBadge}]{appsvc}{repo}
  \umlimplement[geometry=--]{adapter}{port}
  \umluniassociate[geometry=--, arg={Mongo R/W}, pos=0.5, style={edgeBadge}]{adapter}{mongo}
  \umluniassociate[geometry=--, arg={Mongo R/W}, pos=0.5, style={edgeBadge}]{repo}{mongo}
\end{tikzpicture}
\end{center}
```

#### View 5: Package Diagram (Monorepo Namespace Layout)

How the `ydjs.ca2451` monorepo is partitioned into code packages. Classes are rendered in title-only mode to prevent empty compartment artifacts, with standard «import» stereotypes positioned cleanly above dependency arrows.

```latex
\begin{center}
\begin{tikzpicture}[scale=0.74, transform shape]
\begin{umlpackage}[name=pkgRoot, fill=black!4]{ydjs.ca2451}
  \begin{umlpackage}[x=0, y=0, name=pkgApi, fill=white]{Api}
    \umlclass[simple, fill=white]{Api::OrderController}{}{}
  \end{umlpackage}

  \begin{umlpackage}[x=5.6, y=0, name=pkgDomain, fill=white]{Domain}
    \umlclass[simple, x=0, y=0, name=svc, fill=white]{Domain::OrderService}{}{}
    \umlclass[simple, x=0, y=-3.0, name=model, fill=white]{Domain::Order}{}{}
  \end{umlpackage}

  \begin{umlpackage}[x=11.2, y=0, name=pkgInfra, fill=white]{Infra}
    \umlclass[simple, fill=white]{Infra::InventoryAdapter}{}{}
  \end{umlpackage}
\end{umlpackage}

\umldepend[name=depApi, geometry=--]{Api::OrderController}{svc}
\node[above=2pt, edgeBadge] at (depApi-middle) {\guillemotleft import\guillemotright};

\umluniassociate[geometry=--, arg={access}, pos=0.5, style={right=2pt, edgeBadge}]{svc}{model}

\umldepend[name=depInfra, geometry=--]{svc}{Infra::InventoryAdapter}
\node[above=2pt, edgeBadge] at (depInfra-middle) {\guillemotleft import\guillemotright};
\end{tikzpicture}
\end{center}
```

#### View 6: Service-Internal Sequence (order-svc Checkout Handling)

The **Component-tier** sequence diagram, the first of the two sequence views. Every lifeline is a layer **inside** `order-svc` (plus its own datastore), so the whole interaction sits within one deployable unit. Compare this with the Container-tier system sequence further down, whose lifelines are whole services in different domains. Lifelines use `no ddots` for crisp alignment (R7).

```latex
\begin{center}
\tikzumlset{call padding=3.5, call dt=5}
\begin{tikzpicture}[scale=0.80, transform shape]
\begin{umlseqdiag}
  \umlactor[class={}, no ddots, x=0]{Client}
  \umlobject[no ddots, x=2.5]{OrderController}
  \umlobject[no ddots, x=5.6]{OrderService}
  \umlobject[no ddots, x=8.8]{InventoryAdapter}
  \umlobject[no ddots, x=12.0]{OrderRepository}
  \umldatabase[no ddots, x=15.0]{MongoDB}

  \begin{umlcall}[op={POST /checkout}, return={201 Created}]{Client}{OrderController}
    \begin{umlcall}[op={createOrder(cmd)}, return={Order}]{OrderController}{OrderService}
      \begin{umlcall}[op={reserve(sku, qty)}, return={true}]{OrderService}{InventoryAdapter}
        \begin{umlcall}[op={conditional update}, return={reserved}]{InventoryAdapter}{MongoDB}
        \end{umlcall}
      \end{umlcall}
      \begin{umlcall}[op={save(order)}, return={persisted}]{OrderService}{OrderRepository}
        \begin{umlcall}[op={insert order}, return={ack}]{OrderRepository}{MongoDB}
        \end{umlcall}
      \end{umlcall}
    \end{umlcall}
  \end{umlcall}
\end{umlseqdiag}
\end{tikzpicture}
\end{center}
```

### Tier 2 -- Container (Physical and Process Views)

The runtime tier. Scope spans several deployable units across separate domains, but never opens a single unit's internal layers. Services take the component fill, datastores the database node type, repos and external SaaS the neutral tones, each inside its own Physical-host boundary.

#### View 7: C4 Container (Platform Runtime Units)

The Container view proper, decomposing the platform into its separately deployable units without opening any one of them (contrast the internal component view above). Each container sits inside its Physical-host domain package (C8); datastores keep the database type in their own data domains; the broker and vendors are neutral externals. This is the view most teams stop at, since Context plus Container suffices for most audiences.

```latex
\begin{center}
\begin{tikzpicture}[scale=0.74, transform shape]
  \node[depSaaS] (shopper) at (0, 3.5) {Shopper};

  \begin{umlpackage}[x=4.2, y=3.5, name=ordersDom]{ca2451 (Orders Domain)}
    \umlbasiccomponent[x=0, y=0, name=ordSvc]{order-svc}
  \end{umlpackage}

  \begin{umlpackage}[x=4.2, y=-1.0, name=payDom]{ca7832 (Payments Domain)}
    \umlbasiccomponent[x=0, y=0, name=paySvc]{payment-svc}
  \end{umlpackage}

  \node[depSaaS] (mq) at (0, -2.5) {Amazon MQ};

  \begin{umlpackage}[x=4.2, y=-5.8, name=notifyDom]{ca9310 (Notification Domain)}
    \umlbasiccomponent[x=0, y=0, name=notifySvc]{notification-svc}
  \end{umlpackage}

  \begin{umlpackage}[x=10.8, y=3.5, name=mongoDom]{db5590 (NoSQL)}
    \umlclass[x=0, y=0, simple, type=database, name=mongo, fill=white]{MongoDB}{}{}
  \end{umlpackage}

  \begin{umlpackage}[x=10.8, y=-1.0, name=sqlDom]{db6120 (SQL)}
    \umlclass[x=0, y=0, simple, type=database, name=pg, fill=white]{PostgreSQL}{}{}
  \end{umlpackage}

  \node[depSaaS] (idp) at (10.8, 6.0) {Auth0};
  \node[depSaaS] (psp) at (10.8, -3.2) {Stripe};

  \draw[depCall] (shopper) -- node[edgeBadge, above]{REST POST /checkout} (ordSvc.west);
  \umluniassociate[geometry=--, arg={Mongo R/W}, pos=0.5, style={edgeBadge}]{ordSvc}{mongo}
  \umluniassociate[geometry=--, arg={gRPC Charge}, pos=0.35, style={edgeBadge}]{ordSvc}{paySvc}
  \umluniassociate[geometry=--, arg={SQL R/W}, pos=0.5, style={edgeBadge}]{paySvc}{pg}
  \draw[depDotted] (ordSvc.north) |- node[edgeBadge, above, pos=0.75]{OIDC} (idp.west);
  % Route Stripe cleanly through the eastern corridor between payDom and sqlDom
  \draw[depDotted] (paySvc.east) ++(0, -0.35) -| (7.6, -3.2) -- node[edgeBadge, above, pos=0.6]{REST /charges} (psp.west);
  \draw[depDotted] (paySvc.west) -| node[edgeBadge, above, pos=0.25]{publish payment.settled} (mq.north);
  \draw[depDotted] (mq.south) |- node[edgeBadge, pos=0.75]{deliver} (notifySvc.west);
\end{tikzpicture}
\end{center}
```

#### View 8: Deployment Diagram (Multi-Session Runtime Topology)

Each app-tier domain runs two sessions, prod and staging (C4). Repos stay in Source Control (R5) deploying to both pods on bold CI/CD edges. Direct orthogonal routing with dedicated corridors prevents line crossing and title collisions.

```latex
\begin{center}
\begin{tikzpicture}[scale=0.78, transform shape]
  % Ingress Queue
  \node[depSaaS] (mq) at (4.8, 4.4) {Amazon MQ};

  % West Column: Source Control Repositories
  \node[depRepo] (r1) at (0, 1.5) {ydjs-ca2451};
  \node[depRepo, below=4mm of r1] (r1i) {ydjs-ca2451-infra};

  \node[depRepo] (r2) at (0, -3.5) {ydjs-ca7832};
  \node[depRepo, below=4mm of r2] (r2i) {ydjs-ca7832-infra};

  % Center Columns: Prod & Staging Compute Pods
  \node[depPod] (opA) at (4.8, 1.5) {order-svc pod A};
  \node[depPod] (opB) at (8.8, 1.5) {order-svc pod B};

  \node[depPod] (ppA) at (4.8, -3.5) {payment-svc pod A};
  \node[depPod] (ppB) at (8.8, -3.5) {payment-svc pod B};

  % East Column: Databases & Third-Party SaaS
  \node[depSaaS] (auth) at (13.6, 4.4) {Auth0 Identity};
  \node[depDb] (mongo) at (13.6, 1.5) {MongoDB\\orders};
  \node[depDb] (pg) at (13.6, -3.5) {PostgreSQL\\payments};
  \node[depSaaS] (psp) at (13.6, -6.2) {Stripe Gateway};

  % Boundaries on background layer
  \begin{scope}[on background layer]
    % Source Control Box
    \node[draw=black, thin, fill=black!3, rounded corners=2mm, inner sep=3.5mm, fit=(r1)(r2i),
          label={[font=\scriptsize\bfseries,text=black]above:Source Control}] (vcsBox) {};

    % Orders prod / staging & domain
    \node[draw=black!70, dashed, rounded corners=2mm, inner sep=2mm, fit=(opA),
          label={[font=\tiny,text=black!80]above left:orders-prod}] (osP) {};
    \node[draw=black!70, dashed, rounded corners=2mm, inner sep=2mm, fit=(opB),
          label={[font=\tiny,text=black!80]below:orders-staging}] (osS) {};
    \node[draw=black, line width=1.4pt, rounded corners=3mm, inner sep=4.5mm, fit=(osP)(osS)] (ordDomBox) {};
    \node[font=\scriptsize\bfseries, text=black, anchor=south east] at (ordDomBox.north east) {ca2451 (Orders Domain)};

    % Payments prod / staging & domain
    \node[draw=black!70, dashed, rounded corners=2mm, inner sep=2mm, fit=(ppA),
          label={[font=\tiny,text=black!80]below:payments-prod}] (psP) {};
    \node[draw=black!70, dashed, rounded corners=2mm, inner sep=2mm, fit=(ppB),
          label={[font=\tiny,text=black!80]below:payments-staging}] (psS) {};
    \node[draw=black, line width=1.4pt, rounded corners=3mm, inner sep=4.5mm, fit=(psP)(psS)] (payDomBox) {};
    \node[font=\scriptsize\bfseries, text=black, anchor=south east] at (payDomBox.north east) {ca7832 (Payments Domain)};

    % Data hosts
    \node[draw=black, line width=1.4pt, rounded corners=3mm, inner sep=3.5mm, fit=(mongo),
          label={[font=\scriptsize\bfseries,text=black]above:db5590 (NoSQL)}] (mongoBox) {};
    \node[draw=black, line width=1.4pt, rounded corners=3mm, inner sep=3.5mm, fit=(pg),
          label={[font=\scriptsize\bfseries,text=black]above:db6120 (SQL)}] (pgBox) {};
  \end{scope}

  % CI/CD Inward Deploys & Configs
  \draw[depCicd] (r1.east) -- node[edgeBadge, above, pos=0.5]{CI/CD} (opA.west);
  \draw[depDotted] (r1i.east) -- node[edgeBadge, below, pos=0.5]{config} (opA.south west);

  \draw[depCicd] (r2.east) -- node[edgeBadge, above, pos=0.5]{CI/CD} (ppA.west);
  \draw[depDotted] (r2i.east) -- node[edgeBadge, below, pos=0.5]{config} (ppA.south west);

  % Ingress queues:
  % Straight down into opA (enters at x=4.8)
  \draw[depDotted] (mq.south) -- node[edgeBadge, right, pos=0.4]{orders queue} (opA.north);
  % Outside corridor to ppA
  \draw[depDotted] (mq.west) -| (-2.2, -1.0) |- node[edgeBadge, left, pos=0.35]{payments queue} (ppA.north west);

  % Inter-service RPC: Straight vertical Southward between Prod pods
  \draw[depCall] (opA.south) -- node[edgeBadge, right, pos=0.4]{gRPC Charge} (ppA.north);

  % Database Persistence: Straight horizontal Eastward
  \draw[depCall] (opB.east) -- node[edgeBadge, above]{Mongo R/W} (mongo.west);
  \draw[depCall] (ppB.east) -- node[edgeBadge, above]{SQL R/W} (pg.west);

  % Identity OIDC: Clean upward path to Auth0 via eastern channel
  \draw[depDotted] (opB.east) ++(0, 0.35) -| (11.2, 4.4) -- node[edgeBadge, above, pos=0.6]{OIDC} (auth.west);

  % External Gateway: Clean downward path to Stripe via eastern channel
  \draw[depDotted] (ppB.east) ++(0, -0.35) -| (11.0, -6.2) -- (psp.west);
  \node[edgeBadge, left] at (11.0, -5.0) {REST /charges};
\end{tikzpicture}
\end{center}
```

#### View 9: Container Integration (Services, Repos, and Broker Ingestion)

The container-tier integration picture, wiring several deployable units to their repos, datastores, and the shared broker in one view. App-tier services and datastores sit in separate domains (C8). Repositories stay in Source Control (R5). All deploy, database, and broker connections route with planar orthogonal alignment, inheriting global `\tikzumlset` styling.

```latex
\begin{center}
\begin{tikzpicture}[scale=0.68, transform shape]
  % -----------------------------------------------------------------------
  % Column 0: Upstream Ingress Systems
  % -----------------------------------------------------------------------
  \node[depSaaS] (crm) at (0, 4.8) {Legacy CRM};
  \node[depSaaS] (vinv) at (0, 2.2) {Vendor Inv.};

  % -----------------------------------------------------------------------
  % Column 1: Broker & Source Control Repositories
  % -----------------------------------------------------------------------
  \node[depSaaS] (mq) at (4.8, 3.5) {Amazon MQ};

  \begin{umlpackage}[x=4.8, y=-1.4, name=vcsO, fill=black!5]{Source Control (Orders)}
    \umlclass[x=0, y=0.0, simple, name=repoO, fill=white]{ydjs-ca2451}{}{}
    \umlclass[x=0, y=-1.3, simple, name=repoOi, fill=white]{ydjs-ca2451-infra}{}{}
  \end{umlpackage}

  \begin{umlpackage}[x=4.8, y=-6.4, name=vcsP, fill=black!5]{Source Control (Payments)}
    \umlclass[x=0, y=0.0, simple, name=repoP, fill=white]{ydjs-ca7832}{}{}
    \umlclass[x=0, y=-1.3, simple, name=repoPi, fill=white]{ydjs-ca7832-infra}{}{}
  \end{umlpackage}

  % -----------------------------------------------------------------------
  % Column 2: Application Domains
  % -----------------------------------------------------------------------
  \begin{umlpackage}[x=10.4, y=0.0, name=ordersDom]{ca2451 (Orders Domain)}
    \umlbasiccomponent[x=0, y=1.6, name=ordCons]{order-svc MQ cons.}
    \umlbasiccomponent[x=0, y=-1.4, name=ordSvc]{order-svc}
  \end{umlpackage}

  \begin{umlpackage}[x=10.4, y=-6.4, name=payDom]{ca7832 (Payments Domain)}
    \umlbasiccomponent[x=0, y=0.0, name=paySvc]{payment-svc}
    \umlbasiccomponent[x=0, y=-2.8, name=payCons]{payment-svc MQ cons.}
  \end{umlpackage}

  % -----------------------------------------------------------------------
  % Column 3: Data Domains & External SaaS Gateways
  % -----------------------------------------------------------------------
  \node[depSaaS] (auth) at (15.6, 1.6) {Auth0 Identity};

  \begin{umlpackage}[x=15.6, y=-1.4, name=mongoDom]{db5590 (NoSQL)}
    \umlclass[x=0, y=0.0, simple, type=database, name=mongo, fill=white]{MongoDB}{}{}
  \end{umlpackage}

  \begin{umlpackage}[x=15.6, y=-6.4, name=sqlDom]{db6120 (SQL)}
    \umlclass[x=0, y=0.0, simple, type=database, name=pg, fill=white]{PostgreSQL}{}{}
  \end{umlpackage}

  \node[depSaaS] (psp) at (15.6, -9.6) {Stripe Gateway};

  % -----------------------------------------------------------------------
  % Planar Connections
  % -----------------------------------------------------------------------
  \draw[depDotted] (crm.east) -- node[edgeBadge, above]{publish} (mq.west);
  \draw[depDotted] (vinv.east) -- node[edgeBadge, below]{publish} (mq.west);

  \draw[depDotted] (mq.east) -- node[edgeBadge, above]{deliver} (ordCons.west);
  \draw[depDotted] (mq.west) -| (-1.8, -1.0) |- node[pos=0.88, edgeBadge]{deliver} (payCons.west);

  \umluniassociate[geometry=--, arg={apply}, pos=0.5, style={edgeBadge}]{ordCons}{ordSvc}
  \umluniassociate[geometry=--, arg={apply}, pos=0.5, style={edgeBadge}]{payCons}{paySvc}

  \umluniassociate[geometry=--, line width=1.3pt, arg={deploy}, pos=0.5, style={edgeBadge}]{repoO}{ordSvc}
  \umldepend[geometry=--, arg={config}, pos=0.5, style={edgeBadge}]{repoOi}{ordSvc}

  \umluniassociate[geometry=--, line width=1.3pt, arg={deploy}, pos=0.5, style={edgeBadge}]{repoP}{paySvc}
  \umldepend[geometry=--, arg={config}, pos=0.5, style={edgeBadge}]{repoPi}{paySvc}

  \umluniassociate[geometry=--, arg={gRPC Charge}, pos=0.5, style={edgeBadge}]{ordSvc}{paySvc}

  \umluniassociate[geometry=--, arg={Mongo R/W}, pos=0.5, style={edgeBadge}]{ordSvc}{mongo}
  \umluniassociate[geometry=--, arg={SQL R/W}, pos=0.5, style={edgeBadge}]{paySvc}{pg}

  \draw[depDotted] (ordSvc.north east) -| (13.2, 1.6) -- node[pos=0.4, edgeBadge]{OIDC} (auth.west);
  \draw[depDotted] (paySvc.south east) -| (13.2, -9.6) -- (psp.west);
  \node[edgeBadge, right] at (13.2, -8.2) {REST POST};
\end{tikzpicture}
\end{center}
```

#### View 10: System Sequence (Cross-Domain Checkout)

The **Container-tier** sequence diagram, the second of the two sequence views. Here every lifeline is a whole service or datastore in its **own domain**, so the interaction crosses service and domain boundaries (contrast the Component-tier service-internal sequence above, whose lifelines are layers inside one service). Two decoupled interaction flows: asynchronous broker ingestion into MongoDB, followed by synchronous client checkout orchestrating Auth0, Stripe, and PostgreSQL. Participants utilize the `no ddots` option for crisp header alignment.

##### Flow A: Asynchronous Ingestion via Amazon MQ

```latex
\begin{center}
\tikzumlset{call padding=3.5, call dt=5}
\begin{tikzpicture}[scale=0.85, transform shape]
\begin{umlseqdiag}
  \umlobject[no ddots, x=0, fill=black!5]{Upstream}
  \umlobject[no ddots, x=3.4, fill=black!5]{Amazon MQ}
  \umlobject[no ddots, x=7.0]{order-svc}
  \umldatabase[no ddots, x=10.6]{MongoDB}

  \begin{umlcall}[op={publish customer.updated}, type=asynchron]{Upstream}{Amazon MQ}
  \end{umlcall}
  \begin{umlcall}[op={deliver customer.updated}, type=asynchron]{Amazon MQ}{order-svc}
    \begin{umlcall}[op={upsert customer doc}, return={Ack}]{order-svc}{MongoDB}
    \end{umlcall}
  \end{umlcall}
\end{umlseqdiag}
\end{tikzpicture}
\end{center}
```

##### Flow B: Synchronous Checkout and Settlement

```latex
\begin{center}
\tikzumlset{call padding=3.5, call dt=5}
\begin{tikzpicture}[scale=0.76, transform shape]
\begin{umlseqdiag}
  \umlactor[class={}, no ddots, x=0]{Client}
  \umlobject[no ddots, x=2.4]{OrderSvc}
  \umlobject[no ddots, x=4.8, fill=black!5]{Auth0}
  \umldatabase[no ddots, x=7.2]{OrderDB}
  \umlobject[no ddots, x=9.6]{PaySvc}
  \umlobject[no ddots, x=12.0, fill=black!5]{Stripe}
  \umldatabase[no ddots, x=14.4]{PayDB}

  \begin{umlcall}[op={POST /checkout}, return={202 Accepted}]{Client}{OrderSvc}
    \begin{umlcall}[op={validate token}, return={token OK}]{OrderSvc}{Auth0}
    \end{umlcall}
    \begin{umlcall}[op={reserve inventory}, return={reserved}]{OrderSvc}{OrderDB}
    \end{umlcall}
    \begin{umlcall}[op={charge order}, return={payment.settled}]{OrderSvc}{PaySvc}
      \begin{umlcall}[op={authorize payment}, return={authorized}]{PaySvc}{Stripe}
      \end{umlcall}
      \begin{umlcall}[op={INSERT transaction}, return={committed}]{PaySvc}{PayDB}
      \end{umlcall}
    \end{umlcall}
    \begin{umlcall}[op={confirm order}, return={confirmed}]{OrderSvc}{OrderDB}
    \end{umlcall}
  \end{umlcall}
\end{umlseqdiag}
\end{tikzpicture}
\end{center}
```

#### View 11: API Exchange (Raw Payloads with Connected Specification Cards)

The literal data crossing the checkout API (R8, C9). Numbered call annotations connect sequence arrows directly to dedicated payload cards positioned cleanly below each lifeline, guaranteeing complete visibility of methods, endpoints, and verbatim JSON bodies.

```latex
\begin{center}
\tikzumlset{call padding=3.5, call dt=4.5}
\begin{tikzpicture}[scale=0.86, transform shape]
\begin{umlseqdiag}
  \umlactor[class={}, no ddots, x=1.8]{Client}
  \umlobject[no ddots, x=6.4]{order-svc}
  \umlobject[no ddots, x=11.2]{payment-svc}

  \begin{umlcall}[op={[1] POST /v1/checkout}, return={[4] 202 Accepted}]{Client}{order-svc}
    \begin{umlcall}[op={[2] POST /v1/charges}, return={[3] 201 Created}]{order-svc}{payment-svc}
    \end{umlcall}
  \end{umlcall}
\end{umlseqdiag}

% Three cleanly aligned, non-overlapping Specification Cards
\node[payloadCard, text width=4.2cm, anchor=north] at (1.8, -4.2) {%
  \scriptsize\textbf{[1] Request Body (Client $\to$ order-svc)}\\[2pt]
  \texttt{\textbf{POST} /v1/checkout}\ \textbullet\ \texttt{application/json}\\[4pt]
  \ttfamily\tiny
  \begin{tabular}{@{}l@{}}
  \{ \\
  \ \ "cartId": "c-8891", \\
  \ \ "items": [\{ \\
  \ \ \ \ "sku": "A-1", \\
  \ \ \ \ "qty": 2 \\
  \ \ \}], \\
  \ \ "currency": "USD" \\
  \}
  \end{tabular}};

\node[payloadCard, text width=4.2cm, anchor=north] at (6.4, -4.2) {%
  \scriptsize\textbf{[2] Charges Request (order-svc $\to$ payment-svc)}\\[2pt]
  \texttt{\textbf{POST} /v1/charges}\ \textbullet\ \texttt{application/json}\\[4pt]
  \ttfamily\tiny
  \begin{tabular}{@{}l@{}}
  \{ \\
  \ \ "orderId": "o-4410", \\
  \ \ "amount": 4200, \\
  \ \ "currency": "USD", \\
  \ \ "source": "tok\_visa" \\
  \}
  \end{tabular}};

\node[payloadCard, text width=4.2cm, anchor=north] at (11.2, -4.2) {%
  \scriptsize\textbf{[3] Charges Response (payment-svc $\to$ order-svc)}\\[2pt]
  \texttt{\textbf{Status} 201 Created}\ \textbullet\ \texttt{application/json}\\[4pt]
  \ttfamily\tiny
  \begin{tabular}{@{}l@{}}
  \{ \\
  \ \ "chargeId": "ch-7731", \\
  \ \ "status": "captured", \\
  \ \ "amount": 4200 \\
  \}
  \end{tabular}};
\end{tikzpicture}
\end{center}
```

#### View 12: Flowchart (Cross-Domain Request Path)

A container-tier control-flow view of a client request crossing domain and session boundaries. Rendered with clean publication shapes: decision diamonds in subtle tint, process steps in white, and terminal rejects in neutral gray.

```latex
\begin{center}
\begin{tikzpicture}[scale=0.76, transform shape]
  % Ingress / Edge routing
  \node[fcproc] (client) at (0, 0) {Client request};
  \node[fcdec] (edge) at (0, -1.8) {Edge auth\\valid?};
  \node[fcterm] (r401) at (3.8, -1.8) {Reject 401};
  \node[fcdec] (route) at (0, -3.8) {Route by\\domain};

  % Left column: Orders Domain (ca2451)
  \node[fcproc] (ordsvc) at (-3.4, -5.8) {order-svc};
  \node[fcdec] (stock) at (-3.4, -7.8) {In stock?};
  \node[fcterm] (rback) at (-6.8, -7.8) {Backorder\\queued};
  \node[fcproc] (reserve) at (-3.4, -9.8) {Reserve\\inventory};

  % Right column: Payments Domain (ca7832)
  \node[fcdec] (paychk) at (3.4, -9.8) {Payment\\authorized?};
  \node[fcterm] (rdecl) at (6.8, -9.8) {Payment\\declined};
  \node[fcproc] (settle) at (3.4, -11.8) {Settle and\\confirm};
  \node[fcproc] (done) at (3.4, -13.6) {202 Accepted};

  % Domain and session boundaries
  \begin{scope}[on background layer]
    \node[logbox, fit=(ordsvc)(stock)(reserve)] (ordSess) {};
    \node[physbox, fit=(ordsvc)(stock)(reserve)(rback)(ordSess)] (ordersDom) {};
    \node[font=\scriptsize\bfseries, text=black, anchor=north east, inner sep=2.5mm] at (ordersDom.north east) {ca2451 (Orders Domain)};

    \node[logbox, fit=(paychk)(settle)] (paySess) {};
    \node[physbox, fit=(paychk)(settle)(rdecl)(done)(paySess)] (payDom) {};
    \node[font=\scriptsize\bfseries, text=black, anchor=north west, inner sep=2.5mm] at (payDom.north west) {ca7832 (Payments Domain)};
  \end{scope}

  % Edges with white badge labels
  \draw[fcedge] (client) -- (edge);
  \draw[fcedge] (edge) -- node[edgeBadge, above]{no} (r401);
  \draw[fcedge] (edge) -- node[edgeBadge, right]{yes} (route);
  \draw[fcedge] (route) -| node[edgeBadge, above, pos=0.25]{order} (ordsvc);
  \draw[fcedge] (ordsvc) -- (stock);
  \draw[fcedge] (stock) -- node[edgeBadge, above]{no} (rback);
  \draw[fcedge] (stock) -- node[edgeBadge, right]{yes} (reserve);
  \draw[fcedge] (reserve) -- node[edgeBadge, above]{charge} (paychk);
  \draw[fcedge] (paychk) -- node[edgeBadge, above]{no} (rdecl);
  \draw[fcedge] (paychk) -- node[edgeBadge, right]{yes} (settle);
  \draw[fcedge] (settle) -- (done);
\end{tikzpicture}
\end{center}
```

### Tier 1 -- System Context (Scenarios View)

The top tier. Scope is the entire platform collapsed into a single unit among its actors and neighboring enterprise systems; no internal structure is drawn. The platform is the subject component, external parties are neutral externals, and human actors use the UML actor glyph.

#### View 13: C4 System Context (Enterprise Landscape)

The highest tier, where the whole platform is a single black box among its actors and neighboring systems. No internal structure is shown, since the System Context view treats the system as one unit. Every edge still names caller and listener with its protocol (R6), and cross-boundary messages from the upstream domain are asynchronous (R6).

```latex
\begin{center}
\begin{tikzpicture}[scale=0.82, transform shape]
  \node[depSaaS] (shopper) at (-4.2, 1.4) {Shopper};
  \node[depSaaS] (ops) at (-4.2, -1.4) {Operations Staff};

  \umlbasiccomponent[x=0, y=0, name=platform]{Checkout Platform}

  \node[depSaaS] (idp) at (5.5, 2.2) {Auth0 Identity};
  \node[depSaaS] (psp) at (5.5, 0.0) {Stripe Payments};

  \begin{scope}[on background layer]
    \node[draw=black, thin, fill=black!3, rounded corners=2mm, inner sep=3.5mm, fit=(idp)(psp)] (extBox) {};
  \end{scope}

  \node[depSaaS] (crm) at (0, -3.8) {Legacy CRM};
  \node[depSaaS] (vinv) at (3.8, -3.8) {Vendor Inventory};
  \begin{scope}[on background layer]
    \node[draw=black, thin, fill=black!3, rounded corners=2mm, inner sep=3.5mm, fit=(crm)(vinv),
          label={[font=\scriptsize\bfseries,text=black]below:Upstream Enterprise Domains}] (upBox) {};
  \end{scope}

  \draw[depCall] (shopper) -- node[edgeBadge, above]{HTTPS checkout} (platform.west);
  \draw[depCall] (ops) -- node[edgeBadge, below]{HTTPS admin} (platform.south west);
  \draw[depDotted] (platform.north east) -- node[edgeBadge, above, pos=0.4]{OIDC} (idp.west);
  \draw[depDotted] (platform.east) -- node[edgeBadge, above, pos=0.35]{REST /charges} (psp.west);
  \draw[depDotted] (crm.north) -- node[edgeBadge, left]{publish customer.updated} (platform.south);
  \draw[depDotted] (vinv.north) -- node[edgeBadge, right]{publish stock.changed} (platform.south east);
\end{tikzpicture}
\end{center}
```
