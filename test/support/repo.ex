defmodule EctoAuditEvents.Test.Repo do
  use Ecto.Repo,
    otp_app: :ecto_audit_events,
    adapter: Ecto.Adapters.Postgres
end
