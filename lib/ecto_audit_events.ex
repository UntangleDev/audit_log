defmodule EctoAuditEvents do
  @moduledoc """
  Records explicit semantic audit events with Ecto and PostgreSQL.

  The caller owns the transaction that makes a domain write and its event
  atomic. This module neither starts a hidden transaction nor stores implicit
  actor context.
  """

  alias EctoAuditEvents.{Context, Event, Subject, Value}

  @doc """
  Records an event and returns the normal `Repo.insert/2` result.

  Event metadata shallowly overrides context metadata on duplicate keys.
  """
  @spec record(module(), Context.t(), String.t(), Subject.t(), keyword()) ::
          {:ok, Event.t()} | {:error, Ecto.Changeset.t()}
  def record(repo, %Context{} = context, action, %Subject{} = subject, opts \\ []) do
    {changeset, repo_opts} = insert_args!(context, action, subject, opts)
    repo.insert(changeset, repo_opts)
  end

  @doc """
  Records an event and returns it, or raises the normal Ecto exception.
  """
  @spec record!(module(), Context.t(), String.t(), Subject.t(), keyword()) :: Event.t()
  def record!(repo, %Context{} = context, action, %Subject{} = subject, opts \\ []) do
    {changeset, repo_opts} = insert_args!(context, action, subject, opts)
    repo.insert!(changeset, repo_opts)
  end

  defp insert_args!(context, action, subject, opts) do
    opts = Keyword.validate!(opts, [:id, :reason, :metadata, :prefix, :repo_opts])
    event_metadata = opts |> Keyword.get(:metadata, %{}) |> Value.metadata!()
    context_metadata = Value.metadata!(context.metadata, :context_metadata)
    repo_opts = opts |> Keyword.get(:repo_opts, []) |> repo_opts!()

    repo_opts =
      if Keyword.has_key?(opts, :prefix) do
        Keyword.put(repo_opts, :prefix, opts[:prefix])
      else
        repo_opts
      end

    attrs = %{
      action: action,
      actor_type: context.actor.type,
      actor_id: context.actor.id,
      actor_label: context.actor.label,
      subject_type: subject.type,
      subject_id: subject.id,
      subject_version_at: subject.version_at,
      reason: normalize_reason(Keyword.get(opts, :reason)),
      correlation_id: Value.uuid!(context.correlation_id, :correlation_id),
      causation_id: optional_uuid!(context.causation_id, :causation_id),
      metadata: Map.merge(context_metadata, event_metadata)
    }

    attrs =
      if Keyword.has_key?(opts, :id) do
        Map.put(attrs, :id, Value.uuid!(opts[:id], :id))
      else
        attrs
      end

    {Event.changeset(%Event{}, attrs), repo_opts}
  end

  defp repo_opts!(opts) when is_list(opts) do
    Keyword.validate!(opts, [:timeout, :log, :telemetry_options])
  end

  defp repo_opts!(opts) do
    raise ArgumentError, "repo_opts must be a keyword list, got: #{inspect(opts)}"
  end

  defp normalize_reason(nil), do: nil

  defp normalize_reason(reason) when is_binary(reason) do
    if String.trim(reason) == "", do: nil, else: reason
  end

  defp normalize_reason(reason), do: reason

  defp optional_uuid!(nil, _field), do: nil
  defp optional_uuid!(uuid, field), do: Value.uuid!(uuid, field)
end
