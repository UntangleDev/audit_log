defmodule AuditLog.Actor do
  @moduledoc """
  A durable snapshot of the person or service responsible for an event.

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
  Builds an actor from an application-owned type and identifier.

  `type`, `id`, and the optional `:label` must implement `String.Chars`. Values
  are converted to strings and trimmed. The required type and ID must not be
  blank.

  ## Example

      AuditLog.Actor.new!("user", 42, label: "ada@example.com")
  """
  @spec new!(String.Chars.t(), String.Chars.t(), keyword()) :: t()
  def new!(type, id, opts \\ []) do
    opts = Keyword.validate!(opts, label: nil)

    %__MODULE__{
      type: Value.required_string!(type, :actor_type),
      id: Value.required_string!(id, :actor_id),
      label: Value.optional_string!(opts[:label], :actor_label)
    }
  end
end
