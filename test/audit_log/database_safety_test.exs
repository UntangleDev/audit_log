defmodule AuditLog.DatabaseSafetyTest do
  use ExUnit.Case, async: true

  alias AuditLog.Test.DatabaseSafety

  test "accepts an exact non-blank database name" do
    assert :ok = DatabaseSafety.assert_allowed!("audit_log_test", "audit_log_test")
  end

  test "rejects a different, missing, or blank expected database name" do
    for {actual, expected} <- [
          {"production", "audit_log_test"},
          {"audit_log_test", nil},
          {"audit_log_test", ""}
        ] do
      assert_raise RuntimeError, ~r/set AUDIT_LOG_TEST_DATABASE_NAME/, fn ->
        DatabaseSafety.assert_allowed!(actual, expected)
      end
    end
  end
end
