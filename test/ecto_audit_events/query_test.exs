defmodule EctoAuditEvents.QueryTest do
  use EctoAuditEvents.Test.DataCase, async: true

  alias EctoAuditEvents.{Actor, Context, Event, Query, Subject}

  @from ~U[2026-07-27 10:00:00.000000Z]
  @middle ~U[2026-07-27 11:00:00.000000Z]
  @to ~U[2026-07-27 12:00:00.000000Z]

  test "subject queries include type as well as ID" do
    context = context("user", 1)
    insert!("shareholder.changed", context, Subject.new!("shareholder", 7))
    insert!("company.changed", context, Subject.new!("company", 7))

    assert [%Event{action: "shareholder.changed"}] =
             Query.for_subject(Subject.new!("shareholder", 7))
             |> Repo.all()

    assert [%Event{action: "company.changed"}] =
             Query.for_subject("company", 7, [])
             |> Repo.all()
  end

  test "actor queries include type as well as ID" do
    subject = Subject.new!("record", 1)
    insert!("user.changed", context("user", 7), subject)
    insert!("service.changed", context("service", 7), subject)

    assert [%Event{action: "user.changed"}] =
             Query.for_actor(Actor.new!("user", 7))
             |> Repo.all()

    assert [%Event{action: "service.changed"}] =
             Query.for_actor("service", 7, [])
             |> Repo.all()
  end

  test "correlation queries isolate one business operation" do
    first = context("user", 1)
    second = context("user", 1)
    subject = Subject.new!("record", 1)
    insert!("first.one", first, subject)
    insert!("first.two", first, subject)
    insert!("second.one", second, subject)

    actions =
      first.correlation_id
      |> Query.for_correlation(order: :asc)
      |> Repo.all()
      |> Enum.map(& &1.action)

    assert MapSet.new(actions) == MapSet.new(["first.one", "first.two"])
  end

  test "between uses exact half-open boundaries" do
    insert_at!("at.from", @from)
    insert_at!("inside", @middle)
    insert_at!("at.to", @to)

    actions =
      @from
      |> Query.between(@to, order: :asc)
      |> Repo.all()
      |> Enum.map(& &1.action)

    assert actions == ["at.from", "inside"]
  end

  test "ascending and descending orders use UUIDs as deterministic tie-breakers" do
    first_id = "00000000-0000-0000-0000-000000000001"
    second_id = "00000000-0000-0000-0000-000000000002"
    insert_at!("first", @middle, first_id)
    insert_at!("second", @middle, second_id)

    assert Query.all(order: :asc) |> Repo.all() |> Enum.map(& &1.id) ==
             [first_id, second_id]

    assert Query.all(order: :desc) |> Repo.all() |> Enum.map(& &1.id) ==
             [second_id, first_id]
  end

  test "queries remain composable with where, select, and pagination" do
    actor = context("user", 1)
    insert!("record.created", actor, Subject.new!("record", 1))
    insert!("record.deleted", actor, Subject.new!("record", 2))

    query =
      actor.actor
      |> Query.for_actor()
      |> where([event], event.action == "record.deleted")
      |> select([event], event.subject_id)
      |> limit(1)

    assert Repo.all(query) == ["2"]
  end

  test "prefix is attached to the returned Ecto query" do
    assert Query.all(prefix: "tenant_one").prefix == "tenant_one"
  end

  test "invalid order, UUID, and time windows raise precise errors" do
    assert_raise ArgumentError, ~r/order must be :asc or :desc/, fn ->
      Query.all(order: :sideways)
    end

    assert_raise ArgumentError, ~r/correlation_id must be a valid UUID/, fn ->
      Query.for_correlation("bad")
    end

    assert_raise ArgumentError, ~r/requires from < to/, fn ->
      Query.between(@to, @from)
    end
  end

  defp context(type, id) do
    Context.new(Actor.new!(type, id))
  end

  defp insert!(action, context, subject) do
    EctoAuditEvents.record!(Repo, context, action, subject)
  end

  defp insert_at!(action, occurred_at, id \\ Ecto.UUID.generate()) do
    Repo.insert_all(Event, [
      %{
        id: id,
        occurred_at: occurred_at,
        action: action,
        actor_type: "user",
        actor_id: "1",
        subject_type: "record",
        subject_id: "1",
        correlation_id: Ecto.UUID.generate(),
        metadata: %{}
      }
    ])
  end
end
