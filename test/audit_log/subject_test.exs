defmodule AuditLog.SubjectTest do
  use ExUnit.Case, async: true

  alias AuditLog.{InvalidValueError, Subject}

  alias AuditLog.Test.{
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

    assert {:ok, %Subject{type: "integer_subjects", id: "42", version_at: nil}} =
             Subject.from_schema(schema)

    assert Subject.from_schema!(schema, type: "shareholder").type == "shareholder"
  end

  test "accepts deleted schemas" do
    schema =
      %StringSchema{id: "customer-1"}
      |> Ecto.put_meta(state: :deleted)

    assert Subject.from_schema!(schema).id == "customer-1"
  end

  test "rejects built schemas, missing keys, and composite keys" do
    assert {:error, %InvalidValueError{reason: :invalid_schema_state}} =
             Subject.from_schema(%IntegerSchema{id: 1})

    nil_key =
      %IntegerSchema{}
      |> Ecto.put_meta(state: :loaded)

    assert {:error, %InvalidValueError{reason: :nil_primary_key}} =
             Subject.from_schema(nil_key)

    no_key =
      %NoPrimaryKeySchema{name: "Ada"}
      |> Ecto.put_meta(state: :loaded)

    assert {:error, %InvalidValueError{reason: :missing_primary_key}} =
             Subject.from_schema(no_key)

    composite =
      %CompositeSchema{left_id: 1, right_id: 2}
      |> Ecto.put_meta(state: :loaded)

    assert {:error, %InvalidValueError{reason: :composite_primary_key}} =
             Subject.from_schema(composite)
  end

  test "structurally extracts sys_period.from" do
    schema =
      %IntegerSchema{id: 42, sys_period: %{from: @version_at, to: nil}}
      |> Ecto.put_meta(state: :loaded)

    assert Subject.from_schema!(schema).version_at == @version_at
  end

  test "extracts the lower boundary from a Postgrex range" do
    range = %Postgrex.Range{
      lower: @version_at,
      upper: :unbound,
      lower_inclusive: true,
      upper_inclusive: false
    }

    schema =
      %IntegerSchema{id: 42, sys_period: range}
      |> Ecto.put_meta(state: :loaded)

    assert Subject.from_schema!(schema).version_at == @version_at
  end

  test "rejects a present but broken temporal period" do
    schema =
      %IntegerSchema{id: 42, sys_period: %{lower: @version_at}}
      |> Ecto.put_meta(state: :loaded)

    assert {:error, %InvalidValueError{reason: :invalid_sys_period}} =
             Subject.from_schema(schema)
  end

  test "an explicit version, including nil, takes precedence over a broken temporal period" do
    schema =
      %IntegerSchema{id: 42, sys_period: %{lower: "broken"}}
      |> Ecto.put_meta(state: :loaded)

    assert Subject.from_schema!(schema, version_at: @version_at).version_at == @version_at
    assert Subject.from_schema!(schema, version_at: nil).version_at == nil
  end

  test "casts stored text IDs through integer, UUID, and string primary keys" do
    uuid = Ecto.UUID.generate()

    assert Subject.cast_id!(IntegerSchema, "42") == 42
    assert Subject.cast_id!(UUIDSchema, uuid) == uuid
    assert Subject.cast_id!(StringSchema, "customer-1") == "customer-1"
    assert Subject.cast_id!(IntegerSchema, Subject.new!("thing", 42)) == 42
  end

  test "rejects values that the primary key type cannot cast" do
    assert {:error, %InvalidValueError{reason: :invalid_subject_id}} =
             Subject.cast_id(IntegerSchema, "not-an-integer")
  end

  test "redacts schemas and rejected IDs from typed errors" do
    secret = "synthetic-secret"
    assert {:error, error} = Subject.cast_id(IntegerSchema, secret)

    assert error.reason == :invalid_subject_id
    refute Exception.message(error) =~ secret
    refute inspect(error) =~ secret

    assert {:error, schema_error} = Subject.cast_id(:not_a_schema, secret)
    assert schema_error.reason == :invalid_schema
    refute Exception.message(schema_error) =~ secret
    refute inspect(schema_error) =~ secret

    assert {:error, datetime_error} =
             Subject.new("record", "1", version_at: secret)

    assert datetime_error.reason == :invalid_datetime
    refute Exception.message(datetime_error) =~ secret
    refute inspect(datetime_error) =~ secret
  end

  test "rejects malformed and unknown options" do
    assert {:error, %InvalidValueError{reason: :invalid_options}} =
             Subject.new("record", 1, %{})

    assert {:error, %InvalidValueError{reason: :invalid_options}} =
             Subject.new("record", 1, [{:version_at, nil} | :tail])

    assert {:error, %InvalidValueError{reason: :unknown_options}} =
             Subject.new("record", 1, unknown: true)
  end
end
