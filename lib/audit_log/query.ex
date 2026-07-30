defmodule AuditLog.Query do
  @moduledoc """
  Builds composable Ecto queries for audit timelines.

  Every helper returns an `%Ecto.Query{}` and uses `occurred_at, id` for a
  deterministic display order. UUID order is only a tie-breaker; it does not
  imply causality.

  All helpers accept:

    * `:order` - `:desc` by default, or `:asc`
    * `:prefix` - optional PostgreSQL schema prefix matching
      `[a-z_][a-z0-9_]*`

  Invalid values and option containers raise `AuditLog.InvalidValueError`
  before Ecto builds the query.
  """

  import Ecto.Query

  alias AuditLog.{Actor, Event, InvalidValueError, Subject, Value}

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

  The public representation is an explicit application-owned subject type and
  identifier. The filter includes and normalizes both values. Invalid values
  raise `AuditLog.InvalidValueError`.
  """
  @spec for_subject(String.Chars.t(), String.Chars.t(), keyword()) :: Ecto.Query.t()
  def for_subject(type, id, opts \\ []) do
    subject = Subject.new!(type, id)
    subject_filter(subject.type, subject.id, opts)
  end

  @doc """
  Filters the timeline to one actor.

  The public representation is an explicit application-owned actor type and
  identifier. The filter includes and normalizes both values. Invalid values
  raise `AuditLog.InvalidValueError`.
  """
  @spec for_actor(String.Chars.t(), String.Chars.t(), keyword()) :: Ecto.Query.t()
  def for_actor(type, id, opts \\ []) do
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
      raise InvalidValueError.new(:invalid_time_window, :window)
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
    opts = Value.options!(opts, [:order, :prefix])
    order = Keyword.get(opts, :order, :desc)

    unless order in [:asc, :desc] do
      raise InvalidValueError.new(:invalid_order, :order)
    end

    {order, Value.prefix!(Keyword.get(opts, :prefix), :prefix)}
  end

  defp with_prefix(query, nil), do: query
  defp with_prefix(query, prefix), do: put_query_prefix(query, prefix)
end
