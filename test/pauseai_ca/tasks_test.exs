defmodule PauseAiCa.TasksTest do
  use PauseAiCa.DataCase, async: false
  import PauseAiCa.AccountsFixtures
  alias PauseAiCa.Accounts.Scope
  alias PauseAiCa.{Tasks, Volunteers}
  alias PauseAiCa.Tasks.{Dependency, Event, Task}

  setup do
    admin = user_fixture() |> change(superadmin: true) |> Repo.update!()
    admin_scope = Scope.for_user(admin)
    {:ok, group} = Volunteers.create_group(admin_scope, %{name: "Tasks group"})
    {:ok, foreign_group} = Volunteers.create_group(admin_scope, %{name: "Foreign tasks"})
    users = for _ <- 1..3, do: user_fixture()

    grants =
      for user <- users do
        {:ok, grant} = Volunteers.assign_manager(admin_scope, group.id, user.email)
        grant
      end

    [alex, blair, casey] = users

    %{
      admin: admin_scope,
      group: group,
      foreign: foreign_group,
      alex: alex,
      blair: blair,
      casey: casey,
      grants: grants,
      scope: Scope.for_user(alex)
    }
  end

  test "manual task lifecycle, dependency blocking and canonical replay", c do
    {:ok, prerequisite} =
      Tasks.create(c.scope, c.group.id, %{title: "Choose date"}, "prerequisite")

    attrs = %{
      title: "Confirm room",
      accountable_id: c.alex.id,
      assignee_id: c.blair.id,
      backup_id: c.casey.id,
      due_date: "2026-11-15",
      prerequisite_ids: [prerequisite.id]
    }

    assert {:ok, task} = Tasks.create(c.scope, c.group.id, attrs, "create")
    assert task.requester_id == c.alex.id
    assert task.due_date == ~D[2026-11-15]
    assert {:ok, replay} = Tasks.create(c.scope, c.group.id, attrs, "create")
    assert replay.id == task.id
    assert Repo.aggregate(Task, :count) == 2
    assert Repo.aggregate(Event, :count) == 2

    assert {:error, :command_conflict} =
             Tasks.create(c.scope, c.group.id, %{title: "Changed"}, "create")

    assert {:ok, started} =
             Tasks.update(
               c.scope,
               c.group.id,
               task.id,
               %{status: "in_progress"},
               task.revision,
               "start"
             )

    assert {:error, {:blocked, [%{id: id}]}} =
             Tasks.update(
               c.scope,
               c.group.id,
               task.id,
               %{status: "done"},
               started.revision,
               "finish"
             )

    assert id == prerequisite.id

    {:ok, _} =
      Tasks.update(
        c.scope,
        c.group.id,
        prerequisite.id,
        %{status: "done"},
        prerequisite.revision,
        "prerequisite-done"
      )

    {:ok, completed} =
      Tasks.update(c.scope, c.group.id, task.id, %{status: "done"}, started.revision, "finish")

    assert completed.status == "done"
    assert completed.revision == started.revision + 1

    {:ok, repeated} =
      Tasks.update(c.scope, c.group.id, task.id, %{status: "done"}, started.revision, "finish")

    assert repeated.revision == completed.revision
    assert {:ok, history} = Tasks.activity(c.scope, c.group.id, task.id)
    assert Enum.count(history, &(&1.action == "transitioned")) == 2
    assert {:ok, all_activity} = Tasks.activity(c.scope, c.group.id)

    assert MapSet.new(Enum.map(history, & &1.id))
           |> MapSet.subset?(MapSet.new(Enum.map(all_activity, & &1.id)))
  end

  test "delegation is reasoned, revision guarded and immutable across stale attempts", c do
    {:ok, task} =
      Tasks.create(c.scope, c.group.id, %{title: "Room", assignee_id: c.blair.id}, "create")

    assert {:error, {:validation, _}} =
             Tasks.update(
               c.scope,
               c.group.id,
               task.id,
               %{assignee_id: c.casey.id},
               task.revision,
               "no-reason"
             )

    {:ok, updated} =
      Tasks.update(
        c.scope,
        c.group.id,
        task.id,
        %{assignee_id: c.casey.id, reason: "Blair unavailable"},
        task.revision,
        "delegate"
      )

    assert {:error, :conflict} =
             Tasks.update(
               c.scope,
               c.group.id,
               task.id,
               %{description: "Stale"},
               task.revision,
               "stale"
             )

    assert {:ok, persisted} = Tasks.get(c.scope, c.group.id, task.id)
    assert persisted.assignee_id == c.casey.id
    assert persisted.description == updated.description
    {:ok, events} = Tasks.activity(c.scope, c.group.id, task.id)
    assert Enum.count(events, &(&1.action == "delegated")) == 1
  end

  test "cancellation reopening and replay preserve identity provenance and attributed history",
       c do
    {:ok, task} =
      Tasks.create(
        c.scope,
        c.group.id,
        %{
          title: "Reusable task",
          accountable_id: c.alex.id,
          assignee_id: c.blair.id,
          backup_id: c.casey.id
        },
        "create"
      )

    {:ok, cancelled} =
      Tasks.update(c.scope, c.group.id, task.id, %{status: "cancelled"}, task.revision, "cancel")

    assert cancelled.status == "cancelled"

    {:ok, reopened} =
      Tasks.update(
        Scope.for_user(c.blair),
        c.group.id,
        task.id,
        %{status: "open"},
        cancelled.revision,
        "reopen"
      )

    assert reopened.status == "open"

    # An old successful command returns its original result, without reverting
    # the current row or adding another historical event.
    {:ok, replay} =
      Tasks.update(c.scope, c.group.id, task.id, %{status: "cancelled"}, task.revision, "cancel")

    assert replay.status == "cancelled"
    assert replay.revision == cancelled.revision
    assert {:ok, %{status: "open", revision: 3}} = Tasks.get(c.scope, c.group.id, task.id)

    {:ok, finished} =
      Tasks.update(
        Scope.for_user(c.casey),
        c.group.id,
        task.id,
        %{status: "done"},
        reopened.revision,
        "finish"
      )

    fields = ~w(id group_id source requester_id accountable_id assignee_id backup_id)a
    assert Map.take(finished, fields) == Map.take(task, fields)
    assert finished.source == "manual"
    assert finished.revision == 4
    {:ok, history} = Tasks.activity(c.scope, c.group.id, task.id)
    assert Enum.sort(Enum.map(history, & &1.revision)) == [1, 2, 3, 4]
    assert Enum.count(Enum.uniq_by(history, & &1.id)) == 4
    assert Enum.find(history, &(&1.command_id == "reopen")).actor_id == c.blair.id
    assert Enum.find(history, &(&1.command_id == "finish")).actor_id == c.casey.id
  end

  test "activity retains a string-keyed frozen task title through later edits and reload", c do
    {:ok, task} = Tasks.create(c.scope, c.group.id, %{title: "Original title"}, "create")

    {:ok, _} =
      Tasks.update(
        c.scope,
        c.group.id,
        task.id,
        %{title: "Current title"},
        task.revision,
        "rename"
      )

    {:ok, events} = Tasks.activity(c.scope, c.group.id)
    created = Enum.find(events, &(&1.command_id == "create"))
    updated = Enum.find(events, &(&1.command_id == "rename"))
    assert created.result["task"]["title"] == "Original title"
    assert updated.result["task"]["title"] == "Current title"
    assert Repo.get!(Event, created.id).result["task"]["title"] == "Original title"
    assert created.result["event"]["id"] == created.id

    assert updated.details["changes"]["title"] == %{
             "from" => "Original title",
             "to" => "Current title"
           }

    assert {:ok, %{title: "Current title"}} = Tasks.get(c.scope, c.group.id, task.id)
  end

  test "replayed create preserves its original result after assignment eligibility changes", c do
    {:ok, grant} = Volunteers.assign_manager(c.admin, c.group.id, c.admin.user.email)
    attrs = %{title: "Stable replay"}
    {:ok, original} = Tasks.create(c.admin, c.group.id, attrs, "manager-create")
    assert original.accountable_id == c.admin.user.id

    :ok = Volunteers.revoke_manager(c.admin, grant.id)
    assert {:ok, replay} = Tasks.create(c.admin, c.group.id, attrs, "manager-create")
    assert replay.id == original.id
    assert replay.accountable_id == original.accountable_id
    assert replay.revision == original.revision

    {:ok, unassigned} = Tasks.create(c.admin, c.group.id, attrs, "admin-create")
    assert unassigned.accountable_id == nil
    {:ok, _grant} = Volunteers.assign_manager(c.admin, c.group.id, c.admin.user.email)
    assert {:ok, replay} = Tasks.create(c.admin, c.group.id, attrs, "admin-create")
    assert replay.id == unassigned.id
    assert replay.accountable_id == nil
    assert Repo.aggregate(Task, :count) == 2
    assert Repo.aggregate(Event, :count) == 2
  end

  test "fresh scope and eligible assignment checks reject foreign, ordinary and revoked accounts",
       c do
    outsider = user_fixture()
    scope = Scope.for_user(outsider)
    {:ok, _} = Volunteers.assign_manager(c.admin, c.foreign.id, outsider.email)
    {:ok, task} = Tasks.create(c.scope, c.group.id, %{title: "Private"}, "create")
    assert {:error, :unauthorized} = Tasks.list(scope, c.group.id)
    assert {:error, :unauthorized} = Tasks.get(scope, c.group.id, task.id)
    assert {:error, :unauthorized} = Tasks.activity(scope, c.group.id)
    assert {:error, :unauthorized} = Tasks.members(scope, c.group.id)
    assert {:error, :unauthorized} = Tasks.create(scope, c.group.id, %{title: "No"}, "no")

    assert {:error, {:validation, _}} =
             Tasks.create(
               c.scope,
               c.group.id,
               %{title: "No", assignee_id: outsider.id},
               "foreign-assignee"
             )

    assert {:error, {:validation, _}} =
             Tasks.create(
               c.scope,
               c.group.id,
               %{title: "No", assignee_id: c.blair.id, backup_id: c.blair.id},
               "same-backup"
             )

    [grant | _] = c.grants
    :ok = Volunteers.revoke_manager(c.admin, grant.id)
    assert {:error, :unauthorized} = Tasks.list(c.scope, c.group.id)
    assert {:error, :unauthorized} = Tasks.get(c.scope, c.group.id, task.id)

    assert {:error, :unauthorized} =
             Tasks.update(c.scope, c.group.id, task.id, %{title: "No"}, task.revision, "revoked")

    assert Repo.aggregate(Task, :count) == 1
    assert Repo.aggregate(Event, :count) == 1
  end

  test "confirmed approved and admitted members are assignable without gaining task authority",
       c do
    for status <- ["approved", "admitted"] do
      user = user_fixture()

      membership =
        Repo.insert!(%PauseAiCa.Incubators.Membership{
          group_id: c.group.id,
          user_id: user.id,
          display_name: "Synthetic task member",
          status: status,
          role: "member"
        })

      assert {:ok, people} = Tasks.members(c.scope, c.group.id)
      assert Enum.any?(people, &(&1.id == user.id))

      assert {:ok, task} =
               Tasks.create(
                 c.scope,
                 c.group.id,
                 %{title: "Newsletter every two weeks", assignee_id: user.id},
                 "assign-#{status}"
               )

      assert task.assignee_id == user.id
      assert {:error, :unauthorized} = Tasks.list(Scope.for_user(user), c.group.id)

      assert {:error, :unauthorized} =
               Tasks.create(
                 Scope.for_user(user),
                 c.group.id,
                 %{title: "Forbidden"},
                 "member-cannot-create-#{status}"
               )

      refute Repo.get_by(PauseAiCa.Volunteers.Manager, group_id: c.group.id, user_id: user.id)

      membership |> change(status: "removed") |> Repo.update!()
      assert {:ok, remaining} = Tasks.members(c.scope, c.group.id)
      refute Enum.any?(remaining, &(&1.id == user.id))

      assert {:error, {:validation, _}} =
               Tasks.create(
                 c.scope,
                 c.group.id,
                 %{title: "Stale assignment", assignee_id: user.id},
                 "revoked-#{status}"
               )
    end
  end

  test "suspended pending foreign and unconfirmed members remain ineligible", c do
    ids =
      for {status, group_id, confirmed?} <- [
            {"suspended", c.group.id, true},
            {"pending", c.group.id, true},
            {"approved", c.foreign.id, true},
            {"approved", c.group.id, false}
          ] do
        user = user_fixture()
        unless confirmed?, do: user |> change(confirmed_at: nil) |> Repo.update!()

        Repo.insert!(%PauseAiCa.Incubators.Membership{
          group_id: group_id,
          user_id: user.id,
          display_name: "Synthetic excluded member",
          status: status,
          role: "member"
        })

        user.id
      end

    assert {:ok, eligible} = Tasks.members(c.scope, c.group.id)
    assert Enum.all?(ids, fn id -> not Enum.any?(eligible, &(&1.id == id)) end)

    for id <- ids do
      assert {:error, {:validation, _}} =
               Tasks.create(
                 c.scope,
                 c.group.id,
                 %{title: "Ineligible assignment", assignee_id: id},
                 "excluded-#{id}"
               )
    end
  end

  test "cycles, self dependencies and cross-group prerequisites leave no partial changes", c do
    {:ok, a} = Tasks.create(c.scope, c.group.id, %{title: "A"}, "a")
    {:ok, b} = Tasks.create(c.scope, c.group.id, %{title: "B", prerequisite_ids: [a.id]}, "b")
    {:ok, foreign} = Tasks.create(c.admin, c.foreign.id, %{title: "Foreign"}, "foreign")

    for {key, ids} <- [{"self", [a.id]}, {"cycle", [b.id]}, {"foreign", [foreign.id]}] do
      assert {:error, _} =
               Tasks.update(c.scope, c.group.id, a.id, %{prerequisite_ids: ids}, a.revision, key)
    end

    assert Repo.aggregate(Dependency, :count) == 1
    {:ok, persisted} = Tasks.get(c.scope, c.group.id, a.id)
    assert persisted.prerequisite_ids == []
    assert persisted.revision == a.revision
  end

  test "two database transactions cannot commit opposite prerequisite links" do
    {scope, group, a, b} =
      unboxed(fn ->
        user = user_fixture() |> change(superadmin: true) |> Repo.update!()
        scope = Scope.for_user(user)

        {:ok, group} =
          Volunteers.create_group(scope, %{name: "Concurrent #{Ecto.UUID.generate()}"})

        {:ok, _} = Volunteers.assign_manager(scope, group.id, user.email)
        {:ok, a} = Tasks.create(scope, group.id, %{title: "Concurrent A"}, "a")
        {:ok, b} = Tasks.create(scope, group.id, %{title: "Concurrent B"}, "b")
        {scope, group, a, b}
      end)

    try do
      jobs =
        for {task, prerequisite} <- [{a, b}, {b, a}] do
          Elixir.Task.async(fn ->
            unboxed(fn ->
              Tasks.update(
                scope,
                group.id,
                task.id,
                %{prerequisite_ids: [prerequisite.id]},
                task.revision,
                "link-#{task.id}"
              )
            end)
          end)
        end

      results = Enum.map(jobs, &Elixir.Task.await(&1, 10_000))
      assert Enum.count(results, &match?({:ok, _}, &1)) == 1

      assert Enum.count(
               results,
               &match?({:error, {:validation, %{prerequisite_ids: :cycle}}}, &1)
             ) == 1

      assert unboxed(fn ->
               Repo.aggregate(from(d in Dependency, where: d.group_id == ^group.id), :count)
             end) == 1
    after
      unboxed(fn ->
        Repo.delete_all(from e in Event, where: e.group_id == ^group.id)
        Repo.delete_all(from d in Dependency, where: d.group_id == ^group.id)
        Repo.delete_all(from t in Task, where: t.group_id == ^group.id)
        Repo.delete_all(from m in PauseAiCa.Volunteers.Manager, where: m.group_id == ^group.id)
        Repo.delete_all(from g in PauseAiCa.Volunteers.Group, where: g.id == ^group.id)

        Repo.delete_all(
          from t in PauseAiCa.Accounts.UserToken, where: t.user_id == ^scope.user.id
        )

        Repo.delete_all(from u in PauseAiCa.Accounts.User, where: u.id == ^scope.user.id)
      end)
    end
  end

  defp unboxed(fun), do: Ecto.Adapters.SQL.Sandbox.unboxed_run(Repo, fun)

  test "shared tasks survive reload and only one manager can claim a step", c do
    {:ok, task} = Tasks.create(c.scope, c.group.id, %{title: "Toronto homepage"}, "new")

    work = fn scope, rev, key, attrs ->
      Tasks.work(scope, c.group.id, task.id, rev, key, attrs)
    end

    assert {:error, :invalid_member} =
             work.(c.scope, 1, "invalid", %{
               "action" => "add_person",
               "person" => user_fixture().id
             })

    assert {:ok, _} =
             work.(c.scope, 1, "add", %{"action" => "add_person", "person" => c.blair.id})

    assert {:ok, _} = work.(c.scope, 2, "team", %{"action" => "team", "team" => "website"})
    params = %{"action" => "add_step", "title" => "Check links", "owner" => "team"}
    assert {:ok, _} = work.(c.scope, 3, "step", params)
    assert {:ok, _} = work.(c.scope, 3, "step", params)

    assert {:error, :command_conflict} =
             work.(c.scope, 3, "step", Map.put(params, "title", "Changed"))

    assert {:ok, saved} = Tasks.get(c.scope, c.group.id, task.id)
    assert saved.work["people"] == [c.blair.id]
    assert [%{"id" => id, "owner" => "team"}] = saved.work["steps"]

    assert {:error, :unfinished_steps} =
             Tasks.update(c.scope, c.group.id, task.id, %{status: "done"}, 4, "early")

    claim = %{"action" => "claim", "step" => id}
    assert {:ok, _} = work.(Scope.for_user(c.blair), 4, "claim", claim)
    assert {:error, :stale} = work.(c.scope, 4, "late", claim)
    assert {:error, :unavailable_step} = work.(c.scope, 5, "again", claim)
    assert {:ok, result} = work.(c.scope, 5, "finish", %{"action" => "complete", "step" => id})
    assert hd(result.work["steps"])["owner"] == c.blair.id
    assert {:ok, done} = Tasks.update(c.scope, c.group.id, task.id, %{status: "done"}, 6, "done")
    assert done.work == result.work
    assert {:error, :closed} = work.(c.scope, 7, "reopen", %{"action" => "reopen", "step" => id})
    assert {:error, :unauthorized} = work.(Scope.for_user(user_fixture()), 7, "intrude", params)
    assert {:error, :not_found} = Tasks.work(c.admin, c.foreign.id, task.id, 7, "cross", params)
    assert {:ok, events} = Tasks.activity(c.scope, c.group.id, task.id)
    assert length(events) == 7
  end

  test "collaborators and step owners see only their work, and lose it after removal", c do
    user = user_fixture()
    member = Scope.for_user(user)

    membership =
      Repo.insert!(%PauseAiCa.Incubators.Membership{
        group_id: c.group.id,
        user_id: user.id,
        display_name: "Editor",
        status: "approved"
      })

    {:ok, task} = Tasks.create(c.scope, c.group.id, %{title: "Homepage"}, "create")

    change = fn rev, attrs ->
      Tasks.work(c.scope, c.group.id, task.id, rev, "change-#{rev}", attrs)
    end

    {:ok, _} = change.(1, %{"action" => "add_person", "person" => user.id})
    assert %{tasks: [%{title: "Homepage", steps: []}]} = Volunteers.my_group_work(member)
    {:ok, _} = change.(2, %{"action" => "remove_person", "person" => user.id})
    assert %{tasks: []} = Volunteers.my_group_work(member)

    {:ok, _} =
      change.(3, %{"action" => "add_step", "title" => "Check mobile", "owner" => user.id})

    {:ok, _} =
      change.(4, %{"action" => "add_step", "title" => "Check desktop", "owner" => c.blair.id})

    assert %{tasks: [%{steps: [%{"title" => "Check mobile", "done" => false}]}]} =
             Volunteers.my_group_work(member)

    assert {:error, :unauthorized} =
             Tasks.work(member, c.group.id, task.id, 5, "forbidden", %{
               "action" => "comment",
               "body" => "Test"
             })

    membership |> Ecto.Changeset.change(status: "removed") |> Repo.update!()
    assert %{tasks: []} = Volunteers.my_group_work(member)

    assert {:error, :invalid_member} =
             change.(5, %{"action" => "add_person", "person" => user.id})
  end

  test "only the accountable owner approves help and completion closes the request", c do
    {:ok, task} =
      Tasks.create(
        c.scope,
        c.group.id,
        %{title: "Review a page", accountable_id: c.alex.id},
        "create"
      )

    {:ok, task} =
      Tasks.work(c.scope, c.group.id, task.id, 1, "step", %{
        "action" => "add_step",
        "owner" => c.blair.id,
        "title" => "Check mobile"
      })

    id = hd(task.work["steps"])["id"]

    update = fn user, rev, action ->
      Tasks.work(Scope.for_user(user), c.group.id, task.id, rev, action, %{
        "action" => action,
        "step" => id
      })
    end

    assert {:ok, _} = update.(c.blair, 2, "request_help")
    assert {:error, :unavailable_step} = update.(c.blair, 3, "approve_help")
    assert {:ok, approved} = update.(c.alex, 3, "approve_help")
    assert hd(approved.work["steps"])["help"]["state"] == "approved"
    assert {:ok, finished} = update.(c.blair, 4, "complete")
    refute hd(finished.work["steps"])["help"]
    :ok = Volunteers.revoke_manager(c.admin, hd(c.grants).id)
    assert {:error, :unauthorized} = update.(c.alex, 5, "reopen")
  end

  test "simultaneous claims commit exactly one attributed winner" do
    {group, users, task} =
      unboxed(fn ->
        admin = user_fixture() |> change(superadmin: true) |> Repo.update!()
        scope = Scope.for_user(admin)
        users = [admin, user_fixture()]
        {:ok, group} = Volunteers.create_group(scope, %{name: "Race #{Ecto.UUID.generate()}"})
        for user <- users, do: {:ok, _} = Volunteers.assign_manager(scope, group.id, user.email)
        {:ok, task} = Tasks.create(scope, group.id, %{title: "Shared queue"}, "create")

        {:ok, task} =
          Tasks.work(scope, group.id, task.id, 1, "step", %{
            "action" => "add_step",
            "title" => "Claim me",
            "owner" => "team"
          })

        {group, users, task}
      end)

    ids = Enum.map(users, & &1.id)

    try do
      step = hd(task.work["steps"])["id"]

      jobs =
        for user <- users do
          Elixir.Task.async(fn ->
            unboxed(fn ->
              Tasks.work(Scope.for_user(user), group.id, task.id, task.revision, "claim", %{
                "action" => "claim",
                "step" => step
              })
            end)
          end)
        end

      results = Enum.map(jobs, &Elixir.Task.await(&1, 10000))
      assert Enum.count(results, &match?({:ok, _}, &1)) == 1
      assert {:error, :stale} in results

      unboxed(fn ->
        winner = Repo.get_by!(Event, task_id: task.id, action: "claim").actor_id
        assert winner in ids
        assert hd(Repo.get!(Task, task.id).work["steps"])["owner"] == winner
      end)
    after
      unboxed(fn ->
        Repo.delete_all(from e in Event, where: e.group_id == ^group.id)
        Repo.delete_all(from t in Task, where: t.group_id == ^group.id)
        Repo.delete_all(from m in PauseAiCa.Volunteers.Manager, where: m.group_id == ^group.id)
        Repo.delete_all(from g in PauseAiCa.Volunteers.Group, where: g.id == ^group.id)
        Repo.delete_all(from t in PauseAiCa.Accounts.UserToken, where: t.user_id in ^ids)
        Repo.delete_all(from u in PauseAiCa.Accounts.User, where: u.id in ^ids)
      end)
    end
  end
end
