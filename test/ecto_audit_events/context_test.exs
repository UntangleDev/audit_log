defmodule EctoAuditEvents.ContextTest do
  use ExUnit.Case, async: true

  alias EctoAuditEvents.{Actor, Context, Event}

  test "generates a correlation UUID" do
    context = Context.new(Actor.new!("service", "billing-worker"))

    assert {:ok, context.correlation_id} == Ecto.UUID.cast(context.correlation_id)
    assert context.causation_id == nil
    assert context.metadata == %{}
  end

  test "preserves supplied UUIDs and metadata" do
    correlation_id = Ecto.UUID.generate()
    causation_id = Ecto.UUID.generate()

    context =
      Context.new(Actor.new!("user", 1),
        correlation_id: correlation_id,
        causation_id: causation_id,
        metadata: %{tenant: "acme"}
      )

    assert context.correlation_id == correlation_id
    assert context.causation_id == causation_id
    assert context.metadata == %{tenant: "acme"}
  end

  test "child preserves correlation, uses its explicit actor, and records causation" do
    parent_actor = Actor.new!("user", 1)
    child_actor = Actor.new!("service", "worker")
    parent = Context.new(parent_actor, metadata: %{tenant: "acme"})
    causing_event_id = Ecto.UUID.generate()

    child = Context.child(parent, child_actor, causing_event_id)

    assert child.actor == child_actor
    assert child.correlation_id == parent.correlation_id
    assert child.causation_id == causing_event_id
    assert child.metadata == parent.metadata
    assert parent.actor == parent_actor
    assert parent.causation_id == nil
  end

  test "child accepts a persisted event struct as its cause" do
    parent = Context.new(Actor.new!("user", 1))
    event = %Event{id: Ecto.UUID.generate()}

    child = Context.child(parent, Actor.new!("service", "worker"), event)

    assert child.causation_id == event.id
  end

  test "context remains ordinary immutable data across tasks" do
    context = Context.new(Actor.new!("user", 1), metadata: %{request: "r1"})

    assert context ==
             Task.async(fn -> context end)
             |> Task.await()
  end

  test "rejects invalid UUIDs and non-object metadata" do
    actor = Actor.new!("user", 1)

    assert_raise ArgumentError, ~r/correlation_id must be a valid UUID/, fn ->
      Context.new(actor, correlation_id: "bad")
    end

    assert_raise ArgumentError, ~r/metadata must be a JSON object/, fn ->
      Context.new(actor, metadata: ["not", "an", "object"])
    end
  end
end
