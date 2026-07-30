# Supplies deliberately varied Ecto primary-key and temporal shapes for tests.
defmodule AuditLog.Test.IntegerSchema do
  @moduledoc false

  use Ecto.Schema

  schema "integer_subjects" do
    field(:name, :string)
    field(:sys_period, :map)
  end
end

# Supplies a binary UUID primary key for subject-ID casting tests.
defmodule AuditLog.Test.UUIDSchema do
  @moduledoc false

  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: true}
  schema "uuid_subjects" do
    field(:name, :string)
  end
end

# Supplies a caller-owned string primary key for subject-ID casting tests.
defmodule AuditLog.Test.StringSchema do
  @moduledoc false

  use Ecto.Schema

  @primary_key {:id, :string, autogenerate: false}
  schema "string_subjects" do
    field(:name, :string)
  end
end

# Supplies the missing-primary-key boundary used by subject validation tests.
defmodule AuditLog.Test.NoPrimaryKeySchema do
  @moduledoc false

  use Ecto.Schema

  @primary_key false
  schema "no_primary_key_subjects" do
    field(:name, :string)
  end
end

# Supplies the unsupported composite-key boundary used by subject tests.
defmodule AuditLog.Test.CompositeSchema do
  @moduledoc false

  use Ecto.Schema

  @primary_key false
  schema "composite_subjects" do
    field(:left_id, :integer, primary_key: true)
    field(:right_id, :integer, primary_key: true)
  end
end
