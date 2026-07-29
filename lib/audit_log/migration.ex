defmodule AuditLog.Migration do
  @moduledoc """
  Installs and removes the PostgreSQL objects used by `AuditLog`.

  `:prefix` defaults to the active Ecto migration prefix. Without one, the
  database's current search path is used. A supplied prefix must already exist
  and match `[a-z_][a-z0-9_]*`.
  """

  @install_path Path.expand("../../priv/sql/install.sql", __DIR__)
  @uninstall_path Path.expand("../../priv/sql/uninstall.sql", __DIR__)
  @external_resource @install_path
  @external_resource @uninstall_path
  @install_sql File.read!(@install_path)
  @uninstall_sql File.read!(@uninstall_path)
  @identifier ~r/\A[a-z_][a-z0-9_]*\z/
  @splitter ~r/^-- audit_log:split\s*$/m

  @doc """
  Creates the `audit_events` table, timeline indexes, and append-only trigger.

  Pass `prefix: :audit` to install the objects in an existing PostgreSQL
  schema.
  """
  @spec up(keyword()) :: :ok
  def up(opts \\ []) do
    opts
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
    |> sql!(:down)
    |> statements()
    |> Enum.each(&Ecto.Migration.execute/1)
  end

  @doc false
  def __sql__(direction, opts \\ []) when direction in [:up, :down] do
    sql!(opts, direction)
  end

  @doc false
  def __statements__(direction, opts \\ []) when direction in [:up, :down] do
    direction
    |> __sql__(opts)
    |> statements()
  end

  defp sql!(opts, direction) do
    opts = Keyword.validate!(opts, prefix: migration_prefix())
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
    |> identifier!(:prefix)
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

  defp identifier!(value, field) do
    unless String.Chars.impl_for(value) do
      raise ArgumentError, "#{field} must be a string or atom, got: #{inspect(value)}"
    end

    identifier = to_string(value)

    if Regex.match?(@identifier, identifier) do
      identifier
    else
      raise ArgumentError,
            "#{field} must match #{inspect(@identifier)}, got: #{inspect(identifier)}"
    end
  end

  defp qualified(nil, name), do: ~s("#{name}")
  defp qualified(prefix, name), do: ~s("#{prefix}"."#{name}")

  defp statements(sql), do: String.split(sql, @splitter, trim: true)

  defp migration_prefix do
    Ecto.Migration.prefix()
  rescue
    error in RuntimeError ->
      if String.starts_with?(
           Exception.message(error),
           "could not find migration runner process"
         ) do
        nil
      else
        reraise error, __STACKTRACE__
      end
  end
end
