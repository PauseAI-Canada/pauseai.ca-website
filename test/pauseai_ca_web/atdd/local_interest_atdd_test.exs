if System.get_env("ATDD") == "true" do
  defmodule PauseAiCaWeb.Atdd.LocalInterestTest do
    use AcceptanceHarness.Playwright.Case, async: false

    import PauseAiCa.AccountsFixtures
    alias PauseAiCa.{Accounts, Repo, Volunteers}
    alias PauseAiCa.Participation.Request
    alias PauseAiCaWeb.{AtddEvidence, AtddNavigation}

    @moduletag :atdd
    @scenarios (for {locale, language, device} <- [
                      {"en", "English", "Desktop"},
                      {"fr", "French", "Phone"}
                    ] do
                  %{
                    id: "LOCAL-FOLLOWUP-01-#{locale}",
                    title: "Local request follow-up and shared gutters · #{language}",
                    tags: ["participation", "management", "layout"],
                    roles: ["Superadmin"],
                    language: language,
                    device: device,
                    source_file: __ENV__.file
                  }
                end)

    setup_all do
      AtddEvidence.reset!("LOCAL-FOLLOWUP-01 · organizer follow-up", @scenarios, %{
        browser: "Chromium",
        viewport: "Desktop and phone"
      })

      on_exit(fn -> AtddEvidence.finalize!() end)
      :ok
    end

    setup do
      previous = Application.fetch_env!(:pauseai_ca, :welcome_calls_enabled)
      Application.put_env(:pauseai_ca, :welcome_calls_enabled, true)
      on_exit(fn -> Application.put_env(:pauseai_ca, :welcome_calls_enabled, previous) end)

      :ok
    end

    for {locale, width, height} <- [{"en", 1280, 900}, {"fr", 390, 844}] do
      @tag screenshot: true
      @tag browser_context_opts: [viewport: %{width: width, height: height}]
      test "LOCAL-FOLLOWUP-01 queue and contained page #{locale}", c do
        locale = unquote(locale)
        id = "LOCAL-FOLLOWUP-01-#{locale}"
        Ecto.Adapters.SQL.Sandbox.mode(Repo, {:shared, self()})

        operator =
          user_fixture()
          |> Ecto.Changeset.change(superadmin: true, name: "Synthetic organizer")
          |> Repo.update!()

        other_organizer =
          user_fixture() |> Ecto.Changeset.change(name: "Jamie Park") |> Repo.update!()

        scope = Accounts.Scope.for_user(operator)
        {:ok, ottawa} = Volunteers.create_group(scope, %{name: "Ottawa"})
        {:ok, toronto} = Volunteers.create_group(scope, %{name: "Toronto"})
        {:ok, _grant} = Volunteers.assign_manager(scope, ottawa.id, other_organizer.email)
        request = confirmed_request("Alex Rivers", ottawa)
        other_ottawa = confirmed_request("Sam Roy", ottawa, other_organizer.id)
        other_city = confirmed_request("Jo Lee", toronto)

        {token, _} = generate_user_magic_link_token(operator)
        row = "#local-request-#{request.id}"

        browser =
          c.conn
          |> visit("/users/log-in/#{token}")
          |> click_button("Keep me logged in on this device")
          |> assert_path("/")
          |> visit("/#{locale}")
          |> AtddNavigation.open_section("manage")
          |> capture(
            id,
            "Administration menu",
            "/#{locale} · signed-in homepage",
            "Administration menu"
          )
          |> click_link(
            "#manage-menu [data-navigation-item='pauseai.local-interest']",
            tr(locale, "Local participation"),
            exact: true
          )
          |> assert_has("[data-phx-main].phx-connected")
          |> assert_has(row, text: tr(locale, "Requested to join a local group"))
          |> capture(
            id,
            "Confirmed local request",
            "/#{locale} · Administration menu",
            tr(locale, "Local participation")
          )
          |> select_filter("group", ottawa.id)
          |> assert_has(row)
          |> assert_has("#local-request-#{other_ottawa.id}")
          |> refute_has("#local-request-#{other_city.id}")
          |> select_filter("followup", "unclaimed")
          |> assert_has(row)
          |> refute_has("#local-request-#{other_ottawa.id}")
          |> assert_has("nav",
            text:
              if(locale == "fr", do: "Page 1 sur 1 · 1 demande", else: "Page 1 of 1 · 1 request"),
            exact: true
          )
          |> capture(
            id,
            "Ottawa requests awaiting follow-up",
            "Local participation",
            "Group and follow-up filters"
          )
          |> PhoenixTest.Playwright.reload_page()
          |> assert_has("#local-interest-filters select[name=group]", value: ottawa.id)
          |> assert_has("#local-interest-filters select[name=followup]", value: "unclaimed")
          |> assert_has(row)
          |> refute_has("#local-request-#{other_city.id}")
          |> click_button("#{row} button", tr(locale, "I’ll follow up"))
          |> refute_has(row)
          |> assert_has("#local-request-queue li", count: 0)
          |> select_filter("followup", "mine")
          |> assert_has(row, text: tr(locale, "Your follow-up"))
          |> refute_has("#local-request-#{other_ottawa.id}")
          |> click_link("#{row} a", tr(locale, "Check onboarding calls"))
          |> assert_path("/manage/welcome-calls")
          |> evaluate("history.back()")
          |> assert_path("/manage/local-interest")
          |> assert_has("#local-interest-filters select[name=followup]", value: "mine")
          |> assert_has("#local-interest-filters select[name=group]", value: ottawa.id)
          |> assert_has(row, text: tr(locale, "Your follow-up"))
          |> capture(
            id,
            "Our claimed request after returning to the queue",
            "Onboarding calls",
            "Browser Back"
          )
          |> select_filter("followup", "claimed")
          |> assert_has("#local-request-#{other_ottawa.id}", text: other_organizer.name)
          |> refute_has("#local-request-#{other_city.id}")
          |> assert_has(row,
            text: tr(locale, "Follow-up by %{organizer}", organizer: operator.name)
          )
          |> visit("/admin/local-interest?locale=#{locale}")
          |> assert_has("[data-phx-main].phx-connected")
          |> assert_has(row,
            text: tr(locale, "Follow-up by %{organizer}", organizer: operator.name)
          )
          |> capture(
            id,
            "Assigned organizer survives reload",
            "/admin/local-interest · confirmed request",
            "#{tr(locale, "I’ll follow up")} · reload"
          )

        assert Repo.reload!(request).followup_owner_id == operator.id
        assert is_nil(Repo.reload!(request).user_id)
        assert Repo.aggregate(Accounts.User, :count) == 2

        evaluate(
          browser,
          """
          (() => {
            const content = document.querySelector('.management-content');
            const heading = content.querySelector('h1').getBoundingClientRect();
            // The Manage link is the first visible breadcrumb on a management page.
            const crumbs = document.querySelector('.workspace-root a').getBoundingClientRect();
            return Math.abs(heading.left - crumbs.left) <= 1 && heading.left >= 19;
          })()
          """,
          &assert(&1)
        )

        browser =
          browser
          |> visit("/manage/administrators?locale=#{locale}")
          |> assert_has("[data-phx-main].phx-connected")
          |> assert_has("#administrators")
          |> capture(
            id,
            "Existing narrow administration page",
            "/admin/local-interest · assigned request",
            "Navigate directly to /manage/administrators?locale=#{locale}"
          )

        evaluate(
          browser,
          """
          (() => {
            const content = document.querySelector('.management-content');
            const page = document.querySelector('#administrators');
            const outer = getComputedStyle(content);
            const inner = getComputedStyle(page);
            return parseFloat(outer.paddingLeft) === 0 && parseFloat(inner.paddingLeft) === 20
              && page.getBoundingClientRect().width <= 1024;
          })()
          """,
          &assert(&1)
        )

        Application.put_env(:pauseai_ca, :welcome_calls_enabled, false)

        browser
        |> visit("/manage/local-interest?locale=#{locale}&followup=mine")
        |> assert_has(row, text: tr(locale, "Your follow-up"))
        |> refute_has("#{row} a[href*='/manage/welcome-calls']")
        |> assert_has("#{row} a[href^='mailto:']")

        AtddEvidence.mark_scenario_success!(Enum.find(@scenarios, &(&1.id == id)))
      end
    end

    defp select_filter(browser, name, value) do
      selector = "#local-interest-filters select[name=#{name}]"
      evaluate(browser, "document.querySelector('#{selector}').labels.length > 0", &assert(&1))

      assert {:ok, _} =
               PlaywrightEx.Frame.select_option(browser.frame_id,
                 selector: selector,
                 options: [%{value: value}],
                 timeout: 5_000
               )

      browser
    end

    defp confirmed_request(name, group, owner_id \\ nil) do
      now = DateTime.utc_now()

      Repo.insert!(%Request{
        email: String.downcase(String.replace(name, " ", ".")) <> "@example.invalid",
        name: name,
        locale: "en",
        state: "confirmed",
        local_kind: "waitlist",
        city: group.name,
        confirmed_at: now,
        expires_at: DateTime.add(now, 86_400),
        withdrawal_hash: :crypto.strong_rand_bytes(32),
        context: %{"incubator_group_id" => group.id},
        followup_owner_id: owner_id,
        onboarding_status: if(owner_id, do: "in_followup", else: "new")
      })
    end

    defp tr(locale, text, bindings \\ []),
      do:
        Gettext.with_locale(PauseAiCaWeb.Gettext, locale, fn ->
          Gettext.gettext(PauseAiCaWeb.Gettext, text, bindings)
        end)

    defp capture(browser, id, title, preceding, control) do
      evaluate(browser, "document.documentElement.scrollWidth <= innerWidth", &assert(&1))
      step = Process.get({:local_followup_step, id}, 0) + 1
      Process.put({:local_followup_step, id}, step)
      filename = "#{id}-#{step}.png"
      evaluate(browser, "location.href", &Process.put(:local_followup_url, &1))
      url = AtddEvidence.safe_url(Process.get(:local_followup_url))
      IO.puts("Capture URL: #{url}")

      metadata = %{
        "scenario_id" => id,
        "step" => step,
        "url" => url,
        "preceding_screen" => preceding,
        "control" => control,
        "fixture" => "Synthetic local organizer and request; no external messages"
      }

      outcome =
        "Clear request and organizer attribution, aligned shared gutters, preserved narrow page."

      AcceptanceHarness.Evidence.record_pending_step(filename, title, outcome, metadata)
      browser = AtddEvidence.capture_full_page(browser, filename)

      AtddEvidence.record_step(
        filename,
        title,
        outcome,
        Map.put(metadata, "page_html", AtddEvidence.scrub_html(AtddEvidence.page_html(browser)))
      )

      browser
    end
  end
end
