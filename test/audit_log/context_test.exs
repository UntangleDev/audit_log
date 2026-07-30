defmodule AuditLog.ContextTest do
  use ExUnit.Case, async: true

  alias AuditLog.{Actor, Context, Event, InvalidValueError}

  test "generates a correlation UUID" do
    assert {:ok, context} = Context.new(Actor.new!("service", "billing-worker"))

    assert {:ok, context.correlation_id} == Ecto.UUID.cast(context.correlation_id)
    assert context.causation_id == nil
    assert context.metadata == %{}
  end

  test "preserves supplied UUIDs and canonicalizes metadata" do
    correlation_id = Ecto.UUID.generate()
    causation_id = Ecto.UUID.generate()

    assert {:ok, context} =
             Context.new(Actor.new!("user", 1),
               correlation_id: correlation_id,
               causation_id: causation_id,
               metadata: %{tenant: "acme"}
             )

    assert context.correlation_id == correlation_id
    assert context.causation_id == causation_id
    assert context.metadata == %{"tenant" => "acme"}
  end

  test "child preserves correlation, uses its explicit actor, and records causation" do
    parent_actor = Actor.new!("user", 1)
    child_actor = Actor.new!("service", "worker")
    parent = Context.new!(parent_actor, metadata: %{tenant: "acme"})
    causing_event_id = Ecto.UUID.generate()

    assert {:ok, child} = Context.child(parent, child_actor, causing_event_id)

    assert child.actor == child_actor
    assert child.correlation_id == parent.correlation_id
    assert child.causation_id == causing_event_id
    assert child.metadata == parent.metadata
    assert parent.actor == parent_actor
    assert parent.causation_id == nil
  end

  test "child accepts a persisted event struct as its cause" do
    parent = Context.new!(Actor.new!("user", 1))
    event = %Event{id: Ecto.UUID.generate()}

    assert {:ok, child} = Context.child(parent, Actor.new!("service", "worker"), event)

    assert child.causation_id == event.id
  end

  test "child metadata shallowly overrides inherited metadata" do
    parent =
      Context.new!(Actor.new!("user", 1),
        metadata: %{tenant: "acme", step: "request"}
      )

    assert {:ok, child} =
             Context.child(
               parent,
               Actor.new!("service", "worker"),
               Ecto.UUID.generate(),
               metadata: %{step: "sync", attempt: 1}
             )

    assert child.metadata == %{
             "tenant" => "acme",
             "step" => "sync",
             "attempt" => 1
           }
  end

  test "context remains ordinary immutable data across tasks" do
    context = Context.new!(Actor.new!("user", 1), metadata: %{request: "r1"})

    assert context ==
             Task.async(fn -> context end)
             |> Task.await()
  end

  test "returns stable errors for invalid UUIDs and metadata" do
    actor = Actor.new!("user", 1)

    assert {:error, %InvalidValueError{reason: :invalid_uuid, field: :correlation_id}} =
             Context.new(actor, correlation_id: "bad")

    assert {:error, %InvalidValueError{reason: :invalid_metadata}} =
             Context.new(actor, metadata: ["not", "an", "object"])

    assert {:error, %InvalidValueError{reason: :invalid_metadata}} =
             Context.new(actor, metadata: %{nested: [%{valid: true}, {:invalid, :tuple}]})

    assert {:error, %InvalidValueError{reason: :invalid_metadata}} =
             Context.new(actor, metadata: %{{:unsupported, :key} => "value"})

    assert {:error, %InvalidValueError{reason: :invalid_metadata}} =
             Context.new(actor, metadata: %{nested: [1 | :tail]})

    assert {:error, %InvalidValueError{reason: :invalid_metadata}} =
             Context.new(actor, metadata: %{:duplicate => 1, "duplicate" => 2})

    assert {:ok, %Context{metadata: %{"nested" => [%{"valid" => true}, nil]}}} =
             Context.new(actor, metadata: %{nested: [%{valid: true}, nil]})
  end

  test "rejects malformed option containers without function-clause errors" do
    actor = Actor.new!("user", 1)

    for options <- [%{}, [{:metadata, %{}}, {:metadata, %{}}], [{:metadata, %{}} | :tail]] do
      assert {:error, %InvalidValueError{}} = Context.new(actor, options)
    end

    assert {:error, %InvalidValueError{reason: :unknown_options}} =
             Context.new(actor, unsupported: true)
  end
end
