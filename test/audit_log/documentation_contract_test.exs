defmodule AuditLog.DocumentationContractTest do
  use ExUnit.Case, async: true

  test "README installation requirement includes the package version" do
    readme = File.read!("README.md")

    assert [requirement] =
             Regex.run(
               ~r/\{:audit_log,\s*"([^"]+)"\}/,
               readme,
               capture: :all_but_first
             )

    assert Version.match?(Mix.Project.config()[:version], requirement)
  end

  test "durable documentation delegates changing inventories to their owners" do
    readme = File.read!("README.md")
    limits = File.read!("guides/limits.md")

    refute readme =~ ~r/CI matrix tests PostgreSQL \d/
    refute limits =~ ~r/maintains? \w+ indexes/
  end
end
