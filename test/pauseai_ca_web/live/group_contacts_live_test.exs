defmodule PauseAiCaWeb.GroupContactsLiveTest do
  use PauseAiCaWeb.ConnCase, async: true
  import Phoenix.LiveViewTest
  import PauseAiCa.AccountsFixtures
  alias PauseAiCa.{CRM, Participation, Repo, Volunteers}
  alias PauseAiCa.Accounts.Scope
  alias PauseAiCa.CRM.{GroupContacts, GroupNote}
  alias PauseAiCa.Participation.Request
  alias PauseAiCa.Accounts.AccessGrant
  alias PauseAiCa.Incubators.Membership

  setup do
    admin =
      user_fixture()
      |> Ecto.Changeset.change(superadmin: true)
      |> Repo.update!()
      |> Scope.for_user()

    manager = Scope.for_user(user_fixture())
    {:ok, group} = Volunteers.create_group(admin, %{name: "Toronto"})
    {:ok, other} = Volunteers.create_group(admin, %{name: "Montréal"})
    {:ok, grant} = Volunteers.assign_manager(admin, group.id, manager.user.email)
    %{admin: admin, manager: manager, group: group.id, other: other.id, grant: grant}
  end

  defp request(group, name, email, attrs \\ %{}) do
    now = DateTime.utc_now()

    Repo.insert!(
      struct!(
        %Request{
          name: name,
          email: email,
          state: "confirmed",
          local_kind: "waitlist",
          city: "Toronto",
          locale: "en",
          context: if(group, do: %{"incubator_group_id" => group}, else: %{}),
          confirmed_at: now,
          expires_at: DateTime.add(now, 86400),
          withdrawal_hash: :crypto.strong_rand_bytes(32)
        },
        attrs
      )
    )
  end

  test "same volunteer, separate notes and server-side searches, withdrawal and revoked stale form",
       %{conn: conn, manager: s, group: g, other: h, admin: a, grant: grant} do
    r = request(g, "Sam", "sam@example.org")
    other = request(h, "Sam", "sam@example.org")
    request(h, "Private", "private@example.org")
    request(g, "Pending", "pending@example.org", %{state: "pending"})
    request(g, "Finished", "finished@example.org", %{onboarding_status: "onboarded"})
    request(nil, "Unassigned", "unassigned@example.org")
    assert {:error, :unauthorized} = GroupContacts.page(s, h, "", 1)
    assert {:error, :unauthorized} = GroupContacts.add_note(s, g, other.id, "cross-group")
    assert {:ok, %{total: 0}} = GroupContacts.page(s, g, "Private", 1)
    assert {:ok, %{total: 1, entries: [%{email: nil}]}} = GroupContacts.page(s, g, "", 1)
    assert {:ok, _} = GroupContacts.add_note(a, h, other.id, "Private")
    conn = log_in_user(conn, s.user)
    {:ok, view, _} = live(conn, "/manage/groups?group=#{g}&tab=contacts")
    assert has_element?(view, "#contact-#{r.id}", "Sam")
    refute render(view) =~ "Private"
    view |> element("#claim-#{r.id}") |> render_click()
    assert Repo.reload!(r).followup_owner_id == s.user.id
    assert has_element?(view, "#contact-#{r.id} a", "sam@example.org")
    view |> form("#contact-note-#{r.id}-0", %{"group_note" => "Thursday"}) |> render_submit()
    assert has_element?(view, "#contact-#{r.id}", "Thursday")
    assert Repo.get_by!(GroupNote, request_id: r.id).author_id == s.user.id

    assert {:ok, %{entries: [%{notes: [%{body: "Private"}]}]}} =
             GroupContacts.page(a, h, "sAm", 1)

    Repo.update!(Ecto.Changeset.change(r, withdrawn_at: DateTime.utc_now()))
    assert {:error, :unauthorized} = GroupContacts.add_note(s, g, r.id, "late")
    assert {:ok, %{total: 0}} = GroupContacts.page(s, g, "", 1)
    :ok = Volunteers.revoke_manager(a, grant.id)
    view |> form("#contact-note-#{r.id}-1", %{"group_note" => "no"}) |> render_submit()
    refute has_element?(view, "#group-panel-contacts")
    assert Repo.aggregate(GroupNote, :count) == 2
    assert {:error, :unauthorized} = GroupContacts.page(s, g, "", 1)
  end

  test "active members only, one card for the same request, no global CRM details", %{
    group: g,
    manager: s,
    admin: a
  } do
    u = user_fixture()

    m =
      Repo.insert!(%Membership{
        group_id: g,
        user_id: u.id,
        display_name: "Jo Roy",
        status: "admitted",
        conduct_at: DateTime.utc_now()
      })

    assert {:ok, n} = GroupContacts.add_note(s, g, m.id, "Workshops")

    assert {:ok, %{entries: [%{name: "Jo Roy", notes: [%{id: id}]}]}} =
             GroupContacts.page(s, g, "Roy", 1)

    assert n.id == id
    r = request(g, "Jo", u.email)
    assert {:ok, %{total: 1, entries: [%{id: key, email: nil}]}} = GroupContacts.page(s, g, "", 1)
    assert key == r.id
    assert {:ok, record} = CRM.create(a, %{name: "Private name", email: u.email})
    assert {:error, _} = CRM.get(s, record.person.id)
    assert {:ok, %{total: 0}} = GroupContacts.page(s, g, "Private", 1)
    assert {:ok, _} = CRM.archive(a, record, true)
    assert {:ok, %{total: 0}} = GroupContacts.page(s, g, "", 1)
    Repo.update!(Ecto.Changeset.change(m, external_removal_pending: true))
    assert {:error, :unauthorized} = GroupContacts.add_note(s, g, m.id, "removed")
  end

  test "coordinator can claim across groups without granting membership or exposing notes", %{
    conn: conn,
    group: g,
    admin: a,
    manager: s
  } do
    user = user_fixture()
    coord = Scope.for_user(user)
    r = request(g, "Sam", "sam@example.org")
    request(g, "Closed", "closed@example.org", %{onboarding_status: "closed"})
    request(nil, "Unassigned", "waiting@example.org")

    assert {:error, :unauthorized} =
             AccessGrant.set(s, user.id, :volunteer_follow_up, :organization, true)

    {:ok, admin_view, _} =
      live(log_in_user(conn, a.user), "/manage/accounts/#{user.id}?locale=en")

    assert has_element?(
             admin_view,
             "#account-access #role-volunteer_follow_up-organization",
             "Grant"
           )

    admin_view |> element("#role-volunteer_follow_up-organization") |> render_click()

    assert has_element?(
             admin_view,
             "#account-roles #role-volunteer_follow_up-organization",
             "Revoke"
           )

    assert has_element?(admin_view, "#account-roles", "All open requests in Canada")
    assert AccessGrant.granted?(coord, :volunteer_follow_up, :organization)
    refute Volunteers.allowed?(coord)
    assert {:ok, %{total: 2}} = Participation.local_requests(coord)
    assert {:error, :unauthorized} = GroupContacts.page(coord, g, "", 1)
    assert {:error, :unauthorized} = GroupContacts.add_note(coord, g, r.id, "no")
    {:ok, view, _} = live(log_in_user(conn, user), "/manage/local-interest?locale=en")
    assert has_element?(view, "#local-request-#{r.id}", "Toronto")
    refute render(view) =~ "sam@example.org"
    refute render(view) =~ "closed@example.org"
    view |> element("#local-request-#{r.id} button", "I’ll follow up") |> render_click()
    assert has_element?(view, "#local-request-#{r.id} a", "Email the volunteer")
    assert {:error, :already_claimed} = Participation.claim(s, r.id, g)
    assert {:ok, _} = Participation.transition(coord, r.id, g, :met)

    assert {:error, :unauthorized} =
             Participation.transition(coord, r.id, g, :onboard, membership: true)

    assert {:error, :unauthorized} =
             Participation.transition(coord, r.id, g, :onboard, invite: true)

    assert {:ok, _} = Participation.transition(coord, r.id, g, :onboard)
    assert {:ok, %{total: 1}} = Participation.local_requests(coord)
    admin_view |> element("#role-volunteer_follow_up-organization") |> render_click()
    refute AccessGrant.granted?(coord, :volunteer_follow_up, :organization)
    assert {:error, :unauthorized} = Participation.local_requests(coord)
    send(view.pid, :refresh_queue)
    refute has_element?(view, "#local-request-queue")
  end

  test "admitting a confirmed volunteer keeps the note on that membership", %{
    group: g,
    manager: s
  } do
    u = user_fixture()
    r = request(g, "Jay", u.email)
    assert {:ok, n} = GroupContacts.add_note(s, g, r.id, "Welcome call")
    assert {:ok, _} = Participation.claim(s, r.id, g)
    assert {:ok, _} = Participation.transition(s, r.id, g, :met)
    assert {:ok, _} = Participation.transition(s, r.id, g, :onboard, membership: true)

    assert {:ok, %{entries: [%{request_id: nil, membership_id: mid, notes: [%{id: id}]}]}} =
             GroupContacts.page(s, g, "", 1)

    assert id == n.id
    assert Repo.reload!(n).membership_id == mid
  end

  test "suppression hides mail links, search and pagination cannot widen group scope", %{
    group: g,
    other: h,
    manager: s
  } do
    for i <- 1..26, do: request(g, "Contact #{i}", "contact#{i}@example.org")
    request(h, "Contact outside", "outside@example.org")
    assert {:ok, %{total: 26, pages: 2, entries: [_]}} = GroupContacts.page(s, g, "Contact", 2)
    r = request(g, "Blocked", "blocked@example.org")

    Repo.insert!(%PauseAiCa.ContactMigration.Contact{
      email: r.email,
      source: "manual",
      classification: "do_not_contact"
    })

    assert {:ok, _} = Participation.claim(s, r.id, g)
    assert {:ok, %{total: 1, entries: [%{email: nil}]}} = GroupContacts.page(s, g, "Blocked", 1)
    assert {:error, :invalid_note} = GroupContacts.add_note(s, g, r.id, "  ")

    assert {:error, :invalid_note} =
             GroupContacts.add_note(s, g, r.id, String.duplicate("a", 2001))
  end

  test "National is a regular group. Revoking a nationwide grant releases pending claims", %{
    admin: a,
    group: g
  } do
    user = user_fixture()
    s = Scope.for_user(user)
    {:ok, national} = Volunteers.create_group(a, %{name: "National"})
    {:ok, _} = Volunteers.assign_manager(a, national.id, user.email)
    r = request(g, "Casey", "casey@example.org")
    assert {:ok, %{total: 0}} = Participation.local_requests(s)
    assert {:ok, true} = AccessGrant.set(a, user.id, :volunteer_follow_up, :organization, true)
    assert {:ok, _} = Participation.claim(s, r.id, g)
    assert %{waiting: 0, total: 1} = Participation.queue_counts(a, g)
    assert {:error, :unauthorized} = GroupContacts.page(s, g, "", 1)
    assert {:ok, false} = AccessGrant.set(a, user.id, :volunteer_follow_up, :organization, false)
    assert %{waiting: 1, total: 1} = Participation.queue_counts(a, g)
    assert {:error, :unauthorized} = Participation.transition(s, r.id, g, :met)
    assert {:ok, _} = Participation.claim(a, r.id, g)
  end
end
