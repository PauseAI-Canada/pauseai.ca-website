defmodule PauseAiCaWeb.PageControllerTest do
  use PauseAiCaWeb.ConnCase

  test "visitors can open the two additional Toronto march photographs in either language", %{
    conn: conn
  } do
    for path <- ["/en/our-actions", "/fr/nos-actions"] do
      html = conn |> get(path) |> html_response(200)

      for name <- ["toronto-sign-1200", "toronto-freeze-1600"] do
        photo = "/images/protest-2026-11-14/#{name}.webp"
        assert html =~ ~s(href="#{photo}")
        assert html =~ ~s(src="#{photo}")
        assert File.regular?(Application.app_dir(:pauseai_ca, "priv/static" <> photo))
      end
    end
  end

  test "GET / preserves the English entry point and declares its canonical URL", %{conn: conn} do
    conn = get(conn, ~p"/")
    assert html_response(conn, 200) =~ ~s(rel="canonical")
  end

  test "the legacy Montreal page permanently redirects to the English home page", %{conn: conn} do
    conn = get(conn, "/en/montreal.html")

    assert conn.status == 301
    assert redirected_to(conn, 301) == "/en"
  end

  test "the old French campaign URL permanently redirects and retains query parameters", %{
    conn: conn
  } do
    for query <- ["", "?utm_source=newsletter&ref=a%2Fb"] do
      response = get(conn, "/fr/tir-de-semonce" <> query)
      assert redirected_to(response, 301) == "/fr/signal-d-alarme" <> query
    end
  end

  test "French navigation points to the renamed campaign", %{conn: conn} do
    html = conn |> get(~p"/fr") |> html_response(200)
    assert html =~ ~s(href="/fr/signal-d-alarme")
    refute html =~ ~s(id="warning-shot-banner")
    refute html =~ ~s(id="campaign-prompt")
    refute html =~ "Choisissez ce que vous souhaitez explorer"
  end

  test "unknown pages return a localized 404 without putting an error on the next home visit", %{
    conn: conn
  } do
    for {path, locale, message} <- [
          {"/en/no-such-page", "en", "Page not found"},
          {"/fr/page-introuvable", "fr", "Page introuvable"},
          {"/not-a-page", "en", "Page not found"}
        ] do
      missing = get(recycle(conn), path)
      assert html_response(missing, 404) =~ message
      assert Phoenix.Flash.get(missing.assigns.flash, :error) == nil
      home = missing |> recycle() |> get("/" <> locale)
      assert html_response(home, 200)
      assert Phoenix.Flash.get(home.assigns.flash, :error) == nil
    end
  end

  test "English and French information paths are available", %{conn: conn} do
    en_html = html_response(get(conn, ~p"/en"), 200)
    assert en_html =~ "Where do you stand today?"

    fr_html = html_response(get(conn, ~p"/fr"), 200)
    assert fr_html =~ "Qu’en pensez-vous aujourd’hui?"
    assert fr_html =~ "Commencez là où vous avez des questions."
    refute fr_html =~ "Explorer les arguments"
    assert fr_html =~ "Créer un compte pour enregistrer votre parcours"
    assert fr_html =~ "Politique de confidentialité"
    assert fr_html =~ ~s(href="/users/register?bookmark=risk")
  end

  test "privacy pages and durable footer links are available", %{conn: conn} do
    fr_html = html_response(get(conn, ~p"/fr/confidentialite"), 200)
    assert fr_html =~ "Politique de confidentialité"

    home = html_response(get(conn, ~p"/fr"), 200)
    assert home =~ ~s(href="/fr/a-propos")
    assert home =~ "Groupes locaux"
    assert home =~ ~s(href="/fr/groupes")
    assert home =~ ~s(href="/fr/confidentialite")
    assert home =~ "Source"

    english_home = html_response(get(conn, ~p"/en"), 200)
    assert english_home =~ "Local groups"
    assert english_home =~ ~s(href="/en/groups")

    for html <- [home, english_home],
        url <- [
          "https://www.instagram.com/pauseaicanada/",
          "https://bsky.app/profile/pauseaicanada.bsky.social",
          "https://x.com/pauseaicanada"
        ] do
      assert html =~ ~s(href="#{url}")
    end
  end

  test "a signed-in reader gets an authenticated bookmark action", %{conn: conn} do
    user = PauseAiCa.AccountsFixtures.user_fixture()

    html =
      conn
      |> log_in_user(user)
      |> get(~p"/fr")
      |> html_response(200)

    assert html =~ ~s(href="/bookmarks/risk?locale=fr")
  end

  test "BOOKMARK-HELP-01 readers reach their account list or registration in their language" do
    user = PauseAiCa.AccountsFixtures.user_fixture()

    for {locale, library, dashboard, label} <- [
          {"en", "/en/learn", "/en/dashboard#saved-resources", "View saved readings"},
          {"fr", "/fr/comprendre", "/fr/tableau-de-bord#saved-resources",
           "Voir les lectures enregistrées"}
        ],
        path <- ["/" <> locale, library] do
      signed_in = build_conn() |> log_in_user(user) |> get(path) |> html_response(200)
      help = signed_in |> LazyHTML.from_document() |> LazyHTML.query(".bookmark-bubble")
      assert LazyHTML.text(help) =~ label
      assert Enum.count(LazyHTML.query(help, ~s(a[href="#{dashboard}"]))) > 0
      assert Enum.count(LazyHTML.query(help, ~s(a[href*="/users/register"]))) == 0

      guest = build_conn() |> get(path) |> html_response(200)
      guest_help = guest |> LazyHTML.from_document() |> LazyHTML.query(".bookmark-bubble")
      assert Enum.count(LazyHTML.query(guest_help, ~s(a[href*="/users/register"]))) > 0
    end
  end

  test "authenticated French LiveViews set the Gettext locale", %{conn: conn} do
    user = PauseAiCa.AccountsFixtures.user_fixture()
    conn = log_in_user(conn, user)

    assert html_response(get(conn, ~p"/fr/profil"), 200) =~ "Code postal complet"
    assert html_response(get(conn, ~p"/fr/tableau-de-bord"), 200) =~ "Mon tableau de bord"
  end

  test "strategy and identity are available without leaving either language", %{conn: conn} do
    en_html = html_response(get(conn, ~p"/en/strategy"), 200)
    fr_html = html_response(get(conn, ~p"/fr/strategie"), 200)

    assert en_html =~ ~s(id="engagement-ladder")
    assert fr_html =~ ~s(id="engagement-ladder")
    about_en = html_response(get(conn, ~p"/en/about"), 200)
    assert about_en =~ ~s(id="about")
    assert about_en =~ "Join PauseAI Canada"
    assert about_en =~ "https://pauseai.info/"
    assert about_en =~ ~s(id="about-protest-link")
    assert about_en =~ ~s(href="/en/our-actions")
    about_fr = html_response(get(conn, ~p"/fr/a-propos"), 200)
    assert about_fr =~ ~s(id="about")
    assert about_fr =~ "Nos actions récentes"
    assert about_fr =~ ~s(href="/fr/nos-actions")
  end
end
