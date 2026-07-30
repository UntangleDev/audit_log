defmodule AuditLog.AppendOnlyTest do
  use AuditLog.Test.DataCase, async: false

  alias AuditLog.{Actor, Context, Subject}
  alias Ecto.Adapters.SQL

  test "direct UPDATE is rejected with SQLSTATE 55000" do
    event = insert_event!()

    error =
      assert_raise Postgrex.Error, fn ->
        SQL.query!(
          Repo,
          "UPDATE audit_events SET action = 'changed' WHERE id = $1",
          [Ecto.UUID.dump!(event.id)]
        )
      end

    assert error.postgres.pg_code == "55000"

    assert Exception.message(error) =~
             "UPDATE and DELETE are not allowed; insert a corrective event instead"
  end

  test "direct DELETE is rejected with SQLSTATE 55000" do
    event = insert_event!()

    error =
      assert_raise Postgrex.Error, fn ->
        SQL.query!(
          Repo,
          "DELETE FROM audit_events WHERE id = $1",
          [Ecto.UUID.dump!(event.id)]
        )
      end

    assert error.postgres.pg_code == "55000"
  end

  for {operation, statement} <- [
        update: "UPDATE audit_events SET action = 'changed' WHERE id = $1",
        delete: "DELETE FROM audit_events WHERE id = $1"
      ] do
    @statement statement

    test "#{operation} remains rejected with session_replication_role = replica" do
      event = insert_event!()
      SQL.query!(Repo, "SET LOCAL session_replication_role = replica")

      error =
        assert_raise Postgrex.Error, fn ->
          SQL.query!(Repo, @statement, [Ecto.UUID.dump!(event.id)])
        end

      assert error.postgres.pg_code == "55000"
    end
  end

  test "the mutation trigger is enabled ALWAYS" do
    %{rows: [["A"]]} =
      SQL.query!(
        Repo,
        """
        SELECT tgenabled::text
          FROM pg_trigger
         WHERE tgrelid = 'audit_events'::regclass
           AND tgname = 'audit_log_prevent_mutation'
        """
      )
  end

  for {field, constraint} <- [
        action: "audit_events_action_not_blank",
        actor_type: "audit_events_actor_type_not_blank",
        actor_id: "audit_events_actor_id_not_blank",
        subject_type: "audit_events_subject_type_not_blank",
        subject_id: "audit_events_subject_id_not_blank"
      ] do
    @field field
    @constraint constraint

    test "direct SQL cannot insert a blank #{field}" do
      error =
        assert_raise Postgrex.Error, fn ->
          direct_insert!([{@field, " "}])
        end

      assert error.postgres.code == :check_violation
      assert error.postgres.constraint == @constraint
    end
  end

  test "direct SQL cannot insert array metadata" do
    error =
      assert_raise Postgrex.Error, fn ->
        direct_insert!(metadata: [])
      end

    assert error.postgres.code == :check_violation
    assert error.postgres.constraint == "audit_events_metadata_object"
  end

  test "direct SQL cannot insert scalar metadata" do
    error =
      assert_raise Postgrex.Error, fn ->
        direct_insert!(metadata: "scalar")
      end

    assert error.postgres.code == :check_violation
    assert error.postgres.constraint == "audit_events_metadata_object"
  end

  test "direct SQL cannot insert a padded action code" do
    error =
      assert_raise Postgrex.Error, fn ->
        direct_insert!(action: "\trecord.created")
      end

    assert error.postgres.code == :check_violation
    assert error.postgres.constraint == "audit_events_action_trimmed"
  end

  defp insert_event! do
    AuditLog.record!(
      Repo,
      "record.created",
      Context.new!(Actor.new!("user", 1)),
      Subject.new!("record", 1)
    )
  end

  defp direct_insert!(overrides) do
    values =
      Keyword.merge(
        [
          action: "valid.action",
          actor_type: "user",
          actor_id: "1",
          subject_type: "record",
          subject_id: "1",
          metadata: %{}
        ],
        overrides
      )

    SQL.query!(
      Repo,
      """
      INSERT INTO audit_events (
        id,
        action,
        actor_type,
        actor_id,
        subject_type,
        subject_id,
        correlation_id,
        metadata
      )
      VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
      """,
      [
        Ecto.UUID.dump!(Ecto.UUID.generate()),
        values[:action],
        values[:actor_type],
        values[:actor_id],
        values[:subject_type],
        values[:subject_id],
        Ecto.UUID.dump!(Ecto.UUID.generate()),
        values[:metadata]
      ]
    )
  end
end
