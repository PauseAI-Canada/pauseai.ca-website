if System.get_env("ATDD") == "true" do
  defmodule PauseAiCaWeb.Atdd.NationalHistoryTest do
    use AcceptanceHarness.Playwright.Case, async: false
    import PauseAiCa.AccountsFixtures
    alias PauseAiCa.{Accounts, Editorial, Repo}
    alias PauseAiCaWeb.EditorialCopy

    @moduletag :atdd
    for {locale, history, from, to, compare} <- [
          {"en", "Version history", "From version", "To version", "Compare"},
          {"fr", "Historique des versions", "De la version", "À la version", "Comparer"}
        ] do
      @tag browser_context_opts: [viewport: %{width: 1280, height: 900}]
      test "National editor compares saved revisions 5 and 10 in #{locale}", %{conn: conn} do
        Ecto.Adapters.SQL.Sandbox.mode(Repo, {:shared, self()})
        locale = unquote(locale)

        user =
          user_fixture()
          |> Ecto.Changeset.change(superadmin: true, name: "Camille")
          |> Repo.update!()

        scope = Accounts.Scope.for_user(user)
        type = EditorialCopy.content_type(:about, locale)

        for revision <- 1..10 do
          {:ok, _} =
            Editorial.save(scope, :about, locale, revision - 1, type, %{
              "title" => "PauseAI Canada (#{revision})"
            })
        end

        {token, _} = generate_user_magic_link_token(user)

        conn
        |> visit("/users/log-in/#{token}")
        |> click_button("Keep me logged in on this device")
        |> assert_path("/")
        |> visit("/manage/editorial/about/#{locale}")
        |> click_link(unquote(history))
        |> assert_path("/manage/editorial/about/#{locale}/history")
        |> select(unquote(from), option: "Version 5", exact: true)
        |> select(unquote(to), option: "Version 10", exact: true)
        |> click_button(unquote(compare))
        |> assert_has("#national-history-diff", text: "PauseAI Canada (5)")
        |> assert_has("#national-history-diff", text: "PauseAI Canada (10)")
        |> assert_has("#national-history-version-10", text: "Camille")
        |> PhoenixTest.Playwright.screenshot("national-history-5-10-#{locale}.png")
      end
    end
  end
end
