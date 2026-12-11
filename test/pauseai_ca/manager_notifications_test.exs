defmodule PauseAiCa.ManagerNotificationsTest do
  use PauseAiCa.DataCase, async: true

  import PauseAiCa.AccountsFixtures
  alias PauseAiCa.{Incubators, Volunteers}
  alias PauseAiCa.Accounts.Scope
  alias PauseAiCa.Incubators.Membership
  alias PauseAiCa.Volunteers.ManagerNotifications

  setup do
    admin = user_fixture() |> change(superadmin: true) |> Repo.update!() |> Scope.for_user()
    target = user_fixture()
    {:ok, group} = Volunteers.create_group(admin, %{name: "Ottawa"})

    %{admin: admin, target: target, group: group}
  end

  test "the rollout recovers one missing notice even when enrollment records two events", c do
    assert {:ok, _} =
             Incubators.add_existing_member(c.admin, c.group.id, c.target.email, "manager")

    assert {1, _} =
             Repo.delete_all(from n in ManagerNotifications, where: n.user_id == ^c.target.id)

    migration =
      Path.expand(
        "../../priv/repo/migrations/20261128194000_queue_pending_manager_grants.exs",
        __DIR__
      )

    Code.require_file(migration)
    sql = apply(PauseAiCa.Repo.Migrations.QueuePendingManagerGrants, :backfill_sql, [])
    assert %{num_rows: 1} = Repo.query!(sql)
    assert %{num_rows: 0} = Repo.query!(sql)

    assert [%{status: "queued", action: "granted", user_id: id}] =
             Repo.all(from n in ManagerNotifications, where: n.user_id == ^c.target.id)

    assert id == c.target.id
  end

  test "duplicate assignment, absent removal and refused access do not queue a notice", c do
    unconfirmed = user_fixture() |> change(confirmed_at: nil) |> Repo.update!()

    assert {:error, :unauthorized} =
             Volunteers.assign_manager(c.admin, c.group.id, unconfirmed.email)

    assert {:error, :unauthorized} =
             Volunteers.assign_manager(Scope.for_user(c.target), c.group.id, c.target.email)

    assert {:ok, grant} = Volunteers.assign_manager(c.admin, c.group.id, c.target.email)

    assert {:ok, %{id: id}} =
             Volunteers.assign_manager(c.admin, c.group.id, c.target.email)

    assert id == grant.id
    assert :ok = Volunteers.revoke_manager(c.admin, grant.id)
    assert :ok = Volunteers.revoke_manager(c.admin, grant.id)
    assert {:ok, next} = Volunteers.assign_manager(c.admin, c.group.id, c.target.email)
    assert next.id != grant.id

    assert MapSet.new(
             Repo.all(
               from n in ManagerNotifications,
                 where: n.user_id == ^c.target.id,
                 select: {n.assignment_id, n.action}
             )
           ) ==
             MapSet.new([{grant.id, "granted"}, {grant.id, "removed"}, {next.id, "granted"}])
  end

  test "the roster queues only changes to assignment rows and preserves last-manager protection",
       c do
    manager = user_fixture()
    manager_scope = Scope.for_user(manager)
    {:ok, existing} = Volunteers.assign_manager(c.admin, c.group.id, manager.email)

    member =
      Repo.insert!(%Membership{
        group_id: c.group.id,
        user_id: c.target.id,
        display_name: "Synthetic account",
        conduct_at: DateTime.utc_now(),
        status: "approved"
      })

    assert {:error, :forbidden} =
             Incubators.delegate(
               Scope.for_user(c.target),
               c.group.id,
               member.id,
               "manager",
               member.revision
             )

    assert {:ok, promoted} =
             Incubators.delegate(manager_scope, c.group.id, member.id, "manager", member.revision)

    assert {:error, :stale} =
             Incubators.delegate(manager_scope, c.group.id, member.id, "member", member.revision)

    assert :ok = Volunteers.revoke_manager(c.admin, existing.id)

    assert {:error, :last_manager} =
             Incubators.delegate(c.admin, c.group.id, member.id, "coordinator", promoted.revision)

    assert [%{action: "granted", actor_id: actor_id}] =
             Repo.all(from n in ManagerNotifications, where: n.user_id == ^c.target.id)

    assert actor_id == manager.id
    assert {:ok, _} = Volunteers.assign_manager(c.admin, c.group.id, manager.email)

    assert {:ok, _} =
             Incubators.withdraw(Scope.for_user(c.target), c.group.id, promoted.revision)

    assert Repo.all(
             from n in ManagerNotifications,
               where: n.user_id == ^c.target.id,
               order_by: n.inserted_at,
               select: n.action
           ) == ["granted", "removed"]
  end

  test "provider rejection is recorded after the change and is not automatically retried", c do
    {:ok, grant} = Volunteers.assign_manager(c.admin, c.group.id, c.target.email)

    ManagerNotifications.dispatch_pending(fn email, opts ->
      assert email.to == [{"", c.target.email}]
      assert email.text_body =~ "Ottawa"
      assert email.text_body =~ "your group manager access changed"
      assert opts == [admin_actor_id: c.admin.user.id]
      send(self(), :attempted)
      {:error, :rejected}
    end)

    assert_received :attempted

    assert [%{status: "failed", outcome: "provider_rejected"}] =
             Repo.all(from n in ManagerNotifications, where: n.user_id == ^c.target.id)

    assert Enum.any?(Volunteers.managers(c.admin), &(&1.id == grant.id))

    ManagerNotifications.dispatch_pending(fn _, _ ->
      send(self(), :retried)
      {:ok, %{}}
    end)

    refute_received :retried
  end
end
