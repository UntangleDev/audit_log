# Keeps destructive test setup behind an explicit database-identity check. The
# error omits both names because CI and developer logs may be retained.
defmodule AuditLog.Test.DatabaseSafety do
  @moduledoc false

  @spec assert_allowed!(term(), term()) :: :ok
  def assert_allowed!(actual_name, expected_name)
      when is_binary(actual_name) and is_binary(expected_name) and expected_name != "" and
             actual_name == expected_name,
      do: :ok

  def assert_allowed!(_actual_name, _expected_name) do
    raise RuntimeError,
          "test database identity check failed; set AUDIT_LOG_TEST_DATABASE_NAME " <>
            "to the exact disposable database name before rerunning the test suite"
  end
end
