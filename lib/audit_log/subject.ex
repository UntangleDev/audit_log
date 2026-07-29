defmodule AuditLog.Subject do
  @moduledoc """
  A durable subject identity and optional exact temporal version boundary.

  Subject types and identifiers are application-owned codes stored as text.
  They are not foreign keys.
  """

  alias AuditLog.Value

  @enforce_keys [:type, :id]
  defstruct [:type, :id, :version_at]

  @type t :: %__MODULE__{
          type: String.t(),
          id: String.t(),
          version_at: DateTime.t() | nil
        }

  @doc """
  Builds a subject from an application-owned type and identifier.

  `type` and `id` must implement `String.Chars`; both are converted to strings,
  trimmed, and required to be non-blank.

  Use `:version_at` to identify the lower boundary of an exact temporal row
  version:

      AuditLog.Subject.new!("invoice", 42, version_at: version_boundary)
  """
  @spec new!(String.Chars.t(), String.Chars.t(), keyword()) :: t()
  def new!(type, id, opts \\ []) do
    opts = Keyword.validate!(opts, version_at: nil)

    %__MODULE__{
      type: Value.required_string!(type, :subject_type),
      id: Value.required_string!(id, :subject_id),
      version_at: Value.datetime!(opts[:version_at], :subject_version_at)
    }
  end

  @doc """
  Builds a subject from one loaded or deleted Ecto schema struct.

  The schema must have one non-nil primary key. The schema source becomes the
  subject type unless `:type` is supplied.

  When no explicit `:version_at` is supplied, a structurally compatible
  `sys_period.from` is used without depending on a temporal-table package. An
  explicit `:version_at` takes precedence.
  """
  @spec from_schema!(Ecto.Schema.t(), keyword()) :: t()
  def from_schema!(struct, opts \\ []) do
    opts = Keyword.validate!(opts, [:type, :version_at])
    schema = schema!(struct)
    source = schema.__schema__(:source)
    primary_key = primary_key!(schema)
    id = Map.fetch!(struct, primary_key)

    if is_nil(id) do
      raise ArgumentError, "schema primary key #{inspect(primary_key)} must not be nil"
    end

    type =
      if Keyword.has_key?(opts, :type) do
        opts[:type]
      else
        source ||
          raise ArgumentError,
                "#{inspect(schema)} has no schema source; supply an explicit subject type"
      end

    version_at =
      if Keyword.has_key?(opts, :version_at) do
        Value.datetime!(opts[:version_at], :subject_version_at)
      else
        version_from_schema!(schema, struct)
      end

    new!(type, id, version_at: version_at)
  end

  @doc """
  Casts a stored text identifier through a schema's single primary-key type.

  Accepts either an `AuditLog.Subject` or a stored subject ID. This is useful
  before querying an application schema whose primary key is an integer, UUID,
  or custom Ecto type.
  """
  @spec cast_id!(module(), t() | String.t()) :: term()
  def cast_id!(schema, subject_or_id) do
    schema = schema_module!(schema)
    primary_key = primary_key!(schema)
    type = schema.__schema__(:type, primary_key)
    id = subject_id(subject_or_id)

    case Ecto.Type.cast(type, id) do
      {:ok, cast_id} ->
        cast_id

      :error ->
        raise ArgumentError,
              "subject_id #{inspect(id)} cannot be cast as " <>
                "#{inspect(schema)}.#{primary_key} (#{inspect(type)})"
    end
  end

  defp schema!(%{
         __struct__: schema,
         __meta__: %Ecto.Schema.Metadata{state: state}
       })
       when state in [:loaded, :deleted] do
    schema_module!(schema)
  end

  defp schema!(struct) do
    raise ArgumentError,
          "expected a loaded or deleted Ecto schema struct, got: #{inspect(struct)}"
  end

  defp schema_module!(schema) when is_atom(schema) do
    if Code.ensure_loaded?(schema) and function_exported?(schema, :__schema__, 1) do
      schema
    else
      raise ArgumentError, "#{inspect(schema)} is not an Ecto schema"
    end
  end

  defp schema_module!(schema) do
    raise ArgumentError, "#{inspect(schema)} is not an Ecto schema"
  end

  defp primary_key!(schema) do
    case schema.__schema__(:primary_key) do
      [primary_key] ->
        primary_key

      [] ->
        raise ArgumentError, "#{inspect(schema)} has no primary key"

      primary_keys ->
        raise ArgumentError,
              "#{inspect(schema)} has a composite primary key: #{inspect(primary_keys)}"
    end
  end

  defp version_from_schema!(schema, struct) do
    if :sys_period in schema.__schema__(:fields) do
      case Map.fetch!(struct, :sys_period) do
        nil ->
          nil

        %{from: %DateTime{} = from} ->
          from

        period ->
          raise ArgumentError,
                "schema sys_period must contain a DateTime :from boundary, " <>
                  "got: #{inspect(period)}"
      end
    end
  end

  defp subject_id(%__MODULE__{id: id}), do: id
  defp subject_id(id), do: id
end
