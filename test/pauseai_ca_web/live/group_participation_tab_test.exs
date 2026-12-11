defmodule PauseAiCaWeb.GroupParticipationTabTest do
  use PauseAiCaWeb.ConnCase, async: false
  import Phoenix.LiveViewTest
  import PauseAiCa.AccountsFixtures
  alias PauseAiCa.{Repo, Volunteers}
  alias PauseAiCa.Accounts.Scope
  alias PauseAiCa.Participation.Request

  test "group tab counts ignore filters, track claims and refresh, and enforce selected group", %{
    conn: conn
  } do
    admin =
      user_fixture()
      |> Ecto.Changeset.change(superadmin: true)
      |> Repo.update!()
      |> Scope.for_user()

    manager = user_fixture()
    {:ok, toronto} = Volunteers.create_group(admin, %{name: "Toronto"})
    {:ok, ottawa} = Volunteers.create_group(admin, %{name: "Ottawa"})
    {:ok, grant} = Volunteers.assign_manager(admin, toronto.id, manager.email)
    {:ok, _} = Volunteers.assign_manager(admin, ottawa.id, manager.email)
    rows = for n <- 1..26, do: request(toronto.id, n)
    elsewhere = request(ottawa.id, 27)

    tab = "#group-tab-local-participation"
    {:ok, view, _} = live(log_in_user(conn, manager), "/manage/groups?group=#{toronto.id}")
    assert has_element?(view, tab, "(26/26)")
    refute has_element?(view, "#local-request-queue")
    render_click(element(view, tab))
    refute has_element?(view, "#interest-group")
    assert has_element?(view, "#local-request-queue")
    refute has_element?(view, "#local-request-#{elsewhere.id}")

    render_click(element(view, "#group-panel-local-participation a", "Next"))
    assert has_element?(view, "#local-request-#{hd(rows).id}")

    render_click(
      element(view, "#local-request-#{hd(rows).id} button[phx-click=claim-local-interest]")
    )

    assert has_element?(view, tab, "(25/26)")
    assert Repo.get!(Request, hd(rows).id).followup_owner_id == manager.id

    render_change(view, "filter-local-interest", %{"group" => ottawa.id, "followup" => "mine"})
    assert has_element?(view, tab, "(25/26)")
    assert has_element?(view, "#local-request-#{hd(rows).id}")
    refute has_element?(view, "#local-request-#{elsewhere.id}")

    render_click(view, "claim-local-interest", %{"id" => elsewhere.id})
    assert Repo.get!(Request, elsewhere.id).followup_owner_id == nil
    Repo.delete!(elsewhere)
    render_change(view, "group", %{"group" => ottawa.id})
    assert has_element?(view, tab <> "[aria-selected=true]", "(0/0)")
    request(ottawa.id, 28)
    send(view.pid, :refresh_access)
    assert has_element?(view, tab, "(1/1)")

    render_change(view, "group", %{"group" => toronto.id})
    :ok = Volunteers.revoke_manager(admin, grant.id)
    send(view.pid, :refresh_access)
    refute has_element?(view, "#local-request-queue")
    refute has_element?(view, tab)
  end

  defp request(group_id, index) do
    now = DateTime.utc_now()

    Repo.insert!(%Request{
      email: "participant-#{index}@example.org",
      state: "confirmed",
      local_kind: "waitlist",
      context: %{"incubator_group_id" => group_id},
      confirmed_at: DateTime.add(now, index),
      expires_at: DateTime.add(now, 86400),
      withdrawal_hash: :crypto.hash(:sha256, to_string(index))
    })
  end
end
