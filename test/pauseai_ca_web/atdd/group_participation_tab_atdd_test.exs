if System.get_env("ATDD") == "true" do
  defmodule PauseAiCaWeb.Atdd.GroupParticipationTabTest do
    use AcceptanceHarness.Playwright.Case, async: false
    import PauseAiCa.AccountsFixtures

    alias PauseAiCa.{Accounts, Repo, Volunteers}
    alias PauseAiCa.Participation.Request
    @moduletag :atdd

    for {locale, width} <- [{"en", 1200}, {"fr", 390}] do
      @tag browser_context_opts: [viewport: %{width: width, height: 850}]
      test "group organizer claims a local request within the selected group in #{locale}", c do
        locale = unquote(locale)
        Ecto.Adapters.SQL.Sandbox.mode(Repo, {:shared, self()})

        admin =
          user_fixture()
          |> Ecto.Changeset.change(superadmin: true)
          |> Repo.update!()
          |> Accounts.Scope.for_user()

        user = user_fixture() |> Ecto.Changeset.change(name: "Morgan Chen") |> Repo.update!()
        {:ok, group} = Volunteers.create_group(admin, %{name: "Ottawa"})
        {:ok, _grant} = Volunteers.assign_manager(admin, group.id, user.email)
        now = DateTime.utc_now()

        for {name, email} <- [{"Alex Rivers", "alex@example.org"}, {"Sam Roy", "sam@example.org"}] do
          Repo.insert!(%Request{
            name: name,
            email: email,
            state: "confirmed",
            local_kind: "waitlist",
            city: "Ottawa",
            locale: locale,
            context: %{"incubator_group_id" => group.id},
            confirmed_at: now,
            expires_at: DateTime.add(now, 86400),
            withdrawal_hash: :crypto.hash(:sha256, email)
          })
        end

        {token, _} = generate_user_magic_link_token(user)
        tab = "#group-tab-local-participation"

        c.conn
        |> visit("/users/log-in/#{token}")
        |> click_button("Keep me logged in on this device")
        |> assert_path("/")
        |> visit("/manage/groups?group=#{group.id}&locale=#{locale}")
        |> assert_has("[data-phx-main].phx-connected")
        |> assert_has(tab, text: "(2/2)")
        |> PhoenixTest.Playwright.click(tab)
        |> assert_has("#local-request-queue", text: "Alex Rivers")
        |> refute_has("#interest-group")
        |> PhoenixTest.Playwright.click(
          "#local-request-queue li:first-child button[phx-click=claim-local-interest]"
        )
        |> assert_has(tab, text: "(1/2)")
        |> assert_has("#local-request-queue", text: "Morgan Chen")
        |> PhoenixTest.Playwright.screenshot("group-participation-#{locale}.png")
      end
    end
  end
end
