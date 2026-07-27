defmodule EctoAuditEvents.Value do
  @moduledoc false

  def required_string!(value, field) do
    value = string!(value, field)

    if value == "" do
      raise ArgumentError, "#{field} must not be blank"
    end

    value
  end

  def optional_string!(nil, _field), do: nil
  def optional_string!(value, field), do: string!(value, field)

  def metadata!(value, field \\ :metadata)

  def metadata!(value, _field) when is_map(value) and not is_struct(value), do: value

  def metadata!(value, field) do
    raise ArgumentError, "#{field} must be a JSON object, got: #{inspect(value)}"
  end

  def uuid!(value, field) do
    case Ecto.UUID.cast(value) do
      {:ok, uuid} -> uuid
      :error -> raise ArgumentError, "#{field} must be a valid UUID, got: #{inspect(value)}"
    end
  end

  def datetime!(nil, _field), do: nil
  def datetime!(%DateTime{} = value, _field), do: value

  def datetime!(value, field) do
    raise ArgumentError, "#{field} must be a DateTime, got: #{inspect(value)}"
  end

  defp string!(value, field) do
    if String.Chars.impl_for(value) do
      value
      |> to_string()
      |> String.trim()
    else
      raise ArgumentError,
            "#{field} must implement String.Chars, got: #{inspect(value)}"
    end
  end
end
