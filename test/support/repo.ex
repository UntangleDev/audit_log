# Provides the isolated PostgreSQL repository used only by the test suite.
defmodule AuditLog.Test.Repo do
  @moduledoc false

  use Ecto.Repo,
    otp_app: :audit_log,
    adapter: Ecto.Adapters.Postgres
end
