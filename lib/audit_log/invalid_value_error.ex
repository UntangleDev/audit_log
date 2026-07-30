defmodule AuditLog.InvalidValueError do
  @moduledoc """
  Describes a rejected value without retaining or printing that value.

  Non-bang constructors return this exception in an `{:error, error}` tuple.
  Bang functions raise the same value. Callers may match on `:reason` and
  `:field`; the message tells an operator how to correct the input.
  """

  @type reason ::
          :blank
          | :composite_primary_key
          | :duplicate_options
          | :invalid_actor
          | :invalid_context
          | :invalid_datetime
          | :invalid_metadata
          | :invalid_options
          | :invalid_order
          | :invalid_prefix
          | :invalid_schema
          | :invalid_schema_state
          | :invalid_subject
          | :invalid_subject_id
          | :invalid_sys_period
          | :invalid_time_window
          | :invalid_uuid
          | :missing_primary_key
          | :missing_schema_source
          | :nil_primary_key
          | :not_stringable
          | :unknown_options
          | :unpersisted_event

  @type t :: %__MODULE__{
          reason: reason(),
          field: atom() | nil,
          message: String.t()
        }

  defexception [:reason, :field, :message]

  @doc """
  Builds an error with a stable reason and a corrective message.
  """
  @spec new(reason(), atom() | nil) :: t()
  def new(reason, field \\ nil) do
    %__MODULE__{
      reason: reason,
      field: field,
      message: message(reason, field)
    }
  end

  @impl Exception
  def exception(opts) do
    new(Keyword.fetch!(opts, :reason), Keyword.get(opts, :field))
  end

  defp message(:blank, field),
    do: "#{field_name(field)} must not be blank; supply a non-blank value"

  defp message(:not_stringable, field),
    do: "#{field_name(field)} must be convertible to text; supply a String.Chars value"

  defp message(:invalid_uuid, field),
    do: "#{field_name(field)} must be a valid UUID; supply a canonical UUID"

  defp message(:invalid_datetime, field),
    do: "#{field_name(field)} must be a DateTime; supply a DateTime value"

  defp message(:invalid_metadata, field),
    do:
      "#{field_name(field)} must be a JSON object with JSON-compatible values; " <>
        "remove unsupported keys or values"

  defp message(:invalid_options, field),
    do: "#{field_name(field)} must be a keyword list; pass options as key-value pairs"

  defp message(:duplicate_options, field),
    do: "#{field_name(field)} contains a duplicate key; pass each option once"

  defp message(:unknown_options, field),
    do: "#{field_name(field)} contains an unsupported key; remove unsupported options"

  defp message(:invalid_actor, _field),
    do: "actor must be an AuditLog.Actor; build and validate the actor first"

  defp message(:invalid_context, _field),
    do: "context must be an AuditLog.Context; build and validate the context first"

  defp message(:invalid_subject, _field),
    do: "subject must be an AuditLog.Subject; build and validate the subject first"

  defp message(:invalid_schema, _field),
    do: "schema must be an Ecto schema module; supply a loaded schema module"

  defp message(:invalid_schema_state, _field),
    do: "subject schema must be loaded or deleted; persist or delete the struct first"

  defp message(:missing_schema_source, _field),
    do: "schema has no source; supply an explicit subject type"

  defp message(:nil_primary_key, _field),
    do: "schema primary key must not be nil; persist the struct before building a subject"

  defp message(:missing_primary_key, _field),
    do: "schema must define one primary key; add a primary key or build the subject explicitly"

  defp message(:composite_primary_key, _field),
    do: "schema has a composite primary key; build the subject with one stable identifier"

  defp message(:invalid_subject_id, _field),
    do: "subject ID does not match the schema primary-key type; supply a compatible ID"

  defp message(:invalid_sys_period, _field),
    do:
      "schema sys_period must contain a DateTime lower boundary; " <>
        "load a compatible map or Postgrex range, or supply :version_at"

  defp message(:unpersisted_event, _field),
    do: "causing event has no ID; persist the event or supply its UUID"

  defp message(:invalid_order, _field),
    do: "order must be :asc or :desc; select one supported order"

  defp message(:invalid_time_window, _field),
    do: "audit event window requires from < to; supply an increasing time window"

  defp message(:invalid_prefix, _field),
    do:
      "prefix must start with a lowercase letter or underscore and contain only " <>
        "lowercase letters, digits, and underscores; supply a safe PostgreSQL schema name"

  defp field_name(nil), do: "value"
  defp field_name(field), do: to_string(field)
end
