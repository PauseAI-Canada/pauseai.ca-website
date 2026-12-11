if System.get_env("ATDD") == "true" do
  defmodule PauseAiCaWeb.Atdd.VolunteerOnboardingTest do
    use AcceptanceHarness.Playwright.Case, async: false

    import PauseAiCa.AccountsFixtures

    alias PauseAiCa.{Accounts, Repo, Volunteers}
    alias PauseAiCa.Incubators.Membership
    alias PauseAiCa.Participation.Request
    alias PauseAiCaWeb.AtddEvidence

    @moduletag :atdd
    @assistant_summary "In Manage → Groups, choose the group and open Local participation. The tab counts unclaimed requests out of all open requests. Choose I’ll follow up, contact the volunteer, and choose Mark as met after meeting them. Complete onboarding only by default. With the volunteer’s agreement, you can instead add their confirmed account to the group. For a volunteer without a confirmed account, the optional account invitation does not grant membership. Close request ends follow-up without completing onboarding. Find closed and onboarded requests under Completed and closed requests and use Reopen follow-up if needed."
    @scenarios (for {locale, language, device} <- [
                      {"en", "English", "Desktop"},
                      {"fr", "French", "Phone"}
                    ] do
                  %{
                    id: "VOL-ONBOARD-01-#{locale}",
                    title: "Manual local onboarding and separate membership · #{language}",
                    tags: ["participation", "management", "incubators"],
                    roles: ["Local group manager"],
                    language: language,
                    device: device,
                    source_file: __ENV__.file
                  }
                end)

    setup_all do
      AtddEvidence.reset!("VOL-ONBOARD-01 · local volunteer onboarding", @scenarios, %{
        browser: "Chromium",
        viewport: "Desktop and phone"
      })

      on_exit(fn -> AtddEvidence.finalize!() end)
      :ok
    end

    for {locale, width} <- [{"en", 1280}, {"fr", 390}] do
      @tag screenshot: true
      @tag browser_context_opts: [viewport: %{width: width, height: 850}]
      test "VOL-ONBOARD-01 local manager completes and reopens requests in #{locale}", c do
        locale = unquote(locale)
        id = "VOL-ONBOARD-01-#{locale}"
        Ecto.Adapters.SQL.Sandbox.mode(Repo, {:shared, self()})

        admin =
          user_fixture()
          |> Ecto.Changeset.change(superadmin: true)
          |> Repo.update!()
          |> Accounts.Scope.for_user()

        manager = user_fixture() |> Ecto.Changeset.change(name: "Morgan Chen") |> Repo.update!()
        volunteer = user_fixture()
        {:ok, group} = Volunteers.create_group(admin, %{name: "Ottawa"})
        {:ok, _grant} = Volunteers.assign_manager(admin, group.id, manager.email)
        alex = request(group, "Alex Rivers", volunteer.email, locale)
        sam = request(group, "Sam Roy", "sam@example.invalid", locale)
        alex_row = "#local-request-#{alex.id}"
        sam_row = "#local-request-#{sam.id}"
        tab = "#group-tab-local-participation"
        {token, _} = generate_user_magic_link_token(manager)

        browser =
          c.conn
          |> visit("/users/log-in/#{token}")
          |> click_button("Keep me logged in on this device")
          |> assert_path("/")
          |> visit("/manage/groups?group=#{group.id}&locale=#{locale}")
          |> assert_has("[data-phx-main].phx-connected")
          |> assert_has(tab, text: "(2/2)")
          |> click(tab)
          |> assert_has("#{alex_row} [data-onboarding-status='new']")
          |> capture(
            id,
            1,
            "Open Ottawa’s Local participation tab",
            "Two requests need an organizer."
          )
          |> click_button("#{alex_row} button", tr(locale, "I’ll follow up"))
          |> assert_has(tab, text: "(1/2)")
          |> assert_has(alex_row, text: manager.name)
          |> click_button("#{alex_row} button", tr(locale, "Mark as met"))
          |> assert_has("#{alex_row} [data-onboarding-status='met']")
          |> assert_has(tab, text: "(1/2)")
          |> assert_has("#onboarding-completion-#{alex.id}", value: "only")
          |> capture(
            id,
            2,
            "Mark the meeting",
            "Alex remains open. Membership is a separate choice."
          )
          |> click_button("#{alex_row} button", tr(locale, "Complete onboarding"))
          |> assert_has("#{alex_row} [data-onboarding-status='onboarded']")
          |> assert_has("#{alex_row} [data-onboarding-membership='none']")
          |> assert_has(tab, text: "(1/1)")
          |> capture(
            id,
            3,
            "Complete onboarding only",
            "Alex is onboarded and has no group membership.",
            %{"assistant_summary" => @assistant_summary}
          )

        assert Repo.reload!(alex).onboarding_status == "onboarded"
        refute Repo.get_by(Membership, group_id: group.id, user_id: volunteer.id)

        browser =
          browser
          |> select_value("#interest-followup", "open")
          |> refute_has(alex_row)
          |> assert_has(sam_row)
          |> click_button("#{sam_row} button", tr(locale, "Close request"))
          |> refute_has(sam_row)
          |> assert_has(tab, text: "(0/0)")
          |> select_value("#interest-followup", "completed")
          |> assert_has("#{sam_row} [data-onboarding-status='closed']")
          |> click_button("#{alex_row} button", tr(locale, "Reopen follow-up"))
          |> refute_has(alex_row)
          |> assert_has(tab, text: "(0/1)")
          |> click_link(tr(locale, "Clear filters"))
          |> assert_has("#{alex_row} [data-onboarding-status='in_followup']")
          |> click_button("#{alex_row} button", tr(locale, "Mark as met"))
          |> select_value("#onboarding-completion-#{alex.id}", "membership")
          |> click_button("#{alex_row} button", tr(locale, "Complete onboarding"))
          |> assert_has("#{alex_row} [data-onboarding-membership='member']")
          |> PhoenixTest.Playwright.reload_page()
          |> assert_has("#{alex_row} [data-onboarding-status='onboarded']")
          |> assert_has("#{alex_row} [data-onboarding-membership='member']")
          |> assert_has(tab, text: "(0/0)")
          |> capture(
            id,
            4,
            "Complete with explicit membership",
            "The membership survives reload."
          )

        assert Repo.get_by!(Membership, group_id: group.id, user_id: volunteer.id).status ==
                 "approved"

        browser
        |> visit("/manage/local-interest?group=#{group.id}&locale=#{locale}")
        |> assert_has("#{alex_row} [data-onboarding-status='onboarded']")
        |> assert_has("#{sam_row} [data-onboarding-status='closed']")
        |> click_button("#{sam_row} button", tr(locale, "Reopen follow-up"))
        |> assert_has("#{sam_row} [data-onboarding-status='in_followup']")
        |> click_button("#{sam_row} button", tr(locale, "Mark as met"))
        |> select_value("#onboarding-completion-#{sam.id}", "invite")
        |> click_button("#{sam_row} button", tr(locale, "Complete onboarding"))
        |> assert_has("#{sam_row} [data-onboarding-status='onboarded']")
        |> assert_has("#{sam_row} [data-onboarding-membership='none']")
        |> assert_has("#{sam_row} [data-onboarding-invitation]")

        finished = Repo.reload!(sam)
        assert finished.onboarding_status == "onboarded"
        assert finished.account_invited_at
        refute Repo.get_by(Membership, group_id: group.id, user_id: finished.user_id)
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

    defp request(group, name, email, locale) do
      now = DateTime.utc_now()

      Repo.insert!(%Request{
        name: name,
        email: email,
        locale: locale,
        state: "confirmed",
        local_kind: "waitlist",
        city: group.name,
        context: %{"incubator_group_id" => group.id},
        confirmed_at: now,
        expires_at: DateTime.add(now, 86_400),
        withdrawal_hash: :crypto.hash(:sha256, email)
      })
    end

    defp tr(locale, key) do
      Gettext.with_locale(PauseAiCaWeb.Gettext, locale, fn ->
        Gettext.gettext(PauseAiCaWeb.Gettext, key)
      end)
    end

    defp capture(browser, id, step, action, outcome, extra \\ %{}) do
      evaluate(browser, "document.documentElement.scrollWidth <= innerWidth", &assert(&1))
      filename = "#{id}-#{step}.png"
      browser = AtddEvidence.capture_full_page(browser, filename)

      AtddEvidence.record_step(
        filename,
        action,
        outcome,
        Map.merge(
          %{
            "scenario_id" => id,
            "step" => step,
            "page_html" => AtddEvidence.scrub_html(AtddEvidence.page_html(browser)),
            "fixture" => "Synthetic local database; no messages sent to volunteers"
          },
          extra
        )
      )

      browser
    end
  end
end
