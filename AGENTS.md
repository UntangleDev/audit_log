# Project

AuditLog is an Elixir library that records explicit semantic audit events
through Ecto in PostgreSQL. The caller supplies the action, actor, subject,
correlation and causation identifiers, optional reason, and metadata. The
caller also owns any transaction that makes the audit event atomic with a
domain write.

The library stores append-only event rows and builds composable timeline
queries. It does not infer events from changesets or database writes, keep
ambient actor context, start hidden transactions, publish messages, reconstruct
application state, or provide tamper evidence. Preserve these boundaries unless
a requested change explicitly alters the project scope.

The PostgreSQL objects, Ecto schema, value objects, public API, tests, and
documentation describe one contract. A change is incomplete if those parts
disagree.

## Engineering preferences

### Priorities, in order

1. **Correctness and safety.** A wrong answer delivered confidently is worse
   than an error. Where the two conflict, fail.
2. **Security.** Secure by default; insecure only by explicit, documented
   opt-out. Never the reverse.
3. **Clarity.** Code is read far more than written, and debugged under
   pressure.
4. **Performance.** Real and measured, not imagined. Optimise after you have a
   benchmark that moves.

Nothing below overrides these.

### Robustness

- **Never silently discard input.** An unrecognised option, an unmatched
  clause, an ignored return value — each is a bug report you will never
  receive. Raise on unknown options; match exhaustively or fail loudly.
- **Validate at the boundary, trust inside it.** Public functions defend
  themselves. Private ones assume their callers did their job; guards and
  pattern matches there are for documentation and crash quality.
- **Rescue only what you can handle.** A blanket `rescue` that turns every
  exception into `{:error, :oops}` destroys the stacktrace and the cause.
  Catch the specific failure, or let it crash and be restarted.
- **Let it crash is about transient faults**, not bad input. A supervisor
  restarting into the same invalid state is an infinite loop, not resilience.
- **Errors carry a matchable reason**, not a formatted string. Callers pattern
  match; humans read the message. Provide both, and keep the reason stable —
  it is API.
- **Every message an operator sees should say what to do next.**

### Security

- Assume every input is hostile and every log is read by someone who should
  not see secrets. Redact at the boundary where the value enters, not at the
  point it is printed.
- Prefer failing closed. If a protective step cannot run, stop; do not proceed
  unprotected.
- Use `:crypto` primitives; never hand-roll. Compare secrets with
  `:crypto.hash_equals/2`, not `==`.
- Never build atoms from external input — the atom table is bounded and not
  garbage collected. `String.to_existing_atom/1`, inside a `rescue`.
- Be explicit about what a defence does *not* cover. A component that makes a
  property look available when it is not is worse than no component.

### Elixir idioms

Follow the standard library. It is the shared vocabulary; deviating from it
costs every reader.

- `fetch/2` returns `{:ok, value} | :error`. `fetch!/2` returns the value or
  raises. `get/3` takes a default. `put`, `update`, `delete`, `pop`, `new`.
- `?` means a boolean, always — never `{:ok, true}`.
- `!` means raises instead of returning an error tuple, and ordinarily exists
  only alongside a non-bang sibling. The narrow exception is `new!` for
  validated immutable values assembled from programmer-owned configuration:
  config groups, keyrings, policies, profiles, scopes, and flow definitions.
  These constructors fail boot or module compilation on invalid static input;
  a recoverable-looking wrapper would invite the application to continue with
  unusable security configuration. They must raise `ArgumentError`, validate
  exhaustively, and must never be used to parse request or other hostile
  runtime input. Every other lone `!` function is a naming error.
- Options are a keyword list; data is a map. Do not mix the roles.
- Domain types are structs with `@enforce_keys`, not bare maps.
- Return tagged tuples. Reserve exceptions for programmer error and for
  genuinely exceptional conditions.
- Pattern match in the function head rather than branching in the body. Many
  small clauses beat one `cond`.
- `with` for a happy path of dependent steps; `case` for a real branch. If a
  `with` needs a large `else`, it wanted a `case`.
- Pipelines express a transformation of one subject. Do not pipe into a single
  call, and do not pipe things that are not the subject.
- `@spec` every public function. `@moduledoc false` on anything internal —
  which is most modules.
- Behaviours for pluggable implementations, protocols for polymorphism over
  data shapes. Neither is justified by a single implementation.
- `mix format` is not negotiable, and `mix compile --warnings-as-errors` is the
  build. Where a project publishes documentation, `mix docs --warnings-as-errors`
  belongs in the build for the same reason — a reference that no longer resolves
  is a broken promise to a reader who cannot see the source. A warning you have
  learned to ignore is a warning that will hide a real one.

### The BEAM

Write for the runtime you are actually on.

- **Processes are for concurrency, isolation, and state — never for code
  organisation.** If it does not need its own lifecycle or failure domain, it
  is a module, not a process.
- A `GenServer` serialises everything through one mailbox. That is the point
  when you need a serialisation boundary, and a bottleneck the rest of the
  time. Do not put one in front of stateless work.
