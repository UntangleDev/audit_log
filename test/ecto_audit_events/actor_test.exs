defmodule EctoAuditEvents.ActorTest do
  use ExUnit.Case, async: true

  alias EctoAuditEvents.Actor

  test "normalises string and integer fields" do
    assert Actor.new!(" user ", 42, label: " Ada ") ==
             %Actor{type: "user", id: "42", label: "Ada"}
  end

  test "rejects blank required fields and values without String.Chars" do
    assert_raise ArgumentError, ~r/actor_type must not be blank/, fn ->
      Actor.new!("  ", "1")
    end

    assert_raise ArgumentError, ~r/actor_id must not be blank/, fn ->
      Actor.new!("user", nil)
    end

    assert_raise ArgumentError, ~r/actor_label must implement String.Chars/, fn ->
      Actor.new!("user", "1", label: %{name: "Ada"})
    end
  end
end
