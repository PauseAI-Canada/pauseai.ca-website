if System.get_env("ATDD") == "true" do
  defmodule PauseAiCaWeb.Atdd.OnboardingAccessTest do
    use AcceptanceHarness.Playwright.Case, async: false

    import PauseAiCaWeb.GroupContactJourney
    alias PauseAiCa.{Participation, Repo, Volunteers}
    alias PauseAiCa.Accounts.Scope
    alias PauseAiCa.CRM.GroupContacts
    alias PauseAiCaWeb.AtddEvidence
    alias PhoenixTest.Playwright, as: Browser
    alias PauseAiCa.Accounts.AccessGrant
    @moduletag :atdd
    @moduletag accept_dialogs: true
    @assistant_summary "Only a superadmin can grant or revoke nationwide onboarding access in Manage → Accounts. Open a confirmed account, expand Access and choose Grant beside Volunteer onboarding (all open requests in Canada). In Local participation, coordinators can claim open requests including those without a group. Choose I’ll follow up, contact the volunteer, then Mark as met after the call and Complete onboarding. This access alone cannot invite accounts, admit members or read group notes or donor records."
    @scenarios (for {locale, language, device} <- [
                      {"en", "English", "Desktop"},
                      {"fr", "French", "Phone"}
                    ] do
                  %{
                    id: "CRM-GROUP-INTAKE-01-#{locale}",
                    title: "Limit nationwide access to onboarding · #{language}",
                    tags: ["participation", "management", "incubators"],
                    roles: ["Superadmin", "Onboarding coordinator"],
                    language: language,
                    device: device,
                    source_file: __ENV__.file
                  }
                end)

    setup_all do
      AtddEvidence.reset!(
        "CRM-GROUP-INTAKE-01 · Limit nationwide access to onboarding",
        @scenarios,
        %{
          browser: "Chromium",
          viewport: "Desktop and phone"
        }
      )

      on_exit(fn -> AtddEvidence.finalize!() end)
      :ok
    end

    for {locale, width} <- [{"en", 1280}, {"fr", 390}] do
      @tag screenshot: true
      @tag browser_context_opts: [viewport: %{width: width, height: 850}]
      test "CRM-GROUP-INTAKE-01 Limit nationwide access to onboarding in #{locale}", c do
        locale = unquote(locale)
        id = "CRM-GROUP-INTAKE-01-#{locale}"
        Ecto.Adapters.SQL.Sandbox.mode(Repo, {:shared, self()})

        admin = Scope.for_user(actor("Robin", true))
        manager = actor("Alex Roy")
        s = Scope.for_user(manager)
        user = actor("Morgan Lee")
        coord = Scope.for_user(user)
        {:ok, g} = Volunteers.create_group(admin, %{name: "Toronto"})
        {:ok, _} = Volunteers.assign_manager(admin, g.id, manager.email)
        r = request(g, "Sam Lee", "sam@example.org", locale)
        late = request(g, "Jo Roy", "jo@example.org", locale)
        other = request(nil, "Lee Park", "lee@example.org", locale)

        assert {:error, :unauthorized} =
                 AccessGrant.set(s, user.id, :volunteer_follow_up, :organization, true)

        refute AccessGrant.granted?(coord, :volunteer_follow_up, :organization)
        refute Volunteers.allowed?(coord)
        row = "#local-request-#{r.id}"
        queue = "/manage/local-interest?locale=#{locale}"
        claim = " button[phx-click=claim-local-interest]"

        v =
          login(c.conn, admin.user)
          |> visit("/manage/accounts/#{user.id}?locale=#{locale}")
          |> assert_has("[data-phx-main].phx-connected")
          |> Browser.click("#account-access > summary")
          |> Browser.click("#role-volunteer_follow_up-organization")
          |> assert_has("#role-volunteer_follow_up-organization[phx-value-enabled=false]")
          |> capture(
            id,
            1,
            "Grant onboarding access as a superadmin",
            "The confirmed account can now follow up nationwide."
          )

        assert Repo.get_by!(AccessGrant, user_id: user.id).granted_by_id == admin.user.id

        v =
          v
          |> switch_browser_identity(&login(&1, user))
          |> visit(queue)
          |> assert_has("[data-phx-main].phx-connected")
          |> assert_has("#local-request-#{other.id}", text: other.name)
          |> assert_has(row, text: r.name)
          |> refute_has(row <> " a[href^=mailto]")
          |> Browser.click(row <> claim)
          |> assert_has(row <> " a[href^=mailto]")
          |> refute_has("#local-request-#{other.id} a[href^=mailto]")
          |> capture(
            id,
            2,
            "Claim one open request",
            "Only the owner can use its email link. The unassigned request is visible.",
            %{"assistant_summary" => @assistant_summary}
          )

        assert {:error, :already_claimed} = Participation.claim(s, r.id, g.id)
        assert {:error, :unauthorized} = GroupContacts.page(coord, g.id, "", 1)
        assert {:error, :unauthorized} = GroupContacts.add_note(coord, g.id, r.id, "Denied")

        assert {:ok, donor} =
                 PauseAiCa.CRM.create(admin, %{
                   name: "Private contact",
                   email: "private@example.org"
                 })

        assert {:error, _} = PauseAiCa.CRM.get(coord, donor.person.id)

        v =
          v
          |> Browser.click(row <> " [phx-value-action=met]")
          |> assert_has("#complete-onboarding-#{r.id}")
          |> refute_has("#onboarding-completion-#{r.id}")

        for option <- [[membership: true], [invite: true]] do
          assert {:error, :unauthorized} =
                   Participation.transition(coord, r.id, g.id, :onboard, option)
        end

        v =
          v
          |> Browser.click("#complete-onboarding-#{r.id} button")
          |> refute_has(row)
          |> Browser.click("#local-request-#{late.id}" <> claim)
          |> assert_has("#local-request-#{late.id} a[href^=mailto]")
          |> Browser.reload_page()
          |> assert_has("#local-request-#{late.id} a[href^=mailto]")
          |> refute_has(row)
          |> capture(
            id,
            3,
            "Complete onboarding",
            "The completed request leaves the open queue. The next claim is pending."
          )

        assert Repo.reload!(r).onboarding_status == "onboarded"
        refute Repo.reload!(r).account_invited_at

        assert {:ok, false} =
                 AccessGrant.set(admin, user.id, :volunteer_follow_up, :organization, false)

        assert Repo.get_by!(AccessGrant, user_id: user.id).revoked_by_id == admin.user.id

        v =
          v
          |> Browser.click("#local-request-#{other.id}" <> claim)
          |> assert_has("#queue-access")
          |> Browser.reload_page()
          |> assert_has("#queue-access")
          |> visit(queue)
          |> assert_has("#queue-access")
          |> refute_has("#local-request-queue")
          |> capture(
            id,
            4,
            "Revoke access and retry the link",
            "The coordinator cannot see or claim any requests."
          )
          |> switch_browser_identity(&login(&1, manager))
          |> visit(queue)
          |> assert_has("[data-phx-main].phx-connected")
          |> Browser.click("#local-request-#{late.id}" <> claim)
          |> assert_has("#local-request-#{late.id} a[href^=mailto]")

        assert Repo.reload!(late).followup_owner_id == manager.id
        refute Repo.reload!(other).followup_owner_id

        v
        |> switch_browser_identity(&login(&1, admin.user))
        |> visit("/manage/accounts/#{user.id}?locale=#{locale}")
        |> assert_has("[data-phx-main].phx-connected")
        |> Browser.click("#account-access > summary")
        |> Browser.click("#role-volunteer_follow_up-organization")
        |> assert_has("#role-volunteer_follow_up-organization[phx-value-enabled=false]")
        |> Browser.click("#role-volunteer_follow_up-organization")
        |> assert_has("#role-volunteer_follow_up-organization[phx-value-enabled=true]")

        refute AccessGrant.granted?(coord, :volunteer_follow_up, :organization)
        AtddEvidence.mark_scenario_success!(Enum.find(@scenarios, &(&1.id == id)))
      end
    end
  end
end
