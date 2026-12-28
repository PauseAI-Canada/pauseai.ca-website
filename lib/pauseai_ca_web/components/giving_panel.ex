defmodule PauseAiCaWeb.GivingPanel do
  @moduledoc """
  The donation page's payment panel. Zeffy and Stripe share one place: Zeffy opens the
  campaign form, Stripe opens a hosted Payment Link for the chosen amount. Stripe appears
  only when PauseAI Canada's links are configured. No card data or secret key reaches this site.
  """
  use PauseAiCaWeb, :html
  alias PauseAiCa.Donations.{StripeLinks, Zeffy}

  @once_amounts [10, 25, 50, 100, 250, 500]

  attr :prefix, :string, default: "donation"
  attr :locale, :string, required: true
  attr :preview_mode, :boolean, default: false

  def panel(assigns) do
    stripe = StripeLinks.options()

    campaign =
      case Zeffy.campaign() do
        {:ok, campaign} -> campaign
        _ -> nil
      end

    assigns =
      assign(assigns,
        campaign: campaign,
        # Zeffy's own form can sit on the page instead of opening from a button.
        on_page?: Application.get_env(:pauseai_ca, :zeffy_form_on_page, false),
        stripe: stripe,
        stripe?: not is_nil(stripe.once) or stripe.monthly != [],
        frequencies:
          [
            {"monthly", pgettext("donation frequency", "Monthly"),
             Enum.map(stripe.monthly, &elem(&1, 0))},
            {"once", pgettext("donation frequency", "Once"),
             if(stripe.once, do: @once_amounts, else: [])}
          ]
          |> Enum.reject(fn {_, _, amounts} -> amounts == [] end)
      )

    ~H"""
    <section id={"#{@prefix}-give"} class="pa-give-panel" aria-labelledby={"#{@prefix}-give-title"}>
      <h2 id={"#{@prefix}-give-title"} class="font-heading">{gettext("Give once or every month")}</h2>

      <fieldset
        :if={@stripe? && @campaign}
        id={"#{@prefix}-service"}
        phx-update="ignore"
        class="pa-switch mt-6"
      >
        <legend class="sr-only">{gettext("Payment service")}</legend>
        <label>
          <input type="radio" name={"#{@prefix}-service"} value="zeffy" checked />
          <span><b>Zeffy</b>{gettext("No fee for us")}</span>
        </label>
        <label>
          <input type="radio" name={"#{@prefix}-service"} value="stripe" />
          <span><b>Stripe</b>{gettext("Card, Apple Pay, Google Pay")}</span>
        </label>
      </fieldset>

      <div id={"#{@prefix}-zeffy"} data-service="zeffy" class="mt-6">
        <%= if @campaign do %>
          <iframe
            :if={@on_page? && !@preview_mode}
            id={"#{@prefix}-zeffy-form"}
            class="pa-zeffy-form"
            src={@campaign.embed_url}
            title={gettext("Zeffy donation form for PauseAI Canada")}
            allow="payment"
            loading="lazy"
          ></iframe>
          <a
            id={"#{@prefix}-zeffy-link"}
            href={if !@preview_mode, do: @campaign.url}
            target={if !@preview_mode, do: "_blank"}
            rel={if !@preview_mode, do: "noopener noreferrer"}
            aria-disabled={if @preview_mode, do: "true"}
            class={if @on_page?, do: "pa-go mt-4", else: "pa-btn pa-btn-orange"}
          >
            {if @on_page?,
              do: gettext("Open the form on Zeffy"),
              else: gettext("Donate with Zeffy")}<span class="sr-only">{gettext("Opens in a new tab")}</span>
          </a>
          <p class="pa-give-note">
            {gettext(
              "This opens our donation form on Zeffy in a new tab. Choose any amount, once or monthly. Zeffy covers the card fees, so PauseAI Canada receives your whole gift. At checkout, Zeffy adds an optional contribution for itself, which you can set to zero."
            )}
          </p>
        <% else %>
          <p id={"#{@prefix}-zeffy-unavailable"} role="status" class="leading-7">
            {gettext("The Zeffy form is not configured here. You can still donate by Interac below.")}
          </p>
        <% end %>
      </div>

      <div
        :if={@stripe?}
        id={"#{@prefix}-stripe"}
        data-service="stripe"
        class="mt-6"
        phx-hook=".StripeGift"
        phx-update="ignore"
        data-locale={@locale}
        data-monthly-label={gettext("Donate $%{amount} a month", amount: "{amount}")}
        data-once-label={gettext("Donate $%{amount}", amount: "{amount}")}
      >
        <fieldset :if={length(@frequencies) > 1} class="pa-switch pa-switch-small">
          <legend class="sr-only">{gettext("How often")}</legend>
          <label :for={{{key, label, _}, index} <- Enum.with_index(@frequencies)}>
            <input type="radio" name={"#{@prefix}-frequency"} value={key} checked={index == 0} />
            <span>{label}</span>
          </label>
        </fieldset>
        <fieldset
          :for={{key, label, amounts} <- @frequencies}
          data-frequency={key}
          class="pa-amounts"
        >
          <legend class="sr-only">{label}: {gettext("amount in Canadian dollars")}</legend>
          <label :for={amount <- amounts}>
            <input
              type="radio"
              name={"#{@prefix}-amount-#{key}"}
              value={amount}
              data-href={if !@preview_mode, do: gift_url(@stripe, key, amount, @locale)}
              checked={amount == default_amount(amounts)}
            />
            <span>{gettext("$%{amount}", amount: amount)}</span>
          </label>
        </fieldset>
        <%!-- No address until the script has matched it to the chosen amount and frequency. --%>
        <a
          id={"#{@prefix}-stripe-link"}
          role="link"
          target={if !@preview_mode, do: "_blank"}
          rel={if !@preview_mode, do: "noopener noreferrer"}
          aria-disabled="true"
          class="pa-btn pa-btn-orange mt-4"
        >
          <span data-gift-label>{gettext("Donate with Stripe")}</span>
          <span class="sr-only">{gettext("Opens in a new tab")}</span>
        </a>
        <p :if={!@preview_mode} data-gift-wait class="pa-give-note pa-gift-wait">
          {gettext("If this button stays grey, reload the page or choose another way to give.")}
        </p>
        <script :type={Phoenix.LiveView.ColocatedHook} name=".StripeGift">
          export default {
            mounted() {
              const root = this.el, link = root.querySelector("a.pa-btn"), wait = root.querySelector("[data-gift-wait]")
              const update = () => {
                link.removeAttribute("href")
                link.setAttribute("aria-disabled", "true")
                const sets = [...root.querySelectorAll("[data-frequency]")]
                const key = root.querySelector("input[name$='-frequency']:checked")?.value || sets[0].dataset.frequency
                sets.forEach(set => set.hidden = set.dataset.frequency !== key)
                const amount = sets.find(set => !set.hidden)?.querySelector("input:checked")
                if (!amount) return
                const label = key === "monthly" ? root.dataset.monthlyLabel : root.dataset.onceLabel
                root.querySelector("[data-gift-label]").textContent = label.replace("{amount}", amount.value)
                if (!amount.dataset.href) return
                link.href = amount.dataset.href
                link.removeAttribute("aria-disabled")
                if (wait) wait.hidden = true
              }
              root.addEventListener("change", update)
              update()
            }
          }
        </script>
      </div>

      <p class="pa-give-note">
        {gettext(
          "PauseAI Canada is a federally incorporated not-for-profit. Please do not assume that your donation is tax-deductible."
        )}
      </p>
    </section>
    """
  end

  defp default_amount(amounts), do: if(25 in amounts, do: 25, else: hd(amounts))

  # Stripe reads the interface language and, for a donor-chosen price, the opening
  # amount in cents from the link's query string.
  defp gift_url(stripe, "once", amount, locale),
    do: stripe.once <> "?prefilled_amount=#{amount * 100}&locale=#{stripe_locale(locale)}"

  defp gift_url(stripe, "monthly", amount, locale) do
    {^amount, url} = List.keyfind(stripe.monthly, amount, 0)
    url <> "?locale=#{stripe_locale(locale)}"
  end

  defp stripe_locale("fr"), do: "fr-CA"
  defp stripe_locale(_), do: "en"
end
