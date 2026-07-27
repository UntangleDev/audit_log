ExUnit.start()

alias EctoAuditEvents.{Migration, Test.Repo}

{:ok, _pid} = Repo.start_link()

Ecto.Adapters.SQL.query!(Repo, "DROP TABLE IF EXISTS audit_events")
Ecto.Adapters.SQL.query!(Repo, "DROP FUNCTION IF EXISTS ecto_audit_events_prevent_mutation()")
Ecto.Adapters.SQL.query!(Repo, "DROP TABLE IF EXISTS domain_records")
Ecto.Adapters.SQL.query!(Repo, "DROP SCHEMA IF EXISTS audit_tenant CASCADE")
Ecto.Adapters.SQL.query!(Repo, "CREATE SCHEMA audit_tenant")

Ecto.Adapters.SQL.query!(
  Repo,
  """
  CREATE TABLE domain_records (
    id bigserial PRIMARY KEY,
    name text
  )
  """
)

for statement <- Migration.__statements__(:up) do
  Ecto.Adapters.SQL.query!(Repo, statement)
end

for statement <- Migration.__statements__(:up, prefix: :audit_tenant) do
  Ecto.Adapters.SQL.query!(Repo, statement)
end
