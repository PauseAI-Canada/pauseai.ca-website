defmodule PauseAiCaWeb.ZeffyGiving do
  @moduledoc """
  The national giving panel. The link opens Zeffy's own page; the embedded form is
  only requested from Zeffy after the visitor asks for it, so opening the donation
  page sends nothing to a third party.
  """
  use PauseAiCaWeb, :html

  attr :prefix, :string, default: "donation"
  attr :preview_mode, :boolean, default: false

  def panel(assigns) do
    campaign =
      case PauseAiCa.Donations.Zeffy.campaign() do
        {:ok, campaign} -> campaign
        _ -> nil
      end

    assigns = assign(assigns, :campaign, campaign)

    ~H"""
    <section id={"#{@prefix}-zeffy"} class="pa-give-panel" aria-labelledby={"#{@prefix}-zeffy-title"}>
      <h2 id={"#{@prefix}-zeffy-title"} class="font-heading">
        {gettext("Give once or every month")}
      </h2>
      <%= if @campaign do %>
        <p class="mt-3 leading-7 text-stone-700">
          {gettext("Choose $25, $50, $100, $250 or your own amount on our secure Zeffy form.")}
        </p>
        <a
          id={"#{@prefix}-zeffy-link"}
          href={if !@preview_mode, do: @campaign.url}
          target={if !@preview_mode, do: "_blank"}
          rel={if !@preview_mode, do: "noopener noreferrer"}
          aria-disabled={if @preview_mode, do: "true"}
          class="pa-btn pa-btn-orange mt-5"
        >
          {gettext("Donate with Zeffy")}
          <span class="sr-only">{gettext("Opens in a new tab")}</span>
        </a>
        <div
          :if={!@preview_mode}
          id={"#{@prefix}-zeffy-embed"}
          phx-hook=".ZeffyForm"
          phx-update="ignore"
          data-src={@campaign.embed_url}
          data-title={gettext("Zeffy donation form for PauseAI Canada")}
        >
          <button type="button" hidden class="pa-btn pa-btn-line mt-3" aria-expanded="false">
            {gettext("Fill in the form on this page")}
          </button>
          <div data-zeffy-frame hidden></div>
          <script :type={Phoenix.LiveView.ColocatedHook} name=".ZeffyForm">
            export default {
              mounted() {
                const button = this.el.querySelector("button")
                const holder = this.el.querySelector("[data-zeffy-frame]")
                button.hidden = false
                button.addEventListener("click", () => {
                  const frame = document.createElement("iframe")
                  frame.src = this.el.dataset.src
                  frame.title = this.el.dataset.title
                  frame.setAttribute("allow", "payment")
                  holder.replaceChildren(frame)
                  holder.hidden = false
                  button.hidden = true
                  frame.focus()
                })
              }
            }
          </script>
        </div>
      <% else %>
        <p id={"#{@prefix}-zeffy-unavailable"} role="status" class="mt-3 leading-7">
          {gettext("The Zeffy form is not configured here. You can still donate by Interac below.")}
        </p>
      <% end %>
      <ul class="pa-give-facts">
        <li>
          {gettext(
            "Zeffy charges us no fees, so your whole donation reaches PauseAI Canada. At checkout, Zeffy may suggest a separate contribution to Zeffy itself. It is optional and you can change it to zero."
          )}
        </li>
        <li>
          {gettext(
            "PauseAI Canada is a federally incorporated not-for-profit. Please do not assume that your donation is tax-deductible."
          )}
        </li>
      </ul>
    </section>
    """
  end
end
