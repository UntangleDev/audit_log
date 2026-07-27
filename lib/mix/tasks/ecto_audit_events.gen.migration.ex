defmodule Mix.Tasks.EctoAuditEvents.Gen.Migration do
  use Mix.Task

  alias Mix.Tasks.Ecto.Gen.Migration, as: GenMigration

  @shortdoc "Generates the migration that installs EctoAuditEvents"

  @moduledoc """
  Generates a reversible Ecto migration in the selected repository:

      mix ecto_audit_events.gen.migration
      mix ecto_audit_events.gen.migration -r MyApp.Repo
  """

  @impl Mix.Task
  def run(ecto_args) do
    paths =
      GenMigration.run([
        "install_ecto_audit_events"
        | ecto_args
      ])

    Enum.each(paths, &write_migration!/1)
  end

  defp write_migration!(path) do
    generated = File.read!(path)

    body =
      [
        "  def up do",
        "    EctoAuditEvents.Migration.up()",
        "  end",
        "",
        "  def down do",
        "    EctoAuditEvents.Migration.down()",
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
      Mix.raise("could not identify the generated migration body in #{path}")
    end

    File.write!(path, migration)
  end
end
