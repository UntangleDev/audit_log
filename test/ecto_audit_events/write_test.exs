defmodule EctoAuditEvents.WriteTest do
  use EctoAuditEvents.Test.DataCase, async: true

  alias EctoAuditEvents.{Actor, Context, Event, Subject}
  alias EctoAuditEvents.Test.DomainRecord

  @version_at ~U[2026-07-27 12:34:56.123456Z]

  test "record writes actor, subject, context, reason, and merged metadata" do
    actor = Actor.new!("user", 42, label: "ada@example.com")

    context =
      Context.new(actor,
        causation_id: Ecto.UUID.generate(),
        metadata: %{tenant: "acme", source: "request"}
      )

    subject = Subject.new!("shareholder", 7, version_at: @version_at)

    assert {:ok, event} =
             EctoAuditEvents.record(
               Repo,
               context,
               "shareholder.address_corrected",
               subject,
               reason: "  Corrected from the signed document.  ",
               metadata: %{source: "operator", fields: ["address"]}
             )

    assert %Event{
             id: id,
             occurred_at: %DateTime{},
             action: "shareholder.address_corrected",
             actor_type: "user",
             actor_id: "42",
             actor_label: "ada@example.com",
             subject_type: "shareholder",
             subject_id: "7",
             subject_version_at: @version_at,
             reason: "  Corrected from the signed document.  ",
             correlation_id: correlation_id,
             causation_id: causation_id,
             metadata: %{
               tenant: "acme",
               source: "operator",
               fields: ["address"]
             }
           } = event

    assert {:ok, ^id} = Ecto.UUID.cast(id)
    assert correlation_id == context.correlation_id
    assert causation_id == context.causation_id
  end

  test "whitespace-only reason becomes nil" do
    event =
      EctoAuditEvents.record!(
        Repo,
        context(),
        "shareholder.reviewed",
        subject(),
        reason: " \t\n "
      )

    assert event.reason == nil
  end

  test "prefix is forwarded to the repository insert" do
    event =
      EctoAuditEvents.record!(
        Repo,
        context(),
        "shareholder.reviewed",
        subject(),
        prefix: "audit_tenant"
      )

    assert event.__meta__.prefix == "audit_tenant"
    assert Repo.get!(Event, event.id, prefix: "audit_tenant").id == event.id
  end

  test "caller-supplied event UUID is preserved and reuse raises" do
    id = Ecto.UUID.generate()

    event =
      EctoAuditEvents.record!(
        Repo,
        context(),
        "shareholder.reviewed",
        subject(),
        id: id
      )

    assert event.id == id

    assert_raise Ecto.ConstraintError, fn ->
      EctoAuditEvents.record!(
        Repo,
        context(),
        "shareholder.reviewed_again",
        subject(),
        id: id
      )
    end
  end

  test "invalid structural options fail before PostgreSQL" do
    assert_raise ArgumentError, ~r/metadata must be a JSON object/, fn ->
      EctoAuditEvents.record!(
        Repo,
        context(),
        "shareholder.reviewed",
        subject(),
        metadata: ["invalid"]
      )
    end

    assert_raise ArgumentError, ~r/id must be a valid UUID/, fn ->
      EctoAuditEvents.record!(
        Repo,
        context(),
        "shareholder.reviewed",
        subject(),
        id: "not-a-uuid"
      )
    end

    assert_raise ArgumentError, fn ->
      EctoAuditEvents.record!(
        Repo,
        context(),
        "shareholder.reviewed",
        subject(),
        occurred_at: DateTime.utc_now()
      )
    end

    assert_raise ArgumentError, fn ->
      EctoAuditEvents.record!(
        Repo,
        context(),
        "shareholder.reviewed",
        subject(),
        repo_opts: [on_conflict: :nothing]
      )
    end
  end

  test "blank actions return normal changeset errors" do
    assert {:error, changeset} =
             EctoAuditEvents.record(Repo, context(), " ", subject())

    assert {_message, _opts} = changeset.errors[:action]
  end

  test "the domain write and event commit together" do
    assert {:ok, {domain, event}} =
             Repo.transaction(fn ->
               domain =
                 %DomainRecord{}
                 |> DomainRecord.changeset(%{name: "Ada"})
                 |> Repo.insert!()

               event =
                 EctoAuditEvents.record!(
                   Repo,
                   context(),
                   "domain_record.created",
                   Subject.from_schema!(domain)
                 )

               {domain, event}
             end)

    assert Repo.get!(DomainRecord, domain.id).name == "Ada"
    assert Repo.get!(Event, event.id).subject_id == to_string(domain.id)
  end

  test "explicit rollback removes the domain write and event" do
    assert {:error, :cancelled} =
             Repo.transaction(fn ->
               domain =
                 %DomainRecord{}
                 |> DomainRecord.changeset(%{name: "Rollback"})
                 |> Repo.insert!()

               EctoAuditEvents.record!(
                 Repo,
                 context(),
                 "domain_record.created",
                 Subject.from_schema!(domain)
               )

               Repo.rollback(:cancelled)
             end)

    refute Repo.exists?(from(record in DomainRecord, where: record.name == "Rollback"))
    refute Repo.exists?(from(event in Event, where: event.action == "domain_record.created"))
  end

  test "event insertion failure rolls back the domain write" do
    assert_raise Ecto.InvalidChangesetError, fn ->
      Repo.transaction(fn ->
        %DomainRecord{}
        |> DomainRecord.changeset(%{name: "Invalid event"})
        |> Repo.insert!()

        EctoAuditEvents.record!(Repo, context(), " ", subject())
      end)
    end

    refute Repo.exists?(from(record in DomainRecord, where: record.name == "Invalid event"))
  end

  test "events in one transaction share occurred_at" do
    {:ok, [first, second]} =
      Repo.transaction(fn ->
        [
          EctoAuditEvents.record!(Repo, context(), "record.first", subject()),
          EctoAuditEvents.record!(Repo, context(), "record.second", subject())
        ]
      end)

    assert first.occurred_at == second.occurred_at
  end

  test "one correlation can contain different actors and subjects" do
    first_context = context()
    second_actor = Actor.new!("service", "background-worker")

    second_context =
      Context.new(second_actor, correlation_id: first_context.correlation_id)

    first =
      EctoAuditEvents.record!(
        Repo,
        first_context,
        "shareholder.requested",
        Subject.new!("shareholder", 1)
      )

    second =
      EctoAuditEvents.record!(
        Repo,
        second_context,
        "document.generated",
        Subject.new!("document", "report-1")
      )

    assert first.correlation_id == second.correlation_id
    assert first.actor_id != second.actor_id
    assert first.subject_type != second.subject_type
  end

  defp context do
    Context.new(Actor.new!("user", 42, label: "ada@example.com"))
  end

  defp subject do
    Subject.new!("shareholder", 7)
  end
end
