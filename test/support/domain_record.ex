# Defines the persisted domain row used to prove transaction atomicity in tests.
defmodule AuditLog.Test.DomainRecord do
  @moduledoc false

  use Ecto.Schema

  import Ecto.Changeset

  schema "domain_records" do
    field(:name, :string)
  end

  @spec changeset(struct(), map()) :: Ecto.Changeset.t()
  def changeset(record, attrs), do: cast(record, attrs, [:name])
end
