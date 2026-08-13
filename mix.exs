defmodule AuditLog.MixProject do
  use Mix.Project

  @source_url "https://github.com/UntangleDev/audit_log"
  @version "0.3.2"

  def project do
    [
      app: :audit_log,
      version: @version,
      elixir: "~> 1.15",
      elixirc_paths: elixirc_paths(Mix.env()),
      deps: deps(),
      description: description(),
      package: package(),
      name: "AuditLog",
      source_url: @source_url,
      homepage_url: @source_url,
      docs: docs(),
      dialyzer: [plt_add_apps: [:ex_unit, :mix]]
    ]
  end

  def application do
    [
      extra_applications: [:logger]
    ]
  end

  defp deps do
    [
      {:ecto_sql, ">= 3.11.0 and < 3.15.0"},
      {:postgrex, ">= 0.19.0 and < 1.0.0"},
      {:jason, "~> 1.4"},
      {:benchee, "~> 1.5", only: :dev},
      {:ex_doc, "~> 0.38", only: :dev, runtime: false},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false}
    ]
  end

  defp description do
    "Explicit semantic audit events for Ecto and PostgreSQL"
  end

  defp package do
    [
      maintainers: ["Billy Grant"],
      licenses: ["MIT"],
      links: %{
        "Changelog" => "#{@source_url}/blob/main/CHANGELOG.md",
        "GitHub" => @source_url,
        "HexDocs" => "https://hexdocs.pm/audit_log"
      },
      files:
        ~w(lib priv/sql guides bench mix.exs README.md CHANGELOG.md ROADMAP.md LICENSE .formatter.exs)
    ]
  end

  defp docs do
    [
      main: "readme",
      source_ref: @version,
      source_url: @source_url,
      extras: [
        "README.md",
        "guides/benchmarks.md",
        "guides/temporal_subjects.md",
        "guides/limits.md",
        "CHANGELOG.md",
        "ROADMAP.md"
      ],
      groups_for_modules: [
        "Value objects": [
          AuditLog.Actor,
          AuditLog.Context,
          AuditLog.Subject
        ],
        Storage: [
          AuditLog.Event,
          AuditLog.Migration,
          AuditLog.Query
        ]
      ]
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_env), do: ["lib"]
end
