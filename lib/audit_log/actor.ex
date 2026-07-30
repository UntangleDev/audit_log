defmodule AuditLog.Actor do
  @moduledoc """
  Represents a durable snapshot of the person or service responsible for an
  event.

  Actor types and identifiers are application-owned codes stored as text. A
  label is an optional display snapshot, such as the email address an operator
  would have recognised when the event occurred. No field is a foreign key to
  a mutable application record.
  """

  alias AuditLog.Value

  @enforce_keys [:type, :id]
  defstruct [:type, :id, :label]

  @type t :: %__MODULE__{
          type: String.t(),
          id: String.t(),
          label: String.t() | nil
        }

  @doc """
  Validates an application-owned actor type and identifier.

  `type`, `id`, and the optional `:label` must implement `String.Chars`.
  `new/3` converts the values to strings and trims them. The required type and
  ID must not be blank.

  ## Example

      AuditLog.Actor.new("user", 42, label: "ada@example.com")
  """
  @spec new(term(), term(), keyword()) ::
          {:ok, t()} | {:error, AuditLog.InvalidValueError.t()}
  def new(type, id, opts \\ []) do
    with {:ok, opts} <- Value.options(opts, [:label]),
         {:ok, type} <- Value.required_string(type, :actor_type),
         {:ok, id} <- Value.required_string(id, :actor_id),
         {:ok, label} <- Value.optional_string(Keyword.get(opts, :label), :actor_label) do
      {:ok,
       %__MODULE__{
         type: type,
         id: id,
         label: label
       }}
    end
  end

  @doc """
  Validates an actor and returns it, or raises `AuditLog.InvalidValueError`.

  Use this function only when invalid input is exceptional. Use `new/3` for
  runtime data that the caller can reject.
  """
  @spec new!(term(), term(), keyword()) :: t()
  def new!(type, id, opts \\ []) do
    type
    |> new(id, opts)
    |> Value.unwrap!()
  end
end
