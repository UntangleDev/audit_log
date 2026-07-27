# Build spec: `ecto_audit_events`

Build a small Elixir library for recording semantic audit events with Ecto and
PostgreSQL. The working package name is `ecto_audit_events`; check it with
`mix hex.info ecto_audit_events` before committing to the name.

Confidence in the architecture: **high**. Keep this library separate from
temporal row-history storage. A temporal system records database state over
system time. This library records who intended an action, why they did it, and
which business operation caused it. Combining those concerns would make both
systems less truthful.

Start from this directory. Work in this order: SQL and migrations, value
objects, the event schema, the write API, queries, temporal interoperability,
tests, then documentation. Get each layer working before starting the next.

---

## 1. The decision

Do not add actor, reason, or correlation fields to temporal rows. Do not pass
audit context to temporal triggers through PostgreSQL settings.

Create explicit application events instead:

```text
Temporal row history
  "What row state existed at system time T?"

ecto_audit_events
  "Who performed business action A, why, and as part of which operation?"
```

The application writes the domain change and its event in the same database
transaction. The event points to the exact temporal version when one exists.
An audit UI can show:

> Alice corrected the registered address because the source document was
> transcribed incorrectly.

It can then load the affected record at `subject_version_at`.

This is a semantic audit log, not exhaustive database provenance. If a SQL
console, migration, ETL job, or replication worker changes a row without
writing an event, no event exists. Do not imply otherwise in names or docs.

---

## 2. Design goals

The library must make the safe path short:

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

The important properties are:

- The domain write and audit event commit or roll back together.
- Actor and subject identifiers survive deletion of their source records.
- Actor labels are snapshots, not joins to mutable user data.
- Correlation crosses all events from one request or business operation.
- Causation can link asynchronous follow-up work without pretending that two
  transactions are one transaction.
- A temporal subject points to an exact row version, not merely a
  nearby timestamp.
- Context is explicit data. It does not live in the process dictionary, a
  PostgreSQL session setting, ETS, or a GenServer.
- Events are append-only under ordinary DML.
- Errors are specific and early. Never guess a composite key, actor, subject,
  or temporal version.

Target size: under 800 lines of Elixir plus about 150 lines of SQL. If the
implementation grows past that, something has entered scope without approval.

---

## 3. Explicit non-goals

Do not build any of these:

- Event sourcing or state reconstruction from events
- A transactional outbox, message relay, or delivery retries
- Trigger-based capture of actor, reason, action, or request context
- Change-data capture or a claim that every database write has an event
- A replacement for a temporal-table implementation
- Field diffs or copies of complete before/after rows
- Actor authentication or authorisation
- A user-facing audit-log UI
- Retention automation, partition management, or archive jobs
- Encryption, redaction workflows, signing, hash chains, or tamper evidence
- A process-local "current actor"
- Plug, Phoenix, Oban, Broadway, or telemetry integrations
- A GenServer, ETS cache, supervision tree, or `Application` module
- Multi-adapter support; PostgreSQL only

Retention is a policy decision with destructive consequences. Document the
required DDL boundary, but do not hide deletion behind a friendly function.

An outbox is also a separate concern. Applications that must publish events
should write an outbox row in the same transaction rather than make this
library perform network work.

---

## 4. Data model

Create one `audit_events` table:

```text
audit_events
├── id                    uuid primary key
├── occurred_at           timestamptz not null
├── action                text not null
├── actor_type            text not null
├── actor_id              text not null
├── actor_label           text null
├── subject_type          text not null
├── subject_id            text not null
├── subject_version_at    timestamptz null
├── reason                text null
├── correlation_id        uuid not null
├── causation_id          uuid null
└── metadata              jsonb not null
```

### Column semantics

`id`

: An Ecto-generated UUID. `record/5` and `record!/5` accept a caller-supplied
  UUID for retry-safe workflows. A duplicate ID must fail; never use
  `on_conflict: :nothing`, because silently accepting a different event under
  the same ID would be a lie.

`occurred_at`

