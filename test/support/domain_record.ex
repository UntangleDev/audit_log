defmodule EctoAuditEvents.Test.DomainRecord do
  use Ecto.Schema

  import Ecto.Changeset

  schema "domain_records" do
    field(:name, :string)
  end

  def changeset(record, attrs), do: cast(record, attrs, [:name])
end
