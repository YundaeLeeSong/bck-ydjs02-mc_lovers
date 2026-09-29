---
inclusion: manual
---

<!------------------------------------------------------------------------------------
   This file is included only when invoked as a slash command (`/<filename>`)
   in chat. Use it for prompts and instructions you want to run on demand —
   the manual replacement for user-triggered hooks.

   Learn about inclusion modes: https://kiro.dev/docs/steering/#inclusion-modes
------------------------------------------------------------------------------------->

# Architecture Diagram Visualization

When producing architecture diagrams, follow this theme. It encodes one model on three independent channels: **shape** carries an element's architectural role, **stroke color** carries its control or trust scope, and **fill color** carries its node type. Emit all diagrams as Mermaid so they stay text-based and version-controllable.

Authority is split in two. **Rules** are absolute invariants that every diagram must satisfy. **Conventions** are project-adjustable defaults: verify each by prompt before generating, and if the user gives no answer, apply the stated default automatically so behavior is always defined.

> [!NOTE] The model is standards-grounded. The [C4 model](https://c4model.com/diagrams/notation) requires color coding to stay consistent across diagrams and be explained in a legend; Coad's [Object Modeling in Color](https://en.wikipedia.org/wiki/Object_Modeling_in_Color) encodes an element's type as color on a light palette.

## Rules (Absolute)

These are non-negotiable. A diagram that violates any rule is incorrect.

- **R1. Three channels, one meaning each.** Shape encodes role, stroke encodes scope, fill encodes node type. Never overload one channel with two meanings.
- **R2. Stroke = scope tier.** Every element's stroke is exactly one tier color: External Slate Gray `#64748B`, Physical Steel Blue `#2563EB`, Logical Teal `#0D9488`, Internal Indigo `#4F46E5`. One color per tier, no alternates.
- **R3. Fill = node type.** Every node's fill is exactly one type color: SaaS `#F1F5F9`, Database `#FAF5FF`, Repository `#FFFBEB`, Process `#F0FDFA`, Component `#EFF6FF`, Class `#EEF2FF`. Fills stay light so black text is legible.
- **R4. Stroke and fill are independent.** An externally owned database takes the External stroke and the Database fill at the same time.
- **R5. Boundary line style.** Physical boundaries use a solid 2px stroke, Logical boundaries a dashed stroke, Package/Namespace boundaries a thin 1px stroke. Boundaries are Mermaid `subgraph` blocks.
- **R6. Codebases never live inside a domain.** A domain is a runtime host where code executes, not where code is pushed. Repositories belong in the Source Control (VCS) boundary and must be drawn outside every Domain and Session. The repo-to-runtime link crosses the boundary inward as a CI/CD deploy edge; it is never a node nested in a domain.
- **R7. Edge semantics.** Synchronous calls are solid arrows, asynchronous or message-driven delivery is a dotted arrow, CI/CD deploys are a bold arrow (`==>`). Any message from a broker or external domain is asynchronous.
- **R8. Legend by consistency.** Because every diagram reuses the same class names and colors, the mapping itself is the legend; do not recolor an element against its type or scope.
- **R9. Every edge names caller and listener.** An edge points from the caller (initiator) to the listener (callee), and its label states the operation and, for calls, the protocol (e.g. `REST POST /orders`, `gRPC Charge`, `SQL R/W`). For request/response, the arrow follows the request; a reply is either implied or drawn as a separate return edge, never as a bare bidirectional line. In component and deployment diagrams a reader must identify who calls whom from the arrow direction and label alone.
- **R10. Show raw data, not prose, for API exchanges.** When a request/response API interaction is worth documenting in detail, show the actual payload rather than describing it. Use a sequence diagram with the request arrow labeled `METHOD /path` and the raw request body in a `Note over` the caller, then a return arrow with the status and the raw response body in a `Note over` the listener. Bodies are shown verbatim as compact JSON. The diagram must set `noteAlign: left` (front-matter `config`) so payloads read left-aligned, not centered. Never replace a concrete payload with a wordy sentence when the literal data fits.
- **R11. Boundary labels never restate scope.** A label carries identity only (id and human name); it must not repeat what a channel already encodes. The scope tier is read from the stroke color and the boundary line style, so tags like `(Physical Host)` or `(Logical)` are forbidden in labels.
- **R12. UML notation is authoritative.** Where the diagram uses UML constructs, follow UML exactly. A package is a tabbed-folder rectangle named in PascalCase (never a `package:` prefix). A member is referenced by its fully qualified name with the `::` separator (e.g. `Domain::Order`), and nested packages qualify under their parent. Class relationships use their UML arrowheads: realization `..|>`, dependency `..>`, composition `*--`, aggregation `o--`, association `-->`, inheritance `<|--`. Package and dependency relationships carry the UML stereotype that fits (`«import»`, `«access»`, `«merge»`), and interfaces use the `<<interface>>` stereotype.

## Conventions (Project-Adjustable)

Each convention is a decision point verified by prompt before steering. If the user gives no answer, the stated **default** applies automatically, so the agent always has a defined behavior.

- **C1. Project and domain naming.** Service repos are named `{project-name}-{domain-id}`, where the domain id is a short opaque token (e.g. `ca2451`). Default project: `ydjs`.
- **C2. Infra repo suffix.** The infrastructure repo is the service-repo name plus an `-infra` suffix (e.g. `ydjs-ca2451-infra`). This repo you are reading, `ydjs-infra`, follows the same rule.
- **C3. Infra-repo cardinality.** Default is one `-infra` repo per service repo, holding all environments (prod, staging) as branches or folders. Alternative: one infra repo per environment.
- **C4. Session cardinality.** Default is one service repo deployed to multiple sessions (namespaces) per domain. Alternative: one repo per single session.
- **C5. Message broker.** Default async ingestion path is **Amazon MQ**, the managed broker for Apache ActiveMQ and RabbitMQ. Swap per project as needed.
- **C6. External vendors.** Example diagrams use Auth0 (identity) and Stripe (payments) as SaaS placeholders; replace with the project's actual vendors.
- **C7. Boundary label format: id first, name in parentheses.** A boundary label leads with the id and puts the human name in parentheses, e.g. `ca7832 (Payments Domain)`, `db5590 (Orders NoSQL)`. Do not append scope or meta-definition tags such as `(Physical Host)`, `(Logical)`, or `(Package/Namespace scope)` to any label; the stroke color and line style already encode the scope (R2, R5). Service nodes carry only their own name (`order-svc`), never the domain id, which the boundary already supplies.
- **C8. Service and data tiers are separate domains.** In large enterprises the application tier and the data tier run on different VMs in different domains, so a database is not drawn inside the service's domain. Each datastore gets its own data domain (its own Physical host), and heterogeneous stores are split by technology: one service may use a NoSQL domain (e.g. MongoDB) while another uses a SQL domain (e.g. PostgreSQL). Alternative for small systems: co-locate the datastore in the service domain.
- **C9. Raw payload format for API exchanges.** Default is compact JSON shown verbatim in `Note over` blocks on a sequence diagram, with request and response bodies capped to the fields that matter (elide the rest with `...`). Request labels use `METHOD /path`; response labels lead with the status code. Alternate formats per project: form-encoded, Protobuf text, or XML. Default cap is roughly 8 lines per body so the note stays readable.
- **C10. Sequence-box tint.** Sequence-diagram `box` blocks are tinted by scope tier with CSS named colors (`whitesmoke` for External, `aliceblue` for Physical hosts), because a `box` accepts a named color or `rgb()` but not hex.

## Mermaid Class Template

Capture the type-and-scope colors once as `classDef` styles, then apply them by attaching a class rather than hand-coloring nodes.

```text
%% Fill = node type; stroke = scope tier. Reuse in every diagram.
classDef saas       fill:#F1F5F9,stroke:#64748B,stroke-width:1px,color:#111;
classDef database   fill:#FAF5FF,stroke:#4F46E5,stroke-width:1px,color:#111;
classDef repo       fill:#FFFBEB,stroke:#4F46E5,stroke-width:1px,color:#111;
classDef process    fill:#F0FDFA,stroke:#0D9488,stroke-width:1px,color:#111;
classDef component  fill:#EFF6FF,stroke:#4F46E5,stroke-width:1px,color:#111;
classDef klass      fill:#EEF2FF,stroke:#4F46E5,stroke-width:1px,color:#111;

%% External-owned override: keep the type fill, swap to the External stroke.
classDef external   stroke:#64748B,stroke-width:2px;
```

## Worked Examples

Twelve views of one microservice architecture, or **MSA**: two app-tier domains (Orders `ca2451`, Payments `ca7832`) as Steel Blue hosts, two heterogeneous data domains (MongoDB `db5590`, PostgreSQL `db6120`) per C8, Teal logical sessions inside the app domains, an Indigo Source Control boundary holding the repos (per R6), and black-boxed upstream domains that publish into Amazon MQ (per C5). Domain ids sit on the boundaries, not the nodes (C7). Together they exercise every node type (SaaS, Database, Repository, Process, Component, Class) and every boundary (Physical, Logical, Package/Namespace), plus a raw request/response payload view (R10). Every example applies the rules and conventions above.

The examples are ordered **bottom-up by C4 abstraction tier**, Code first and System Context last, mirroring the definition order in `/doc-md03-organization`: a tier can only be drawn honestly once the tier beneath it is understood. The reader therefore climbs from a single class model up to the whole enterprise landscape.

Scale is the axis that separates the tiers, so each diagram is scoped to make its abstraction level visible. A Code-tier diagram stays inside one type or one aggregate; a Component-tier diagram stays inside one deployable unit; a Container-tier diagram spans several deployable units across domains; a System-Context diagram collapses the whole platform into one box. Two diagram types deliberately recur at more than one tier, and the pair shows the scale shift explicitly: the **sequence diagram** appears once at the Component tier (method calls between beans inside `order-svc`) and once at the Container tier (calls across services and domains), and a **deployment/runtime** view likewise belongs to the Container tier while the high-level node view belongs to System Context.

### Tier 4 -- Code and Design (Logical View)

The implementation tier. Scope is a single class model, one aggregate, or one schema; nothing here crosses a service boundary. Nodes are Class fill (`#EEF2FF`), except data models, which are Database fill (`#FAF5FF`, R3).

#### Class Diagram: order-svc Domain Model

The internal object model of `order-svc`, exercising the Class node type (`#EEF2FF`, Soft Indigo). A `namespace` groups the classes, an `<<interface>>` is realized (`..|>`), and composition (`*--`) and association (`-->`) show structure. Class nodes are styled via `cssClass`; the interface is tinted with the same Internal Indigo stroke.

```mermaid
classDiagram
    direction LR
    namespace orders {
        class OrderService {
            +createOrder(cmd) Order
            +confirm(id) void
        }
        class Order {
            +UUID id
            +OrderStatus status
            +total() Money
        }
        class LineItem {
            +UUID sku
            +int qty
            +Money price
        }
        class InventoryPort {
            <<interface>>
            +reserve(sku, qty) bool
        }
        class InventoryAdapter {
            +reserve(sku, qty) bool
        }
    }

    OrderService --> Order : creates
    Order *-- LineItem : contains
    OrderService ..> InventoryPort : uses
    InventoryAdapter ..|> InventoryPort : realizes

    cssClass "OrderService,Order,LineItem,InventoryAdapter" klass
    style InventoryPort fill:#EEF2FF,stroke:#4F46E5,stroke-width:1px,color:#111
    classDef klass fill:#EEF2FF,stroke:#4F46E5,stroke-width:1px,color:#111;
```

#### State Machine Diagram: Order Lifecycle

A Code-tier lifecycle model for the `Order` aggregate, showing the states an order moves through and the transitions between them. States carry the Class fill (`#EEF2FF`, Soft Indigo) because a state machine is a Code-tier design artifact, applied with the `:::` operator so each named state is styled inline. Transition labels state the trigger, per R9's spirit that every edge is labeled. Mermaid limits `classDef` on state diagrams: it cannot style the start or end pseudostates or composite states, so those are left at the default and only concrete states are classed.

```mermaid
stateDiagram-v2
    direction LR
    [*] --> Draft
    Draft --> UnderReview: submit
    UnderReview --> Approved: authorize payment
    UnderReview --> Rejected: decline
    Approved --> Confirmed: reserve inventory
    Confirmed --> Shipped: dispatch
    Shipped --> [*]
    Rejected --> [*]
    Draft --> Expired: timeout
    Expired --> [*]

    classDef state fill:#EEF2FF,stroke:#4F46E5,stroke-width:1px,color:#111;
    class Draft,UnderReview,Approved,Rejected,Confirmed,Shipped,Expired state
```

#### Entity-Relationship Diagram: Orders Schema

A Code-tier data model for the orders datastore, drawn with Mermaid's crow's-foot `erDiagram`. Entities carry the Database fill (`#FAF5FF`, Soft Purple) rather than the Class fill, because an ERD models persisted tables and collections, which are Database-type nodes under R3. Attribute keys use the ERD `PK`, `FK`, and `UK` markers, and relationship cardinality uses crow's-foot notation (`||--o{` for one-to-many). Horizontal layout (`direction LR`) keeps crow's-foot markers legible on horizontal lines. Entities are styled by attaching a class, consistent with the class-based coloring used everywhere else.

```mermaid
erDiagram
    direction LR
    CUSTOMER ||--o{ ORDER : places
    ORDER ||--|{ LINE_ITEM : contains
    PRODUCT ||--o{ LINE_ITEM : listed_in
    ORDER ||--o| PAYMENT : settled_by

    CUSTOMER {
        uuid id PK
        string email UK
        string display_name
    }
    ORDER {
        uuid id PK
        uuid customer_id FK
        string status
        int total_cents
    }
    LINE_ITEM {
        uuid id PK
        uuid order_id FK
        uuid product_id FK
        int qty
    }
    PRODUCT {
        uuid id PK
        string sku UK
        int price_cents
    }
    PAYMENT {
        uuid id PK
        uuid order_id FK
        string charge_ref
    }

    classDef entity fill:#FAF5FF,stroke:#4F46E5,stroke-width:1px,color:#111;
    class CUSTOMER,ORDER,LINE_ITEM,PRODUCT,PAYMENT entity
```

### Tier 3 -- Component (Development View)

The module tier. Scope is the inside of a single deployable unit; the diagram stops at that service's own boundary and never spans two services. Internal layers are Component fill (`#EFF6FF`); the sequence diagram here traces calls between those layers, not between services.

#### C4 Component: Inside order-svc

The decomposition of the single `order-svc` container into its internal layers, staying entirely within that one deployable unit (contrast the Container tier below, which spans several). Each layer is a Component-fill node; the `InventoryPort`/`InventoryAdapter` pair shows the Clean Architecture port and adapter, and the outbound datastore call names its protocol (R9). The service boundary is a Logical subgraph (dashed, R5) because these are logical layers within one runtime unit, not separate hosts.

```mermaid
flowchart TB
    inbound[[HTTP request]]

    subgraph svc["order-svc"]
        ctrl[OrderController]
        appSvc[OrderService]
        port[InventoryPort]
        adapter[InventoryAdapter]
        repo[OrderRepository]
    end

    ordDb[(MongoDB<br/>orders)]

    inbound -->|REST POST /checkout| ctrl
    ctrl -->|createOrder cmd| appSvc
    appSvc -->|reserve sku, qty| port
    port -->|delegates| adapter
    appSvc -->|save order| repo
    adapter -->|Mongo query R/W| ordDb
    repo -->|Mongo query R/W| ordDb

    classDef component fill:#EFF6FF,stroke:#4F46E5,stroke-width:1px,color:#111;
    classDef database  fill:#FAF5FF,stroke:#4F46E5,stroke-width:1px,color:#111;
    classDef saas      fill:#F1F5F9,stroke:#64748B,stroke-width:1px,color:#111;
    class ctrl,appSvc,port,adapter,repo component;
    class ordDb database;
    class inbound saas;
    style svc fill:#EFF6FF,stroke:#0D9488,stroke-width:1px,stroke-dasharray:5 5,color:#111;
```

#### Package Diagram: Monorepo Namespace Layout

The Package/Namespace boundary (thin 1px Indigo stroke), showing how the `ydjs.ca2451` repo is organized into code packages. Applies R12 throughout: PascalCase package names, `::` qualified members (`Domain::Order`), and `«import»` / `«access»` dependency stereotypes. Mermaid's `subgraph` stands in for the UML tabbed-folder glyph.

```mermaid
flowchart TB
    subgraph root["ydjs.ca2451"]
        subgraph api["Api"]
            ctrl["Api::OrderController"]
        end
        subgraph domain["Domain"]
            svc["Domain::OrderService"]
            model["Domain::Order"]
        end
        subgraph infra["Infra"]
            adapter["Infra::InventoryAdapter"]
        end
    end

    ctrl -.->|«import»| svc
    svc -->|«access»| model
    svc -.->|«import»| adapter

    classDef klass fill:#EEF2FF,stroke:#4F46E5,stroke-width:1px,color:#111;
    class ctrl,svc,model,adapter klass;
    style root fill:#FFFBEB,stroke:#4F46E5,stroke-width:1px,color:#111;
    style api fill:#EEF2FF,stroke:#4F46E5,stroke-width:1px,color:#111;
    style domain fill:#EEF2FF,stroke:#4F46E5,stroke-width:1px,color:#111;
    style infra fill:#EEF2FF,stroke:#4F46E5,stroke-width:1px,color:#111;
```

#### Service-Internal Sequence: order-svc Checkout Handling

The **Component-tier** sequence diagram, the first of the two sequence views. Every participant is a layer **inside** `order-svc` (plus its own datastore), so the whole interaction sits within one deployable unit: `OrderController` to `OrderService` to `InventoryPort`/`InventoryAdapter` to `OrderRepository`. Compare this with the Container-tier sequence further down, whose participants are whole services in different domains. Participants are grouped in one `aliceblue` box for the single Physical host (C10); solid arrows are synchronous method calls, and activations mark each layer's work span.

```mermaid
sequenceDiagram
    autonumber
    actor Client
    box aliceblue ca2451 (Orders Domain) - inside order-svc
        participant Ctrl as OrderController
        participant Svc as OrderService
        participant Port as InventoryAdapter
        participant Repo as OrderRepository
    end
    box aliceblue db5590 (Orders NoSQL)
        participant DB as MongoDB
    end

    Client->>Ctrl: POST /checkout
    activate Ctrl
    Ctrl->>Svc: createOrder(cmd)
    activate Svc
    Svc->>Port: reserve(sku, qty)
    activate Port
    Port->>DB: Mongo conditional update
    DB-->>Port: reserved
    Port-->>Svc: true
    deactivate Port
    Svc->>Repo: save(order)
    activate Repo
    Repo->>DB: Mongo insert order
    DB-->>Repo: ack
    Repo-->>Svc: persisted
    deactivate Repo
    Svc-->>Ctrl: Order
    deactivate Svc
    Ctrl-->>Client: 201 Created
    deactivate Ctrl
```

### Tier 2 -- Container (Physical and Process Views)

The runtime tier. Scope spans several deployable units across separate domains, but never opens a single unit's internal layers. Services are Component fill, datastores Database fill, repos Repository fill, broker and vendors SaaS fill, each inside its own Physical-host boundary (solid 2px, R5).

#### C4 Container: Platform Runtime Units

The second tier from the top, decomposing the single black box from the System Context view into its separately deployable units, still without opening any one of them. Each container is a Component-fill node inside its Physical-host domain boundary (Steel Blue, solid 2px per R5), the datastores keep the Database fill in their own data domains (C8), and the message broker and external vendors keep the SaaS fill. Edges name the protocol per R9, deploys are bold (R7, R6), and broker delivery is asynchronous (R7). This is the view most teams stop at, since Context plus Container is sufficient for most audiences.

```mermaid
flowchart TB
    shopper([Shopper])
    idp[[Auth0]]
    psp[[Stripe]]
    mq[[Amazon MQ]]

    subgraph ordersDom["ca2451 (Orders Domain)"]
        ordSvc[order-svc<br/>Spring Boot]
    end

    subgraph payDom["ca7832 (Payments Domain)"]
        paySvc[payment-svc<br/>Spring Boot]
    end

    subgraph notifyDom["ca9310 (Notification Domain)"]
        notifySvc[notification-svc<br/>worker daemon]
    end

    subgraph mongoDom["db5590 (Orders NoSQL)"]
        ordDb[(MongoDB<br/>orders)]
    end

    subgraph sqlDom["db6120 (Payments SQL)"]
        payDb[(PostgreSQL<br/>payments ledger)]
    end

    shopper -->|REST POST /checkout| ordSvc
    ordSvc -->|Mongo query R/W| ordDb
    ordSvc -->|gRPC Charge| paySvc
    paySvc -->|SQL R/W| payDb
    ordSvc -.->|OIDC authorize| idp
    paySvc -.->|REST POST /charges| psp
    paySvc -.->|publish payment.settled| mq
    mq -.->|deliver payment.settled| notifySvc

    classDef component fill:#EFF6FF,stroke:#4F46E5,stroke-width:1px,color:#111;
    classDef database  fill:#FAF5FF,stroke:#4F46E5,stroke-width:1px,color:#111;
    classDef process   fill:#F0FDFA,stroke:#0D9488,stroke-width:1px,color:#111;
    classDef saas      fill:#F1F5F9,stroke:#64748B,stroke-width:2px,color:#111;
    class ordSvc,paySvc,notifySvc component;
    class ordDb,payDb database;
    class shopper process;
    class idp,psp,mq saas;
    style ordersDom fill:#EFF6FF,stroke:#2563EB,stroke-width:2px,color:#111;
    style payDom fill:#EFF6FF,stroke:#2563EB,stroke-width:2px,color:#111;
    style notifyDom fill:#EFF6FF,stroke:#2563EB,stroke-width:2px,color:#111;
    style mongoDom fill:#EFF6FF,stroke:#2563EB,stroke-width:2px,color:#111;
    style sqlDom fill:#EFF6FF,stroke:#2563EB,stroke-width:2px,color:#111;
```

#### Deployment Diagram: Multi-Session Runtime Topology

Mermaid has no native deployment diagram, so subgraphs act as deployment boundaries. Each app-tier domain runs two sessions, prod and staging (C4), with its id on the boundary (C7); the datastores live in separate data domains by technology (C8), a MongoDB NoSQL domain for orders and a PostgreSQL SQL domain for payments, each reached by a directional query edge. Repos stay in the Source Control boundary (R6): the service repo deploys to both pods on bold CI/CD edges, and one `-infra` repo per domain (C3) supplies both environments' config on dotted edges. Cross-service calls run caller to listener with protocol labels and a separate reply edge (R9).

```mermaid
flowchart TB
    auth[[Auth0]]
    upstream[[Black-boxed Upstream]]
    mq[[Amazon MQ]]

    subgraph vcs["Source Control"]
        ordSvcRepo{{ydjs-ca2451}}
        ordInfraRepo{{ydjs-ca2451-infra}}
        paySvcRepo{{ydjs-ca7832}}
        payInfraRepo{{ydjs-ca7832-infra}}
    end

    subgraph ordersDom["ca2451 (Orders Domain)"]
        subgraph ordProd["orders-prod"]
            ordProdPod([order-svc pod])
        end
        subgraph ordStg["orders-staging"]
            ordStgPod([order-svc pod])
        end
    end

    subgraph payDom["ca7832 (Payments Domain)"]
        subgraph payProd["payments-prod"]
            payProdPod([payment-svc pod])
        end
        subgraph payStg["payments-staging"]
            payStgPod([payment-svc pod])
        end
    end

    subgraph mongoDom["db5590 (Orders NoSQL)"]
        ordDb[(MongoDB<br/>orders)]
    end

    subgraph sqlDom["db6120 (Payments SQL)"]
        payDb[(PostgreSQL<br/>payments)]
    end

    ordSvcRepo ==>|CI/CD deploy| ordProdPod
    ordSvcRepo ==>|CI/CD deploy| ordStgPod
    ordInfraRepo -.->|prod config| ordProdPod
    ordInfraRepo -.->|staging config| ordStgPod
    ordProdPod -->|Mongo query R/W| ordDb

    paySvcRepo ==>|CI/CD deploy| payProdPod
    paySvcRepo ==>|CI/CD deploy| payStgPod
    payInfraRepo -.->|prod config| payProdPod
    payInfraRepo -.->|staging config| payStgPod
    payProdPod -->|SQL R/W| payDb

    ordProdPod -->|gRPC Charge| payProdPod
    payProdPod -->|reply ChargeResult| ordProdPod
    ordProdPod -.->|OIDC authorize| auth
    payProdPod -.->|OIDC authorize| auth

    upstream -.->|publish events| mq
    mq -.->|deliver orders queue| ordProdPod
    mq -.->|deliver payments queue| payProdPod

    classDef process  fill:#F0FDFA,stroke:#0D9488,stroke-width:1px,color:#111;
    classDef database fill:#FAF5FF,stroke:#64748B,stroke-width:2px,color:#111;
    classDef repo     fill:#FFFBEB,stroke:#4F46E5,stroke-width:1px,color:#111;
    classDef saas     fill:#F1F5F9,stroke:#64748B,stroke-width:2px,color:#111;
    class ordProdPod,ordStgPod,payProdPod,payStgPod process;
    class ordDb,payDb database;
    class ordSvcRepo,ordInfraRepo,paySvcRepo,payInfraRepo repo;
    class auth,upstream,mq saas;
    style vcs fill:#FFFBEB,stroke:#4F46E5,stroke-width:1px,color:#111;
    style ordersDom fill:#EFF6FF,stroke:#2563EB,stroke-width:2px,color:#111;
    style payDom fill:#EFF6FF,stroke:#2563EB,stroke-width:2px,color:#111;
    style mongoDom fill:#EFF6FF,stroke:#2563EB,stroke-width:2px,color:#111;
    style sqlDom fill:#EFF6FF,stroke:#2563EB,stroke-width:2px,color:#111;
    style ordProd fill:#F0FDFA,stroke:#0D9488,stroke-width:1px,stroke-dasharray:5 5,color:#111;
    style ordStg fill:#F0FDFA,stroke:#0D9488,stroke-width:1px,stroke-dasharray:5 5,color:#111;
    style payProd fill:#F0FDFA,stroke:#0D9488,stroke-width:1px,stroke-dasharray:5 5,color:#111;
    style payStg fill:#F0FDFA,stroke:#0D9488,stroke-width:1px,stroke-dasharray:5 5,color:#111;
```

#### System Sequence: Cross-Domain Checkout

The **Container-tier** sequence diagram, the second of the two sequence views. Here every participant is a whole service or datastore in its **own domain**, so the interaction crosses service and domain boundaries (contrast the Component-tier sequence above, whose participants are layers inside one service). Two flows: an async ingestion (upstream publishes to Amazon MQ, order-svc consumes and persists) then a sync checkout across both domains. Participants are grouped into `box` blocks tinted by scope tier with CSS named colors (`whitesmoke` for External, `aliceblue` for the Physical hosts), since a `box` takes a named color or `rgb()` but not hex. Solid arrows are sync, `-)` arrows are async, activations mark work spans.

```mermaid
sequenceDiagram
    autonumber
    actor Client
    box whitesmoke External
        participant Upstream as Black-boxed Upstream
        participant MQ as Amazon MQ
        participant IdP as Auth0
        participant PSP as Stripe
    end
    box aliceblue ca2451 (Orders Domain)
        participant OrderSvc as order-svc
    end
    box aliceblue ca7832 (Payments Domain)
        participant PaySvc as payment-svc
    end
    box aliceblue db5590 (Orders NoSQL)
        participant OrderDB as MongoDB
    end
    box aliceblue db6120 (Payments SQL)
        participant PayDB as PostgreSQL
    end

    Note over Upstream,OrderDB: Asynchronous ingestion via Amazon MQ
    Upstream-)MQ: publish customer.updated
    MQ-)OrderSvc: deliver customer.updated
    activate OrderSvc
    OrderSvc->>OrderDB: Mongo upsert customer doc
    OrderDB-->>OrderSvc: Ack
    deactivate OrderSvc

    Note over Client,PayDB: Synchronous checkout
    Client->>OrderSvc: POST /checkout
    activate OrderSvc
    OrderSvc->>IdP: Validate token
    IdP-->>OrderSvc: Token OK
    OrderSvc->>OrderDB: Mongo reserve inventory
    OrderDB-->>OrderSvc: Reserved

    OrderSvc->>PaySvc: Charge order
    activate PaySvc
    PaySvc->>PSP: Authorize payment
    PSP-->>PaySvc: Authorized
    PaySvc->>PayDB: SQL INSERT transaction
    PayDB-->>PaySvc: Committed
    PaySvc-)OrderSvc: payment.settled (async)
    deactivate PaySvc

    OrderSvc->>OrderDB: Mark order confirmed
    OrderSvc-->>Client: 202 Accepted
    deactivate OrderSvc
```

#### System Sequence (Payload Detail): Checkout API Exchange

A Container-tier sequence diagram variant focusing on the literal data crossing the checkout API (R10, C9). Each call shows the request body in a `Note over` the caller and the response body in a `Note over` the listener, as compact JSON. Reading the payloads is faster and less ambiguous than a prose description of the fields.

```mermaid
---
config:
  sequence:
    noteAlign: left
---
sequenceDiagram
    autonumber
    actor Client
    box aliceblue ca2451 (Orders Domain)
        participant OrderSvc as order-svc
    end
    box aliceblue ca7832 (Payments Domain)
        participant PaySvc as payment-svc
    end

    Client->>OrderSvc: POST /v1/checkout
    Note over Client: {<br/>  "cartId": "c-8891",<br/>  "items": [{"sku":"A-1","qty":2}],<br/>  "currency": "USD"<br/>}
    OrderSvc->>PaySvc: POST /v1/charges
    Note over OrderSvc: {<br/>  "orderId": "o-4410",<br/>  "amount": 4200,<br/>  "currency": "USD",<br/>  "source": "tok_visa"<br/>}
    PaySvc-->>OrderSvc: 201 Created
    Note over PaySvc: {<br/>  "chargeId": "ch-7731",<br/>  "status": "captured",<br/>  "amount": 4200<br/>}
    OrderSvc-->>Client: 202 Accepted
    Note over OrderSvc: {<br/>  "orderId": "o-4410",<br/>  "status": "confirmed",<br/>  "paid": true<br/>}
```

#### Activity Diagram: Cross-Domain Request Path

A Container-tier UML Activity view of a client request crossing domain and session boundaries. Decision diamonds take the host stroke, process steps the Process fill, terminal rejects the neutral SaaS fill.

```mermaid
flowchart TD
    client([Client request]) --> edge{Edge auth valid?}
    edge -->|no| r401[[Reject 401]]
    edge -->|yes| route{Route by domain}

    subgraph ordersDom["ca2451 (Orders Domain)"]
        subgraph ordSess["orders-prod"]
            ordSvc([order-svc]) --> stock{In stock?}
            stock -->|no| rBackorder[[Backorder queued]]
            stock -->|yes| reserve([Reserve inventory])
        end
    end

    subgraph payDom["ca7832 (Payments Domain)"]
        subgraph paySess["payments-prod"]
            payChk{Payment authorized?}
            payChk -->|no| rDeclined[[Payment declined]]
            payChk -->|yes| settle([Settle and confirm])
        end
    end

    route -->|order| ordSvc
    reserve -->|charge| payChk
    settle --> done([202 Accepted])

    classDef process fill:#F0FDFA,stroke:#0D9488,stroke-width:1px,color:#111;
    classDef saas    fill:#F1F5F9,stroke:#64748B,stroke-width:1px,color:#111;
    class client,ordSvc,reserve,settle,done process;
    class r401,rBackorder,rDeclined saas;
    style edge fill:#EFF6FF,stroke:#2563EB,stroke-width:1px,color:#111;
    style route fill:#EFF6FF,stroke:#2563EB,stroke-width:1px,color:#111;
    style stock fill:#EFF6FF,stroke:#2563EB,stroke-width:1px,color:#111;
    style payChk fill:#EFF6FF,stroke:#2563EB,stroke-width:1px,color:#111;
    style ordersDom fill:#EFF6FF,stroke:#2563EB,stroke-width:2px,color:#111;
    style payDom fill:#EFF6FF,stroke:#2563EB,stroke-width:2px,color:#111;
    style ordSess fill:#F0FDFA,stroke:#0D9488,stroke-width:1px,stroke-dasharray:5 5,color:#111;
    style paySess fill:#F0FDFA,stroke:#0D9488,stroke-width:1px,stroke-dasharray:5 5,color:#111;
```

### Tier 1 -- System Context (Scenarios View)

The top tier. Scope is the entire platform collapsed into a single box among its actors and neighboring enterprise systems; no internal structure is drawn. The platform takes the Component fill as the subject, external parties the SaaS fill with the External stroke (R4).

#### C4 System Context: Enterprise Landscape

The highest tier, where the whole platform is a single black box among its actors and neighboring systems. The platform itself takes the Component fill so it reads as the subject of the diagram, external SaaS vendors and upstream domains take the SaaS fill with the External stroke (R4), and a human actor uses the stadium shape. No internal structure is shown, since the System Context view treats the system as one unit. Every edge still names caller and listener with its protocol (R9), and cross-boundary messages from the upstream domain are asynchronous (R7).

```mermaid
flowchart TB
    shopper([Shopper])
    ops([Operations Staff])

    platform[Checkout Platform]

    idp[[Auth0 Identity]]
    psp[[Stripe Payments]]

    subgraph blackbox["Upstream Enterprise Domains"]
        crm[[Legacy CRM]]
        inv[[Vendor Inventory]]
    end

    shopper -->|HTTPS browse and checkout| platform
    ops -->|HTTPS admin console| platform
    platform -.->|OIDC authorize| idp
    platform -.->|REST POST /charges| psp
    crm -.->|publish customer.updated| platform
    inv -.->|publish stock.changed| platform

    classDef component fill:#EFF6FF,stroke:#4F46E5,stroke-width:1px,color:#111;
    classDef process   fill:#F0FDFA,stroke:#0D9488,stroke-width:1px,color:#111;
    classDef saas      fill:#F1F5F9,stroke:#64748B,stroke-width:2px,color:#111;
    class platform component;
    class shopper,ops process;
    class idp,psp,crm,inv saas;
    style blackbox fill:#F1F5F9,stroke:#64748B,stroke-width:2px,color:#111;
```
