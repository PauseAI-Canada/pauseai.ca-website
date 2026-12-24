defmodule PauseAiCaWeb.DonationPageContent do
  @moduledoc "Published donation content and an inert CMS preview share one consumer rendering."
  use PauseAiCaWeb, :html

  attr :interac_form, :any, default: nil
  attr :interac_submission_token, :string, default: nil
  attr :interac_saved, :boolean, default: false
  attr :linked_account, :boolean, default: false
  attr :page, :map, required: true
  attr :locale, :string, required: true
  attr :preview_mode, :boolean, default: false
  attr :campaign_active, :boolean, default: true
  attr :observation, :any, default: nil

  slot :before_heading

  def content(assigns) do
    copy = get_in(assigns.page, ["editions", assigns.locale]) || %{}

    progress =
      if assigns.campaign_active,
        do: PauseAiCa.Donations.Campaign.raised_progress(assigns.observation)

    assigns =
      assign(assigns,
        copy: copy,
        minimum_progress:
          if(assigns.campaign_active,
            do: PauseAiCa.Donations.Campaign.minimum_progress(assigns.observation)
          ),
        countdown:
          if(assigns.campaign_active, do: PauseAiCa.Donations.Campaign.countdown(assigns.page)),
        raised: progress,
        pending: match?(%{measure: :pending_offers}, assigns.observation),
        prefix: if(assigns.preview_mode, do: "donation-cms-preview", else: "donation"),
        campaign_url: safe_url(get_in(assigns.page, ["links", "campaign"])),
        brochure_url: safe_url(get_in(assigns.page, ["links", "brochure"]))
      )

    ~H"""
    <section
      id={if @preview_mode, do: "donation-cms-preview", else: "donate-page"}
      class="donation-authored"
    >
      {render_slot(@before_heading)}
      <div class="pa-give pa-orange">
        <div class="pa-give-copy">
          <h1 class="font-heading">{text(@copy, "title")}</h1>
          <div id={"#{@prefix}-campaign-copy"}>
            <p :if={present?(@copy, "lead")} class="pa-lead mt-8">{text(@copy, "lead")}</p>
          </div>
        </div>
        <PauseAiCaWeb.ZeffyGiving.panel prefix={@prefix} preview_mode={@preview_mode} />
      </div>
      <section id={"#{@prefix}-campaign"} class="pa-spread">
        <figure>
          <.street_photo name="montreal-futur" sizes="(min-width: 900px) 66vw, 100vw" />
        </figure>
        <div class="pa-spread-copy">
          <h2 :if={present?(@copy, "campaign_heading")} class="font-heading">
            {text(@copy, "campaign_heading")}
          </h2>
          <p :if={present?(@copy, "campaign_body")} class="pa-lead">
            {text(@copy, "campaign_body")}
          </p>
          <p class="pa-credit"><.photo_credit name="montreal-futur" /></p>
        </div>
      </section>
      <div class="pa-wrap pa-band">
        <div class="giving-options">
          <div>
            <h2 class="font-heading">{gettext("Other ways to give")}</h2>
            <p class="mt-4 max-w-prose leading-7 text-stone-700">
              {gettext(
                "Our Manifund campaign funds the national expansion and shows its progress in public. You can also send an Interac e-Transfer from your bank."
              )}
            </p>
          </div>
          <section id={"#{@prefix}-allocation"} class="fund-card">
            <aside
              :if={@countdown}
              id={"#{@prefix}-countdown-panel"}
              class="campaign-timer mb-4 rounded-lg border border-brand bg-brand-wash p-3"
            >
              <PauseAiCaWeb.CampaignCountdown.timer id={"#{@prefix}-countdown"} state={@countdown} />
            </aside>
            <div id={"#{@prefix}-allocation-header"}>
              <div :if={@raised} id={"#{@prefix}-funding-raised"}>
                <div class="goal-line">
                  <strong>{money(@raised.amount, @locale, "USD")} {dgettext("plans", "raised")}</strong>
                  <span>{dgettext("plans", "Goal")} {money(@raised.goal, @locale, "USD")}</span>
                </div>
                <progress
                  value={min(@raised.amount, @raised.goal)}
                  max={@raised.goal}
                  aria-label={dgettext("plans", "Manifund campaign progress")}
                ></progress>
                <p class="text-sm">
                  {dgettext("plans", "%{percent}% of our Manifund goal", percent: @raised.percent)} · {Date.to_iso8601(
                    @raised.date
                  )}
                </p>
              </div>
              <.minimum_progress
                :if={@minimum_progress}
                progress={@minimum_progress}
                locale={@locale}
                prefix={@prefix}
              />
            </div>
            <p :if={!@raised && !@pending} id={"#{@prefix}-funding-unknown"} class="text-sm">
              {dgettext("plans", "The current campaign total is unavailable.")}
            </p>
            <p
              :if={!@preview_mode && @pending}
              id="donation-funding-source"
              class="mt-3 text-sm text-stone-600"
            >
              {gettext(
                "Pending Manifund offers: %{amount}. These offers have not been received. USD converted at %{rate} CAD on %{date} (Bank of Canada).",
                amount: money(@observation.amount_minor, @locale),
                rate: @observation.fx_rate,
                date: Date.to_iso8601(@observation.fx_date)
              )}
            </p>
            <p
              :if={@minimum_progress}
              id={"#{@prefix}-minimum-note"}
              class="mt-2 text-xs leading-5 text-stone-600"
            >
              {gettext(
                "Funds become available after the minimum is reached, Manifund approves the project and the grant agreement is signed."
              )}
            </p>
            <div class="mt-4 flex flex-wrap items-center gap-3">
              <a
                :if={@campaign_url && present?(@copy, "cta_label")}
                id={if @preview_mode, do: "donation-cms-preview-cta", else: "manifund-donate"}
                href={if !@preview_mode, do: @campaign_url}
                phx-hook={if !@preview_mode, do: "PauseAiCaWeb.Layouts.TrackOutbound"}
                data-donation={if !@preview_mode, do: "manifund"}
                target={if !@preview_mode, do: "_blank"}
                rel={if !@preview_mode, do: "noopener noreferrer"}
                aria-disabled={if @preview_mode, do: "true"}
                class="pa-btn pa-btn-line"
              >
                <span class="min-w-0">{text(@copy, "cta_label")}</span>
                <span
                  :if={!@preview_mode}
                  class="sr-only"
                >{gettext("Opens in a new tab")}</span>
              </a>
            </div>
            <p
              :if={@campaign_url && present?(@copy, "account_requirement")}
              id={
                if @preview_mode,
                  do: "donation-cms-preview-account-note",
                  else: "manifund-account-requirement"
              }
              class="mt-3 text-sm leading-6 text-stone-700"
            >
              <.account_requirement text={text(@copy, "account_requirement")} locale={@locale} />
            </p>
            <p :if={@campaign_url && present?(@copy, "proposal_label")} class="mt-2 text-sm">
              <a
                id={if @preview_mode, do: "donation-cms-preview-proposal", else: "manifund-proposal"}
                href={if !@preview_mode, do: @campaign_url}
                aria-disabled={if @preview_mode, do: "true"}
                class="underline underline-offset-4"
              >{text(@copy, "proposal_label")}</a>
            </p>
            <p :if={!@campaign_url && present?(@copy, "unavailable_note")} class="mt-3 text-sm">
              {text(@copy, "unavailable_note")}
            </p>
            <details
              id="donate-interac"
              phx-mounted={Phoenix.LiveView.JS.ignore_attributes(["open"])}
              open={!@campaign_active}
              class="mt-4 border-t border-stone-300 pt-3"
            >
              <summary class="cursor-pointer font-semibold underline">
                {text(@copy, "interac_heading")}
              </summary>
              <p :if={present?(@copy, "interac_body")} class="mt-3 leading-7">
                {text(@copy, "interac_body")}
              </p>
              <p class="mt-3 break-all font-semibold">
                <span
                  id={if @preview_mode, do: "donation-cms-preview-email", else: "donation-email"}
                  class="select-all"
                >pauseaicanada@proton.me</span>
              </p>
              <p class="mt-2">{text(@copy, "recipient_label")}: <strong>PauseAI Canada</strong></p>
              <PauseAiCaWeb.InteracDeclarationForm.declaration
                form={@interac_form}
                submission_token={@interac_submission_token}
                saved={@interac_saved}
                linked_account={@linked_account}
                preview_mode={@preview_mode}
              />
            </details>
          </section>
        </div>
        <PauseAiCaWeb.DonationPlans.comparison
          prefix={@prefix}
          locale={@locale}
          preview_mode={@preview_mode}
        />
        <div class="mt-5 flex flex-wrap gap-4">
          <a
            id={"#{@prefix}-outlook"}
            href={if !@preview_mode, do: ~p"/documents/paic-outlook-2027.pdf"}
            aria-disabled={if @preview_mode, do: "true"}
            class="font-semibold underline underline-offset-4"
          >{gettext("Read our 2027 outlook (PDF, English)")}</a>
          <a
            :if={@brochure_url && present?(@copy, "brochure_label")}
            id={if @preview_mode, do: "donation-cms-preview-brochure", else: "donation-brochure"}
            href={if !@preview_mode, do: @brochure_url}
            phx-hook={if !@preview_mode, do: "PauseAiCaWeb.Layouts.TrackOutbound"}
            data-donation={if !@preview_mode, do: "brochure"}
            target={if !@preview_mode, do: "_blank"}
            rel={if !@preview_mode, do: "noopener noreferrer"}
            aria-disabled={if @preview_mode, do: "true"}
            class="font-semibold underline underline-offset-4"
          >{text(@copy, "brochure_label")}
          <span :if={!@preview_mode} class="sr-only">{gettext("Opens in a new tab")}</span></a>
        </div>
        <p class="mt-8 text-sm text-stone-600">
          {gettext("PauseAI Canada")} · {gettext("Corporation number")}: 1819452-1 · {gettext(
            "Business Number"
          )}: 791107246
        </p>
      </div>
      <style>
        .donation-authored {overflow-wrap:anywhere;container-type:inline-size}
        .donation-authored :is(h1,h2,h3,a) {text-wrap:balance}
        .giving-options p {text-wrap:pretty}
        .giving-options > div {min-width:0}
        .giving-options {display:grid;grid-template-columns:1fr 1.15fr;gap:5%;align-items:start}
        .fund-card {min-width:0;border-top:2px solid #000;padding-top:1.25rem}
        .fund-card progress {display:block;width:100%;height:12px;margin:.75rem 0;accent-color:#000}
        .fund-card .goal-line {display:flex;align-items:baseline;justify-content:space-between;gap:.25rem;flex-wrap:wrap}
        .goal-line strong {font:300 2.4rem/1.1 var(--font-heading);letter-spacing:-.03em}
        .annual-plans {margin-top:clamp(3rem,6vw,5rem);padding-top:2.5rem;border-top:1px solid #cacaca}
        .annual-plans p {margin:.5rem 0 1rem}
        .plan-options {display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:.625rem;min-width:0}
        .plan-options label {display:flex;flex-wrap:wrap;justify-content:space-between;align-items:center;gap:.2rem;padding:.85rem;position:relative;cursor:pointer;background:white;border:1px solid #767676;border-radius:0;font-weight:550}
        .plan-options input {position:absolute;opacity:0;inset:0;width:100%;height:100%;cursor:pointer}
        .plan-options label:hover {background:#ffe7cc}
        .plan-options label:has(:checked) {background:#ff9416;border-color:#000;box-shadow:inset 0 0 0 1px #000}
        .plan-options label:has(:focus-visible) {outline:3px solid #225f9c;outline-offset:2px}
        .plan-options b {white-space:nowrap}
        .annual-plans article {display:none;grid-template-columns:1fr 1.65fr;gap:5%;margin:1.5rem 0}
        .plan-options:has([value=volunteer]:checked) ~ [data-budget=volunteer],
        .plan-options:has([value=part-time]:checked) ~ [data-budget=part-time],
        .plan-options:has([value=full]:checked) ~ [data-budget=full] {display:grid}
        .annual-plans dl > div {display:grid;grid-template-columns:42% 1fr;gap:.6rem;align-items:center;min-height:2.1rem;font-size:.9rem}
        .annual-plans dd {display:grid;align-items:center;grid-template-columns:1fr 3.4rem 6.1rem;gap:.5rem;text-align:right;font-variant-numeric:tabular-nums}
        .plan-share {font-size:.8rem;color:#555}
        .plan-bar {background:#f0f0f0;height:.6rem;border-radius:.25rem;overflow:hidden}
        .plan-bar i {background:#ff9416;display:block;height:100%}
        @container (max-width: 51rem) {
          .giving-options,.annual-plans article {grid-template-columns:minmax(0,1fr);gap:1.1rem}
          .plan-options label {flex-direction:column;align-items:start;font-size:.9rem}
        }
        @container (min-width: 43rem) and (max-width: 51rem) {
          .giving-options:has(.campaign-timer) {grid-template-columns:minmax(0,1fr) 22rem}
        }
        @container (max-width: 33rem) {
          .fund-card {padding:1rem}
          .plan-options {gap:.3rem}
          .plan-options label {font-size:.8rem;padding:.65rem .35rem;line-height:1.25}
          .annual-plans dl > div {grid-template-columns:minmax(0,1fr) auto;position:relative;padding:0 0 .55rem;margin-bottom:.6rem}
          .annual-plans dd {grid-template-columns:auto auto}
          .plan-bar {position:absolute;bottom:0;left:0;width:100%;height:.35rem}
        }
        @container (max-width: 21rem) {
          .plan-options {grid-template-columns:1fr}
          .plan-options label {flex-direction:row;font-size:.92rem;padding:.65rem}
        }
        @media (forced-colors:active) { .plan-options label:has(:checked) {border:3px solid Highlight} }
        @supports not selector(:has(*)) { .plan-options {display:none} .annual-plans article {display:grid} }
      </style>
    </section>
    """
  end

  attr :text, :string, required: true
  attr :locale, :string, required: true

  def account_requirement(assigns) do
    phrase =
      Gettext.with_locale(PauseAiCaWeb.Gettext, assigns.locale, fn ->
        gettext("A Manifund account is required to donate")
      end)

    assigns = assign(assigns, phrase: phrase, parts: String.split(assigns.text, phrase, parts: 2))

    ~H"""
    <%= case @parts do %>
      <% [before, after_text] -> %>
        {before}<mark class="bg-transparent font-semibold text-black">{@phrase}</mark>{after_text}
      <% _ -> %>
        {@text}
    <% end %>
    """
  end

  attr :progress, :map, required: true
  attr :locale, :string, required: true
  attr :prefix, :string, required: true

  def minimum_progress(assigns) do
    tenths = assigns.progress.percent_tenths
    separator = if assigns.locale == "fr", do: ",", else: "."

    percent =
      Integer.to_string(div(tenths, 10)) <> separator <> Integer.to_string(rem(tenths, 10))

    assigns =
      assign(assigns, :percent_label, gettext("%{percent}% of the minimum", percent: percent))

    ~H"""
    <aside
      id={"#{@prefix}-minimum-progress"}
      class="relative w-48 max-w-[48%] shrink-0 text-right"
      aria-labelledby={"#{@prefix}-minimum-heading"}
    >
      <span id={"#{@prefix}-minimum-heading"} class="sr-only">
        {gettext("Minimum funding target")}
      </span>
      <p id={"#{@prefix}-minimum-percent"} class="font-heading text-lg leading-tight text-stone-950">
        {@percent_label}
      </p>
      <p id={"#{@prefix}-minimum-amount"} class="mt-1 text-xs leading-4 text-stone-700">
        {gettext("%{amount} / %{minimum} pledged",
          amount: money(@progress.pledged_minor, @locale, "USD"),
          minimum: money(@progress.minimum_minor, @locale, "USD")
        )}
      </p>
      <div
        role="progressbar"
        aria-labelledby={"#{@prefix}-minimum-heading"}
        aria-describedby={"#{@prefix}-minimum-amount #{@prefix}-minimum-note"}
        aria-valuemin="0"
        aria-valuemax="100"
        aria-valuenow={@progress.bar_percent}
        aria-valuetext={@percent_label}
        class="mt-1.5 h-2 overflow-hidden rounded-full border border-stone-500 bg-white"
      >
        <div class="h-full bg-black" style={"width: #{@progress.bar_percent}%"} />
      </div>
      <p :if={@progress.reached?} role="status" class="mt-1 text-xs font-semibold text-stone-950">
        {gettext("Minimum reached")}
      </p>
    </aside>
    """
  end

  defp text(copy, key), do: Map.get(copy, key, "")
  defp present?(copy, key), do: String.trim(text(copy, key)) != ""

  def money(minor, locale, currency \\ "CAD") when currency in ["CAD", "USD"] do
    whole =
      minor
      |> div(100)
      |> Integer.to_string()
      |> String.replace(~r/\B(?=(\d{3})+(?!\d))/, if(locale == "fr", do: " ", else: ","))

    cents = rem(minor, 100)

    number =
      whole <>
        if(cents == 0,
          do: "",
          else:
            if(locale == "fr", do: ",", else: ".") <>
              String.pad_leading(Integer.to_string(cents), 2, "0")
        )

    prefixes = %{"CAD" => "C$", "USD" => "US$"}
    suffixes = %{"CAD" => "CA", "USD" => "US"}

    if locale == "fr",
      do: number <> " $ " <> Map.fetch!(suffixes, currency),
      else: Map.fetch!(prefixes, currency) <> number
  end

  defp safe_url(value) when is_binary(value) do
    case URI.parse(value) do
      %URI{scheme: "https", host: host, userinfo: nil} when is_binary(host) and host != "" ->
        value

      _ ->
        nil
    end
  end

  defp safe_url(_), do: nil
end
