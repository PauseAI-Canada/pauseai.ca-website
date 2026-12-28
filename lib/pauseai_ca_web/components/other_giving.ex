defmodule PauseAiCaWeb.OtherGiving do
  @moduledoc "Interac details in a dialog, and the outlook and brochure as documents to open."
  use PauseAiCaWeb, :html

  attr :heading, :string, default: nil
  attr :body, :string, default: nil
  attr :recipient_label, :string, default: nil
  attr :preview_mode, :boolean, default: false
  slot :inner_block

  def interac(assigns) do
    ~H"""
    <section class="pa-way">
      <h3 class="font-heading">{gettext("Interac e-Transfer")}</h3>
      <button type="button" class="pa-btn pa-btn-ink" popovertarget="donate-interac">
        {gettext("Show e-Transfer details")}
      </button>
      <div
        id="donate-interac"
        class="pa-dialog"
        popover
        role="dialog"
        aria-labelledby="donate-interac-title"
      >
        <.dialog_close target="donate-interac" />
        <h2 id="donate-interac-title">{@heading || gettext("Donate by Interac e-Transfer")}</h2>
        <p class="mt-3 leading-7">
          {@body ||
            gettext(
              "Send your donation from your banking app to the address below. Autodeposit is enabled. Check that the recipient name is PauseAI Canada before confirming."
            )}
        </p>
        <dl>
          <div>
            <dt>{gettext("Send to")}</dt>
            <dd>
              <span
                id={if @preview_mode, do: "donation-cms-preview-email", else: "donation-email"}
                class="select-all break-all"
              >pauseaicanada@proton.me</span>
            </dd>
          </div>
          <div>
            <dt>{@recipient_label || gettext("Recipient")}</dt>
            <dd><strong>PauseAI Canada</strong></dd>
          </div>
        </dl>
        <button
          :if={!@preview_mode}
          id="copy-interac-email"
          type="button"
          class="pa-btn pa-btn-orange mt-5"
          phx-hook=".CopyAddress"
          phx-update="ignore"
          data-copied={gettext("Copied")}
        >{gettext("Copy address")}</button>
        <script :type={Phoenix.LiveView.ColocatedHook} name=".CopyAddress">
          export default {
            mounted() {
              const label = this.el.textContent
              this.el.addEventListener("click", async () => {
                const address = document.getElementById("donation-email")
                try {
                  await navigator.clipboard.writeText(address.textContent.trim())
                  this.el.textContent = this.el.dataset.copied
                  setTimeout(() => this.el.textContent = label, 2500)
                } catch {
                  getSelection().selectAllChildren(address)
                }
              })
            }
          }
        </script>
        <p class="mt-3 leading-7">
          {gettext("Use that address for transfers only. For questions, write to")}
          <a class="pa-go" href={if !@preview_mode, do: "mailto:donate@pauseai.ca"}>donate@pauseai.ca</a>
        </p>
        {render_slot(@inner_block)}
      </div>
    </section>
    """
  end

  attr :prefix, :string, default: "donation"

  attr :preview_mode, :boolean, default: false

  @doc "Tax and non-cash questions. Answers must never promise a receipt or a deduction."
  def faq(assigns) do
    assigns =
      assign(assigns, :questions, [
        {gettext("Is PauseAI Canada a registered charity?"),
         gettext(
           "No. PauseAI Canada is a federally incorporated not-for-profit, not a registered charity."
         ), nil},
        {gettext("Do you accept non-cash donations?"),
         gettext(
           "If you would like to give securities or make another non-cash gift, please write to us."
         ), true},
        {gettext("I live in Canada. Is my donation tax-deductible?"),
         gettext(
           "Gifts made directly to us do not come with an official donation receipt. We work with Canadian fiscal sponsors that could issue receipts for eligible gifts. If you are considering a larger gift, please write to us."
         ), true},
        {gettext("I live in the US. Is my donation tax-deductible?"),
         gettext(
           "Gifts made directly to us do not come with a US tax receipt. We work with American fiscal sponsors that could issue receipts for eligible gifts. If you are considering a larger gift, please write to us."
         ), true}
      ])

    ~H"""
    <section id={"#{@prefix}-faq"} class="pa-faq" aria-labelledby={"#{@prefix}-faq-title"}>
      <h2 id={"#{@prefix}-faq-title"} class="font-heading">{gettext("Questions about giving")}</h2>
      <div>
        <details :for={{question, answer, contact} <- @questions} name={"#{@prefix}-faq"}>
          <summary>{question}</summary>
          <p>{answer}</p>
          <p :if={contact}>
            <a class="pa-go" href={if !@preview_mode, do: "mailto:donate@pauseai.ca"}>donate@pauseai.ca</a>
          </p>
        </details>
      </div>
    </section>
    """
  end

  attr :prefix, :string, default: "donation"
  attr :brochure_url, :string, default: nil
  attr :brochure_label, :string, default: nil
  attr :preview_mode, :boolean, default: false

  def documents(assigns) do
    ~H"""
    <section class="pa-docs" aria-labelledby={"#{@prefix}-docs-title"}>
      <h2 id={"#{@prefix}-docs-title"} class="font-heading">{gettext("Read the plan")}</h2>
      <div>
        <a
          id={"#{@prefix}-outlook"}
          href={if !@preview_mode, do: ~p"/documents/paic-outlook-2027.pdf"}
          aria-disabled={if @preview_mode, do: "true"}
        >
          <img
            src={~p"/images/documents/outlook-2027.webp"}
            width="560"
            height="724"
            alt=""
            loading="lazy"
          />
          <span>
            <b>{gettext("Read our outlook 2027")}</b>
          </span>
        </a>
        <a
          :if={@brochure_url}
          id={if @preview_mode, do: "donation-cms-preview-brochure", else: "#{@prefix}-brochure"}
          href={if !@preview_mode, do: @brochure_url}
          phx-hook={if !@preview_mode, do: "PauseAiCaWeb.Layouts.TrackOutbound"}
          data-donation={if !@preview_mode, do: "brochure"}
          target={if !@preview_mode, do: "_blank"}
          rel={if !@preview_mode, do: "noopener noreferrer"}
          aria-disabled={if @preview_mode, do: "true"}
        >
          <img
            src={~p"/images/documents/brochure.webp"}
            width="560"
            height="792"
            alt=""
            loading="lazy"
          />
          <span>
            <b>{@brochure_label || gettext("Read our brochure (PDF)")}</b>
            <span :if={!@preview_mode} class="sr-only">{gettext("Opens in a new tab")}</span>
          </span>
        </a>
      </div>
    </section>
    """
  end
end
