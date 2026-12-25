defmodule PauseAiCaWeb.ChapterLive do
  use PauseAiCaWeb, :live_view
  alias PauseAiCa.Incubators
  alias PauseAiCa.Incubators.ChapterMarkdown
  alias PauseAiCaWeb.{ChapterPagesLive, IncubatorsLive, TorontoLanding}

  @impl true
  def mount(params, _, socket) do
    locale = PauseAiCaWeb.Site.locale(params, socket)
    Gettext.put_locale(PauseAiCaWeb.Gettext, locale)
    socket = assign(socket, locale: locale, page_title: gettext("Chapter homepage"))

    cond do
      not Application.get_env(:pauseai_ca, :incubators_enabled, false) ->
        {:ok, redirect(socket, to: IncubatorsLive.directory(locale))}

      socket.assigns.live_action == :index ->
        scope = socket.assigns.current_scope

        if PauseAiCa.Volunteers.allowed?(scope) do
          groups = Incubators.managed_groups(scope)
          ids = MapSet.new(groups, & &1.id)
          chapters = Enum.filter(Incubators.public_groups(), &MapSet.member?(ids, &1.group_id))
          {:ok, assign(socket, chapters: chapters, page_title: gettext("Group websites"))}
        else
          {:ok, redirect(socket, to: ~p"/dashboard")}
        end

      socket.assigns.live_action == :show ->
        chapter = Incubators.published_chapter!(params["slug"])

        {:ok,
         assign(socket,
           chapter: chapter,
           path: "/groups/#{chapter.slug}",
           page_title: chapter_name(chapter, locale)
         )}

      true ->
        case Incubators.configuration(socket.assigns.current_scope, params["id"]) do
          {:ok, %{published: true} = profile} ->
            {:ok,
             socket
             |> assign(path: "/manage/groups/#{profile.group_id}/homepage")
             |> load(profile)}

          _ ->
            {:ok, redirect(socket, to: "/manage/groups")}
        end
    end
  end

  defp load(socket, profile) do
    fields = Map.put(profile.chapter_draft, "slug", profile.chapter_slug)
    assign(socket, profile: profile, form: to_form(fields, as: :chapter))
  end

  @impl true
  def handle_info({:markdown_editor_changed, "chapter-editor-" <> lang, source}, socket)
      when lang in ~w(en fr) do
    {:noreply,
     update(socket, :form, fn form ->
       to_form(Map.put(form.params, lang, source), as: :chapter)
     end)}
  end

  @impl true
  def handle_event("save", %{"chapter" => fields} = params, socket) do
    %{profile: p, current_scope: scope} = socket.assigns
    socket = assign(socket, form: to_form(fields, as: :chapter))

    if params["intent"] == "publish" do
      result(
        socket,
        Incubators.publish_chapter(scope, p.group_id, p.revision, fields),
        gettext("Published")
      )
    else
      result(
        socket,
        Incubators.save_chapter(scope, p.group_id, p.revision, fields),
        gettext("Draft saved")
      )
    end
  end

  defp result(socket, {:ok, p}, notice),
    do: {:noreply, socket |> load(p) |> put_flash(:info, notice)}

  defp result(socket, {:error, :forbidden}, _),
    do: {:noreply, redirect(socket, to: "/manage/groups")}

  defp result(socket, {:error, reason}, _) do
    message =
      case reason do
        :stale ->
          gettext("The group changed. Reload before editing again.")

        :incomplete ->
          gettext("Enter a welcome before publishing.")

        _ ->
          gettext("Check the chapter address and welcome text. Your changes have not been saved.")
      end

    {:noreply, put_flash(socket, :error, message)}
  end

  attr :chapter, :map, required: true
  attr :locale, :string, required: true
  attr :page, :string, default: nil

  def trail(assigns) do
    city =
      chapter_name(assigns.chapter, assigns.locale) |> String.replace(~r/^Pause(?:AI|IA) +/, "")

    assigns = assign(assigns, :city, city)

    ~H"""
    <nav id="chapter-trail" aria-label={gettext("Breadcrumbs")} class="mx-auto max-w-6xl px-4 py-3">
      <ol class="flex flex-wrap items-baseline gap-x-1.5 text-xs sm:gap-x-2 sm:text-sm">
        <li>
          <.link
            href={if @locale == "fr", do: ~p"/fr/participer", else: ~p"/en/participate"}
            class="underline underline-offset-2"
          >{gettext("Get involved")}</.link>
        </li>
        <li aria-hidden="true" class="text-stone-500">/</li>
        <li>
          <.link href={IncubatorsLive.directory(@locale)} class="underline underline-offset-2">{gettext(
            "Local Groups"
          )}</.link>
        </li>
        <li aria-hidden="true" class="text-stone-500">/</li>
        <li :if={is_nil(@page)} aria-current="page" class="font-semibold">{@city}</li>
        <li :if={@page}>
          <.link
            href={~p"/groups/#{@chapter.slug}?#{[locale: @locale]}"}
            class="underline underline-offset-2"
          >{@city}</.link>
        </li>
        <li :if={@page} aria-hidden="true" class="text-stone-500">/</li>
        <li :if={@page} aria-current="page" class="font-semibold [overflow-wrap:anywhere]">
          {@page}
        </li>
      </ol>
    </nav>
    """
  end

  @impl true
  def render(%{live_action: :index} = assigns) do
    ~H"""
    <Layouts.management
      current_scope={@current_scope}
      flash={@flash}
      locale={@locale}
      active_tab="group-websites"
    >
      <section class="mx-auto max-w-4xl px-5 py-8">
        <h1 class="mb-5 text-3xl font-bold">{gettext("Group websites")}</h1>
        <p :if={@chapters == []}>
          {gettext("None of the groups you manage is published in the local directory.")}
        </p>
        <ul class="divide-y divide-stone-200">
          <li
            :for={chapter <- @chapters}
            class="flex flex-wrap items-center justify-between gap-3 py-4"
          >
            <strong>{if @locale == "fr", do: chapter.name_fr, else: chapter.name_en}</strong>
            <.link
              class="underline"
              href={~p"/manage/groups/#{chapter.group_id}/homepage?#{[locale: @locale]}"}
            >{gettext("Edit chapter homepage")}<span class="sr-only"> · {if @locale == "fr",
              do: chapter.name_fr,
              else: chapter.name_en}</span></.link>
          </li>
        </ul>
      </section>
    </Layouts.management>
    """
  end

  def render(assigns) do
    ~H"""
    <Layouts.app
      flash={@flash}
      locale={@locale}
      current_scope={@current_scope}
      active_tab={if @live_action == :edit, do: "group-websites"}
      translated_path={@path <> "?locale=" <> if(@locale == "fr", do: "en", else: "fr")}
    >
      <:chapter_trail :if={@live_action == :show}>
        <.trail chapter={@chapter} locale={@locale} />
      </:chapter_trail>
      <section class={[
        "mx-auto space-y-5 px-4",
        if(@live_action == :show, do: "!px-0", else: "max-w-4xl py-8")
      ]}>
        <%= if @live_action == :show do %>
          <div data-published-chapter>
            <.chapter_content group={@chapter} content={@chapter.content} locale={@locale} />
            <ChapterPagesLive.navigation chapter={@chapter} locale={@locale} />
          </div>
        <% else %>
          <.link href={IncubatorsLive.directory(@locale)} class="underline">{gettext("Local groups")}</.link>
          <h1 class="text-3xl font-bold">{gettext("Edit chapter homepage")}</h1>
          <.link
            class="underline"
            navigate={~p"/manage/groups/#{@profile.group_id}/homepage/history?#{[locale: @locale]}"}
          >{gettext("Version history")}</.link>
          <ChapterPagesLive.manage_link profile={@profile} locale={@locale} />
          <.form for={@form} id="chapter-form" phx-submit="save" class="space-y-4">
            <.input
              field={@form[:slug]}
              label={gettext("Chapter address under /groups/")}
              readonly={!!@profile.chapter_slug}
              required
            />
            <p class="text-sm">
              {PauseAiCaWeb.ChapterPageCopy.text(:home_limit)}
            </p>
            <details>
              <summary class="cursor-pointer underline">{gettext("Markdown guide")}</summary>
              <pre class="mt-2 whitespace-pre-wrap"><code>{gettext("## Next meetup\n\nJoin **local volunteers**.\n\n- Bring a friend\n- [Find an event](https://pauseai.ca/en/groups)")}</code></pre>
            </details>
            <.edition lang="en" form={@form} profile={@profile} />
            <details open={String.trim(@profile.chapter_draft["fr"] || "") != "" || @locale == "fr"}>
              <summary class="cursor-pointer underline">
                {gettext("French edition (optional)")}
              </summary>
              <.edition lang="fr" form={@form} profile={@profile} />
            </details>
            <div class="flex flex-wrap gap-3">
              <button type="submit" class="btn">{gettext("Save draft")}</button>
              <button
                type="submit"
                id="chapter-publish"
                name="intent"
                value="publish"
                class="btn btn-primary"
              >
                {gettext("Publish")}
              </button>
            </div>
          </.form>
        <% end %>
      </section>
    </Layouts.app>
    """
  end

  defp edition(assigns) do
    ~H"""
    <div class="space-y-2" id={"chapter-edition-#{@lang}"} data-chapter-editor>
      <.live_component
        module={PhoenixMarkdownEditor.Component}
        id={"chapter-editor-#{@lang}"}
        source={@form.params[@lang] || ""}
        name={"chapter[#{@lang}]"}
        label={if @lang == "en", do: gettext("English welcome"), else: gettext("French welcome")}
        render_preview={fn source -> preview(@profile, @lang, source) end}
        preview_label={gettext("Preview") <> " ↗"}
        preview_title={gettext("Draft preview")}
        popup_blocked_message={gettext("Allow the preview window, then try again.")}
        preview_open_message={gettext("Preview opened")}
        preview_updated_message={gettext("Preview updated")}
        preview_error_message={gettext("Preview unavailable. Your text is retained.")}
        disconnected_message={gettext("Connection interrupted; text retained in this page.")}
      />
      <.image_library />
    </div>
    """
  end

  def image_library(assigns) do
    ~H"""
    <details>
      <summary class="cursor-pointer underline">{gettext("Image library")}</summary>
      <div class="grid gap-3 sm:grid-cols-2">
        <button
          :for={{url, alt, credit} <- ChapterMarkdown.images()}
          type="button"
          data-snippet={"\n\n![#{alt}](#{url})\n\n*#{credit}*\n"}
          phx-click={JS.dispatch("chapter:insert-image")}
          class="text-left rounded border p-2"
        >
          <img src={url} alt={alt} loading="lazy" class="h-24 w-full object-cover" />
          <span>{gettext("Insert image")} · {credit}</span>
        </button>
      </div>
    </details>
    """
  end

  defp preview(group, locale, source) do
    chapter_content(%{
      __changed__: nil,
      group: group,
      content: %{locale => source},
      locale: locale
    })
    |> Phoenix.HTML.Safe.to_iodata()
    |> IO.iodata_to_binary()
  end

  defp chapter_content(assigns) do
    lang =
      if String.trim(assigns.content[assigns.locale] || "") != "",
        do: assigns.locale,
        else: if(assigns.locale == "en", do: "fr", else: "en")

    slug =
      if ChapterPagesLive.available?() do
        Map.get(assigns.group, :slug) || Map.get(assigns.group, :chapter_slug)
      end

    source = assigns.content[lang] || ""
    sections = if slug == "toronto", do: ChapterMarkdown.toronto_landing_sections(source)

    assigns =
      assign(assigns,
        content_lang: lang,
        photo: if(slug == "montreal", do: "montreal-square"),
        name: chapter_name(assigns.group, assigns.locale),
        sections: sections,
        welcome: if(is_nil(sections), do: ChapterMarkdown.render(source, slug))
      )

    ~H"""
    <TorontoLanding.landing
      :if={@sections}
      sections={@sections}
      name={@name}
      lang={@content_lang}
      locale={@locale}
    />
    <article :if={!@sections}>
      <.masthead title={@name} photo={@photo} focus="50% 70%">
        <p class="pa-lead">{gettext("A local chapter of PauseAI Canada.")}</p>
        <:actions>
          <.link
            href={IncubatorsLive.directory(@locale) <> "#group-#{@group.group_id}"}
            class="pa-btn pa-btn-ink"
          >{gettext("Get involved")}</.link>
          <.link :if={@group.events_url} href={@group.events_url} class="pa-btn pa-btn-line">{gettext(
            "Events"
          )}</.link>
        </:actions>
      </.masthead>
      <div class="pa-wrap pa-band grid items-start gap-10 md:grid-cols-[minmax(0,1.4fr)_minmax(0,1fr)]">
        <div class="space-y-6 text-lg">
          <.welcome_text html={@welcome.intro} lang={@content_lang} />
          <.welcome_text html={@welcome.body} lang={@content_lang} />
        </div>
        <figure
          :if={@welcome.photo != ""}
          lang={@content_lang}
          class="min-w-0 [&_img]:h-auto [&_img]:w-full"
        >
          {raw(@welcome.photo)}
          <figcaption :if={@welcome.caption != ""} class="mt-2 text-sm">
            {raw(@welcome.caption)}
          </figcaption>
        </figure>
      </div>
    </article>
    """
  end

  defp chapter_name(chapter, "fr"), do: chapter.name_fr
  defp chapter_name(chapter, _locale), do: chapter.name_en

  defp welcome_text(assigns) do
    ~H"""
    <div
      :if={@html != ""}
      lang={@lang}
      class="min-w-0 max-w-prose [overflow-wrap:anywhere] space-y-3 leading-relaxed [&_h1]:text-2xl [&_h2]:text-2xl [&_h3]:text-xl [&_a]:underline [&_ul]:list-disc [&_ol]:list-decimal [&_ul]:pl-6 [&_ol]:pl-6 [&_img]:rounded-xl"
    >
      {raw(@html)}
    </div>
    """
  end
end
