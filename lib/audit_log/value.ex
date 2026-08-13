# Centralises boundary validation for the public value objects. Rejected values
# never enter error messages because callers commonly log raised exceptions.
defmodule AuditLog.Value do
  @moduledoc false

  alias AuditLog.InvalidValueError

  @prefix ~r/\A[a-z_][a-z0-9_]*\z/

  @spec required_string(term(), atom()) ::
          {:ok, String.t()} | {:error, InvalidValueError.t()}
  def required_string(value, field) do
    with {:ok, value} <- string(value, field) do
      if value == "" do
        error(:blank, field)
      else
        {:ok, value}
      end
    end
  end

  @spec required_string!(term(), atom()) :: String.t()
  def required_string!(value, field) do
    value
    |> required_string(field)
    |> unwrap!()
  end

  @spec optional_string(term(), atom()) ::
          {:ok, String.t() | nil} | {:error, InvalidValueError.t()}
  def optional_string(nil, _field), do: {:ok, nil}
  def optional_string(value, field), do: string(value, field)

  @spec optional_string!(term(), atom()) :: String.t() | nil
  def optional_string!(value, field) do
    value
    |> optional_string(field)
    |> unwrap!()
  end

  @spec metadata(term(), atom()) ::
          {:ok, map()} | {:error, InvalidValueError.t()}
  def metadata(value, field \\ :metadata)

  def metadata(value, field) when is_map(value) and not is_struct(value) do
    if json_container_shape?(value) do
      encode_metadata(value, field)
    else
      error(:invalid_metadata, field)
    end
  end

  def metadata(_value, field), do: error(:invalid_metadata, field)

  @spec metadata!(term(), atom()) :: map()
  def metadata!(value, field \\ :metadata) do
    value
    |> metadata(field)
    |> unwrap!()
  end

  @spec uuid(term(), atom()) ::
          {:ok, Ecto.UUID.t()} | {:error, InvalidValueError.t()}
  def uuid(value, field) do
    case Ecto.UUID.cast(value) do
      {:ok, uuid} -> {:ok, uuid}
      :error -> error(:invalid_uuid, field)
    end
  end

  @spec uuid!(term(), atom()) :: Ecto.UUID.t()
  def uuid!(value, field) do
    value
    |> uuid(field)
    |> unwrap!()
  end

  @spec datetime(term(), atom()) ::
          {:ok, DateTime.t()} | {:error, InvalidValueError.t()}
  def datetime(%DateTime{} = value, _field), do: {:ok, value}
  def datetime(_value, field), do: error(:invalid_datetime, field)

  @spec datetime!(term(), atom()) :: DateTime.t()
  def datetime!(value, field) do
    value
    |> datetime(field)
    |> unwrap!()
  end

  @spec optional_datetime(term(), atom()) ::
          {:ok, DateTime.t() | nil} | {:error, InvalidValueError.t()}
  def optional_datetime(nil, _field), do: {:ok, nil}
  def optional_datetime(value, field), do: datetime(value, field)

  @spec prefix(term(), atom()) ::
          {:ok, String.t() | nil} | {:error, InvalidValueError.t()}
  def prefix(value, field \\ :prefix)
  def prefix(nil, _field), do: {:ok, nil}

  def prefix(value, field) when is_binary(value) or is_atom(value) do
    prefix = to_string(value)

    if Regex.match?(@prefix, prefix) do
      {:ok, prefix}
    else
      error(:invalid_prefix, field)
    end
  end

  def prefix(_value, field), do: error(:invalid_prefix, field)

  @spec prefix!(term(), atom()) :: String.t() | nil
  def prefix!(value, field \\ :prefix) do
    value
    |> prefix(field)
    |> unwrap!()
  end

  @spec options(term(), [atom()], atom()) ::
          {:ok, keyword()} | {:error, InvalidValueError.t()}
  def options(value, allowed_keys, field \\ :options)

  def options(value, allowed_keys, field) when is_list(value) do
    if Keyword.keyword?(value) do
      keys = Keyword.keys(value)

      cond do
        length(keys) != MapSet.size(MapSet.new(keys)) ->
          error(:duplicate_options, field)

        Enum.any?(keys, &(&1 not in allowed_keys)) ->
          error(:unknown_options, field)

        true ->
          {:ok, value}
      end
    else
      error(:invalid_options, field)
    end
  end

  def options(_value, _allowed_keys, field), do: error(:invalid_options, field)

  @spec options!(term(), [atom()], atom()) :: keyword()
  def options!(value, allowed_keys, field \\ :options) do
    value
    |> options(allowed_keys, field)
    |> unwrap!()
  end

  @spec unwrap!({:ok, term()} | {:error, term()}) :: term()
  def unwrap!({:ok, value}), do: value
  def unwrap!({:error, error}), do: raise(error)

  # Strict encoding rejects keys that collapse to the same JSON string. Decoding
  # the result gives callers the same primitive values and string keys they get
  # after PostgreSQL returns jsonb through Jason.
  defp encode_metadata(value, field) do
    case Jason.encode(value, maps: :strict) do
      {:ok, json} -> decode_metadata(json, field)
      {:error, _error} -> error(:invalid_metadata, field)
    end
  rescue
    Protocol.UndefinedError -> error(:invalid_metadata, field)
    FunctionClauseError -> error(:invalid_metadata, field)
  end

  defp decode_metadata(json, field) do
    case Jason.decode(json) do
      {:ok, metadata} -> {:ok, metadata}
      {:error, _error} -> error(:invalid_metadata, field)
    end
  end

  defp json_container_shape?(value) when is_map(value) and not is_struct(value) do
    Enum.all?(value, fn {key, child} ->
      String.Chars.impl_for(key) != nil and json_container_shape?(child)
    end)
  end

  defp json_container_shape?([]), do: true

  defp json_container_shape?([head | tail]) do
    json_container_shape?(head) and json_list_shape?(tail)
  end

  defp json_container_shape?(value) when is_tuple(value), do: false
  defp json_container_shape?(_value), do: true

  defp json_list_shape?([]), do: true

  defp json_list_shape?([head | tail]) do
    json_container_shape?(head) and json_list_shape?(tail)
  end

  defp json_list_shape?(_tail), do: false

  defp string(value, field) do
    if String.Chars.impl_for(value) do
      string = value |> to_string() |> String.trim()
      {:ok, string}
    else
      error(:not_stringable, field)
    end
  end

  defp error(reason, field), do: {:error, InvalidValueError.new(reason, field)}
end
