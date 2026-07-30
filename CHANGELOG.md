# Changelog

AuditLog follows [Semantic Versioning](https://semver.org/).

## Unreleased

- Add tagged-error actor, context, and subject constructors with bang siblings.
- Return typed, redacted boundary errors for invalid options and values.
- Validate complete JSON metadata before repository insertion.
- Keep duplicate event IDs in the documented non-bang changeset contract.
- Use one scalar query form for actor and subject timelines.
- Guard destructive test setup with an exact database-name check.

## 0.2.0

- Breaking: changed the `AuditLog.record/5` and `AuditLog.record!/5` argument
  order to repository, action, context, subject, and options.

## 0.1.0

Initial release.

- Record explicit semantic audit events through an Ecto repository.
- Store durable actor and subject identities without foreign keys.
- Correlate related events and link direct causes.
- Write domain changes and audit events in one caller-owned transaction.
- Protect the PostgreSQL event table from ordinary `UPDATE` and `DELETE`.
- Query timelines by subject, actor, correlation UUID, and time window.
- Link events to compatible temporal row versions.
- Install database objects with a generated reversible Ecto migration.