: The database transaction boundary:
  `DEFAULT transaction_timestamp()`. Mark it `read_after_writes: true` in the
  schema. Normal writes do not accept an application-supplied value.

  All events in one transaction share this value. This is desirable: they
  become visible atomically. It is the transaction start time, not wall-clock
  insertion time or commit time. Do not call it any of those.

`action`

: A stable machine-readable business code such as
  `shareholder.address_corrected`. Store no presentation prose here. Human
  sentences belong in the UI, where they can change and be translated.

`actor_type`, `actor_id`, `actor_label`

: A durable actor snapshot. The type may be `user`, `service`, `api_client`, or
  another application-owned code. The ID is always required, including for a
  service actor. Use a stable name such as `billing-worker` for a system actor.
  The optional label records what operators would have recognised at the time.

  Do not add a foreign key to a user table. Users can be renamed or deleted,
  and an old audit event must remain intelligible.

`subject_type`, `subject_id`

: A durable subject identity. Store IDs as text so UUID, integer, and other
  common keys share one indexed representation. `Subject.from_schema!/2`
  canonicalises single-column primary keys with `to_string/1`. It must reject
  composite keys rather than use `inspect/1`.

  `subject_type` is an application-owned stable code. The schema source is a
  useful default, but callers should set an explicit type when table renames
  are plausible.

`subject_version_at`

: The lower boundary of the exact temporal version associated with the
  event. It is optional because non-temporal subjects and domain events without
  a row version are valid.

  This field is deliberately separate from `occurred_at`. Timestamp proximity
  is not identity.

`reason`

: Optional operator-supplied prose explaining why the action occurred. Preserve
  it verbatim except that an empty or whitespace-only value becomes `nil`.
  Do not use it as an action code or parse it for application logic.

`correlation_id`

: A UUID shared by all events from one request or business operation.
  `Context.new/2` generates one when the caller does not supply it. Web and job
  boundaries should create or restore the context once and pass it explicitly.

`causation_id`

: The UUID of the event that directly caused this event, when known. Do not add
  a foreign key. The cause may live in another service, arrive later, or be
  removed under a different retention policy.

`metadata`

: A JSON object for small, queryable facts that do not deserve first-class
  columns. Default it to `{}`. Reject arrays and scalar JSON values. Do not put
  whole records, secrets, access tokens, or unbounded payloads here.

### Constraints

Add database checks for all invariants that PostgreSQL can enforce:

- `btrim(action) <> ''`
- `btrim(actor_type) <> ''`
- `btrim(actor_id) <> ''`
- `btrim(subject_type) <> ''`
- `btrim(subject_id) <> ''`
- `reason IS NULL OR btrim(reason) <> ''`
- `jsonb_typeof(metadata) = 'object'`

Validate the same conditions before insertion so callers get useful changeset
errors. Database checks remain necessary for direct SQL.

Do not impose a clever action-name regular expression. Stable naming is an
application concern, and rejecting a legitimate existing vocabulary would not
protect the data.

### Indexes

Create only indexes tied to concrete access paths:

```sql
CREATE INDEX audit_events_subject_timeline_idx
  ON audit_events (subject_type, subject_id, occurred_at DESC, id DESC);

CREATE INDEX audit_events_correlation_timeline_idx
  ON audit_events (correlation_id, occurred_at ASC, id ASC);

CREATE INDEX audit_events_actor_timeline_idx
  ON audit_events (actor_type, actor_id, occurred_at DESC, id DESC);

CREATE INDEX audit_events_timeline_idx
  ON audit_events (occurred_at DESC, id DESC);
```

UUID order is only a stable tie-breaker for display when one transaction emits
several events. It does not establish causal order. Use `causation_id` when
causal order matters.

Do not add indexes on `action`, `metadata`, `reason`, or `causation_id` until a
real query justifies their write cost.

---

## 5. Append-only enforcement

Create a `BEFORE UPDATE OR DELETE` trigger on `audit_events` that raises SQLSTATE
`55000` with a clear message:

```text
audit_events is append-only; UPDATE and DELETE are not allowed
```

Enable it with:

```sql
ALTER TABLE audit_events
  ENABLE ALWAYS TRIGGER ecto_audit_events_prevent_mutation;
```

