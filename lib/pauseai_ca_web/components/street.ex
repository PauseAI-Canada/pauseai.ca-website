defmodule PauseAiCaWeb.Street do
  @moduledoc """
  Shared pieces of the national front end: street photographs, their credits dialog
  and the masthead that opens every interior page.
  """
  use Phoenix.Component
  use Gettext, backend: PauseAiCaWeb.Gettext

  # Every photograph used by the national pages, with its rendered widths and its
  # intrinsic size at the largest width. `credits_dialog/1` names the photographers.
  @photos %{
    "bar-montreal" => {[420, 800], 800, 1900},
    "bar-toronto" => {[420, 800], 800, 1847},
    "montreal-banner" => {[800, 1600], 1600, 973},
    "montreal-chorus" => {[800, 1600], 1600, 1075},
    "montreal-futur" => {[800, 1600], 1600, 1184},
    "montreal-humain" => {[800, 1600], 1600, 1280},
    "montreal-march" => {[600, 1200], 1200, 960},
    "montreal-square" => {[900, 1800], 1800, 1008},
    "montreal-talk" => {[700, 1300], 1300, 1253},
    "toronto-courthouse" => {[800, 1600], 1600, 961},
    "toronto-crew" => {[800, 1600], 1600, 960},
    "toronto-deal" => {[800, 1600], 1600, 1067},
    "toronto-march" => {[800, 1600], 1600, 939},
    "toronto-square" => {[900, 1800, 2300], 2300, 951},
    "toronto-steer" => {[600, 1100], 1100, 1288},
    "toronto-treaty-now" => {[800, 1500], 1500, 1063}
  }

  def photos, do: @photos

  attr :name, :string, required: true
  attr :sizes, :string, default: "100vw"
  attr :eager, :boolean, default: false
  attr :rest, :global

  def street_photo(assigns) do
    {widths, width, height} = Map.fetch!(@photos, assigns.name)

    assigns =
      assign(assigns,
        width: width,
        height: height,
        alt: photo_alt(assigns.name),
        src: path(assigns.name, List.last(widths)),
        srcset: Enum.map_join(widths, ", ", &"#{path(assigns.name, &1)} #{&1}w")
      )

    ~H"""
    <img
      src={@src}
      srcset={@srcset}
      sizes={@sizes}
      width={@width}
      height={@height}
      alt={@alt}
      loading={if !@eager, do: "lazy"}
      decoding={if !@eager, do: "async"}
      fetchpriority={if @eager, do: "high"}
      {@rest}
    />
    """
  end

  @doc "The four pages under About, shown at the top of each of them."
  attr :current, :atom, required: true, values: [:about, :outlook, :actions, :team]
  attr :locale, :string, required: true

  def about_tabs(assigns) do
    fr? = assigns.locale == "fr"

    assigns =
      assign(assigns, :tabs, [
        {:about, gettext("About"), if(fr?, do: "/fr/a-propos", else: "/en/about")},
        {:outlook, gettext("Outlook 2027"),
         if(fr?, do: "/fr/perspectives-2027", else: "/en/outlook-2027")},
        {:actions, gettext("Recent actions"),
         if(fr?, do: "/fr/nos-actions", else: "/en/our-actions")},
        {:team, gettext("Our team"), if(fr?, do: "/fr/equipe", else: "/en/team")}
      ])

    ~H"""
    <nav id="about-tabs" class="pa-tabs" aria-label={gettext("About PauseAI Canada")}>
      <a :for={{id, label, href} <- @tabs} href={href} aria-current={if id == @current, do: "page"}>{label}</a>
    </nav>
    """
  end

  @doc "A quiet button that opens the site's one photo-credits dialog."
  attr :class, :string, default: nil

  def credits_toggle(assigns) do
    ~H"""
    <button type="button" popovertarget="photo-credits" class={["pa-credits", @class]}>
      {gettext("Credits")}
    </button>
    """
  end

  @doc "Every photographer credited on the site, in one dialog. Rendered once by the layout."
  def credits_dialog(assigns) do
    assigns =
      assign(assigns, :credits, [
        {gettext("Montréal, September 26, 2026"), "Clara Lacasse", nil, nil},
        {gettext("Montréal, November 14, 2026"), "Clara Lacasse",
         "https://drive.google.com/drive/folders/1slbLd1MK7VrmGv4iDeBUdCCuKZ4SGKW7", nil},
        {gettext("Toronto, November 14, 2026"), "David Akio Grant", "https://davidakiogrant.com/",
         "PauseAI Toronto"}
      ])

    ~H"""
    <div
      id="photo-credits"
      class="pa-dialog"
      popover
      role="dialog"
      aria-labelledby="photo-credits-title"
    >
      <.dialog_close target="photo-credits" />
      <h2 id="photo-credits-title">{gettext("Photo credits")}</h2>
      <dl>
        <div :for={{place, name, url, group} <- @credits}>
          <dt>{place}</dt>
          <dd>
            <a :if={url} href={url} target="_blank" rel="noopener noreferrer">{name}</a><span :if={
              !url
            }>{name}</span><span :if={group}>, {group}</span>
          </dd>
        </div>
      </dl>
    </div>
    """
  end

  attr :target, :string, required: true

  def dialog_close(assigns) do
    ~H"""
    <button
      type="button"
      class="pa-dialog-close"
      popovertarget={@target}
      popovertargetaction="hide"
      aria-label={gettext("Close")}
    >
      <span aria-hidden="true">×</span>
    </button>
    """
  end

  @doc "The parliamentarians who signed, by chamber, set large with their party beside them."
  attr :locale, :string, required: true
  attr :notes, :boolean, default: false

  def signatories(assigns) do
    assigns = assign(assigns, :people, PauseAiCa.Library.signatories())

    ~H"""
    <div class="pa-signed">
      <div :for={
        {chamber, label} <- [commons: gettext("House of Commons"), senate: gettext("Senate")]
      }>
        <h3>{label}</h3>
        <ul>
          <li :for={person <- Enum.filter(@people, &(&1.chamber == chamber))}>
            <span class="pa-signed-name">{person.name}</span>
            <span class="pa-signed-party">
              {affiliation(person, @locale)}<span :if={
                @notes && PauseAiCa.Library.Signatory.note(person, @locale)
              }>. {PauseAiCa.Library.Signatory.note(person, @locale)}</span>
            </span>
          </li>
        </ul>
      </div>
    </div>
    """
  end

  # Senate groups are known by initials the public rarely recognizes.
  @senate_groups %{
    "CSG" => {"Canadian Senators Group", "Groupe des sénateurs canadiens"},
    "ISG" => {"Independent Senators Group", "Groupe des sénateurs indépendants"},
    "PSG" => {"Progressive Senate Group", "Groupe progressiste du Sénat"}
  }
  defp affiliation(person, locale) do
    case Map.get(@senate_groups, person.party["en"]) do
      nil -> PauseAiCa.Library.Signatory.party(person, locale)
      {_en, fr} when locale == "fr" -> fr
      {en, _fr} -> en
    end
  end

  @doc "Opens an interior page. A photograph is optional; without one it is type only."
  attr :title, :string, required: true
  attr :lead, :string, default: nil
  attr :photo, :string, default: nil
  attr :focus, :string, default: "50% 50%", doc: "object-position of the photograph"
  attr :id, :string, default: nil
  slot :before
  slot :actions
  slot :inner_block

  def masthead(assigns) do
    ~H"""
    <header id={@id} class={["pa-masthead", @photo && "has-photo"]}>
      <div class={!@photo && "pa-wrap"}>
        <div class="pa-masthead-copy">
          {render_slot(@before)}
          <h1 class="font-heading">{@title}</h1>
          <p :if={@lead not in [nil, ""]} class="pa-lead">{@lead}</p>
          {render_slot(@inner_block)}
          <div :if={@actions != []} class="pa-masthead-actions">{render_slot(@actions)}</div>
        </div>
      </div>
      <figure :if={@photo} class="pa-masthead-photo">
        <.street_photo
          name={@photo}
          sizes="(min-width: 900px) 48vw, 100vw"
          eager
          style={"object-position: #{@focus}"}
        />
        <figcaption><.credits_toggle /></figcaption>
      </figure>
    </header>
    """
  end

  defp path(name, width),
    do: PauseAiCaWeb.Endpoint.static_path("/images/street/#{name}-#{width}.webp")

  defp photo_alt("bar-montreal"),
    do: gettext("A volunteer in Montréal holds a giant round pause button.")

  defp photo_alt("bar-toronto"),
    do: gettext("A marcher in Toronto holds a hand-painted stop sign reading “Global pause now”.")

  defp photo_alt("montreal-banner"),
    do: gettext("Demonstrators holding a PauseAI banner and signs at Phillips Square")

  defp photo_alt("montreal-chorus"),
    do: gettext("Demonstrators holding signs calling for a worldwide pause on AI")

  defp photo_alt("montreal-futur"),
    do:
      gettext(
        "Demonstrators in Montréal hold signs reading “Le futur est humain!” and “Non à l’IA incontrôlable”."
      )

  defp photo_alt("montreal-humain"),
    do: gettext("Hand-lettered French signs raised against the Montréal skyline.")

  defp photo_alt("montreal-march"),
    do:
      gettext(
        "Montréal marchers gathered behind the orange PauseAI banner with signs calling for an AI treaty on November 14."
      )

  defp photo_alt("montreal-square"),
    do: gettext("Passersby stop to read the signs at Phillips Square in Montréal.")

  defp photo_alt("montreal-talk"),
    do: gettext("A PauseAI volunteer explains the call for a pause to two people in Montréal.")

  defp photo_alt("toronto-courthouse"),
    do: gettext("Marchers with signs and a long banner on University Avenue in Toronto.")

  defp photo_alt("toronto-crew"),
    do: gettext("Four PauseAI volunteers with signs in front of the Toronto sign.")

  defp photo_alt("toronto-deal"),
    do:
      gettext(
        "A marcher carries a sign reading “Make a deal: pause AI”, with the CN Tower behind."
      )

  defp photo_alt("toronto-march"),
    do: gettext("Marchers walk along a downtown Toronto sidewalk with PauseAI signs.")

  defp photo_alt("toronto-square"),
    do: gettext("Marchers gather with signs and a banner at Nathan Phillips Square in Toronto.")

  defp photo_alt("toronto-steer"),
    do: gettext("A marcher holds a sign reading “If you can’t steer, don’t race”.")

  defp photo_alt("toronto-treaty-now"),
    do: gettext("A marcher raises a sign reading “AI treaty now” outside a Toronto courthouse.")
end
