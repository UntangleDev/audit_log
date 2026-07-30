defmodule AuditLog.ActorTest do
  use ExUnit.Case, async: true

  alias AuditLog.{Actor, InvalidValueError}

  test "normalises string and integer fields" do
    assert {:ok, %Actor{type: "user", id: "42", label: "Ada"}} =
             Actor.new(" user ", 42, label: " Ada ")
  end

  test "returns stable reasons without retaining rejected values" do
    secret = "synthetic-secret"

    assert {:error, %InvalidValueError{reason: :blank, field: :actor_type} = blank} =
             Actor.new("  ", "1")

    assert {:error, %InvalidValueError{reason: :blank, field: :actor_id}} =
             Actor.new("user", nil)

    assert {:error, %InvalidValueError{reason: :not_stringable, field: :actor_label} = error} =
             Actor.new("user", "1", label: %{name: secret})

    refute Exception.message(blank) =~ secret
    refute Exception.message(error) =~ secret
    refute inspect(error) =~ secret
  end

  test "bang construction raises the same typed error" do
    error =
      assert_raise InvalidValueError, fn ->
        Actor.new!("", "1")
      end

    assert error.reason == :blank
    assert error.field == :actor_type
  end

  test "rejects malformed, duplicate, and unknown options" do
    for options <- [%{}, [{:label, "first"}, {:label, "second"}], [{:label, "ok"} | :tail]] do
      assert {:error, %InvalidValueError{}} = Actor.new("user", "1", options)
    end

    assert {:error, %InvalidValueError{reason: :unknown_options}} =
             Actor.new("user", "1", unknown: true)
  end
end
