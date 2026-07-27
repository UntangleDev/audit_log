defmodule EctoAuditEvents.SubjectTest do
  use ExUnit.Case, async: true

  alias EctoAuditEvents.Subject

  alias EctoAuditEvents.Test.{
    CompositeSchema,
    IntegerSchema,
    NoPrimaryKeySchema,
    StringSchema,
    UUIDSchema
  }

  @version_at ~U[2026-07-27 12:34:56.123456Z]

  test "derives a single primary key and prefers an explicit type" do
    schema =
      %IntegerSchema{id: 42, name: "Ada"}
      |> Ecto.put_meta(state: :loaded)

    assert Subject.from_schema!(schema) ==
             %Subject{type: "integer_subjects", id: "42", version_at: nil}

    assert Subject.from_schema!(schema, type: "shareholder").type == "shareholder"
  end

  test "accepts deleted schemas" do
    schema =
      %StringSchema{id: "customer-1"}
      |> Ecto.put_meta(state: :deleted)

    assert Subject.from_schema!(schema).id == "customer-1"
  end

  test "rejects built schemas, missing keys, and composite keys" do
    assert_raise ArgumentError, ~r/loaded or deleted/, fn ->
      Subject.from_schema!(%IntegerSchema{id: 1})
    end

    nil_key =
      %IntegerSchema{}
      |> Ecto.put_meta(state: :loaded)

    assert_raise ArgumentError, ~r/primary key :id must not be nil/, fn ->
      Subject.from_schema!(nil_key)
    end

    no_key =
      %NoPrimaryKeySchema{name: "Ada"}
      |> Ecto.put_meta(state: :loaded)

    assert_raise ArgumentError, ~r/has no primary key/, fn ->
      Subject.from_schema!(no_key)
    end

    composite =
      %CompositeSchema{left_id: 1, right_id: 2}
      |> Ecto.put_meta(state: :loaded)

    assert_raise ArgumentError, ~r/composite primary key/, fn ->
      Subject.from_schema!(composite)
    end
  end

  test "structurally extracts sys_period.from" do
    schema =
      %IntegerSchema{id: 42, sys_period: %{from: @version_at, to: nil}}
      |> Ecto.put_meta(state: :loaded)

    assert Subject.from_schema!(schema).version_at == @version_at
  end

  test "rejects a present but broken temporal period" do
    schema =
      %IntegerSchema{id: 42, sys_period: %{lower: @version_at}}
      |> Ecto.put_meta(state: :loaded)

    assert_raise ArgumentError, ~r/sys_period must contain a DateTime :from/, fn ->
      Subject.from_schema!(schema)
    end
  end

  test "an explicit version takes precedence over a broken temporal period" do
    schema =
      %IntegerSchema{id: 42, sys_period: %{lower: "broken"}}
      |> Ecto.put_meta(state: :loaded)

    assert Subject.from_schema!(schema, version_at: @version_at).version_at == @version_at
  end

  test "casts stored text IDs through integer, UUID, and string primary keys" do
    uuid = Ecto.UUID.generate()

    assert Subject.cast_id!(IntegerSchema, "42") == 42
    assert Subject.cast_id!(UUIDSchema, uuid) == uuid
    assert Subject.cast_id!(StringSchema, "customer-1") == "customer-1"
    assert Subject.cast_id!(IntegerSchema, Subject.new!("thing", 42)) == 42
  end

  test "rejects values that the primary key type cannot cast" do
    assert_raise ArgumentError, ~r/cannot be cast/, fn ->
      Subject.cast_id!(IntegerSchema, "not-an-integer")
    end
  end
end
