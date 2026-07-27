import Config

config :ecto_audit_events, ecto_repos: [EctoAuditEvents.Test.Repo]

config :ecto_audit_events, EctoAuditEvents.Test.Repo,
  url:
    System.get_env(
      "ECTO_AUDIT_EVENTS_DATABASE_URL",
      "postgresql://postgres:postgres@localhost:55432/ecto_audit_events_test"
    ),
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: 10,
  log: false,
  show_sensitive_data_on_connection_error: true
