defmodule AuditLog.MigrationTest do
  use ExUnit.Case, async: true

  alias AuditLog.{InvalidValueError, Migration}
  alias AuditLog.Test.Repo
  alias Ecto.Migration.Runner

  test "installation creates the table, four indexes, and an ALWAYS trigger" do
    sql = Migration.__sql__(:up, prefix: :audit)

    assert sql =~ ~s(CREATE TABLE "audit"."audit_events")
    assert sql =~ "occurred_at timestamptz NOT NULL DEFAULT transaction_timestamp()"
    assert sql =~ "CONSTRAINT audit_events_action_trimmed"
    assert sql =~ "action !~ '^[[:space:]]|[[:space:]]$'"
    assert sql =~ "jsonb_typeof(metadata) = 'object'"
    assert sql =~ ~s|CREATE FUNCTION "audit"."audit_log_prevent_mutation"()|
    assert sql =~ "USING ERRCODE = '55000'"
    assert sql =~ "ENABLE ALWAYS TRIGGER audit_log_prevent_mutation"
    assert length(Regex.scan(~r/CREATE INDEX/, sql)) == 4
  end

  test "all prefix-sensitive objects use the validated prefix" do
    sql = Migration.__sql__(:up, prefix: "tenant_one")

    assert sql =~ ~s("tenant_one"."audit_events")
    assert sql =~ ~s("tenant_one"."audit_log_prevent_mutation")
    assert sql =~ ~s(CREATE INDEX "audit_events_subject_timeline_idx")
    refute sql =~ ~s("public".)
  end

  test "an absent prefix leaves names on the current search path" do
    sql = Migration.__sql__(:up, prefix: nil)

    assert sql =~ ~s(CREATE TABLE "audit_events")
    assert sql =~ ~s|CREATE FUNCTION "audit_log_prevent_mutation"()|
  end

  test "up reads the active Ecto migration prefix" do
    {:ok, runner} =
      Runner.start_link({
        self(),
        Repo,
        [],
        __MODULE__,
        :forward,
        :up,
        %{level: false, sql: false}
      })

    Runner.metadata(runner, prefix: :tenant_one)

    on_exit(fn ->
      Process.delete(:ecto_migration)
      if Process.alive?(runner), do: Agent.stop(runner)
    end)

    assert :ok = Migration.up()

    commands = Agent.get(runner, & &1.commands)

    assert Enum.any?(commands, fn command ->
             is_binary(command) and command =~ ~s(CREATE TABLE "tenant_one"."audit_events")
           end)
  end

  test "down removes only the owned table and trigger function" do
    sql = Migration.__sql__(:down, prefix: :audit)

    assert sql =~ ~s(DROP TABLE "audit"."audit_events")
    assert sql =~ ~s|DROP FUNCTION "audit"."audit_log_prevent_mutation"()|
    refute sql =~ "DROP SCHEMA"
    refute sql =~ "CASCADE"
  end

  test "rejects unsafe prefixes and unknown options" do
    for prefix <- ["Audit", "public.audit", "x; DROP TABLE users"] do
      error =
        assert_raise InvalidValueError, fn ->
          Migration.__sql__(:up, prefix: prefix)
        end

      assert error.reason == :invalid_prefix
      refute Exception.message(error) =~ prefix
    end

    error =
      assert_raise InvalidValueError, fn ->
        Migration.__sql__(:up, unknown: true)
      end

    assert error.reason == :unknown_options

    for options <- [%{}, [{:prefix, nil}, {:prefix, nil}], [{:prefix, nil} | :tail]] do
      assert_raise InvalidValueError, fn ->
        Migration.__sql__(:up, options)
      end
    end

    secret = "synthetic-secret"

    error =
      assert_raise InvalidValueError, fn ->
        Migration.__sql__(:up, prefix: secret)
      end

    refute Exception.message(error) =~ secret
    refute inspect(error) =~ secret
  end
end
