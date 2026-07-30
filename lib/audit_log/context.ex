defmodule AuditLog.Context do
  @moduledoc """
  An audit context carries an explicit actor, correlation ID, causation ID, and
  shared event metadata.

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
  Validates an actor and creates a context.

  If the caller omits `:correlation_id`, `new/2` generates a correlation UUID.

  ## Options

    * `:correlation_id` - UUID for the request or business operation; generated
      when omitted
    * `:causation_id` - optional UUID of the event that caused later work
    * `:metadata` - JSON-object map canonicalized and inherited by events
  """
  @spec new(Actor.t(), keyword()) ::
          {:ok, t()} | {:error, AuditLog.InvalidValueError.t()}
  def new(actor, opts \\ [])

  def new(%Actor{} = actor, opts) do
    with {:ok, opts} <- Value.options(opts, [:correlation_id, :causation_id, :metadata]),
         {:ok, actor} <- Actor.new(actor.type, actor.id, label: actor.label),
         {:ok, correlation_id} <- correlation_id(opts),
         {:ok, causation_id} <-
           optional_uuid(Keyword.get(opts, :causation_id), :causation_id),
         {:ok, metadata} <- Value.metadata(Keyword.get(opts, :metadata, %{})) do
      {:ok,
       %__MODULE__{
         actor: actor,
         correlation_id: correlation_id,
         causation_id: causation_id,
         metadata: metadata
       }}
    end
  end

  def new(_actor, _opts),
    do: {:error, AuditLog.InvalidValueError.new(:invalid_actor, :actor)}

  @doc """
  Creates a context or raises `AuditLog.InvalidValueError`.

  Use this function only when invalid input is exceptional. Use `new/2` when
  rebuilding a context from serialized runtime data.
  """
  @spec new!(Actor.t(), keyword()) :: t()
  def new!(actor, opts \\ []) do
    actor
    |> new(opts)
    |> Value.unwrap!()
  end

  @doc """
  Validates and creates a context for follow-up work.

  `child/4` retains the parent correlation ID, assigns the supplied actor, and
  accepts an event struct or UUID as `causing_event`. Child metadata shallowly
  overrides parent metadata. Build a new context when follow-up work must
  discard the parent metadata.

  This function does not mutate the parent context.
  """
  @spec child(t(), Actor.t(), AuditLog.Event.t() | Ecto.UUID.t(), keyword()) ::
          {:ok, t()} | {:error, AuditLog.InvalidValueError.t()}
  def child(parent, actor, causing_event, opts \\ [])

  def child(%__MODULE__{} = parent, %Actor{} = actor, causing_event, opts) do
    with {:ok, opts} <- Value.options(opts, [:metadata]),
         {:ok, parent} <-
           new(parent.actor,
             correlation_id: parent.correlation_id,
             causation_id: parent.causation_id,
             metadata: parent.metadata
           ),
         {:ok, actor} <- Actor.new(actor.type, actor.id, label: actor.label),
         {:ok, causation_id} <- causing_event_id(causing_event),
         {:ok, metadata} <-
           Value.metadata(Keyword.get(opts, :metadata, %{})) do
      {:ok,
       %__MODULE__{
         actor: actor,
         correlation_id: parent.correlation_id,
         causation_id: causation_id,
         metadata: Map.merge(parent.metadata, metadata)
       }}
    end
  end

  def child(%__MODULE__{}, _actor, _causing_event, _opts),
    do: {:error, AuditLog.InvalidValueError.new(:invalid_actor, :actor)}

  def child(_parent, _actor, _causing_event, _opts),
    do: {:error, AuditLog.InvalidValueError.new(:invalid_context, :context)}

  @doc """
  Creates a child context or raises `AuditLog.InvalidValueError`.

  Use `child/4` when the caller can recover from malformed runtime data.
  """
  @spec child!(t(), Actor.t(), AuditLog.Event.t() | Ecto.UUID.t(), keyword()) :: t()
  def child!(parent, actor, causing_event, opts \\ []) do
    parent
    |> child(actor, causing_event, opts)
    |> Value.unwrap!()
  end

  defp correlation_id(opts) do
    case Keyword.fetch(opts, :correlation_id) do
      {:ok, correlation_id} -> Value.uuid(correlation_id, :correlation_id)
      :error -> {:ok, Ecto.UUID.generate()}
    end
  end

  defp causing_event_id(%{__struct__: AuditLog.Event, id: nil}),
    do: {:error, AuditLog.InvalidValueError.new(:unpersisted_event, :causation_id)}

  defp causing_event_id(%{__struct__: AuditLog.Event, id: id}),
    do: Value.uuid(id, :causation_id)

  defp causing_event_id(uuid), do: Value.uuid(uuid, :causation_id)

  defp optional_uuid(nil, _field), do: {:ok, nil}
  defp optional_uuid(uuid, field), do: Value.uuid(uuid, field)
end