`ENABLE ALWAYS` is required so logical-replication apply workers cannot mutate
events while running with `session_replication_role = replica`.

The trigger enforces DML immutability. A table owner can still use DDL such as
`TRUNCATE` or `DROP TABLE`, disable the trigger, or alter the data as a
superuser. State this boundary honestly; this is not tamper evidence.

Any future retention procedure must make its destructive DDL conspicuous. Do
not add a hidden escape hatch to the write API.

---

## 6. Public API

Use these modules:

```text
lib/ecto_audit_events.ex
lib/ecto_audit_events/actor.ex
lib/ecto_audit_events/context.ex
lib/ecto_audit_events/subject.ex
lib/ecto_audit_events/event.ex
lib/ecto_audit_events/query.ex
lib/ecto_audit_events/migration.ex
lib/mix/tasks/ecto_audit_events.gen.migration.ex
priv/sql/install.sql
priv/sql/uninstall.sql
```

### `EctoAuditEvents.Actor`

```elixir
@enforce_keys [:type, :id]
defstruct [:type, :id, :label]
```

Expose:

```elixir
Actor.new!(type, id, opts \\ [])
```

Convert `type`, `id`, and `label` through `String.Chars` and trim surrounding
whitespace before storage. Raise `ArgumentError` naming the invalid field. Do
not derive actors from arbitrary application structs: actor meaning belongs to
the application.

### `EctoAuditEvents.Context`

```elixir
@enforce_keys [:actor, :correlation_id]
defstruct [:actor, :correlation_id, :causation_id, metadata: %{}]
```

Expose:

```elixir
Context.new(actor, opts \\ [])
Context.child(parent, actor, causing_event, opts \\ [])
```

`new/2` accepts `:correlation_id`, `:causation_id`, and `:metadata`, generating
the correlation UUID when absent.

`child/4` keeps the correlation ID, requires the actor that performs the child
action, sets `causation_id` from an event struct or UUID, and allows explicit
metadata changes. It does not mutate the parent.

Requiring the child actor is deliberate. A background service may act because
of a user's event, but attributing the service's later write to that user would
be false. Pass `parent.actor` explicitly when the actor genuinely remains the
same.

Never add `put_current_actor`, `get_context`, a process dictionary, or implicit
Plug integration. Explicit context works across Tasks, jobs, tests, and service
boundaries without leakage.

### `EctoAuditEvents.Subject`

```elixir
@enforce_keys [:type, :id]
defstruct [:type, :id, :version_at]
```

Expose:

```elixir
Subject.new!(type, id, opts \\ [])
Subject.from_schema!(struct, opts \\ [])
Subject.cast_id!(schema, subject_or_id)
```

`new!/3` accepts `:version_at`.

`from_schema!/2`:

- Requires an Ecto schema struct whose metadata state is `:loaded` or
  `:deleted`.
- Requires exactly one primary-key field.
- Requires a non-`nil` primary-key value.
- Uses `opts[:type]` or the schema source.
- Uses `opts[:version_at]` when supplied.
- Otherwise, if `struct.sys_period.from` is a `DateTime`, uses that boundary.
- If the schema has no `sys_period` field, or its value is `nil`, leaves
  `version_at` as `nil`.
- If `sys_period` is present and non-`nil` but has no valid `from`, raises
  instead of dropping a broken temporal link.
- Raises a clear `ArgumentError` for a composite key, missing key, invalid
  period, or source without a schema.

Use structural matching for `sys_period`; do not make a temporal-table package
a compile-time dependency.

`cast_id!/2` casts the stored text ID back through the schema's single primary
key type with `Ecto.Type.cast/2`. It exists for integer and custom Ecto keys.
UUID and string callers may often use `subject.id` directly, but documentation
must show the type-safe helper.

### `EctoAuditEvents.Event`

An ordinary Ecto schema for `audit_events`:

```elixir
@primary_key {:id, :binary_id, autogenerate: true}
@timestamps_opts []
schema "audit_events" do
  field :occurred_at, :utc_datetime_usec, read_after_writes: true
  field :action, :string
  field :actor_type, :string
  field :actor_id, :string
  field :actor_label, :string
  field :subject_type, :string
  field :subject_id, :string
  field :subject_version_at, :utc_datetime_usec
  field :reason, :string
  field :correlation_id, Ecto.UUID
  field :causation_id, Ecto.UUID
  field :metadata, :map, default: %{}
end
```

