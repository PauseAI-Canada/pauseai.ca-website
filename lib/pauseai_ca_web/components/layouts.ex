defmodule PauseAiCaWeb.Layouts do
  @moduledoc """
  This module holds layouts and related functionality
  used by your application.
  """
  use PauseAiCaWeb, :html

  # Embed all files in layouts/* within this module.
  # The default root.html.heex file contains the HTML
  # skeleton of your application, namely HTML headers
  # and other static content.
  embed_templates "layouts/*"

  @doc """
  Renders your app layout.

  This function is typically invoked from every template,
  and it often contains your application menu, sidebar,
  or similar.

  ## Examples

      <Layouts.app flash={@flash}>
        <h1>Content</h1>
      </Layouts.app>

  """
  attr :flash, :map, required: true, doc: "the map of flash messages"

  attr :current_scope, :map,
    default: nil,
    doc: "the current [scope](https://phoenix.hexdocs.pm/scopes.html)"

  attr :locale, :string, default: nil

  attr :translated_path, :string,
    default: nil,
    doc: "where the language switch should go; defaults to the other home page"

  attr :promote_warning_shot, :boolean,
    default: true,
    doc: "whether to show the site-wide warning-shot banner and prompt"

  attr :show_announcements, :boolean, default: true
  attr :show_menu_countdown, :boolean, default: true

  slot :chapter_trail
  slot :management_navigation
  attr :breadcrumb_context, :map, default: %{}
  attr :breadcrumb_scope, :string, default: nil
  attr :show_current_breadcrumb, :boolean, default: true
  attr :active_tab, :string, default: nil
  slot :inner_block, required: true

  def app(assigns) do
    locale = assigns.locale || Gettext.get_locale(PauseAiCaWeb.Gettext)

    items =
      if assigns.current_scope,
        do: PauseAiCaWeb.Navigation.assemble(assigns.current_scope, locale),
        else: []

    assigns =
      assigns
      |> assign(:navigation_items, items)
      |> assign(:locale, locale)
      |> assign(:learn_items, learn_items(locale))
      |> assign(
        :campaign_countdown,
        PauseAiCa.Donations.Campaign.countdown(PauseAiCa.Donations.Pages.published())
      )

    assigns =
      assign(
        assigns,
        :menu_countdown,
        if(assigns.show_menu_countdown, do: assigns.campaign_countdown)
      )

    ~H"""
    <a href="#main-content" class="pa-skip">{gettext("Skip to content")}</a>
    <PauseAiCaWeb.NovemberMarchesBanner.banner :if={@show_announcements} />
    <header
      id="site-header"
      phx-hook=".HeaderHeight"
      class="sticky top-0 z-40"
    >
      <.signed_in_navigation
        :if={@current_scope}
        current_scope={@current_scope}
        locale={@locale}
        translated_path={@translated_path}
        countdown={@menu_countdown}
        learn_items={@learn_items}
        items={@navigation_items}
        active_tab={@active_tab}
      />
      <nav
        :if={!@current_scope}
        data-journey-start
        class="pa-nav"
        aria-label="Main navigation"
      >
        <a
          href={if(@locale == "fr", do: ~p"/fr", else: ~p"/en")}
          aria-label={if @locale == "fr", do: "PauseIA Canada", else: "PauseAI Canada"}
          class="pa-brand"
        >
          <span class="relative inline-flex shrink-0">
            <img
              src={~p"/images/pauseai-canada-logo.png"}
              alt=""
              width="40"
              height="40"
              class="size-10"
            />
            <span
              :if={PauseAiCa.Environment.badged?()}
              class="pointer-events-none absolute left-1/2 top-1/4 -translate-x-1/2 -translate-y-1/2 rotate-[-12deg] rounded-[3px] px-1.5 py-0.5 text-[10px] font-black uppercase leading-none tracking-wide text-white"
              style={"background: #{env_badge_colour()}"}
            >
              {PauseAiCa.Environment.label()}
            </span>
          </span>
          <span class="pa-brand-name">{gettext("PauseAI Canada")}</span>
        </a>
        <details id="learn-menu" class="act-menu pa-wide-only relative">
          <summary>{gettext("Learn")}</summary>
          <div class="pa-panel">
            <.link
              :for={{id, label, href} <- @learn_items}
              id={"learn-#{id}"}
              href={if(id == "rogue-game", do: href)}
              navigate={if(id != "rogue-game", do: href)}
              data-rogue-launch={if(id == "rogue-game", do: "true")}
            >{label}</.link>
          </div>
        </details>
        <.link
          id="events-link"
          class="pa-nav-link pa-wide-only"
          href={if(@locale == "fr", do: ~p"/fr/evenements", else: ~p"/en/events")}
        >{gettext("Events")}</.link>
        <%!-- The menu is CSS-only, so it still works before JavaScript loads. --%>
        <details id="involvement-menu" class="act-menu relative">
          <summary>
            <span class="pa-wide-only">{gettext("Get involved")}</span>
            <span class="sr-only pa-narrow-only">{gettext("Menu")}</span>
            <.icon name="hero-bars-3" class="pa-menu-icon size-8" />
          </summary>
          <div class="pa-panel">
            <div class="pa-narrow-only">
              <h2>{gettext("Learn")}</h2>
              <.link
                :for={{id, label, href} <- @learn_items}
                id={"mobile-learn-#{id}"}
                href={if(id == "rogue-game", do: href)}
                navigate={if(id != "rogue-game", do: href)}
                data-rogue-launch={if(id == "rogue-game", do: "true")}
              >{label}</.link>
            </div>
            <.link
              class="pa-narrow-only pa-menu-top"
              href={if(@locale == "fr", do: ~p"/fr/evenements", else: ~p"/en/events")}
            >{gettext("Events")}</.link>
            <h2 class="pa-narrow-only">{gettext("Get involved")}</h2>
            <.participation_links locale={@locale} prefix="act-" />
            <div class="pa-narrow-only">
              <h2>{gettext("PauseAI Canada")}</h2>
              <.link href={if(@locale == "fr", do: ~p"/fr/a-propos", else: ~p"/en/about")}>{gettext(
                "About"
              )}</.link>
              <.link href={
                if(@locale == "fr", do: ~p"/fr/perspectives-2027", else: ~p"/en/outlook-2027")
              }>{gettext("Outlook 2027")}</.link>
              <.link href={if @locale == "fr", do: ~p"/fr/nos-actions", else: ~p"/en/our-actions"}>{gettext(
                "Recent actions"
              )}</.link>
              <.link href={if(@locale == "fr", do: ~p"/fr/equipe", else: ~p"/en/team")}>{gettext(
                "Our team"
              )}</.link>
              <.link href={~p"/users/log-in?#{%{from: "header", locale: @locale}}"}>{pgettext(
                "header account entry",
                "Sign in"
              )}</.link>
            </div>
          </div>
        </details>
        <.link
          class="pa-nav-link pa-wide-only"
          href={if(@locale == "fr", do: ~p"/fr/a-propos", else: ~p"/en/about")}
        >{gettext("About")}</.link>
        <.language_toggle id="language-toggle" locale={@locale} path={@translated_path} />
        <.link
          id="account-entry"
          class="pa-nav-link pa-signin"
          href={~p"/users/log-in?#{%{from: "header", locale: @locale}}"}
        >
          {pgettext("header account entry", "Sign in")}
        </.link>
        <PauseAiCaWeb.CampaignCountdown.timer
          :if={@menu_countdown}
          id="menu-countdown"
          state={@menu_countdown}
          compact
        />
        <.link
          id="donate-link"
          navigate={if @locale == "fr", do: ~p"/fr/faire-un-don", else: ~p"/en/donate"}
          class="pa-donate"
        >{pgettext("header donation link", "Donate")}</.link>
      </nav>
      <script :type={Phoenix.LiveView.ColocatedHook} name=".HeaderHeight">
        export default {
          mounted() {
            this.measureHeader = () => {
              const bounds = this.el.getBoundingClientRect()
              document.documentElement.style.setProperty('--header-height', `${Math.ceil(bounds.height)}px`)
              document.documentElement.style.setProperty('--header-bottom', `${Math.ceil(bounds.bottom)}px`)
            }
            this.onHeaderScroll = () => {
              if (this.headerFrame) return
              this.headerFrame = requestAnimationFrame(() => {
                this.headerFrame = null
                this.measureHeader()
              })
            }
            window.addEventListener('scroll', this.onHeaderScroll, {passive: true})
            this.headerObserver = new ResizeObserver(this.measureHeader)
            this.headerObserver.observe(this.el)
            this.measureHeader()
          },
          updated() { this.measureHeader() },
          destroyed() {
            this.headerObserver.disconnect()
            window.removeEventListener('scroll', this.onHeaderScroll)
            if (this.headerFrame) cancelAnimationFrame(this.headerFrame)
          }
        }
      </script>
    </header>

    <div
      :if={@show_announcements}
      id="announcement-banners"
      class="sticky top-[var(--header-height)] z-30"
    >
      <a
        :if={@campaign_countdown}
        id="fundraising-campaign-banner"
        data-campaign-promotion
        data-campaign-closes-at={DateTime.to_iso8601(@campaign_countdown.closes_at)}
        href={if @locale == "fr", do: ~p"/fr/faire-un-don", else: ~p"/en/donate"}
        class="flex flex-wrap items-center justify-center gap-x-4 gap-y-1 bg-black px-4 py-2.5 text-center text-white hover:bg-stone-800 focus-visible:outline-2 focus-visible:outline-offset-[-3px] focus-visible:outline-white"
      >
        <span class="text-pretty font-semibold">{gettext("Help build the movement for an AI pause")}</span>
        <span class="text-sm">{PauseAiCaWeb.CampaignCountdown.deadline(@campaign_countdown)}</span>
        <span class="whitespace-nowrap text-sm font-semibold underline underline-offset-4">
          {gettext("Support the campaign")}
        </span>
      </a>

      <script :type={Phoenix.LiveView.ColocatedHook} name=".TrackOutbound">
        export default {
          mounted() {
            const donation = () => {
              const destination = this.el.dataset.donation
              if (!["manifund", "brochure"].includes(destination)) return
              const signal = destination === "brochure" ? "brochure_opened" : "donation_link_opened"
              const csrfToken = document.querySelector("meta[name='csrf-token']")?.content
              fetch(`/engagement/donation-links/${destination}`, {
                method: "POST",
                headers: {"x-csrf-token": csrfToken},
                keepalive: true
              }).catch(() => {})

              try {
                if (localStorage.getItem("pauseai-ca:analytics-consent") === "granted" &&
                    window.gtag && window.pauseaiSignupAnalytics.publicPage()) {
                  window.gtag("event", signal, {
                    destination,
                    page_location: window.pauseaiSignupAnalytics.publicLocation(),
                    page_referrer: window.location.origin
                  })
                }
              } catch (_) { /* Tracking never blocks opening the donation page. */ }
            }
            this.el.addEventListener("auxclick", event => {
              if (event.button === 1 && this.el.dataset.donation) donation()
            })
            this.el.addEventListener("click", () => {
              if (this.el.dataset.donation) {
                donation()
                return
              }
              const event = this.el.dataset.event
              const csrfToken = document.querySelector("meta[name='csrf-token']")?.content

              fetch(`/engagement/event-links/${event}`, {
                method: "POST",
                headers: {"x-csrf-token": csrfToken},
                keepalive: true
              }).catch(() => {})

              if (window.gtag) {
                window.gtag("event", "select_content", {
                  content_type: "event_recap",
                  content_id: event
                })
              }
            })
          }
        }
      </script>
    </div>

    {render_slot(@management_navigation)}
    {render_slot(@chapter_trail)}
    <div
      :if={@chapter_trail == []}
      class={[
        "mx-auto max-w-6xl px-5 pt-3",
        @active_tab && "workspace-trail",
        !@show_current_breadcrumb && "breadcrumb-links-only"
      ]}
    >
      <span
        :if={
          @active_tab &&
            Enum.any?(@navigation_items, &(&1.area == :manage and &1.id == "pauseai." <> @active_tab))
        }
        class="workspace-root"
        data-journey-start
      >
        <.link href={~p"/manage?#{[locale: @locale]}"}>{gettext("Manage")}</.link>
        <span aria-hidden="true">›</span>
      </span>
      <PhoenixAppShell.Components.breadcrumbs
        label={gettext("Breadcrumbs")}
        scope={(if @current_scope && @current_scope.user, do: @current_scope.user.id, else: "guest") <> if(@breadcrumb_scope, do: ":" <> @breadcrumb_scope, else: "")}
        current_label={gettext("Current page")}
        context_json={Jason.encode!(@breadcrumb_context)}
      />
    </div>
    <main id="main-content" tabindex="-1">
      {render_slot(@inner_block)}
    </main>

    <footer id="site-footer">
      <div class="pa-wrap pa-foot">
        <div class="pa-foot-top">
          <div>
            <p class="pa-foot-brand">
              {gettext("Hear about meetings, marches and AI policy in Canada")}
            </p>
            <.link
              href={
                if @locale == "fr",
                  do: ~p"/fr/participer?intent=newsletter&from=home_footer",
                  else: ~p"/en/participate?intent=newsletter&from=home_footer"
              }
              class="pa-btn pa-btn-line mt-6"
            >{pgettext("homepage CTA", "Get updates")}</.link>
          </div>
          <div class="pa-foot-cols">
            <div>
              <h2>{gettext("Take action")}</h2>
              <.link href={
                if @locale == "fr", do: ~p"/fr/contacter-votre-depute", else: ~p"/en/contact-your-mp"
              }>{gettext("Email your MP")}</.link>
              <.link href={if(@locale == "fr", do: ~p"/fr/evenements", else: ~p"/en/events")}>{gettext(
                "Events"
              )}</.link>
              <.link href={if(@locale == "fr", do: ~p"/fr/groupes", else: ~p"/en/groups")}>{gettext(
                "Local groups"
              )}</.link>
              <.link href={if @locale == "fr", do: ~p"/fr/faire-un-don", else: ~p"/en/donate"}>{gettext(
                "Donate"
              )}</.link>
              <.link href={if(@locale == "fr", do: ~p"/fr/aide", else: ~p"/en/help")}>{gettext("Help")}</.link>
            </div>
            <div>
              <h2>{gettext("PauseAI Canada")}</h2>
              <.link href={if(@locale == "fr", do: ~p"/fr/a-propos", else: ~p"/en/about")}>{gettext(
                "About"
              )}</.link>
              <.link href={if(@locale == "fr", do: ~p"/fr/equipe", else: ~p"/en/team")}>{gettext(
                "Team"
              )}</.link>
              <.link
                id="footer-our-actions"
                href={if @locale == "fr", do: ~p"/fr/nos-actions", else: ~p"/en/our-actions"}
              >{gettext("Our actions")}</.link>
              <.link href={if(@locale == "fr", do: ~p"/fr/strategie", else: ~p"/en/strategy")}>{gettext(
                "Our strategy"
              )}</.link>
              <.link href={if(@locale == "fr", do: ~p"/fr/confidentialite", else: ~p"/en/privacy")}>{gettext(
                "Privacy"
              )}</.link>
            </div>
            <nav aria-label={gettext("PauseAI Canada social accounts")}>
              <h2>{gettext("Follow us")}</h2>
              <.link
                :for={
                  {platform, url} <- [
                    {"Instagram", "https://www.instagram.com/pauseaicanada/"},
                    {"Bluesky", "https://bsky.app/profile/pauseaicanada.bsky.social"},
                    {"X", "https://x.com/pauseaicanada"}
                  ]
                }
                href={url}
                target="_blank"
                rel="me noopener noreferrer"
                aria-label={gettext("%{platform} (opens in a new tab)", platform: platform)}
              >
                {platform}
              </.link>
            </nav>
          </div>
        </div>
        <div class="pa-foot-legal">
          <span>{gettext("PauseAI Canada is a federally incorporated not-for-profit.")}</span>
          <span>{gettext("Corporation number")} 1819452-1</span>
          <.link
            id="hosting-location"
            href={if(@locale == "fr", do: ~p"/fr/a-propos#technical", else: ~p"/en/about#technical")}
          >{gettext("Made in Canada")} <span aria-hidden="true">🇨🇦</span></.link>
          <PauseAiCaWeb.Street.credits_toggle />
        </div>
      </div>
    </footer>
    <PauseAiCaWeb.Street.credits_dialog />

    <.flash_group flash={@flash} />
    <.analytics measurement_id={analytics_id()} locale={@locale} />
    <div
      :if={Phoenix.Flash.get(@flash, :signup_metric)}
      id="signup-success-event"
      phx-hook=".SignupSuccess"
      phx-update="ignore"
      hidden
      data-event={Phoenix.Flash.get(@flash, :signup_metric)}
    />
    <script :type={Phoenix.LiveView.ColocatedHook} name=".SignupSuccess">
      export default {
        mounted() {
          try { window.pauseaiSignupAnalytics.queue(JSON.parse(this.el.dataset.event)) } catch (_e) {}
        }
      }
    </script>
    """
  end

  defp analytics_id, do: Application.get_env(:pauseai_ca, :ga_measurement_id)

  # Red for the environment that looks most like production and is not it.
  defp env_badge_colour do
    if PauseAiCa.Environment.label() == "STAGING", do: "#b91c1c", else: "#1d4ed8"
  end

  # The remaining PauseAI Global actions leave this site, so each says where it
  # goes rather than pretending to be a local page.

  @doc """
  Shows the flash group with standard titles and content.

  ## Examples

      <.flash_group flash={@flash} />
  """
  attr :flash, :map, required: true, doc: "the map of flash messages"
  attr :id, :string, default: "flash-group", doc: "the optional id of flash container"

  def flash_group(assigns) do
    ~H"""
    <div
      id={@id}
      aria-live="polite"
      class="pointer-events-none fixed left-1/2 top-[calc(var(--header-bottom,var(--header-height))+0.75rem)] z-50 flex w-[calc(100%-2rem)] max-w-96 -translate-x-1/2 flex-col gap-2"
    >
      <.flash kind={:info} flash={@flash} />
      <.flash kind={:error} flash={@flash} />

      <.flash
        id="client-error"
        kind={:error}
        title={gettext("We can't find the internet")}
        phx-disconnected={
          show(".phx-client-error #client-error")
          |> JS.remove_attribute("hidden", to: ".phx-client-error #client-error")
        }
        phx-connected={hide("#client-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>

      <.flash
        id="server-error"
        kind={:info}
        title={gettext("Connection interrupted")}
        phx-disconnected={
          show(".phx-server-error #server-error")
          |> JS.remove_attribute("hidden", to: ".phx-server-error #server-error")
        }
        phx-connected={hide("#server-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>
    </div>
    """
  end

  @doc """
  Provides dark vs light theme toggle based on themes defined in app.css.

  See <head> in root.html.heex which applies the theme before page load.
  """
  def theme_toggle(assigns) do
    ~H"""
    <div class="card relative flex flex-row items-center border-2 border-base-300 bg-base-300 rounded-full">
      <div class="absolute w-1/3 h-full rounded-full border-1 border-base-200 bg-base-100 brightness-200 left-0 [[data-theme=light]_&]:left-1/3 [[data-theme=dark]_&]:left-2/3 [[data-theme-source=system]_&]:!left-0 transition-[left]" />

      <button
        class="flex p-2 cursor-pointer w-1/3"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="system"
      >
        <.icon name="hero-computer-desktop-micro" class="size-4 opacity-75 hover:opacity-100" />
      </button>

      <button
        class="flex p-2 cursor-pointer w-1/3"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="light"
      >
        <.icon name="hero-sun-micro" class="size-4 opacity-75 hover:opacity-100" />
      </button>

      <button
        class="flex p-2 cursor-pointer w-1/3"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="dark"
      >
        <.icon name="hero-moon-micro" class="size-4 opacity-75 hover:opacity-100" />
      </button>
    </div>
    """
  end

  attr :locale, :string, required: true
  attr :prefix, :string, required: true

  defp participation_links(assigns) do
    ~H"""
    <.link
      :if={Application.get_env(:pauseai_ca, :incubators_enabled, false)}
      id={@prefix <> "local-groups"}
      href={if(@locale == "fr", do: "/fr/groupes", else: "/en/groups")}
      class="block px-4 py-3 font-semibold hover:bg-brand-wash"
    >{gettext("Local groups")}</.link>
    <.link
      id={@prefix <> "help"}
      href={if(@locale == "fr", do: ~p"/fr/aide", else: ~p"/en/help")}
      class="block px-4 py-3 font-semibold hover:bg-brand-wash"
    >{gettext("Help")}</.link>
    <.link
      id={@prefix <> "contact-mp"}
      navigate={
        if(@locale == "fr", do: ~p"/fr/contacter-votre-depute", else: ~p"/en/contact-your-mp")
      }
      class="block px-4 py-3 font-semibold hover:bg-brand-wash"
    >{gettext("Email your MP")}</.link>
    <.link
      id={@prefix <> "solo"}
      navigate={
        if(@locale == "fr",
          do: ~p"/fr/participer?intent=account",
          else: ~p"/en/participate?intent=account"
        )
      }
      class="block px-4 py-3 font-semibold hover:bg-brand-wash"
    >{gettext("Record my actions")}</.link>
    <.link
      :if={!Application.get_env(:pauseai_ca, :incubators_enabled, false)}
      id={@prefix <> "local"}
      navigate={
        if(@locale == "fr",
          do: ~p"/fr/participer?intent=waitlist",
          else: ~p"/en/participate?intent=waitlist"
        )
      }
      class="block px-4 py-3 font-semibold hover:bg-brand-wash"
    >{gettext("Join or help a local group")}</.link>
    <a
      href="https://pauseai-shop.fourthwall.com/"
      class="block px-4 py-3 font-semibold hover:bg-brand-wash"
    >{gettext("Shop")}</a>
    """
  end

  attr :learn_items, :list, required: true
  attr :prefix, :string, required: true

  defp learning_links(assigns) do
    ~H"""
    <.link
      :for={{id, label, href} <- @learn_items}
      id={@prefix <> id}
      href={if id == "rogue-game", do: href}
      navigate={if id != "rogue-game", do: href}
      data-rogue-launch={if id == "rogue-game", do: "true"}
      class="section-public-link"
    >{label}</.link>
    """
  end

  attr :id, :string, required: true
  attr :label, :string, required: true
  attr :area, :atom, required: true
  attr :items, :list, required: true
  attr :active_id, :string, default: nil

  defp section_menu(assigns) do
    ~H"""
    <details :if={Enum.any?(@items, &(&1.area == @area))} id={@id} class="act-menu section-menu">
      <summary>{@label}</summary>
      <div :if={@area == :manage} class="section-menu-panel manage-panel">
        <.link
          href={~p"/manage?#{[locale: Gettext.get_locale(PauseAiCaWeb.Gettext)]}"}
          class="section-public-link manage-overview"
        >{gettext("Manage overview")}</.link>
        <div class="manage-sections">
          <div :for={section <- PauseAiCaWeb.Navigation.manage_sections(@items)}>
            <p class="section-menu-heading">{section.label}</p>
            <PhoenixAppShell.Components.navigation
              id={
                if section.key == "people", do: @id <> "-navigation", else: @id <> "-" <> section.key
              }
              items={section.items}
              area={:manage}
              label={section.label}
              area_labels={PauseAiCaWeb.Navigation.area_labels()}
              active_id={@active_id}
              compact
            />
          </div>
        </div>
      </div>
      <div :if={@area != :manage} class="section-menu-panel">
        <PhoenixAppShell.Components.navigation
          id={@id <> "-navigation"}
          items={@items}
          area={@area}
          label={@label}
          area_labels={PauseAiCaWeb.Navigation.area_labels()}
          active_id={@active_id}
          compact
        />
      </div>
    </details>
    """
  end

  attr :locale, :string, required: true
  attr :path, :string, default: nil
  attr :id, :string, default: nil

  # One control, two positions: the whole switch leads to the other edition.
  defp language_toggle(assigns) do
    ~H"""
    <a
      id={@id}
      class="pa-lang"
      data-locale={@locale}
      href={@path || if(@locale == "fr", do: ~p"/en", else: ~p"/fr")}
      lang={if @locale == "fr", do: "en", else: "fr"}
      hreflang={if @locale == "fr", do: "en", else: "fr"}
    >
      <span aria-hidden="true" data-on={to_string(@locale != "fr")}>EN</span>
      <span aria-hidden="true" data-on={to_string(@locale == "fr")}>FR</span>
      <span class="sr-only">{gettext("Français")}</span>
    </a>
    """
  end

  attr :current_scope, :map, required: true
  attr :locale, :string, required: true
  attr :translated_path, :string, default: nil
  attr :countdown, :map, default: nil
  attr :learn_items, :list, required: true
  attr :active_tab, :string, default: nil

  attr :items, :list, required: true

  defp signed_in_navigation(assigns) do
    assigns =
      assign(assigns,
        active_id: if(assigns.active_tab, do: "pauseai." <> assigns.active_tab)
      )

    ~H"""
    <nav
      id="section-navigation"
      class="signed-section-navigation"
      aria-label={gettext("Main navigation")}
      data-journey-start
    >
      <details id="brand-menu" class="act-menu section-menu brand-section-menu">
        <summary aria-label={gettext("PauseAI Canada")}>
          <span class="relative inline-flex shrink-0">
            <img
              src={~p"/images/pauseai-canada-logo.png"}
              width="30"
              height="30"
              alt=""
              class="section-brand-logo"
            />
            <span
              :if={PauseAiCa.Environment.badged?()}
              class="section-environment-badge"
              style={"background: #{env_badge_colour()}"}
            >{PauseAiCa.Environment.label()}</span>
          </span>
          <span class="section-brand-name">{gettext("PauseAI Canada")}</span>
        </summary>
        <div class="section-menu-panel brand-menu-panel">
          <.link href={if @locale == "fr", do: ~p"/fr", else: ~p"/en"} class="section-public-link">{gettext(
            "Home"
          )}</.link>
          <.link
            id="compact-donate-link"
            navigate={if @locale == "fr", do: ~p"/fr/faire-un-don", else: ~p"/en/donate"}
            class="section-public-link font-bold"
          >{gettext("Donate")}</.link>
          <p class="section-menu-heading">{gettext("Learn")}</p>
          <.learning_links learn_items={@learn_items} prefix="mobile-learn-" />
          <.link
            href={if(@locale == "fr", do: ~p"/fr/evenements", else: ~p"/en/events")}
            class="section-public-link"
          >{gettext("Events")}</.link>
          <p class="section-menu-heading">{gettext("Get involved")}</p>
          <.participation_links locale={@locale} prefix="act-" />
          <.link
            href={if @locale == "fr", do: ~p"/fr/a-propos", else: ~p"/en/about"}
            class="section-public-link"
          >{gettext("About")}</.link>
        </div>
      </details>
      <details id="learn-menu" class="act-menu section-menu section-wide-public">
        <summary>{gettext("Learn")}</summary>
        <div class="section-menu-panel">
          <.learning_links learn_items={@learn_items} prefix="learn-" />
        </div>
      </details>
      <.link
        href={if(@locale == "fr", do: ~p"/fr/evenements", else: ~p"/en/events")}
        class="section-top-link section-wide-public"
      >{gettext("Events")}</.link>
      <div class="signed-campaign-controls">
        <.link
          id="donate-link"
          navigate={if @locale == "fr", do: ~p"/fr/faire-un-don", else: ~p"/en/donate"}
          class="pa-donate"
        >{gettext("Donate")}</.link>
        <PauseAiCaWeb.CampaignCountdown.timer
          :if={@countdown}
          id="menu-countdown"
          state={@countdown}
          compact
        />
      </div>
      <details id="involvement-menu" class="act-menu section-menu section-wide-public">
        <summary>
          {gettext("Get involved")}
        </summary>
        <div class="section-menu-panel">
          <.participation_links locale={@locale} prefix="wide-act-" />
        </div>
      </details>
      <.link
        href={if @locale == "fr", do: ~p"/fr/a-propos", else: ~p"/en/about"}
        class="section-top-link section-wide-public"
      >{gettext("About")}</.link>
      <.language_toggle id="language-toggle" locale={@locale} path={@translated_path} />
      <div class="section-private-menus">
        <.section_menu
          id="manage-menu"
          label={gettext("Manage")}
          area={:manage}
          items={@items}
          active_id={@active_id}
        />
        <.section_menu
          id="admin-menu"
          label={pgettext("compact navigation", "Admin")}
          area={:admin}
          items={@items}
          active_id={@active_id}
        />
        <details id="account-menu" class="act-menu section-menu account-section-menu">
          <summary>
            {gettext("My account")}
          </summary>
          <div class="section-menu-panel">
            <p class="break-all px-3 py-2 text-sm text-stone-500">{@current_scope.user.email}</p>
            <PhoenixAppShell.Components.navigation
              id="account-navigation"
              items={@items}
              area={:account}
              label={gettext("My account")}
              area_labels={PauseAiCaWeb.Navigation.area_labels()}
              compact
            />
            <.dev_mailbox_link class="section-public-link" />
            <a
              href={@translated_path || if(@locale == "fr", do: ~p"/en", else: ~p"/fr")}
              lang={if @locale == "fr", do: "en", else: "fr"}
              hreflang={if @locale == "fr", do: "en", else: "fr"}
              class="section-public-link"
            >{gettext("Français")}</a>
            <.link href={~p"/users/log-out"} method="delete" class="section-public-link">{gettext(
              "Log out"
            )}</.link>
          </div>
        </details>
      </div>
    </nav>
    """
  end

  defp learn_items(locale) do
    blog =
      if PauseAiCa.Blog.published_in?(locale) do
        [{"blog", gettext("Blog"), PauseAiCaWeb.BlogLive.path(locale)}]
      else
        []
      end

    blog ++
      [
        {"test", gettext("Take the test"),
         if(locale == "fr", do: ~p"/fr#questions", else: ~p"/en#questions")},
        {"risks", gettext("Learn about the risks"),
         if(locale == "fr", do: ~p"/fr/comprendre", else: ~p"/en/learn")},
        {"warning-shot", gettext("Warning shot"),
         if(locale == "fr", do: ~p"/fr/signal-d-alarme", else: ~p"/en/warning-shot")},
        {"basket", gettext("My learning list"),
         if(locale == "fr",
           do: ~p"/fr/comprendre#my-learning-list",
           else: ~p"/en/learn#my-learning-list"
         )},
        {"rogue-game", gettext("Rogue Agent Game"),
         if(locale == "fr", do: ~p"/fr/agent-rebelle", else: ~p"/en/rogue-agent")}
      ]
  end

  @doc "Task-focused layout for management and administration."
  attr :flash, :map, required: true
  attr :current_scope, :map, default: nil
  attr :locale, :string, default: nil
  attr :translated_path, :string, default: nil
  attr :active_tab, :string, default: "accounts"
  slot :inner_block, required: true

  attr :breadcrumb_context, :map, default: nil

  def management(assigns) do
    ~H"""
    <.app
      flash={@flash}
      current_scope={@current_scope}
      locale={@locale}
      translated_path={@translated_path}
      show_announcements={false}
      active_tab={@active_tab}
      breadcrumb_context={
        @breadcrumb_context ||
          if(@active_tab == "mail",
            do: PauseAiCaWeb.Navigation.mail_breadcrumb_context(@current_scope, @locale),
            else: PauseAiCaWeb.Navigation.breadcrumb_context(@current_scope, @locale)
          )
      }
    >
      <div class="management-content">{render_slot(@inner_block)}</div>
    </.app>
    """
  end
end
