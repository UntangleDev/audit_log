defmodule AuditLog.MigrationGeneratorTest do
  use ExUnit.Case, async: false

  alias Mix.Tasks.AuditLog.Gen.Migration

  test "generates explicit up and down callbacks and refuses a duplicate" do
    path =
      Path.join(
        System.tmp_dir!(),
        "audit_log_migrations_#{System.unique_integer([:positive])}"
      )

    on_exit(fn -> File.rm_rf!(path) end)

    args = [
      "--migrations-path",
      path,
      "-r",
      "AuditLog.Test.Repo"
    ]

    Mix.Task.reenable("audit_log.gen.migration")
    assert :ok = Migration.run(args)

    assert [migration_path] = Path.wildcard(Path.join(path, "*_install_audit_log.exs"))
    migration = File.read!(migration_path)

    assert migration =~ "def up do"
    assert migration =~ "AuditLog.Migration.up()"
    assert migration =~ "def down do"
    assert migration =~ "AuditLog.Migration.down()"
    refute migration =~ "def change do"

    Mix.Task.reenable("audit_log.gen.migration")

    assert_raise Mix.Error, ~r/already a migration file/, fn ->
      Migration.run(args)
    end
  end
end