Do not define `timestamps()`: `occurred_at` is the event boundary, and a mutable
`updated_at` has no place on an append-only row.

Keep the changeset used by the public write API private or `@doc false`.
Application callers should construct `Actor`, `Context`, and `Subject` rather
than manufacture raw event changesets.

### `EctoAuditEvents`

Expose:

```elixir
record(repo, context, action, subject, opts \\ [])
record!(repo, context, action, subject, opts \\ [])
```

Options:

- `:id` — an explicit event UUID
- `:reason` — optional non-empty prose
- `:metadata` — event-specific JSON object
- `:prefix` — forwarded to `Repo.insert/2`
- `:repo_opts` — other insert options, limited to `:timeout`, `:log`, and
  `:telemetry_options`

The write API copies actor, correlation, causation, and shared metadata from the
context. It copies subject identity and version from the subject. Event metadata
overrides context metadata on duplicate keys; document this shallow merge.

Do not accept raw overrides for actor, correlation, subject, `occurred_at`, or
`subject_version_at` in `opts`. Those values come from typed inputs.

`record/5` returns the normal `Repo.insert/2` result. `record!/5` returns the
event or raises the normal Ecto exception. Neither function starts a
transaction. Hidden transactions would make atomic domain writes harder, not
easier.

The docs must put every state-changing example inside `Repo.transaction/2` or
`Ecto.Multi`. Standalone events, such as a failed-login audit entry, may be
inserted without a domain write and therefore need no caller-owned transaction.

Do not try to check whether the caller is in a transaction. The library cannot
know whether an event represents a row change or a standalone occurrence.

### `EctoAuditEvents.Query`

Return ordinary, composable Ecto queries. Provide:

```elixir
all(opts \\ [])
for_subject(subject, opts \\ [])
for_subject(type, id, opts)
for_actor(actor, opts \\ [])
for_actor(type, id, opts)
for_correlation(correlation_id, opts \\ [])
between(from, to, opts \\ [])
```

The two-argument `for_subject/2` requires a `%Subject{}` and options; the
three-argument form takes an explicit type and ID. `for_actor/2,3` follows the
same rule with `%Actor{}`. Guard and pattern-match these clauses so a malformed
call raises a useful function-clause or argument error rather than choosing a
different meaning.

All helpers accept `order: :asc | :desc` and `prefix: prefix`, defaulting to
`:desc` and no explicit prefix. They produce a deterministic
`occurred_at, id` order. `between/3` uses a half-open `[from, to)` window and
raises unless `from < to`.

`for_subject` accepts a `%Subject{}` or explicit type and ID.
`for_actor` accepts an `%Actor{}` or explicit type and ID.

Keep filters in Ecto expressions. Do not return loaded rows or call a repo from
the query module.

---

## 7. Migration API

Expose migration-friendly wrappers:

```elixir
EctoAuditEvents.Migration.up(opts \\ [])
EctoAuditEvents.Migration.down(opts \\ [])
```

Support a PostgreSQL schema prefix through `:prefix`, defaulting to the
migration prefix when available and otherwise to the current search path. A
custom prefix affects the table, trigger function, and indexes consistently.

Validate any interpolated identifier against:

```text
\A[a-z_][a-z0-9_]*\z
```

Never quote arbitrary user input and call it safe.

Read SQL at compile time with `Path.expand("../../priv/sql/install.sql",
__DIR__)`; do not use `:code.priv_dir/1` while compiling the library itself.

`down/1` must remove only objects owned by this library. It is destructive and
should be obvious in the generated Ecto migration.

Add:

```shell
mix ecto_audit_events.gen.migration
```

The task writes a normal reversible migration that calls `up/1` and `down/1`.
It must refuse to overwrite an existing file and should follow the selected
repo's migration directory.

---

## 8. Temporal interoperability

Temporal-table packages remain optional. Do not add one to `mix.exs`.

The stable contract is one `DateTime`:

