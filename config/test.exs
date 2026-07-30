import Config

config :audit_log, ecto_repos: [AuditLog.Test.Repo]

config :audit_log,
       :test_database_name,
       System.get_env("AUDIT_LOG_TEST_DATABASE_NAME", "audit_log_test")

config :audit_log, AuditLog.Test.Repo,
  url:
    System.get_env(
      "AUDIT_LOG_DATABASE_URL",
      "postgresql://postgres:postgres@localhost:55432/audit_log_test"
    ),
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: 10,
  log: false,
  show_sensitive_data_on_connection_error: true
