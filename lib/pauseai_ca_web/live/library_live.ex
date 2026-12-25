defmodule PauseAiCaWeb.LibraryLive do
  @moduledoc """
  The bilingual reading library and the Canadian voices behind it.

  Everything is available to everyone; the stages order the material, they do
  not gate it. Cards say plainly when the linked source is only available in the
  other language, so a French reader is never sent to an English page without
  warning.
  """

  use PauseAiCaWeb, :live_view

  alias PauseAiCa.Library
  alias PauseAiCa.Library.Reference
  alias PauseAiCa.Library.Resource
  alias PauseAiCa.Library.Voice

  @impl true
  def mount(_params, _session, socket) do
    locale = if socket.assigns.live_action == :fr, do: "fr", else: "en"
    Gettext.put_locale(PauseAiCaWeb.Gettext, locale)

    {:ok,
     socket
     |> assign(:locale, locale)
     |> assign(:page_title, page_title(locale))
     |> assign(:stages, Library.stages())
     |> assign(:voices, Library.voices(locale))
     |> assign(:signatories, Library.signatories())
     |> assign(
       :participation_context,
       PauseAiCa.Accounts.Onboarding.context(
         %{"locale" => locale, "from" => "home_footer"},
         socket.assigns[:learning_visitor_id]
       )
     )}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      flash={@flash}
      current_scope={@current_scope}
      locale={@locale}
      show_current_breadcrumb={false}
      translated_path={if(@locale == "fr", do: ~p"/en/learn", else: ~p"/fr/comprendre")}
    >
      <.masthead
        title={page_title(@locale)}
        lead={lede(@locale)}
        photo="montreal-humain"
        focus="60% 60%"
      >
        <:actions>
          <.link
            id="learn-self-assessment"
            navigate={if(@locale == "fr", do: ~p"/fr#questions", else: ~p"/en#questions")}
            class="pa-btn pa-btn-ink"
          >
            {gettext("Where do I stand?")}
          </.link>
        </:actions>
      </.masthead>

      <PauseAiCaWeb.LearningJourney.journey locale={@locale} current_scope={@current_scope} />
      <section id="voices">
        <div class="pa-wrap pa-band">
          <h2 class="font-heading text-3xl text-stone-950">
            {voices_heading(@locale)}
          </h2>
          <p class="mt-3 max-w-3xl leading-7 text-stone-600">{voices_note(@locale)}</p>

          <ul class="mt-8 grid gap-x-12 gap-y-14 lg:grid-cols-2">
            <li
              :for={voice <- @voices}
              id={"voice-#{voice.id}"}
              class="flex flex-col pt-4"
            >
              <h3 class="mt-3 font-heading text-2xl text-stone-950">{voice.name}</h3>
              <p class="mt-1 text-sm leading-6 text-stone-500">
                {Voice.affiliation(voice, @locale)}
              </p>

              <blockquote
                :for={quotation <- voice_quotes(voice, @locale)}
                class="mt-5"
              >
                <p class="font-heading text-xl font-light leading-8">
                  “{Voice.quote_text(quotation, @locale)}”
                </p>
                <footer class="mt-2 text-sm text-stone-500">
                  <a
                    href={quotation.url}
                    rel="noreferrer"
                    class="underline underline-offset-[.3em]"
                  >{publisher_name(quotation.source)}</a><span :if={quotation.said_on}>, {quotation.said_on}</span><span
                    :if={quotation.language != @locale}
                    class="ml-2 pa-tag"
                  >{quotation.language}</span>
                </footer>
              </blockquote>

              <div class="mt-5">
                <p class="text-xs font-bold text-stone-500">
                  {further_label(@locale)}
                </p>
                <ul class="mt-2 space-y-1.5">
                  <li :for={reference <- voice.references} class="leading-6">
                    <a
                      href={reference.url}
                      rel="noreferrer"
                      class="text-stone-900 underline underline-offset-[.3em]"
                    >{Reference.label(reference, @locale)}</a>
                    <span class="text-sm text-stone-500">· {publisher_name(reference.publisher)}</span>
                  </li>
                </ul>
              </div>
            </li>
          </ul>
        </div>
      </section>

      <section id="parliament" class="pa-wash">
        <div class="pa-wrap pa-band">
          <h2 class="font-heading text-3xl text-stone-950">
            {parliament_heading(@locale)}
          </h2>
          <p class="mt-3 max-w-3xl leading-7 text-stone-600">{parliament_note(@locale)}</p>

          <PauseAiCaWeb.Street.signatories locale={@locale} notes />

          <p class="mt-6">
            <a
              id="parliament-source"
              href={Library.statement_url(@locale)}
              rel="noreferrer"
              class="font-semibold text-stone-900 underline underline-offset-[.3em]"
            >
              {parliament_source(@locale)}
            </a>
          </p>
        </div>
      </section>

      <section id="reading" class="pa-wrap pa-band">
        <h2 class="font-heading text-3xl text-stone-950">
          {reading_heading(@locale)}
        </h2>

        <div :for={stage <- @stages} id={"stage-#{stage}"} class="pa-stage">
          <h3 class="font-heading text-2xl ">
            {Library.stage_label(stage, @locale)}
          </h3>

          <ul class="pa-readings">
            <li
              :for={resource <- Library.resources(stage) |> Enum.sort_by(&(&1.language != @locale))}
              id={"resource-#{resource.id}"}
              class="pa-reading"
            >
              <h4>
                <a href={~p"/learning/resources/#{resource.id}"} target="_blank" rel="noreferrer">
                  {Resource.copy(resource, @locale).title}<span class="sr-only">. {gettext(
                    "Opens in a new tab"
                  )}</span>
                </a>
              </h4>
              <p class="mt-2 leading-7 text-stone-700">
                {Resource.copy(resource, @locale).summary}
              </p>
              <p class="mt-2 flex flex-wrap items-center gap-2 text-sm text-stone-600">
                <span>{publisher_name(resource.publisher)}</span>
                <span :if={resource.author}>· {author_label(resource.author)}</span>
                <span
                  :if={resource.canadian}
                  class="pa-tag"
                >
                  {canadian_label(@locale)}
                </span>
                <span
                  :if={Resource.foreign_language?(resource, @locale)}
                  class="pa-tag"
                >
                  {resource.language}
                </span>
              </p>
              <.resource_bookmark
                title={Resource.copy(resource, @locale).title}
                current_scope={@current_scope}
                selected={!!@current_scope && resource.id in @current_scope.user.saved_resources}
                href={
                  if @current_scope,
                    do: ~p"/bookmarks/#{resource.id}?locale=#{@locale}",
                    else: ~p"/users/register?#{%{bookmark: resource.id, locale: @locale}}"
                }
                method={if @current_scope, do: "post", else: "get"}
              />
            </li>
          </ul>
        </div>
      </section>

      <section id="updates">
        <div id="local-participation" class="pa-wrap pa-band">
          <.live_component
            module={PauseAiCaWeb.ParticipationForm}
            id="participation-entry"
            locale={@locale}
            current_scope={@current_scope}
            intent="newsletter"
            city=""
            registration={false}
            context={@participation_context}
          />
        </div>
      </section>
    </Layouts.app>
    """
  end

  defp page_title(_locale), do: gettext("Should we slow AI down?")

  defp voice_quotes(voice, locale) do
    local = Enum.filter(voice.quotes, &(&1.language == locale))
    if local == [], do: voice.quotes, else: local
  end

  defp lede(_locale),
    do:
      gettext(
        "Researchers in Canada and elsewhere warn that advanced AI could escape human control. Read their arguments and the proposals for responding to that risk."
      )

  defp voices_heading(_locale), do: gettext("Canadian voices")

  defp voices_note(_locale),
    do:
      gettext(
        "Two of the three Turing Award winners for deep learning built their careers in Canada. Both now say the technology they created could escape human control."
      )

  defp parliament_heading(_locale), do: gettext("Parliamentarians have already signed")

  defp parliament_note(_locale),
    do:
      gettext(
        "Current and former Canadian parliamentarians from several parties have signed a statement calling for an international agreement to prohibit superintelligent AI. Read the statement and see who has signed."
      )

  defp author_label("Chaired by Yoshua Bengio"), do: gettext("Chaired by Yoshua Bengio")
  defp author_label("Founded by Yoshua Bengio"), do: gettext("Founded by Yoshua Bengio")
  defp author_label(author), do: author

  defp parliament_source(_locale), do: gettext("The statement and the full list of supporters")

  defp reading_heading(_locale), do: gettext("The arguments")

  defp further_label(_locale), do: gettext("Further reading")

  defp canadian_label(_locale), do: gettext("Canada")
end
