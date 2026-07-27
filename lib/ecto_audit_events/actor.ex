defmodule EctoAuditEvents.Actor do
  @moduledoc """
  A durable snapshot of the person or service responsible for an event.

  Actor identifiers are stored as text and labels are snapshots. Neither field
  implies a foreign key to a mutable application record.
  """

  alias EctoAuditEvents.Value

  @enforce_keys [:type, :id]
  defstruct [:type, :id, :label]

  @type t :: %__MODULE__{
          type: String.t(),
          id: String.t(),
          label: String.t() | nil
        }

  @doc """
  Builds an actor and normalises fields through `String.Chars`.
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
