if System.get_env("ATDD") == "true" do
  defmodule PauseAiCaWeb.Atdd.GroupContactsTest do
    use AcceptanceHarness.Playwright.Case, async: false

    import PauseAiCaWeb.GroupContactJourney
    alias PauseAiCa.{Participation, Repo, Volunteers}
    alias PauseAiCa.Accounts.Scope
    alias PauseAiCa.CRM.GroupContacts
    alias PauseAiCaWeb.AtddEvidence
    alias PhoenixTest.Playwright, as: Browser
    alias PauseAiCa.CRM.GroupNote
    alias PauseAiCa.Incubators.Membership
    @moduletag :atdd
    @assistant_summary "In Manage → Groups, select a group and open Contacts. Search by name across members and open requests. Choose Claim follow-up to take responsibility. Only use the email link if it appears. Use Group note and Save note for information other managers of this group and superadmins need. Notes stay with the group when the volunteer joins. Claiming a request does not admit anyone."
    @scenarios (for {locale, language, device} <- [
                      {"en", "English", "Desktop"},
                      {"fr", "French", "Phone"}
                    ] do
                  %{
                    id: "CRM-GROUP-MANAGER-01-#{locale}",
                    title: "Follow up with a group contact · #{language}",
                    tags: ["participation", "management", "incubators"],
                    roles: ["Group manager"],
                    language: language,
                    device: device,
                    source_file: __ENV__.file
                  }
                end)

    setup_all do
      AtddEvidence.reset!("CRM-GROUP-MANAGER-01 · Follow up with a group contact", @scenarios, %{
        browser: "Chromium",
        viewport: "Desktop and phone"
      })

      on_exit(fn -> AtddEvidence.finalize!() end)
      :ok
    end

    for {locale, width} <- [{"en", 1280}, {"fr", 390}] do
      @tag screenshot: true
      @tag browser_context_opts: [viewport: %{width: width, height: 850}]
      test "CRM-GROUP-MANAGER-01 Follow up with a group contact in #{locale}", c do
        locale = unquote(locale)
        id = "CRM-GROUP-MANAGER-01-#{locale}"
        Ecto.Adapters.SQL.Sandbox.mode(Repo, {:shared, self()})

        admin = Scope.for_user(actor("Robin", true))
        tor = actor("Alex Roy")
        mtl = actor("Camille Roy")
        sam = actor("Sam Lee")
        {:ok, g} = Volunteers.create_group(admin, %{name: "Toronto"})
        {:ok, h} = Volunteers.create_group(admin, %{name: "Montréal"})
        {:ok, grant} = Volunteers.assign_manager(admin, g.id, tor.email)
        {:ok, _} = Volunteers.assign_manager(admin, h.id, mtl.email)
        r = request(g, sam.name, sam.email, locale)
        other = request(h, sam.name, sam.email, locale)
        {:ok, _} = GroupContacts.add_note(Scope.for_user(mtl), h.id, other.id, "Montréal only")
        request(g, "Pending", "pending@example.org", locale, state: "pending")
        blocked = request(g, "Jo Lee", "blocked@example.org", locale)

        Repo.insert!(%PauseAiCa.ContactMigration.Contact{
          email: blocked.email,
          source: "manual",
          classification: "do_not_contact"
        })

        jo = actor("Jo Lee")

        Repo.insert!(%Membership{
          group_id: g.id,
          user_id: jo.id,
          display_name: jo.name,
          status: "admitted",
          conduct_at: DateTime.utc_now()
        })

        request(g, jo.name, jo.email, locale)
        token = Ecto.UUID.generate()
        late = request(g, "Lee Park", "late@example.org", locale, token: token)
        path = "/manage/groups?group=#{g.id}&locale=#{locale}&tab=contacts"
        row = "#contact-#{r.id}"
        note = tr(locale, "Group note")
        text = if locale == "fr", do: "Appeler jeudi.", else: "Call on Thursday."

        v =
          login(c.conn, tor)
          |> visit(path)
          |> assert_has("[data-phx-main].phx-connected")
          |> assert_has("#group-panel-contacts article", count: 4)
          |> refute_has("#group-panel-contacts", text: "Pending")
          |> Browser.click("#claim-#{blocked.id}")
          |> assert_has("#contact-#{blocked.id}", text: tor.name)
          |> refute_has("#contact-#{blocked.id} a[href^=mailto]")
          |> fill_in(tr(locale, "Search by name"), with: "Sam")
          |> Browser.click("#group-contact-search button:first-of-type")
          |> assert_has("#group-panel-contacts article", count: 1)
          |> assert_has("#group-panel-contacts [role=status]", text: "1 contact")
          |> assert_has(row, text: sam.name)
          |> refute_has(row, text: "Montréal only")
          |> capture(
            id,
            1,
            "Search Toronto by name",
            "One volunteer matches. The Montréal note stays private."
          )
          |> Browser.click("#claim-#{r.id}")
          |> assert_has(row, text: tor.name)
          |> assert_has(row <> " a[href^=mailto]", text: sam.email)
          |> fill_in("#note-text-#{r.id}", note, with: text)
          |> Browser.click("#save-#{r.id}")
          |> assert_has(row, text: text)
          |> Browser.reload_page()
          |> assert_has(row, text: text)

        assert Repo.reload!(r).followup_owner_id == tor.id
        n = Repo.get_by!(GroupNote, request_id: r.id)
        assert n.author_id == tor.id and n.body == text
        queue = "#local-request-#{r.id}"

        v =
          v
          |> assert_has("#note-#{n.id}", text: tor.name)
          |> assert_has("#group-note-time-#{n.id}")
          |> capture(
            id,
            2,
            "Claim and save a group note",
            "The owner, note, author and time survive reload.",
            %{"assistant_summary" => @assistant_summary}
          )
          |> Browser.click("#group-tab-local-participation")
          |> assert_has(queue, text: tor.name)
          |> Browser.click(queue <> " [phx-value-action=met]")
          |> select_value("#onboarding-completion-#{r.id}", "membership")
          |> Browser.click("#complete-onboarding-#{r.id} button")
          |> assert_has(queue <> " [data-onboarding-membership=member]")
          |> Browser.click("#group-tab-contacts")
          |> assert_has("#note-#{n.id}", text: text)

        assert Repo.reload!(n).membership_id ==
                 Repo.get_by!(Membership, group_id: g.id, user_id: sam.id).id

        v =
          v
          |> switch_browser_identity(&login(&1, mtl))
          |> visit("/manage/groups?group=#{h.id}&locale=#{locale}&tab=contacts")
          |> assert_has("#contact-#{other.id}", text: "Montréal only")
          |> refute_has("#group-panel-contacts", text: text)
          |> capture(
            id,
            3,
            "Open Montréal as its manager",
            "Only the Montréal note appears for the same volunteer."
          )
          |> switch_browser_identity(&login(&1, tor))
          |> visit(path)
          |> assert_has("#contact-#{late.id}")

        assert {:ok, _} = Participation.withdraw(token)

        v =
          v
          |> Browser.reload_page()
          # Text typed before the page connects is replaced by the connected page.
          |> assert_has("[data-phx-main].phx-connected")
          |> assert_has("#note-#{n.id}")
          |> refute_has("#contact-#{late.id}")
          |> fill_in("#note-text-#{blocked.id}", note, with: "Stale")

        :ok = Volunteers.revoke_manager(admin, grant.id)
        assert {:error, :unauthorized} = GroupContacts.page(Scope.for_user(tor), g.id, "Sam", 1)

        v
        |> Browser.click("#save-#{blocked.id}")
        |> refute_has("#group-panel-contacts")
        |> visit(path)
        |> assert_has("[data-phx-main].phx-connected")
        |> refute_has("#group-panel-contacts")
        |> refute_has("#group-tab-contacts")
        |> capture(
          id,
          4,
          "Reopen the saved link after revocation",
          "No group contacts or counts remain. A stale note was rejected."
        )

        assert Repo.aggregate(GroupNote, :count) == 2
        AtddEvidence.mark_scenario_success!(Enum.find(@scenarios, &(&1.id == id)))
      end
    end

    defp select_value(browser, selector, value) do
      browser = assert_has(browser, selector)
      evaluate(browser, "document.querySelector('#{selector}').labels.length > 0", &assert(&1))

      assert {:ok, _} =
               PlaywrightEx.Frame.select_option(browser.frame_id,
                 selector: selector,
                 options: [%{value: value}],
                 timeout: 5_000
               )

      browser
    end
  end
end
