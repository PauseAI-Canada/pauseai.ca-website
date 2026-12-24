defmodule PauseAiCaWeb.LearningJourney do
  use PauseAiCaWeb, :html
  attr :locale, :string, required: true
  attr :current_scope, :any, default: nil

  def journey(assigns) do
    catalogue = PauseAiCa.Learning.QuestionBank.catalogue(assigns.locale)

    assigns =
      assigns
      |> assign(:catalogue, catalogue)
      |> assign(:groups, groups(catalogue))

    ~H"""
    <section
      id="knowledge"
      class="learning-journey pa-wrap pa-band"
      phx-update="ignore"
      data-learning-root
      data-learning-catalog={Jason.encode!(Enum.map(@catalogue, &Map.take(&1, ["id", "title"])))}
      data-learning-copy={Jason.encode!(learning_copy())}
      data-locale={@locale}
      data-account-id={if(@current_scope, do: @current_scope.user.id, else: "")}
      data-account={
        if(@current_scope, do: Jason.encode!(@current_scope.user.saved_resources), else: "")
      }
    >
      <p class="eyebrow">{gettext("Choose what to explore")}</p>
      <h2 class="mt-3 font-heading text-4xl">
        {gettext("What would you like to understand?")}
      </h2>
      <p class="mt-4 max-w-3xl leading-7">
        {gettext(
          "Explore a question, read the short answer and add what interests you to your learning list."
        )}
      </p>
      <div class="pa-topics">
        <nav aria-label={gettext("Topics")}>
          <a :for={{topic, label, _} <- @groups} href={"#topic-#{topic}"}>{label}</a>
        </nav>
        <div>
          <section
            :for={{topic, label, nuggets} <- @groups}
            id={"topic-#{topic}"}
            class="pa-topic"
            aria-labelledby={"topic-#{topic}-title"}
          >
            <h3 id={"topic-#{topic}-title"}>{label}</h3>
            <article
              :for={n <- nuggets}
              id={"nugget-#{n["id"]}"}
              class="learning-card"
              data-nugget={n["id"]}
              data-nugget-title={n["title"]}
              data-quiz-correct={n["correct"] || 0}
            >
              <details data-explanation>
                <summary>
                  <h4>{n["title"]}</h4>
                </summary>
                <div class="learning-answer-copy">
                  <p class="mb-2 text-sm text-stone-600">
                    <span class={"learning-topic topic-#{topic}"}>{label}</span><span
                      :if={n["id"] in ["bengio-speed", "research-acceleration"] && topic != "voices"}
                      class="learning-topic topic-voices"
                    >, {gettext("People and quotations")}</span>
                  </p>
                  <figure :if={n["image_url"] not in [nil, ""]} class="mb-4">
                    <img src={n["image_url"]} alt={n["image_alt"]} loading="lazy" class="w-full" />
                    <figcaption :if={n["image_credit"] not in [nil, ""]} class="mt-1 text-sm">
                      {n["image_credit"]}
                    </figcaption>
                  </figure>
                  <p :if={!n["cms"]}>{n["answer"]}</p>
                  <div :if={n["cms"]} class="prose">
                    {Phoenix.HTML.raw(PauseAiCa.Mail.Render.html(n["answer"]))}
                  </div>
                  <p :if={n["cms"] && n["action"] not in [nil, ""]} class="mt-3">{n["action"]}</p>
                  <p
                    :if={n["evidence"] not in [nil, "", n["source"]]}
                    class="mt-3 text-sm text-stone-600"
                  >
                    {n["evidence"]}
                  </p>
                  <p class="mt-3">
                    <a href={n["url"]} class="pa-link" rel="noreferrer">{n["source"]}</a>
                    <span :if={n["language"] != @locale} class="pa-tag ml-2">{String.upcase(
                      n["language"]
                    )}</span>
                  </p>
                </div>
              </details>
              <.resource_bookmark
                title={n["title"]}
                toggle_id={n["id"]}
                current_scope={@current_scope}
              />
            </article>
          </section>
        </div>
      </div>
      <section
        id="my-learning-list"
        class="pa-sheet mt-14"
        aria-labelledby="learning-list-title"
      >
        <h3 id="learning-list-title" class="font-heading text-3xl">{gettext("My learning list")}</h3>
        <p data-basket-status role="status" class="mt-3"></p>
        <ul data-basket-list class="mt-4 space-y-3"></ul>
        <p data-learning-storage-warning role="status" class="mt-3 text-amber-900 hidden">
          {gettext("Browser storage is unavailable. Your list will last for this page only.")}
        </p>
        <a
          href={if(@locale == "fr", do: "/fr/comprendre#knowledge", else: "/en/learn#knowledge")}
          class="mt-4 inline-block font-semibold underline"
        >{gettext("Explore the library")}</a>
      </section>
      <section class="mt-14 bg-brand-wash p-6 sm:p-10" aria-labelledby="learning-next-title">
        <h3 id="learning-next-title" class="font-heading text-2xl">{gettext("Stay informed")}</h3>
        <p class="mt-3">
          {gettext(
            "Receive news about AI policy and ways to take part. Choose email updates first; location can wait until you want to organize locally."
          )}
        </p>
        <a
          href={if(@locale == "fr", do: "/fr/comprendre#updates", else: "/en/learn#updates")}
          class="pa-btn pa-btn-orange mt-4"
        >{gettext("Subscribe")}</a>
        <div data-return-invitation class="mt-6 hidden">
          <h4 class="font-semibold">{gettext("Welcome back")}</h4>
          <p class="mt-2">
            {gettext(
              "Save your learning list across devices and keep a record of your actions with an account."
            )}
          </p>
          <a
            data-learning-register
            href={"/users/register?locale=#{@locale}"}
            class="mt-3 inline-block font-semibold underline"
          >{gettext("Create an account")}</a>
          <button type="button" data-dismiss-return class="ml-4 underline">{gettext("Later")}</button>
        </div>
        <div class="mt-6 flex flex-wrap gap-5">
          <a
            href={
              if(@locale == "fr",
                do: "/fr/comprendre#local-participation",
                else: "/en/learn#local-participation"
              )
            }
            class="underline"
          >{gettext("Join or start a group")}</a>
          <a
            href={
              if(@locale == "fr",
                do: "/fr/strategie#engagement-ladder",
                else: "/en/strategy#engagement-ladder"
              )
            }
            class="underline"
          >{gettext("Ways to take part")}</a>
          <a href={if(@locale == "fr", do: "/fr/faire-un-don", else: "/en/donate")} class="underline">{gettext(
            "Support our work"
          )}</a>
        </div>
      </section>
    </section>
    """
  end

  defp learning_copy do
    %{
      "remove" => gettext("Remove from my list"),
      "add" => gettext("Bookmark"),
      "saved" => gettext("Saved"),
      "removeShort" => gettext("Remove"),
      "empty" => gettext("Your list is empty. Add the topics that interest you."),
      "count" => gettext("Topics in your list:"),
      "syncError" =>
        gettext("Saved in this browser. Account synchronization failed; reload to retry."),
      "unknown" => gettext("Here is some context to explore the question."),
      "correct" => gettext("Yes. Read the qualifications and source."),
      "incorrect" => gettext("Read the explanation to see why.")
    }
  end

  defp topics,
    do: [
      {"research", gettext("Research")},
      {"incidents", gettext("Incidents")},
      {"voices", gettext("People and quotations")},
      {"politics", gettext("Politics")},
      {"treaty", gettext("Treaties and action")}
    ]

  # Each question sits under its first topic; empty topics are left out.
  defp groups(catalogue) do
    for {topic, label} <- topics(),
        nuggets = Enum.filter(catalogue, &(&1["topic"] == topic)),
        nuggets != [],
        do: {topic, label, nuggets}
  end
end
