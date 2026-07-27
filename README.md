# EctoAuditEvents

`EctoAuditEvents` records semantic audit events with Ecto and PostgreSQL. It
answers who intended a business action, why they did it, and which operation the
action belonged to.

Write the domain change and its event in the same database transaction:

```elixir
actor =
  EctoAuditEvents.Actor.new!("user", current_user.id,
    label: current_user.email
  )

context =
  EctoAuditEvents.Context.new(actor,
    correlation_id: request_id
  )

Repo.transaction(fn ->
  shareholder =
    shareholder
    |> Shareholder.changeset(%{address: corrected_address})
    |> Repo.update!()

  subject =
    EctoAuditEvents.Subject.from_schema!(shareholder,
      type: "shareholder"
    )

  EctoAuditEvents.record!(
    Repo,
    context,
    "shareholder.address_corrected",
    subject,
    reason: "Corrected from the signed source document",
    metadata: %{fields: ["address"]}
  )

  shareholder
end)
```

The transaction commits or rolls back both writes. `EctoAuditEvents` does not
start a hidden transaction and cannot reconstruct an event that the application
failed to write.

## Installation

Add the package and your PostgreSQL adapter:

```elixir
def deps do
  [
    {:ecto_audit_events, "~> 0.1.0"},
    {:postgrex, ">= 0.19.0 and < 1.0.0"}
  ]
end
```

Generate and run the migration:

```console
mix ecto_audit_events.gen.migration
mix ecto.migrate
```

Pass the usual Ecto repository options when the application has several repos
or a custom migration directory:

```console
mix ecto_audit_events.gen.migration -r MyApp.Repo
```

For a PostgreSQL schema prefix, edit the generated migration:

```elixir
def up, do: EctoAuditEvents.Migration.up(prefix: :audit)
def down, do: EctoAuditEvents.Migration.down(prefix: :audit)
```

The prefix must already exist. Its name may contain lowercase ASCII letters,
digits, and underscores, and cannot start with a digit.

## Values recorded

An actor is a durable snapshot, not a join to a user table:

```elixir
user = EctoAuditEvents.Actor.new!("user", user.id, label: user.email)
worker = EctoAuditEvents.Actor.new!("service", "billing-worker")
```

The type and ID remain meaningful after the source record is deleted. The label
records what an operator would have recognised at the time.

A subject identifies the affected business object:

```elixir
subject = EctoAuditEvents.Subject.new!("invoice", invoice.id)

subject =
  EctoAuditEvents.Subject.from_schema!(invoice,
    type: "invoice"
  )
```

`from_schema!/2` accepts loaded or deleted Ecto structs with one primary key. It
rejects missing and composite keys instead of guessing an identity.

A context carries values shared by related events:

- `correlation_id` groups one request or business operation.
- `causation_id` names the event that directly caused later work.
- `metadata` holds small shared facts.

`Context.new/2` generates a correlation UUID when none is supplied. Pass the
context explicitly across functions, tasks, and job boundaries. The library
uses no process dictionary, connection setting, ETS table, or server process.

For follow-up work, retain correlation but name the actor that actually performs
the child action:

```elixir
child_context =
  EctoAuditEvents.Context.child(
    parent_context,
    EctoAuditEvents.Actor.new!("service", "billing-worker"),
    causing_event
  )
```

Event metadata shallowly overrides context metadata when both maps contain the
same key:

```elixir
context = EctoAuditEvents.Context.new(actor, metadata: %{tenant: "acme"})

EctoAuditEvents.record!(
  Repo,
  context,
  "invoice.sent",
  subject,
  metadata: %{channel: "email"}
)
```

Keep metadata small and queryable. Do not put complete records, secrets, access
tokens, or unbounded payloads in it.

`reason` is optional operator prose. The library preserves a non-empty reason
verbatim and turns an empty or whitespace-only reason into `nil`. Application
logic should use the stable `action` code, never parse the reason.

## Transactions and Ecto.Multi

`record/5` returns the normal `Repo.insert/2` result. `record!/5` returns the
event or raises the normal Ecto exception. Neither function starts a
transaction.

Use `Ecto.Multi.run/3` when the subject depends on an earlier result:

```elixir
Ecto.Multi.new()
|> Ecto.Multi.update(:shareholder, changeset)
|> Ecto.Multi.run(:audit_event, fn repo, %{shareholder: shareholder} ->
  subject =
    EctoAuditEvents.Subject.from_schema!(shareholder,
      type: "shareholder"
    )

  EctoAuditEvents.record(
    repo,
    context,
    "shareholder.address_corrected",
    subject,
    reason: reason
  )
end)
|> Repo.transaction()
```

A standalone event, such as a failed login, needs no domain-write transaction.

Supply an event UUID for retry-safe workflows:

```elixir
EctoAuditEvents.record!(
  Repo,
  context,
  "invoice.sent",
  subject,
  id: event_id
)
```

Reusing the UUID fails. The library never uses `on_conflict: :nothing`, because
silently accepting a different event under the same ID would corrupt the audit
record.

## Queries

The query module returns ordinary, composable Ecto queries:

```elixir
events =
  subject
  |> EctoAuditEvents.Query.for_subject(order: :desc)
  |> where([event], event.action in ^visible_actions)
  |> limit(50)
  |> Repo.all()
```

Available timelines cover a subject, actor, correlation UUID, or half-open
`[from, to)` time window. Every query orders by `occurred_at, id`; the UUID is a
stable display tie-breaker for events in one transaction, not evidence of
causal order.

Use `Subject.cast_id!/2` before querying an application schema whose primary key
is not text:

```elixir
shareholder_id =
  EctoAuditEvents.Subject.cast_id!(Shareholder, event.subject_id)
```

## Temporal subjects

`EctoAuditEvents` can link an event to an exact row version without depending
on a temporal-table library. For a compatible schema,
`Subject.from_schema!/2` structurally reads `sys_period.from` into
`subject_version_at`.

That boundary identifies the affected row version. `occurred_at` does not: it
is the audit event transaction's start time. See
[Temporal subjects](guides/temporal_subjects.md) for insert, update, delete, and
ID-casting guidance.

## What this library is not

This library is not database-wide change capture. Direct SQL, migrations, ETL,
replication workers, and application paths that omit `record/5` create no
semantic event.

It is also not:

- event sourcing or state reconstruction;
- a transactional outbox or message publisher;
- authentication or authorisation;
- a field-diff engine;
- tamper evidence; or
- retention automation.

The append-only trigger rejects ordinary `UPDATE` and `DELETE`, including DML
performed with `session_replication_role = replica`. A table owner or superuser
can still use DDL, disable the trigger, truncate or drop the table, or otherwise
administer the data. See [Limits and operations](guides/limits.md) before
deploying the library.
