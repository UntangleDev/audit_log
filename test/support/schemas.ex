defmodule AuditLog.Test.IntegerSchema do
  use Ecto.Schema

  schema "integer_subjects" do
    field(:name, :string)
    field(:sys_period, :map)
  end
end

defmodule AuditLog.Test.UUIDSchema do
  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: true}
  schema "uuid_subjects" do
    field(:name, :string)
  end
end

defmodule AuditLog.Test.StringSchema do
  use Ecto.Schema

  @primary_key {:id, :string, autogenerate: false}
  schema "string_subjects" do
    field(:name, :string)
  end
end

defmodule AuditLog.Test.NoPrimaryKeySchema do
  use Ecto.Schema

  @primary_key false
  schema "no_primary_key_subjects" do
    field(:name, :string)
  end
end

defmodule AuditLog.Test.CompositeSchema do
  use Ecto.Schema

  @primary_key false
  schema "composite_subjects" do
    field(:left_id, :integer, primary_key: true)
    field(:right_id, :integer, primary_key: true)
  end
end