```elixir
subject.version_at == temporal_row.sys_period.from
```

For an insert or update, build the subject from the struct returned by
`Repo.insert!` or `Repo.update!`. A compatible temporal schema marks
`sys_period` as `read_after_writes`, so this is the new version's lower
boundary.

For a delete, build the subject from the struct returned by `Repo.delete!`.
Its existing lower boundary identifies the outgoing version now stored in
history.

Cast the stored identifier before passing it to the application's exact-version
query:

```elixir
subject_id =
  EctoAuditEvents.Subject.cast_id!(Shareholder, event.subject_id)

# Pass subject_id and event.subject_version_at to the temporal query.
```

Do not substitute `event.occurred_at` for `subject_version_at`:

- An update boundary usually resolves to the post-change version.
- A delete boundary resolves to no live row when temporal periods are `[)`.
- A temporal implementation may move a lock-contended boundary forward to
  preserve non-overlap.
- `transaction_timestamp()` denotes transaction start, not commit.

The exact lower boundary works for all three write operations. Timestamp
proximity only appears to work.

An event may describe several affected records. Record one event per subject
and share the correlation ID. Do not add an event-subject join table in this
version.

---

## 9. Failure behaviour

Prefer a function that raises a precise `ArgumentError` over one that guesses:

- Empty actor type or ID
- Empty subject type or ID
- Invalid UUID
- Non-object metadata
- Composite or missing schema primary key
- Invalid or missing temporal lower boundary when the caller supplied one
- An invalid query window
- Unsupported repo option

`record/5` still returns changeset errors for event validation. Constructors
ending in `!` raise because their input is programmer-owned structure, not
untrusted form input.

Let PostgreSQL and Ecto raise their native exceptions for:

- Duplicate event UUIDs
- Check-constraint violations
- Attempts to update or delete events
- Connection and transaction failures

Do not rescue broad exception classes and turn them into generic tuples.

---

## 10. Tests that must pass

Use a real PostgreSQL database. Test application behaviour through the public
API and test database invariants with direct SQL where needed.

### Values and validation

- `Actor.new!/3` accepts string and integer IDs and rejects blanks.
- `Context.new/2` generates a valid correlation UUID.
- A supplied correlation UUID is preserved.
- `Context.child/4` preserves correlation, uses its explicit actor, and records
  causation.
- Context remains ordinary immutable data across `Task.async`.
- Context and event metadata merge as documented.
- `Subject.from_schema!/2` derives one primary key.
- It rejects no primary key, a `nil` key, and a composite key.
- It uses an explicit subject type in preference to the table source.
- It structurally extracts `sys_period.from`.
- `Subject.cast_id!/2` restores integer, UUID, and string keys.

### Writes and transactions

- `record/5` writes all actor, subject, correlation, reason, and metadata fields.
- `occurred_at` comes from PostgreSQL and is returned after insertion.
- The write API rejects attempts to override `occurred_at`.
- Whitespace-only reason becomes `nil`.
- Non-object metadata fails before reaching PostgreSQL.
- A caller-supplied event UUID is preserved.
- Reusing an event UUID raises rather than silently succeeding.
- A domain write and its event commit together.
- Rolling back the transaction removes both.
- Failure to insert the event rolls back the domain write.
- Several events in one transaction share `occurred_at`.
- Events with one correlation ID can have different actors and subjects.

### Append-only database invariants

- Direct `UPDATE` is rejected with SQLSTATE `55000`.
- Direct `DELETE` is rejected with SQLSTATE `55000`.
- Both operations are still rejected under
  `session_replication_role = replica`.
- The trigger has `tgenabled = 'A'`.
- Direct SQL cannot insert blank required identifiers.
- Direct SQL cannot insert array or scalar JSON metadata.

### Queries

- Subject queries do not return another subject with the same ID and a
  different type.
- Actor queries do not return another actor with the same ID and a different
  type.
- Correlation queries return only the requested operation.
- `between/3` has exact half-open boundary behaviour.
- Ascending and descending orders are deterministic.
- Query helpers remain composable with ordinary Ecto `where`, `select`, and
  pagination clauses.

### Temporal contract

