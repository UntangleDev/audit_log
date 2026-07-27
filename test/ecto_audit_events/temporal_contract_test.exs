defmodule EctoAuditEvents.TemporalContractTest do
  use EctoAuditEvents.Test.DataCase, async: true

  alias EctoAuditEvents.{Actor, Context, Subject}
  alias EctoAuditEvents.Test.IntegerSchema

  @inserted_at ~U[2026-07-27 10:00:00.000001Z]
  @updated_at ~U[2026-07-27 11:00:00.000002Z]

  test "inserted and updated temporal-shaped structs yield their new lower boundaries" do
    inserted = temporal_struct(:loaded, @inserted_at)
    updated = temporal_struct(:loaded, @updated_at)

    assert Subject.from_schema!(inserted).version_at == @inserted_at
    assert Subject.from_schema!(updated).version_at == @updated_at
  end

  test "a deleted temporal-shaped struct retains the outgoing lower boundary" do
    deleted = temporal_struct(:deleted, @updated_at)

    assert Subject.from_schema!(deleted).version_at == @updated_at
  end

  test "event occurrence and subject version boundaries may differ" do
    subject =
      :loaded
      |> temporal_struct(@inserted_at)
      |> Subject.from_schema!()

    event =
      EctoAuditEvents.record!(
        Repo,
        Context.new(Actor.new!("user", 1)),
        "record.updated",
        subject
      )

    assert event.subject_version_at == @inserted_at
    refute event.occurred_at == event.subject_version_at
  end

  defp temporal_struct(state, from) do
    %IntegerSchema{id: 1, sys_period: %{from: from, to: nil}}
    |> Ecto.put_meta(state: state)
  end
end
