defmodule EctoAuditEvents.MixProject do
  use Mix.Project

  def project do
    [
      app: :ecto_audit_events,
      version: "0.1.0",
      elixir: "~> 1.15",
      elixirc_paths: elixirc_paths(Mix.env()),
      deps: deps(),
      description: description(),
      package: package(),
      name: "EctoAuditEvents",
      docs: docs(),
      dialyzer: [plt_add_apps: [:mix]]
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
      {:ex_doc, "~> 0.38", only: :dev, runtime: false},
      {:dialyxir, "~> 1.4", only: :dev, runtime: false},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false}
    ]
  end

  defp description do
    "Semantic audit events for Ecto and PostgreSQL"
  end

  defp package do
    [
      licenses: ["Apache-2.0"],
      links: %{"HexDocs" => "https://hexdocs.pm/ecto_audit_events"},
      files: ~w(lib priv/sql guides mix.exs README.md ROADMAP.md LICENSE .formatter.exs)
    ]
  end

  defp docs do
    [
      main: "readme",
      extras: ["README.md", "ROADMAP.md", "guides/temporal_subjects.md", "guides/limits.md"],
      groups_for_modules: [
        "Value objects": [
          EctoAuditEvents.Actor,
          EctoAuditEvents.Context,
          EctoAuditEvents.Subject
        ],
        Storage: [
          EctoAuditEvents.Event,
          EctoAuditEvents.Migration,
          EctoAuditEvents.Query
        ]
      ]
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_env), do: ["lib"]
end
