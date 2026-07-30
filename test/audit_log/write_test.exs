defmodule AuditLog.WriteTest do
  use AuditLog.Test.DataCase, async: true

  alias AuditLog.{Actor, Context, Event, InvalidValueError, Subject}
  alias AuditLog.Test.DomainRecord

  @version_at ~U[2026-07-27 12:34:56.123456Z]

  test "record writes actor, subject, context, reason, and merged metadata" do
    actor = Actor.new!("user", 42, label: "ada@example.com")

    context =
      Context.new!(actor,
        causation_id: Ecto.UUID.generate(),
        metadata: %{tenant: "acme", source: "request"}
      )

    subject = Subject.new!("shareholder", 7, version_at: @version_at)

    assert {:ok, event} =
             AuditLog.record(
               Repo,
               "shareholder.address_corrected",
               context,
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
               "tenant" => "acme",
               "source" => "operator",
               "fields" => ["address"]
             }
           } = event

    assert {:ok, ^id} = Ecto.UUID.cast(id)
    assert correlation_id == context.correlation_id
    assert causation_id == context.causation_id
  end

  test "returned and reloaded events have identical canonical metadata" do
    event =
      AuditLog.record!(
        Repo,
        "shareholder.reviewed",
        context(),
        subject(),
        metadata: %{
          stage: :review,
          nested: [%{at: @version_at, approved: true}]
        }
      )

    reloaded = Repo.get!(Event, event.id)

    assert event.metadata == reloaded.metadata

    assert event.metadata == %{
             "stage" => "review",
             "nested" => [
               %{"at" => DateTime.to_iso8601(@version_at), "approved" => true}
             ]
           }
  end

  test "whitespace-only reason becomes nil" do
    event =
      AuditLog.record!(
        Repo,
        "shareholder.reviewed",
        context(),
        subject(),
        reason: " \t\n "
      )

    assert event.reason == nil
  end

  test "prefix is forwarded to the repository insert" do
    event =
      AuditLog.record!(
        Repo,
        "shareholder.reviewed",
        context(),
        subject(),
        prefix: "audit_tenant"
      )

    assert event.__meta__.prefix == "audit_tenant"
    assert Repo.get!(Event, event.id, prefix: "audit_tenant").id == event.id
  end

  test "caller-supplied event UUID preserves non-bang and bang contracts on reuse" do
    id = Ecto.UUID.generate()

    event =
      AuditLog.record!(
        Repo,
        "shareholder.reviewed",
        context(),
        subject(),
        id: id
      )

    assert event.id == id

    assert {:error, changeset} =
             AuditLog.record(
               Repo,
               "shareholder.reviewed_again",
               context(),
               subject(),
               id: id
             )

    assert {"has already been taken", constraint: :unique, constraint_name: _name} =
             changeset.errors[:id]

    assert_raise Ecto.InvalidChangesetError, fn ->
      AuditLog.record!(
        Repo,
        "shareholder.reviewed_again",
        context(),
        subject(),
        id: id
      )
    end
  end

  test "invalid structural values return stable errors before PostgreSQL" do
    for {options, reason} <- [
          {[metadata: ["invalid"]], :invalid_metadata},
          {[metadata: %{nested: [{:invalid, :tuple}]}], :invalid_metadata},
          {[id: "not-a-uuid"], :invalid_uuid},
          {[occurred_at: DateTime.utc_now()], :unknown_options},
          {[repo_opts: [on_conflict: :nothing]], :unknown_options},
          {[repo_opts: %{}], :invalid_options},
          {[repo_opts: [{:timeout, 1}, {:timeout, 2}]], :duplicate_options},
          {[repo_opts: [{:timeout, 1} | :tail]], :invalid_options},
          {%{}, :invalid_options},
          {[{:metadata, %{}} | :tail], :invalid_options},
          {[metadata: %{}, metadata: %{}], :duplicate_options}
        ] do
      assert {:error, %InvalidValueError{reason: ^reason}} =
               AuditLog.record(Repo, "shareholder.reviewed", context(), subject(), options)
    end

    secret = "highly-sensitive-invalid-uuid"

    error =
      assert_raise InvalidValueError, fn ->
        AuditLog.record!(
          Repo,
          "shareholder.reviewed",
          context(),
          subject(),
          id: secret
        )
      end

    assert error.reason == :invalid_uuid
    refute Exception.message(error) =~ secret
    refute inspect(error) =~ secret
  end

  test "blank and padded actions return normal changeset errors" do
    for action <- [" ", " shareholder.reviewed", "shareholder.reviewed "] do
      assert {:error, changeset} =
               AuditLog.record(Repo, action, context(), subject())

      assert {_message, _opts} = changeset.errors[:action]
    end
  end

  test "non-string action codes return normal changeset errors" do
    assert {:error, changeset} =
             AuditLog.record(Repo, :shareholder_reviewed, context(), subject())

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
                 AuditLog.record!(
                   Repo,
                   "domain_record.created",
                   context(),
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

               AuditLog.record!(
                 Repo,
                 "domain_record.created",
                 context(),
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

        AuditLog.record!(Repo, " ", context(), subject())
      end)
    end

    refute Repo.exists?(from(record in DomainRecord, where: record.name == "Invalid event"))
  end

  test "events in one transaction share occurred_at" do
    {:ok, [first, second]} =
      Repo.transaction(fn ->
        [
          AuditLog.record!(Repo, "record.first", context(), subject()),
          AuditLog.record!(Repo, "record.second", context(), subject())
        ]
      end)

    assert first.occurred_at == second.occurred_at
  end

  test "one correlation can contain different actors and subjects" do
    first_context = context()
    second_actor = Actor.new!("service", "background-worker")

    second_context =
      Context.new!(second_actor, correlation_id: first_context.correlation_id)

    first =
      AuditLog.record!(
        Repo,
        "shareholder.requested",
        first_context,
        Subject.new!("shareholder", 1)
      )

    second =
      AuditLog.record!(
        Repo,
        "document.generated",
        second_context,
        Subject.new!("document", "report-1")
      )

    assert first.correlation_id == second.correlation_id
    assert first.actor_id != second.actor_id
    assert first.subject_type != second.subject_type
  end

  defp context do
    Context.new!(Actor.new!("user", 42, label: "ada@example.com"))
  end

  defp subject do
    Subject.new!("shareholder", 7)
  end
end
