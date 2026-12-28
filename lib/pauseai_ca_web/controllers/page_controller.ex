defmodule PauseAiCaWeb.PageController do
  use PauseAiCaWeb, :controller

  alias PauseAiCa.Editorial
  alias PauseAiCaWeb.EditorialCopy

  def index(conn, _params) do
    if PauseAiCaWeb.Site.default_locale(conn.host) == "fr" do
      suffix = if conn.query_string == "", do: "", else: "?" <> conn.query_string
      redirect(conn, to: "/fr" <> suffix)
    else
      render_home(conn, "en")
    end
  end

  def groups_en(conn, _), do: permanent_redirect(conn, "/en/groups")
  def groups_fr(conn, _), do: permanent_redirect(conn, "/fr/groupes")

  def toronto(conn, _) do
    locale = if conn.query_params["locale"] == "fr", do: "fr", else: "en"
    query = Map.put(conn.query_params, "locale", locale)

    conn
    |> put_status(:moved_permanently)
    |> redirect(to: ~p"/groups/toronto?#{query}")
  end

  def legacy_canada(conn, _params),
    do: permanent_redirect(conn, "/en")

  def legacy_french_learn(conn, _params),
    do: permanent_redirect(conn, "/fr/comprendre")

  def en(conn, _params), do: render_home(conn, "en")
  def fr(conn, _params), do: render_home(conn, "fr")
  def strategy_en(conn, _params), do: render_editorial(conn, :strategy, "en", "Our strategy")
  def strategy_fr(conn, _params), do: render_editorial(conn, :strategy, "fr", "Notre stratégie")
  def about_en(conn, _params), do: render_editorial(conn, :about, "en", "Who we are")
  def about_fr(conn, _params), do: render_editorial(conn, :about, "fr", "Qui sommes-nous?")
  def team_en(conn, _params), do: public_page(conn, :team, "en")
  def team_fr(conn, _params), do: public_page(conn, :team, "fr")
  def outlook_en(conn, _params), do: public_page(conn, :outlook, "en")
  def outlook_fr(conn, _params), do: public_page(conn, :outlook, "fr")
  def events_en(conn, _params), do: public_page(conn, :events, "en")
  def events_fr(conn, _params), do: public_page(conn, :events, "fr")

  defp public_page(conn, page, locale) do
    Gettext.put_locale(PauseAiCaWeb.Gettext, locale)

    title =
      case page do
        :team -> gettext("Our team")
        :outlook -> gettext("Outlook 2027")
        :events -> gettext("Events")
      end

    conn |> assign(:locale, locale) |> render(page, locale: locale, page_title: title)
  end

  def help_en(conn, params), do: help(conn, params, "en")
  def help_fr(conn, params), do: help(conn, params, "fr")

  defp help(conn, params, locale) do
    Gettext.put_locale(PauseAiCaWeb.Gettext, locale)
    guide = if params["guide"] in ~w(ottawa montreal), do: params["guide"], else: "volunteer"
    render(conn, :help, locale: locale, guide: guide, page_title: gettext("Help"))
  end

  def privacy_en(conn, _params), do: render_editorial(conn, :privacy, "en", "Privacy policy")

  def privacy_fr(conn, _params),
    do: render_editorial(conn, :privacy, "fr", "Politique de confidentialité")

  def editorial_preview(conn, %{"page" => page, "locale" => locale})
      when locale in ["en", "fr"] do
    with template when not is_nil(template) <- EditorialCopy.page(page),
         {:ok, %{draft: draft}} when is_map(draft) <-
           Editorial.load(conn.assigns.current_scope, template, locale) do
      Gettext.put_locale(PauseAiCaWeb.Gettext, locale)
      values = Map.merge(EditorialCopy.defaults(template, locale), draft)

      conn
      |> assign(:locale, locale)
      |> assign(:editorial_preview, true)
      |> put_resp_header("cache-control", "private, no-store")
      |> render_page(template, locale, values, EditorialCopy.page_title(template, locale))
    else
      _ -> send_resp(conn, :not_found, "Draft unavailable")
    end
  end

  def editorial_preview(conn, _), do: send_resp(conn, :not_found, "Draft unavailable")

  def legacy_warning_shot(conn, _params) do
    path = ~p"/fr/signal-d-alarme"
    destination = if conn.query_string == "", do: path, else: path <> "?" <> conn.query_string

    conn
    |> put_status(:moved_permanently)
    |> redirect(to: destination)
  end

  def legacy_montreal(conn, _params) do
    conn
    |> put_status(:moved_permanently)
    |> redirect(to: "/en")
  end

  def not_found(conn, %{"path" => path}) do
    locale = if List.first(path) == "fr", do: "fr", else: "en"
    Gettext.put_locale(PauseAiCaWeb.Gettext, locale)

    conn
    |> put_status(:not_found)
    |> render(:not_found, locale: locale, page_title: gettext("Page not found"))
  end

  defp permanent_redirect(conn, path) do
    destination = if conn.query_string == "", do: path, else: path <> "?" <> conn.query_string
    conn |> put_status(:moved_permanently) |> redirect(to: destination)
  end

  defp render_home(conn, locale), do: render_editorial(conn, :home, locale, nil)

  defp render_editorial(conn, template, locale, title) do
    published = Editorial.published(template, locale) || %{}
    values = Map.merge(EditorialCopy.defaults(template, locale), published)
    render_page(conn, template, locale, values, title)
  end

  defp render_page(conn, template, locale, values, title) do
    Gettext.put_locale(PauseAiCaWeb.Gettext, locale)

    assigns = [locale: locale, page_title: title, editorial: values]

    assigns =
      if template == :home do
        assigns
        |> Keyword.put(:page_title, gettext("Understand and act"))
        |> Keyword.put(:home_resources, PauseAiCa.Learning.QuestionBank.homepage(locale))
      else
        assigns
      end

    render(assign(conn, :locale, locale), template, assigns)
  end
end
