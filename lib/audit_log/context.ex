defmodule AuditLog.Context do
  @moduledoc """
  Explicit actor, correlation, causation, and shared metadata for audit events.

  A context is ordinary immutable data with no process- or connection-local
  state. Pass it through functions and tasks. Across a serialization boundary,
  store its primitive fields and rebuild the context in the receiving process.
  """

  alias AuditLog.{Actor, Value}

  @enforce_keys [:actor, :correlation_id]
  defstruct [:actor, :correlation_id, :causation_id, metadata: %{}]

  @type t :: %__MODULE__{
          actor: Actor.t(),
          correlation_id: Ecto.UUID.t(),
          causation_id: Ecto.UUID.t() | nil,
          metadata: map()
        }

  @doc """
  Creates a context, generating a correlation UUID unless one is supplied.

  ## Options

    * `:correlation_id` - UUID for the request or business operation; generated
      when omitted
    * `:causation_id` - optional UUID of the event that caused later work
    * `:metadata` - JSON-object map inherited by events
  """
  @spec new(Actor.t(), keyword()) :: t()
  def new(%Actor{} = actor, opts \\ []) do
    opts =
      Keyword.validate!(opts,
        correlation_id: Ecto.UUID.generate(),
        causation_id: nil,
        metadata: %{}
      )

    %__MODULE__{
      actor: actor,
      correlation_id: Value.uuid!(opts[:correlation_id], :correlation_id),
      causation_id: optional_uuid!(opts[:causation_id], :causation_id),
      metadata: Value.metadata!(opts[:metadata])
    }
  end

  @doc """
  Creates a context for follow-up work.

  The parent correlation is retained, the explicitly supplied actor performs
  the child action, and `causing_event` may be an event struct or UUID. Parent
  metadata is inherited unless `:metadata` is supplied.

  This function does not mutate the parent context.
  """
  @spec child(t(), Actor.t(), AuditLog.Event.t() | Ecto.UUID.t(), keyword()) :: t()
  def child(%__MODULE__{} = parent, %Actor{} = actor, causing_event, opts \\ []) do
    opts = Keyword.validate!(opts, metadata: parent.metadata)

    %__MODULE__{
      actor: actor,
      correlation_id: Value.uuid!(parent.correlation_id, :correlation_id),
      causation_id: causing_event_id!(causing_event),
      metadata: Value.metadata!(opts[:metadata])
    }
  end

  defp causing_event_id!(%{__struct__: AuditLog.Event, id: id}) do
    Value.uuid!(id, :causation_id)
  end

  defp causing_event_id!(uuid), do: Value.uuid!(uuid, :causation_id)

  defp optional_uuid!(nil, _field), do: nil
  defp optional_uuid!(uuid, field), do: Value.uuid!(uuid, field)
end
