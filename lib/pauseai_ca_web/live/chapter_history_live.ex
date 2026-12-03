defmodule PauseAiCaWeb.ChapterHistoryLive do
  use PauseAiCaWeb, :live_view
  use PhoenixCMSWeb
  alias PauseAiCa.Incubators.ChapterHistory
  alias PauseAiCaWeb.{ChapterPagesLive, Site}

  @impl true
  def mount(params, _, socket) do
    locale = Site.locale(params, socket)
    Gettext.put_locale(PauseAiCaWeb.Gettext, locale)
    {:ok, assign(socket, locale: locale, page_title: gettext("Version history"))}
  end

  @impl true
  def handle_params(%{"id" => group} = params, _, socket) do
    slug = params["page"]
    before = number(params["before"])

    with true <- Application.get_env(:pauseai_ca, :incubators_enabled, false),
         true <- is_nil(slug) or ChapterPagesLive.available?(),
         {:ok, history} <-
           ChapterHistory.load(
             socket.assigns.current_scope,
             group,
             slug,
             before,
             {number(params["from"]), number(params["to"])}
           ) do
      editor =
        if slug,
          do: ~p"/manage/groups/#{group}/pages/#{slug}",
          else: ~p"/manage/groups/#{group}/homepage"

      {:noreply,
       assign(socket,
         title: Map.fetch!(history.title, socket.assigns.locale),
         editor: editor,
         before: before,
         versions:
           Enum.map(
             history.versions,
             &Map.merge(&1, %{
               summary: label(&1.action),
               at: &1.at || gettext("Date not recorded")
             })
           ),
         more?: history.more?,
         diff: diff(history.comparison, slug)
       )}
    else
      _ -> {:noreply, redirect(socket, to: ~p"/manage/groups")}
    end
  end

  defp number(s) when is_binary(s) and byte_size(s) in 1..10 do
    case Integer.parse(s) do
      {n, ""} when n in 1..2_147_483_647 -> n
      _ -> nil
    end
  end

  defp number(_), do: nil

  defp label("saved"), do: gettext("Draft saved")
  defp label("published"), do: gettext("Published")
  defp label("reviewed"), do: gettext("Passage review")

  defp diff(nil, _), do: nil

  defp diff({a, b, first, last}, slug),
    do: %{from: a, to: b, from_source: source(first, slug), to_source: source(last, slug)}

  defp source(content, nil), do: "English\n#{content["en"]}\n\nFrançais\n#{content["fr"]}"

  defp source(content, _slug),
    do:
      Enum.join(
        [
          content["title"],
          content["body"],
          "#{gettext("Navigation order")}: #{content["navigation_order"]}"
        ],
        "\n\n"
      )

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.management
      active_tab="groups"
      current_scope={@current_scope}
      flash={@flash}
      locale={@locale}
    >
      <section
        data-breadcrumb-label={gettext("Version history")}
        class="mx-auto max-w-5xl space-y-5 px-5 py-8"
      >
        <.link class="underline" navigate={@editor <> "?" <> URI.encode_query(locale: @locale)}>{gettext(
          "Back to the editor"
        )}</.link>
        <h1 class="text-3xl font-bold">{@title}</h1>
        <.history
          id="chapter-history"
          versions={@versions}
          locale={@locale}
          diff={@diff}
          compare={%{href: @editor <> "/history", params: %{locale: @locale, before: @before}}}
        />
        <.link
          :if={@more?}
          class="underline"
          patch={@editor <> "/history?" <> URI.encode_query(locale: @locale, before: List.last(@versions).version)}
        >{gettext("Earlier revisions")}</.link>
      </section>
    </Layouts.management>
    """
  end
end