Test the structural contract without adding a temporal package dependency:

- An inserted temporal-shaped struct yields its new lower boundary.
- An updated temporal-shaped struct yields its new lower boundary.
- A deleted temporal-shaped struct retains the outgoing lower boundary.
- `occurred_at` and `subject_version_at` are allowed to differ.

---

## 11. Documentation

Produce:

- `README.md`
- `guides/temporal_subjects.md`
- `guides/limits.md`
- Hex package metadata and ExDoc groups
- GitHub Actions for supported Elixir/OTP and PostgreSQL versions
- Credo, Dialyzer, and formatter configuration

### README

Lead with the transaction example from this spec. Explain:

- What the library records
- Why the application writes events explicitly
- Installation and migration generation
- Actors, subjects, correlation, causation, reason, and metadata
- Transaction and `Ecto.Multi` usage
- Queries for audit UIs
- The optional temporal-version link
- The difference from an outbox and event sourcing

Never market this as automatic, complete, immutable against administrators, or
tamper-proof.

### `guides/temporal_subjects.md`

Show insert, update, and delete examples. Explain why
`subject_version_at`, not `occurred_at`, locates a version. Include integer-ID
casting with `Subject.cast_id!/2`.

### `guides/limits.md`

State these costs and limits plainly:

- Missing explicit events cannot be reconstructed.
- Same-database transactions give atomicity; cross-database writes do not.
- `occurred_at` is transaction start time.
- UUID tie-breaking is stable display order, not causality.
- Actor labels and reasons may become stale, sensitive, or subject to retention
  policy.
- JSON metadata weakens schema guarantees and should stay small.
- Four indexes amplify every write.
- The append-only trigger blocks ordinary cleanup.
- Table owners and superusers can bypass DML protections.
- Restore, retention, and destructive maintenance require an explicit runbook.
- Correlation IDs group work but do not prove causation.
- The library does not publish or deliver events.

---

## 12. CI and quality

PostgreSQL 14 is the expected minimum unless current dependency constraints
force a higher floor.

CI must run:

```shell
mix format --check-formatted
mix compile --warnings-as-errors
mix credo --strict
mix test
mix dialyzer
mix hex.build
```

Run database tests without `async: true` where they change
`session_replication_role` or inspect shared catalog state. Other tests may use
the SQL Sandbox if isolation is sound; this library does not depend on observing
several `transaction_timestamp()` values inside one test.

Check the generated package tarball so tests, local paths, and development-only
files do not leak into the Hex package.

---

## 13. Implementation order

1. Check the Hex package name and initialise the Mix library without an
   application module or supervision tree.
2. Write and test `install.sql` and `uninstall.sql`.
3. Add migration wrappers and the migration generator.
4. Implement `Actor`, `Context`, and `Subject` with unit tests.
5. Implement the `Event` schema and database-backed constraint tests.
6. Implement `record/5` and `record!/5`.
7. Test atomic transaction and rollback behaviour.
8. Implement composable query helpers and boundary tests.
9. Verify the structural temporal contract.
10. Write the README and limits guides.
11. Run formatting, warnings-as-errors, Credo, tests, Dialyzer, and
    `mix hex.build`.

Do not start a later layer while the earlier one is failing.

---

## 14. Acceptance criteria

The library is ready when:

- A normal application write plus event needs one explicit `Repo.transaction`
  and one `record!` call.
- The event survives actor and subject deletion without losing identity.
- A correlation ID groups one business operation across events.
- An asynchronous child event can name its cause without hidden context.
- Temporal-table users can load the exact affected version after insert,
  update, and delete.
- Direct event updates and deletes fail even in replica mode.
- Bad structure raises early with a message naming the bad field or invariant.
- Query helpers return plain Ecto queries with deterministic ordering.
- No process, connection, or global state can leak actor context.
- The docs state every material limit without euphemism.
- The full test and package checks pass from a clean checkout.

Before coding, state back in a few lines:

1. Why actor and reason do not belong in temporal triggers.
2. Why `subject_version_at` is different from `occurred_at`.
3. How the application makes a domain write and event atomic.
4. Which guarantees the append-only trigger does and does not provide.
