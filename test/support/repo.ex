defmodule AuditLog.Test.Repo do
  use Ecto.Repo,
    otp_app: :audit_log,
    adapter: Ecto.Adapters.Postgres
end