- Messages are copied between processes. Passing large structures repeatedly
  is real cost; binaries over 64 bytes are refcounted and are not.
- Unbounded mailboxes and unbounded ETS tables are the two classic ways to
  fall over in production. Bound both.
- Every wait needs a timeout and a considered value. `GenServer.call/3`
  defaults to five seconds; decide rather than inherit.
- A `Task` must be awaited or supervised. An un-awaited task is a leak with a
  delay fuse.
- Prefer ETS for shared read-heavy state; `:persistent_term` only for
  write-once data, since writing triggers a global GC.
- The process dictionary is a last resort, with one honest exception: ambient
  request-scoped context that must not be threaded through every signature.
  Keep it to that, and always restore what you replaced.

### API design

The measure is whether someone can do the common thing correctly on the first
try, without reading the source.

- **The common case is one call with no configuration.** Then options for the
  next ten percent. Then a documented escape hatch. Progressive disclosure, in
  that order.
- **No magic.** No implicit global state, no action at a distance, no
  auto-registration the caller cannot see. Delight comes from a well-shaped
  API, not from a framework guessing.
- **Equally, no ceremony.** Do not make callers construct a builder to express
  what a keyword list expresses.
- **One way to do a thing.** A second way is a defect: it doubles the surface,
  splits the documentation, and guarantees the two will drift.
- **Hold each value in exactly one place.** If it is derivable, derive it. Two
  copies is a bug waiting for someone to update one of them.
- Names must be honest about cost and effect. `get_or_create` is not `get`.
- Return values should compose — matchable, pipeable, and the same shape on
  every path.
- Expose the minimum. Every public function is a permanent commitment; every
  struct field is part of the contract.
- Do not hide cruft behind a facade. If the thing underneath is confusing,
  fix it rather than wrapping it.

### Documentation

Use the `forensic-plain-english` skill when writing or revising README files,
guides, moduledocs, function documentation, operator-facing messages, and source
comments. Preserve every supported fact, technical distinction, and
qualification. Do not invent details to make vague source material sound
concrete; state what the source does not establish.

Write for someone reading at the call site, under pressure, who has never seen
this file. They can already see what a line does. What they cannot see is what
it is for, what it deliberately refuses to do, and what breaks if they change
it. Document that, and nothing else — prose that restates the code is worse
than silence, because it drifts and the reader cannot tell which is
authoritative.

- **Document the decision, not the mechanism.** `Base.encode16(case: :lower)`
  explains itself. That the case is signed content, so switching to `:upper`
  would invalidate every chain ever written, does not.
- **Name the owner, never the value.** Point at the module responsible for a
  constant rather than reproducing its contents. Values change; ownership
  rarely does. A comment quoting a tag, a column list, or a version number is
  stale at the next bump and will mislead someone who trusts it.
- **No countable facts.** "Each call site that needs a digest" survives; "each
  of the six call sites" is wrong after the next commit. The same goes for line
  numbers, field counts, and test totals.
- **Spend the words on the hazard, not the happy path.** The argument order
  that silently authenticates nothing, the comparison that leaks a prefix, the
  clause that looks redundant and is not. Failures that produce a plausible
  wrong answer deserve the most prose, because nothing else will catch them.
- **Say what a module refuses to do.** "Nothing here compares digests" is worth
  more than another paragraph on what it does compute, because it is the
  question the reader will otherwise answer wrong.
- **Explain non-obvious ordering.** If steps run in a particular sequence for a
  reason, give the reason where they run, or someone will tidy them into a
  nicer order and lose the property.
- **Justify every deviation from these preferences where it occurs.** A blanket
  `rescue`, a hand-rolled primitive, a bare map standing in for a struct — each
  needs a line saying why the general rule does not apply here. Otherwise it
  reads as an oversight and will eventually be "fixed".
- **Be as honest in comments as in the README.** Where a value looks like
  evidence and is not, or a defence covers less than its name suggests, say so
  next to the code rather than only in the docs.
- `@moduledoc false` does not mean undocumented. Internal modules get a `#`
  block for whoever opens the file; `@doc` still reaches the call site through
  editor hover and `h` in IEx.

Do not reference GitHub issues, pull requests, or discussions in source comments, moduledocs, guides, README files, or changelogs. Durable documentation must stand on its own.

Remove references such as `(#173)`, `issue #110`, `since #199`, and GitHub issue or discussion URLs. Preserve useful context by stating the current invariant, failure mode, or design reason directly; do not replace references with vague phrases such as “after review” or “as discussed.”

Links to standards, RFCs, CVEs, official documentation, and internal guide sections are allowed. Do not change behaviour while cleaning documentation, and do not open an issue to track the cleanup.

### Restraint

- **Less is more, but never less than necessary.** Removing something load
  bearing is not simplification.
- Build the abstraction when the second caller arrives, not in anticipation of
  it. Speculative generality is the most expensive kind of code: it constrains
  the design and earns nothing.
- Prefer deleting to deprecating. Before 1.0, prefer deleting to everything.
- When a change adds more than it removes, say so and justify it.
- The right answer is often "no". A feature not built has no bugs, no
  documentation, and no migration path.
