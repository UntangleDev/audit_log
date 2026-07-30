defmodule Mix.Tasks.AuditLog.Gen.Migration do
  use Mix.Task

  alias Mix.Tasks.Ecto.Gen.Migration, as: GenMigration

  @shortdoc "Generates an AuditLog installation migration"

  @moduledoc """
  Generates a reversible Ecto migration that installs AuditLog:

      mix audit_log.gen.migration
      mix audit_log.gen.migration -r MyApp.Repo

  The task passes all options to `mix ecto.gen.migration`. For example, use
  `--migrations-path` to select a custom directory.

  The generated migration calls `AuditLog.Migration.up/1` and
  `AuditLog.Migration.down/1`. Edit those calls to add a PostgreSQL schema
  prefix when needed.
  """

  @impl Mix.Task
  @spec run([String.t()]) :: :ok
  def run(ecto_args) do
    paths =
      GenMigration.run([
        "install_audit_log"
        | ecto_args
      ])

    Enum.each(paths, &write_migration!/1)
  end

  defp write_migration!(path) do
    generated = File.read!(path)

    body =
      [
        "  def up do",
        "    AuditLog.Migration.up()",
        "  end",
        "",
        "  def down do",
        "    AuditLog.Migration.down()",
        "  end"
      ]
      |> Enum.join("\n")

    migration =
      Regex.replace(
        ~r/  def change do.*?  end/s,
        generated,
        body
      )

    if migration == generated do
      Mix.raise(
        "could not identify the generated migration body; " <>
          "inspect the generated Ecto migration and add AuditLog.Migration.up/1 " <>
          "and AuditLog.Migration.down/1 manually"
      )
    end

    File.write!(path, migration)
  end
end
