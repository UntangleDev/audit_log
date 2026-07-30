defmodule AuditLog.EventTest do
  use ExUnit.Case, async: true

  alias AuditLog.Event

  test "changeset validates every database-enforced string invariant" do
    attrs = %{
      action: " ",
      actor_type: "",
      actor_id: "\t",
      subject_type: "\n",
      subject_id: " ",
      reason: " ",
      correlation_id: Ecto.UUID.generate(),
      metadata: %{}
    }

    changeset = Event.changeset(%Event{}, attrs)

    for field <- [:action, :actor_type, :actor_id, :subject_type, :subject_id] do
      assert errors_on(changeset, field) != []
    end

    assert Ecto.Changeset.get_field(changeset, :reason) == nil
  end

  test "occurred_at cannot be cast by the write changeset" do
    supplied = ~U[2000-01-01 00:00:00Z]
    changeset = Event.changeset(%Event{}, %{occurred_at: supplied})

    refute Ecto.Changeset.get_change(changeset, :occurred_at)
  end

  test "metadata validation checks nested JSON values" do
    valid = Event.changeset(%Event{}, %{metadata: %{nested: [%{valid: true}, nil]}})
    invalid = Event.changeset(%Event{}, %{metadata: %{nested: [{:invalid, :tuple}]}})

    assert errors_on(valid, :metadata) == []

    assert Ecto.Changeset.get_change(valid, :metadata) == %{
             "nested" => [%{"valid" => true}, nil]
           }

    assert errors_on(invalid, :metadata) != []
    assert {_message, options} = invalid.errors[:metadata]
    assert options[:reason] == :invalid_metadata
  end

  test "action codes cannot start or end with whitespace" do
    for action <- [" action.created", "action.created ", "\taction.created"] do
      changeset = Event.changeset(%Event{}, %{action: action})
      assert "must not start or end with whitespace" in errors_on(changeset, :action)
    end
  end

  defp errors_on(changeset, field) do
    for {message, _opts} <- Keyword.get_values(changeset.errors, field), do: message
  end
end
