defmodule AuditLog.Migration do
  @moduledoc """
  Installs and removes the PostgreSQL objects used by `AuditLog`.

  `:prefix` defaults to the active Ecto migration prefix. If the migration has
  no prefix, PostgreSQL resolves object names through the current search path.
  A supplied prefix must already exist and match `[a-z_][a-z0-9_]*`.
  """

  alias AuditLog.Value

  @install_path Path.expand("../../priv/sql/install.sql", __DIR__)
  @uninstall_path Path.expand("../../priv/sql/uninstall.sql", __DIR__)
  @external_resource @install_path
  @external_resource @uninstall_path
  @install_sql File.read!(@install_path)
  @uninstall_sql File.read!(@uninstall_path)
  @splitter ~r/^-- audit_log:split\s*$/m

  @type direction :: :up | :down

  @doc """
  Creates the `audit_events` table, timeline indexes, and append-only trigger.

  Pass `prefix: :audit` to install the objects in an existing PostgreSQL
  schema.
  """
  @spec up(keyword()) :: :ok
  def up(opts \\ []) do
    opts
    |> migration_options!()
    |> sql!(:up)
    |> statements()
    |> Enum.each(&Ecto.Migration.execute/1)
  end

  @doc """
  Drops the event table and trigger function.

  This permanently removes every recorded event in the selected prefix.
  """
  @spec down(keyword()) :: :ok
  def down(opts \\ []) do
    opts
    |> migration_options!()
    |> sql!(:down)
    |> statements()
    |> Enum.each(&Ecto.Migration.execute/1)
  end

  @doc """
  Returns the rendered SQL for tests and migration inspection.

  Code outside an active Ecto migration must pass `prefix: nil` explicitly
  when it wants PostgreSQL to resolve names through the search path. Unlike
  `up/1` and `down/1`, this function never reads the active migration prefix.
  """
  @spec __sql__(direction(), keyword()) :: String.t()
  def __sql__(direction, opts) when direction in [:up, :down] do
    sql!(opts, direction)
  end

  @doc """
  Returns the executable SQL statements for tests and migration inspection.

  Prefix handling is identical to `__sql__/2`.
  """
  @spec __statements__(direction(), keyword()) :: [String.t()]
  def __statements__(direction, opts) when direction in [:up, :down] do
    direction
    |> __sql__(opts)
    |> statements()
  end

  defp sql!(opts, direction) do
    opts = Value.options!(opts, [:prefix])
    names = names!(opts[:prefix])
    template = if direction == :up, do: @install_sql, else: @uninstall_sql

    Enum.reduce(names, template, fn {placeholder, name}, sql ->
      String.replace(sql, placeholder, name)
    end)
  end

  defp names!(nil) do
    names(nil)
  end

  defp names!(prefix) do
    prefix
    |> Value.prefix!(:prefix)
    |> names()
  end

  defp names(prefix) do
    %{
      "__TABLE__" => qualified(prefix, "audit_events"),
      "__FUNCTION__" => qualified(prefix, "audit_log_prevent_mutation"),
      "__SUBJECT_INDEX__" => qualified(nil, "audit_events_subject_timeline_idx"),
      "__CORRELATION_INDEX__" => qualified(nil, "audit_events_correlation_timeline_idx"),
      "__ACTOR_INDEX__" => qualified(nil, "audit_events_actor_timeline_idx"),
      "__TIMELINE_INDEX__" => qualified(nil, "audit_events_timeline_idx")
    }
  end

  defp qualified(nil, name), do: ~s("#{name}")
  defp qualified(prefix, name), do: ~s("#{prefix}"."#{name}")

  defp statements(sql), do: String.split(sql, @splitter, trim: true)

  defp migration_options!(opts) do
    opts = Value.options!(opts, [:prefix])

    if Keyword.has_key?(opts, :prefix) do
      opts
    else
      Keyword.put(opts, :prefix, Ecto.Migration.prefix())
    end
  end
end
