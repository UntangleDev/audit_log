defmodule AuditLog.Subject do
  @moduledoc """
  Represents a durable subject identity and an optional exact temporal version
  boundary.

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
  Validates an application-owned subject type and identifier.

  `type` and `id` must implement `String.Chars`. `new/3` converts both values
  to strings, trims them, and rejects blank results.

  Use `:version_at` to identify the lower boundary of an exact temporal row
  version:

      AuditLog.Subject.new("invoice", 42, version_at: version_boundary)
  """
  @spec new(term(), term(), keyword()) ::
          {:ok, t()} | {:error, AuditLog.InvalidValueError.t()}
  def new(type, id, opts \\ []) do
    with {:ok, opts} <- Value.options(opts, [:version_at]),
         {:ok, type} <- Value.required_string(type, :subject_type),
         {:ok, id} <- Value.required_string(id, :subject_id),
         {:ok, version_at} <-
           Value.optional_datetime(Keyword.get(opts, :version_at), :subject_version_at) do
      {:ok,
       %__MODULE__{
         type: type,
         id: id,
         version_at: version_at
       }}
    end
  end

  @doc """
  Validates a subject and returns it, or raises `AuditLog.InvalidValueError`.

  Use this function only when invalid input is exceptional. Use `new/3` for
  runtime identifiers.
  """
  @spec new!(term(), term(), keyword()) :: t()
  def new!(type, id, opts \\ []) do
    type
    |> new(id, opts)
    |> Value.unwrap!()
  end

  @doc """
  Validates one loaded or deleted Ecto schema struct and builds its subject.

  The schema must have one non-nil primary key. `from_schema/2` uses the schema
  source as the subject type unless the caller supplies `:type`.

  If the caller omits `:version_at`, `from_schema/2` reads either a structurally
  compatible `sys_period.from` or a `Postgrex.Range` lower boundary. An explicit
  `:version_at` takes precedence.
  """
  @spec from_schema(Ecto.Schema.t(), keyword()) ::
          {:ok, t()} | {:error, AuditLog.InvalidValueError.t()}
  def from_schema(struct, opts \\ []) do
    with {:ok, opts} <- Value.options(opts, [:type, :version_at]),
         {:ok, schema} <- schema(struct),
         {:ok, primary_key} <- primary_key(schema),
         {:ok, id} <- primary_key_value(struct, primary_key),
         {:ok, type} <- subject_type(schema, opts),
         {:ok, version_at} <- version_at(schema, struct, opts) do
      new(type, id, version_at: version_at)
    end
  end

  @doc """
  Builds a subject from a schema struct or raises `AuditLog.InvalidValueError`.

  Use `from_schema/2` when the caller can recover from an invalid schema or
  temporal value.
  """
  @spec from_schema!(Ecto.Schema.t(), keyword()) :: t()
  def from_schema!(struct, opts \\ []) do
    struct
    |> from_schema(opts)
    |> Value.unwrap!()
  end

  @doc """
  Casts a stored text identifier through a schema's single primary-key type.

  Accepts either an `AuditLog.Subject` or a stored subject ID. Use the result to
  query an application schema whose primary key is an integer, UUID, or custom
  Ecto type.
  """
  @spec cast_id(module(), t() | String.t()) ::
          {:ok, term()} | {:error, AuditLog.InvalidValueError.t()}
  def cast_id(schema, subject_or_id) do
    with {:ok, schema} <- schema_module(schema),
         {:ok, primary_key} <- primary_key(schema) do
      type = schema.__schema__(:type, primary_key)

      case Ecto.Type.cast(type, subject_id(subject_or_id)) do
        {:ok, cast_id} ->
          {:ok, cast_id}

        :error ->
          {:error, AuditLog.InvalidValueError.new(:invalid_subject_id, :subject_id)}
      end
    end
  end

  @doc """
  Casts a stored subject ID or raises `AuditLog.InvalidValueError`.

  Use `cast_id/2` when a stored ID may not match the application schema.
  """
  @spec cast_id!(module(), t() | String.t()) :: term()
  def cast_id!(schema, subject_or_id) do
    schema
    |> cast_id(subject_or_id)
    |> Value.unwrap!()
  end

  defp schema(%{
         __struct__: schema,
         __meta__: %Ecto.Schema.Metadata{state: state}
       })
       when state in [:loaded, :deleted] do
    schema_module(schema)
  end

  defp schema(_struct),
    do: {:error, AuditLog.InvalidValueError.new(:invalid_schema_state, :subject)}

  defp schema_module(schema) when is_atom(schema) do
    if Code.ensure_loaded?(schema) and function_exported?(schema, :__schema__, 1) do
      {:ok, schema}
    else
      {:error, AuditLog.InvalidValueError.new(:invalid_schema, :schema)}
    end
  end

  defp schema_module(_schema),
    do: {:error, AuditLog.InvalidValueError.new(:invalid_schema, :schema)}

  defp primary_key(schema) do
    case schema.__schema__(:primary_key) do
      [primary_key] ->
        {:ok, primary_key}

      [] ->
        {:error, AuditLog.InvalidValueError.new(:missing_primary_key, :subject)}

      _primary_keys ->
        {:error, AuditLog.InvalidValueError.new(:composite_primary_key, :subject)}
    end
  end

  defp primary_key_value(struct, primary_key) do
    case Map.fetch!(struct, primary_key) do
      nil -> {:error, AuditLog.InvalidValueError.new(:nil_primary_key, :subject_id)}
      id -> {:ok, id}
    end
  end

  defp subject_type(schema, opts) do
    if Keyword.has_key?(opts, :type) do
      {:ok, Keyword.fetch!(opts, :type)}
    else
      case schema.__schema__(:source) do
        nil -> {:error, AuditLog.InvalidValueError.new(:missing_schema_source, :subject_type)}
        source -> {:ok, source}
      end
    end
  end

  defp version_at(schema, struct, opts) do
    if Keyword.has_key?(opts, :version_at) do
      Value.optional_datetime(Keyword.fetch!(opts, :version_at), :subject_version_at)
    else
      version_from_schema(schema, struct)
    end
  end

  defp version_from_schema(schema, struct) do
    if :sys_period in schema.__schema__(:fields) do
      case Map.fetch!(struct, :sys_period) do
        nil ->
          {:ok, nil}

        %{from: %DateTime{} = from} ->
          {:ok, from}

        %Postgrex.Range{lower: %DateTime{} = lower} ->
          {:ok, lower}

        _period ->
          {:error, AuditLog.InvalidValueError.new(:invalid_sys_period, :subject_version_at)}
      end
    else
      {:ok, nil}
    end
  end

  defp subject_id(%__MODULE__{id: id}), do: id
  defp subject_id(id), do: id
end
