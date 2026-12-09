defmodule PauseAiCaWeb.StripeDonations do
  use PauseAiCaWeb, :html

  attr :preview_mode, :boolean, default: false

  def options(assigns) do
    assigns = assign(assigns, PauseAiCa.Donations.StripeLinks.options())

    ~H"""
    <section
      :if={@once || @monthly != []}
      id="stripe-donations"
      aria-labelledby="stripe-heading"
      class="my-6 rounded-xl border border-stone-200 bg-white p-5"
    >
      <h2 id="stripe-heading" class="font-heading text-2xl">{gettext("Donate by card")}</h2>
      <p class="my-3">{gettext("Choose a gift in Canadian dollars for PauseAI Canada.")}</p>
      <a
        :if={@once}
        id="stripe-once"
        href={if !@preview_mode, do: @once}
        aria-disabled={if @preview_mode, do: "true"}
        class="inline-flex rounded-lg bg-brand px-4 py-3 font-semibold text-stone-950"
      >
        {gettext("Give once")}
      </a>
      <div :if={@monthly != []} class="mt-4">
        <h3 class="font-semibold">{gettext("Give monthly")}</h3>
        <ul class="mt-2 flex flex-wrap gap-2">
          <li :for={{amount, href} <- @monthly}>
            <a
              id={"stripe-monthly-#{amount}"}
              href={if !@preview_mode, do: href}
              aria-disabled={if @preview_mode, do: "true"}
              class="inline-flex rounded-lg border border-stone-300 px-3 py-2 font-semibold"
            >
              {gettext("CA$%{amount} / month", amount: amount)}
            </a>
          </li>
        </ul>
      </div>
    </section>
    """
  end
end
