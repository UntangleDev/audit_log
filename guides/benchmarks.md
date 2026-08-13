# Benchmarks

AuditLog includes a database-backed write benchmark for comparing one source
revision with another. It does not predict application throughput. PostgreSQL
configuration, storage, network latency, hardware, and competing work can move
the result more than a library change.

## Measured paths

The suite measures these sequential write paths through one Ecto repository
connection:

| Scenario | Timed work |
|---|---|
| Ecto insert baseline | Builds an `AuditLog.Event` changeset and inserts it with Ecto |
| Minimal event | Calls `AuditLog.record!/5` without optional event fields |
| Metadata event | Calls `AuditLog.record!/5` with a reason and bounded nested metadata |

The Ecto baseline is a control, not a supported application write path. It
bypasses the validation performed at AuditLog's public boundary.

The suite constructs its actor, context, and subject before measurement and
reuses them. Each timed call performs a database insert. Every scenario run
uses a fresh temporary schema, so table and index growth from an earlier run
cannot affect a later run. Rows inserted during warm-up remain present during
measurement. The suite retains all measured samples when it calculates its
statistics.

Reference mode runs every scenario in every position of a rotated execution
order. This limits systematic warm-up and order effects. It does not remove
noise from the operating system, PostgreSQL, or storage. The script refuses to
start a reference while the host's one-minute load per core exceeds its
recorded limit.

## Run a reference benchmark

Use a disposable PostgreSQL database. The default connection expects a local
database named `audit_log_benchmark`. Describe the database storage so a later
reader can decide whether two results are comparable:

```console
mix deps.get
AUDIT_LOG_BENCH_STORAGE="local NVMe storage" mix run bench/write.exs
```

Set the connection URL and expected database name when the defaults do not
match the disposable database:

```console
AUDIT_LOG_BENCH_DATABASE_URL=postgresql://postgres:postgres@localhost:5432/audit_log_benchmark \
AUDIT_LOG_BENCH_DATABASE_NAME=audit_log_benchmark \
AUDIT_LOG_BENCH_STORAGE="local NVMe storage" \
mix run bench/write.exs
```

The script asks PostgreSQL for the active database name before it creates any
objects. It stops when that name does not exactly match
`AUDIT_LOG_BENCH_DATABASE_NAME`.

Reference mode takes several minutes. For a fast installation check, use smoke
mode:

```console
AUDIT_LOG_BENCH_MODE=smoke mix run bench/write.exs
```

Smoke mode uses short measurements, does not rotate scenario order, and does
not save a result. Its timings are not a performance reference.

## Preserve and compare results

Reference mode writes `bench/results/reference.json`. The result records:

- the source revision, dirty-worktree state, package version, and a digest of
  the benchmarked source files;
- the Elixir, Erlang, Benchee, operating-system, CPU, and memory details
  reported by Benchee;
- the host's one-minute load before and after measurement;
- the PostgreSQL version, durability settings, connection endpoint, connection
  count, and operator-supplied storage description;
- the complete benchmark configuration and rotated scenario orders; and
- each run's median, 99th percentile, deviation, sample count, and position.

Run a reference benchmark from a quiet, clean checkout when possible. Commit
the result with the source change that it measures. Review the new result with
`git diff -- bench/results/reference.json`.

When an existing result has the same recorded environment and configuration,
the script prints the change in median and 99th-percentile latency before it
replaces that result. It refuses to replace a result from a different
environment or configuration. Use a stable name for each distinct environment:

```console
AUDIT_LOG_BENCH_RESULT=ci_linux_postgres_16 \
AUDIT_LOG_BENCH_STORAGE="CI network-attached storage" \
mix run bench/write.exs
```

The summary reports the median of the repeated medians, their range, the median
of the repeated 99th percentiles, and its range. The script reports ratios to
the Ecto control only when both stability gates pass. Every rotated round must
have the same median ordering. No scenario's slowest median may exceed its
fastest median by more than the limit recorded in the result. The limit controls
reporting; it is not a regression threshold. A run that fails either gate did
not establish a relative difference.

The script does not classify a percentage change as a regression or an
improvement. Repeat a surprising result under controlled conditions and inspect
the absolute latency ranges. Use an application load test before making a
capacity decision.

## Cleanup and exclusions

The suite drops each temporary schema after its scenario completes or raises.
A forced process stop can leave a schema whose name starts with
`audit_log_bench_` in the disposable database.

The suite does not measure concurrent writers, lock contention between
transactions, timeline queries, replication, application domain writes, or
end-to-end request latency. It also does not vary subjects, actors, correlation
identifiers, payload sizes, table sizes, or connection-pool concurrency. Add a
separate benchmark when a change affects one of those paths; do not infer that
this write suite covers it.

## Current reference

The repository keeps its current machine-readable reference in
`bench/results/reference.json`. Treat it as a local result for the recorded
environment, not as a general AuditLog performance claim.

The current result did not pass the relative-comparison gates. Its scenario
ordering changed between rounds, and its repeated medians exceeded the recorded
spread limit. The run therefore did not distinguish the relative write paths.
It remains useful as an explicit rejected reference and as a check that future
runs record enough evidence to reject noisy measurements. Its source record
also states that the worktree was dirty; the source digest identifies the exact
benchmarked files.
