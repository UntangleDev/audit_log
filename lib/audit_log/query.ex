defmodule AuditLog.Query do
  @moduledoc """
  Composable Ecto queries for audit timelines.

  Every helper returns an `%Ecto.Query{}` and uses `occurred_at, id` for a
  deterministic display order. UUID order is only a tie-breaker; it does not
  imply causality.

  All helpers accept:

    * `:order` - `:desc` by default, or `:asc`
    * `:prefix` - optional PostgreSQL schema prefix
  """

  import Ecto.Query

  alias AuditLog.{Actor, Event, Subject, Value}

  @doc "Returns the complete event timeline."
  @spec all(keyword()) :: Ecto.Query.t()
  def all(opts \\ []) do
    {order, prefix} = query_options!(opts)

    query =
      from(event in Event,
        order_by: [{^order, event.occurred_at}, {^order, event.id}]
      )

    with_prefix(query, prefix)
  end

  @doc """
  Filters the timeline to one subject.

  The filter includes both subject type and ID.
  """
  @spec for_subject(Subject.t(), keyword()) :: Ecto.Query.t()
  def for_subject(subject, opts \\ [])

  def for_subject(%Subject{} = subject, opts) when is_list(opts) do
    subject_filter(subject.type, subject.id, opts)
  end

  @doc """
  Filters the timeline to an explicit subject type and identifier.

  The type and ID are normalized in the same way as `AuditLog.Subject.new!/3`.
  """
  @spec for_subject(String.Chars.t(), String.Chars.t(), keyword()) :: Ecto.Query.t()
  def for_subject(type, id, opts) when is_list(opts) do
    subject = Subject.new!(type, id)
    subject_filter(subject.type, subject.id, opts)
  end

  @doc """
  Filters the timeline to one actor.

  The filter includes both actor type and ID.
  """
  @spec for_actor(Actor.t(), keyword()) :: Ecto.Query.t()
  def for_actor(actor, opts \\ [])

  def for_actor(%Actor{} = actor, opts) when is_list(opts) do
    actor_filter(actor.type, actor.id, opts)
  end

  @doc """
  Filters the timeline to an explicit actor type and identifier.

  The type and ID are normalized in the same way as `AuditLog.Actor.new!/3`.
  """
  @spec for_actor(String.Chars.t(), String.Chars.t(), keyword()) :: Ecto.Query.t()
  def for_actor(type, id, opts) when is_list(opts) do
    actor = Actor.new!(type, id)
    actor_filter(actor.type, actor.id, opts)
  end

  @doc "Filters the timeline to one correlation UUID."
  @spec for_correlation(Ecto.UUID.t(), keyword()) :: Ecto.Query.t()
  def for_correlation(correlation_id, opts \\ []) do
    correlation_id = Value.uuid!(correlation_id, :correlation_id)

    opts
    |> all()
    |> where([event], event.correlation_id == ^correlation_id)
  end

  @doc """
  Filters events to the half-open `[from, to)` time window.

  Both boundaries must be `DateTime` values and `from` must be earlier than
  `to`.
  """
  @spec between(DateTime.t(), DateTime.t(), keyword()) :: Ecto.Query.t()
  def between(from, to, opts \\ []) do
    from = Value.datetime!(from, :from)
    to = Value.datetime!(to, :to)

    if DateTime.compare(from, to) != :lt do
      raise ArgumentError,
            "audit event window requires from < to, got: " <>
              "#{inspect(from)} and #{inspect(to)}"
    end

    opts
    |> all()
    |> where([event], event.occurred_at >= ^from and event.occurred_at < ^to)
  end

  defp subject_filter(type, id, opts) do
    opts
    |> all()
    |> where(
      [event],
      event.subject_type == ^type and event.subject_id == ^id
    )
  end

  defp actor_filter(type, id, opts) do
    opts
    |> all()
    |> where(
      [event],
      event.actor_type == ^type and event.actor_id == ^id
    )
  end

  defp query_options!(opts) do
    opts = Keyword.validate!(opts, order: :desc, prefix: nil)
    order = opts[:order]

    unless order in [:asc, :desc] do
      raise ArgumentError, "order must be :asc or :desc, got: #{inspect(order)}"
    end

    {order, opts[:prefix]}
  end

  defp with_prefix(query, nil), do: query
  defp with_prefix(query, prefix), do: put_query_prefix(query, prefix)
end
