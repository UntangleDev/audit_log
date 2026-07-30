defmodule AuditLog.Event do
  @moduledoc """
  Defines the stored representation of one semantic audit event.

  Construct events through `AuditLog.record/5` or `AuditLog.record!/5`.

  `occurred_at` is PostgreSQL's transaction start time. Events written in one
  transaction therefore share it. The field is not the insertion time, commit
  time, or proof of causal order.

  Actor and subject identities are durable text snapshots without foreign
  keys. `correlation_id` groups one operation; `causation_id` identifies a
  direct cause when known. `subject_version_at` may identify an exact temporal
  row version and has a different meaning from `occurred_at`.
  """

  use Ecto.Schema

  import Ecto.Changeset

  alias AuditLog.Value

  @primary_key {:id, :binary_id, autogenerate: true}
  @timestamps_opts []

  schema "audit_events" do
    field(:occurred_at, :utc_datetime_usec, read_after_writes: true)
    field(:action, :string)
    field(:actor_type, :string)
    field(:actor_id, :string)
    field(:actor_label, :string)
    field(:subject_type, :string)
    field(:subject_id, :string)
    field(:subject_version_at, :utc_datetime_usec)
    field(:reason, :string)
    field(:correlation_id, Ecto.UUID)
    field(:causation_id, Ecto.UUID)
    field(:metadata, :map, default: %{})
  end

  @type t :: %__MODULE__{
          id: Ecto.UUID.t(),
          occurred_at: DateTime.t(),
          action: String.t(),
          actor_type: String.t(),
          actor_id: String.t(),
          actor_label: String.t() | nil,
          subject_type: String.t(),
          subject_id: String.t(),
          subject_version_at: DateTime.t() | nil,
          reason: String.t() | nil,
          correlation_id: Ecto.UUID.t(),
          causation_id: Ecto.UUID.t() | nil,
          metadata: map()
        }

  @fields [
    :id,
    :action,
    :actor_type,
    :actor_id,
    :actor_label,
    :subject_type,
    :subject_id,
    :subject_version_at,
    :reason,
    :correlation_id,
    :causation_id,
    :metadata
  ]

  @required_fields [
    :action,
    :actor_type,
    :actor_id,
    :subject_type,
    :subject_id,
    :correlation_id,
    :metadata
  ]

  @doc """
  Builds the insert changeset used by `AuditLog.record/5`.

  Callers should record events through `AuditLog`; this function remains
  public so Ecto can report field and constraint errors in the standard
  changeset shape. PostgreSQL, not this changeset, supplies `occurred_at`.
  """
  @spec changeset(struct(), map()) :: Ecto.Changeset.t()
  def changeset(event, attrs) do
    event
    |> cast(attrs, @fields)
    |> validate_required(@required_fields)
    |> validate_not_blank([
      :action,
      :actor_type,
      :actor_id,
      :subject_type,
      :subject_id,
      :reason
    ])
    |> validate_action_boundary()
    |> validate_metadata_object()
    |> check_constraint(:action, name: :audit_events_action_not_blank)
    |> check_constraint(:action, name: :audit_events_action_trimmed)
    |> check_constraint(:actor_type, name: :audit_events_actor_type_not_blank)
    |> check_constraint(:actor_id, name: :audit_events_actor_id_not_blank)
    |> check_constraint(:subject_type, name: :audit_events_subject_type_not_blank)
    |> check_constraint(:subject_id, name: :audit_events_subject_id_not_blank)
    |> check_constraint(:reason, name: :audit_events_reason_not_blank)
    |> check_constraint(:metadata, name: :audit_events_metadata_object)
    |> unique_constraint(:id, name: :audit_events_pkey)
  end

  defp validate_not_blank(changeset, fields) do
    Enum.reduce(fields, changeset, fn field, acc ->
      validate_change(acc, field, &not_blank_errors/2)
    end)
  end

  defp not_blank_errors(field, value) when is_binary(value) do
    if String.trim(value) == "", do: [{field, "must not be blank"}], else: []
  end

  defp not_blank_errors(_field, _value), do: []

  defp validate_action_boundary(changeset) do
    validate_change(changeset, :action, fn :action, action ->
      trimmed = String.trim(action)

      if trimmed != "" and trimmed != action do
        [action: "must not start or end with whitespace"]
      else
        []
      end
    end)
  end

  defp validate_metadata_object(changeset) do
    case fetch_change(changeset, :metadata) do
      {:ok, value} ->
        case Value.metadata(value) do
          {:ok, metadata} ->
            put_change(changeset, :metadata, metadata)

          {:error, error} ->
            add_error(changeset, :metadata, error.message,
              validation: :json_object,
              reason: error.reason
            )
        end

      :error ->
        changeset
    end
  end
end
