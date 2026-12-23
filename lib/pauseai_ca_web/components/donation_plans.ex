defmodule PauseAiCaWeb.DonationPlans do
  @moduledoc "PauseAI Canada's alternative annual budgets. Independent of campaign receipts."
  use PauseAiCaWeb, :html
  alias PauseAiCaWeb.DonationPageContent

  # Budget PAIC 2027, Line Items tabs. One row per expense, in USD cents.
  # Each column is a complete annual plan. Never subtract raised funds from it.
  @sheet "https://docs.google.com/spreadsheets/d/15dziOUP6NYwjr6e_9TXU_FGw31PxuKSSdSqTPd87NxQ/edit#gid="
  @costs [
    {dgettext_noop("plans", "Events and printing"), 1_780_000, 1_930_000, 3_840_000},
    {dgettext_noop("plans", "Campus organizing"), 1_150_000, 1_190_000, 2_380_000},
    {dgettext_noop("plans", "Media and films"), 3_469_680, 3_555_000, 7_110_000},
    {dgettext_noop("plans", "Volunteer support and travel"), 1_950_000, 2_060_000, 460_000},
    {dgettext_noop("plans", "Staff and stipends"), 0, 15_155_400, 34_247_680},
    {dgettext_noop("plans", "Operations"), 1_170_000, 1_740_000, 1_740_000},
    {dgettext_noop("plans", "Contingency"), 475_984, 1_281_520, 2_488_884}
  ]

  attr :locale, :string, required: true
  attr :prefix, :string, required: true
  attr :preview_mode, :boolean, required: true

  def comparison(assigns) do
    assigns =
      assign(assigns, :copy, Gettext.with_locale(PauseAiCaWeb.Gettext, assigns.locale, &copy/0))

    ~H"""
    <section id={"#{@prefix}-plans"} class="annual-plans" aria-labelledby={"#{@prefix}-plans-title"}>
      <h2 id={"#{@prefix}-plans-title"} class="font-heading text-2xl">{@copy.title}</h2>
      <p>{@copy.intro}</p>
      <fieldset class="plan-options">
        <legend class="sr-only">{@copy.title}</legend>
        <label :for={plan <- @copy.plans} for={"#{@prefix}-plan-#{plan.id}"}>
          <input
            type="radio"
            id={"#{@prefix}-plan-#{plan.id}"}
            name={"#{@prefix}-plan"}
            value={plan.id}
            checked={plan.id == "volunteer"}
            aria-controls={"#{@prefix}-budget-#{plan.id}"}
          />
          <span>{plan.name}</span>
          <b>{dollars(plan.total, @locale)}</b>
        </label>
      </fieldset>
      <article
        :for={plan <- @copy.plans}
        data-budget={plan.id}
        id={"#{@prefix}-budget-#{plan.id}"}
        aria-labelledby={"#{@prefix}-story-#{plan.id}"}
      >
        <div>
          <h3 class="font-heading text-xl" id={"#{@prefix}-story-#{plan.id}"}>{plan.heading}</h3>
          <p>{plan.story}</p>
          <a
            href={if !@preview_mode, do: plan.href}
            aria-disabled={if @preview_mode, do: "true"}
            class="text-sm font-semibold underline"
          >{@copy.source}</a>
        </div>
        <div>
          <dl>
            <div :for={{label, cost} <- plan.rows} data-cost={cost}>
              <dt>{label}</dt>
              <dd>
                <span class="plan-bar" aria-hidden="true"><i style={"width: #{100 * cost / plan.total}%"}></i></span>
                <span class="plan-share">{share(cost, plan.total, @locale)}</span>
                <b>{dollars(cost, @locale)}</b>
              </dd>
            </div>
          </dl>
          <p class="text-sm">{@copy.rounding}</p>
        </div>
      </article>
      <details class="border-t border-stone-300 pt-4">
        <summary class="cursor-pointer font-semibold">{@copy.details}</summary>
        <p>{@copy.scope}</p>
        <p>{@copy.explanation}</p>
      </details>
    </section>
    """
  end

  defp copy do
    %{
      title: dgettext("plans", "What we could do in 2027"),
      intro:
        dgettext(
          "plans",
          "Compare three possible budgets for the year. All amounts are in US dollars."
        ),
      source: dgettext("plans", "See the detailed budget"),
      rounding: dgettext("plans", "Amounts and percentages are rounded."),
      details: dgettext("plans", "What each amount covers"),
      scope:
        dgettext(
          "plans",
          "The Manifund total tracks one campaign. These estimates cover a year of work across Canada, which we could fund through several sources."
        ),
      explanation:
        dgettext(
          "plans",
          "Events include printing. Media covers production and promotion. Volunteer support includes meals, training and travel. Stipends appear with staff costs. Operations include software, insurance, banking, recruitment and rent. We set aside 5% of direct costs for unexpected expenses."
        ),
      plans: [
        plan(
          1,
          "volunteer",
          "383622904",
          dgettext("plans", "Volunteer-run"),
          dgettext("plans", "Local groups led by volunteers"),
          dgettext(
            "plans",
            "Volunteers host local events and start a campus program at the University of Toronto. This plan sets aside $19,500 for meals, transit and training so more people can take part."
          )
        ),
        plan(
          2,
          "part-time",
          "978667115",
          dgettext("plans", "Part-time team"),
          dgettext("plans", "Four part-time staff"),
          dgettext(
            "plans",
            "Four people work half time on national coordination, policy, media and local organizing. Volunteers have a $20,000 fund for meals, transit and training."
          )
        ),
        plan(
          3,
          "full",
          "1001",
          dgettext("plans", "Full team"),
          dgettext("plans", "Four full-time staff and five volunteer stipends"),
          dgettext(
            "plans",
            "The team could support about 187 events and expand the university pilot to 30 more campuses. Five volunteers would receive stipends for up to ten hours a week."
          )
        )
      ]
    }
  end

  defp plan(column, id, tab, name, heading, story) do
    rows =
      for row <- @costs,
          do: {Gettext.dgettext(PauseAiCaWeb.Gettext, "plans", elem(row, 0)), elem(row, column)}

    %{
      id: id,
      href: @sheet <> tab,
      name: name,
      heading: heading,
      story: story,
      rows: rows,
      total: Enum.sum(Enum.map(rows, &elem(&1, 1)))
    }
  end

  defp dollars(cents, locale),
    do: DonationPageContent.money(div(cents + 50, 100) * 100, locale, "USD")

  defp share(cost, total, locale) do
    number = :erlang.float_to_binary(100 * cost / total, decimals: 1)
    if locale == "fr", do: String.replace(number, ".", ",") <> " %", else: number <> "%"
  end
end
