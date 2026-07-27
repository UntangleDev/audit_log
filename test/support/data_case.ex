defmodule EctoAuditEvents.Test.DataCase do
  @moduledoc false

  use ExUnit.CaseTemplate

  alias Ecto.Adapters.SQL.Sandbox
  alias EctoAuditEvents.Test.Repo

  using do
    quote do
      alias EctoAuditEvents.Test.Repo

      import Ecto.Query
    end
  end

  setup tags do
    pid = Sandbox.start_owner!(Repo, shared: not tags[:async])
    on_exit(fn -> Sandbox.stop_owner(pid) end)
    :ok
  end
end
