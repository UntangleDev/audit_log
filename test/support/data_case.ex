# Owns SQL Sandbox checkout and the imports shared by database-backed tests.
defmodule AuditLog.Test.DataCase do
  @moduledoc false

  use ExUnit.CaseTemplate

  alias AuditLog.Test.Repo
  alias Ecto.Adapters.SQL.Sandbox

  using do
    quote do
      alias AuditLog.Test.Repo

      import Ecto.Query
    end
  end

  setup tags do
    pid = Sandbox.start_owner!(Repo, shared: not tags[:async])
    on_exit(fn -> Sandbox.stop_owner(pid) end)
    :ok
  end
end
