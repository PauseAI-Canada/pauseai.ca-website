defmodule PauseAiCaWeb.SlackTasksTest do
  use PauseAiCaWeb.ConnCase, async: false
  import PauseAiCa.AccountsFixtures
  alias PauseAiCa.{SlackFixtures, Repo, Volunteers, Tasks}
  alias PauseAiCa.Accounts.Scope

  setup do
    saved = SlackFixtures.configure!()
    on_exit(fn -> SlackFixtures.restore!(saved) end)

    admin =
      user_fixture()
      |> Ecto.Changeset.change(superadmin: true)
      |> Repo.update!()
      |> Scope.for_user()

    {:ok, group} = Volunteers.create_group(admin, %{name: "Toronto"})
    user = user_fixture()
    scope = Scope.for_user(user)
    {:ok, grant} = Volunteers.assign_manager(admin, group.id, user.email)
    config = Application.fetch_env!(:pauseai_ca, :slack)

    Application.put_env(
      :pauseai_ca,
      :slack,
      Map.put(config, :channel_audiences, %{"C1" => %{"group_id" => group.id}})
    )

    SlackFixtures.connect!(scope)
    %{scope: scope, group: group, admin: admin, grant: grant}
  end

  defp send_command(text, trigger, params \\ %{}, age \\ 0) do
    raw =
      Map.merge(
        %{
          "command" => "/pai",
          "team_id" => "T1",
          "api_app_id" => "A1",
          "channel_id" => "C1",
          "user_id" => "U1",
          "trigger_id" => trigger,
          "text" => text
        },
        params
      )
      |> URI.encode_query()

    ts = Integer.to_string(System.system_time(:second) - age)

    sig =
      "v0=" <>
        Base.encode16(:crypto.mac(:hmac, :sha256, "synthetic-signing", "v0:#{ts}:#{raw}"),
          case: :lower
        )

    build_conn()
    |> put_req_header("content-type", "application/x-www-form-urlencoded")
    |> put_req_header("x-slack-request-timestamp", ts)
    |> put_req_header("x-slack-signature", sig)
    |> post("/integrations/slack/tasks", raw)
  end

  test "private commands create once, list and finish a real task step", c do
    for _ <- 1..2 do
      assert %{"response_type" => "ephemeral", "text" => "Created" <> _} =
               json_response(send_command("add Fix links", "one"), 200)
    end

    {:ok, [task]} = Tasks.list(c.scope, c.group.id)
    assert task.title == "Fix links"
    assert task.assignee_id == c.scope.user.id

    {:ok, _} =
      Tasks.work(c.scope, c.group.id, task.id, 1, "new-step", %{
        "action" => "add_step",
        "title" => "Review links",
        "owner" => c.scope.user.id
      })

    %{"response_type" => "ephemeral", "text" => reply} =
      json_response(send_command("mine", "two"), 200)

    assert reply =~ "Fix links"
    [_, code] = Regex.run(~r{/pai done ([a-f0-9-]+ [a-f0-9-]+ [0-9]+)}, reply)

    for _ <- 1..2 do
      assert json_response(send_command("done " <> code, "three"), 200)["text"] =~ "Completed"
    end

    {:ok, saved} = Tasks.get(c.scope, c.group.id, task.id)
    assert saved.revision == 3
    assert hd(saved.work["steps"])["done"]
    assert :ok = Volunteers.revoke_manager(c.admin, c.grant.id)
    refute json_response(send_command("mine", "four"), 200)["text"] =~ "Fix links"
  end

  test "rejects stale signatures, wrong workspace, channels, unlinked and revoked users", c do
    assert send_command("mine", "expired", %{}, 3600).status == 403

    for params <- [
          %{"team_id" => "other"},
          %{"channel_id" => "C2"},
          %{"api_app_id" => "other"},
          %{"user_id" => "U2"}
        ] do
      assert json_response(send_command("add Private", "untrusted", params), 200)["text"] =~
               "unavailable"
    end

    Application.put_env(:pauseai_ca, :slack_test_revoked, true)
    assert json_response(send_command("add Private", "revoked"), 200)["text"] =~ "unavailable"
    assert {:ok, []} = Tasks.list(c.scope, c.group.id)
  end
end
