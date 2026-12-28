defmodule PauseAiCaWeb.ActionsLive do
  use PauseAiCaWeb, :live_view

  @impl true
  def mount(_, _, socket) do
    locale = if socket.assigns.live_action == :fr, do: "fr", else: "en"
    Gettext.put_locale(PauseAiCaWeb.Gettext, locale)
    {:ok, assign(socket, locale: locale, page_title: gettext("Our actions"))}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      flash={@flash}
      current_scope={@current_scope}
      locale={@locale}
      show_current_breadcrumb={false}
      promote_warning_shot={false}
      translated_path={if @locale == "fr", do: ~p"/en/our-actions", else: ~p"/fr/nos-actions"}
    >
      <.about_tabs current={:actions} locale={@locale} />
      <article id="our-actions">
        <.masthead
          title={gettext("Our actions")}
          lead={gettext("Marches and public actions for an international treaty on advanced AI.")}
          photo="toronto-courthouse"
          focus="35% 60%"
        >
          <:actions>
            <nav
              class="flex flex-wrap gap-x-6 gap-y-3 text-sm font-semibold"
              aria-label={gettext("Our actions")}
            >
              <a
                href="#montreal-2026-11-14"
                class="pa-go pa-go-down whitespace-nowrap"
              >{gettext("Montréal · Nov. 14")}</a>
              <a
                href="#toronto-2026-11-14"
                class="pa-go pa-go-down whitespace-nowrap"
              >{gettext("Toronto · Nov. 14")}</a>
              <a
                href="#montreal-2026-09-26"
                class="pa-go pa-go-down whitespace-nowrap"
              >{gettext("Montréal · Sept. 26")}</a>
            </nav>
          </:actions>
        </.masthead>
        <div class="pa-wrap pb-20">
          <section id="montreal-2026-11-14" class="mt-12 scroll-mt-40 pt-10">
            <h2 class="font-heading text-3xl text-stone-950">
              Montréal ·
              <time datetime="2026-11-14" class="inline-block max-w-full">{gettext(
                "November 14, 2026"
              )}</time>
            </h2>
            <div class="mt-6 grid items-start gap-8 lg:grid-cols-2">
              <figure class="lg:col-span-2">
                <img
                  src={~p"/images/protest-2026-11-14/clara-lacasse-34.jpg"}
                  srcset={"#{~p"/images/protest-2026-11-14/clara-lacasse-34-small.jpg"} 640w, #{~p"/images/protest-2026-11-14/clara-lacasse-34.jpg"} 1200w"}
                  sizes="(min-width:1152px) 1112px, calc(100vw - 24px)"
                  width="1200"
                  height="960"
                  alt={
                    gettext(
                      "Montréal marchers gathered behind the orange PauseAI banner with signs calling for an AI treaty on November 14."
                    )
                  }
                  class="h-auto max-h-[38rem] w-full rounded object-cover object-bottom"
                  fetchpriority="high"
                />
              </figure>
              <div class="lg:col-span-2">
                <p class="mt-4 leading-8 text-stone-700">
                  {gettext(
                    "The Coalition for an AI Treaty brought together PauseAI Canada, Stop the AI Race and Horizon Omega for a march in Montréal on November 14."
                  )}
                </p>
                <p class="mt-4 leading-8 text-stone-700">
                  {gettext(
                    "Participants gathered at Dorchester Square at 1 p.m., then marched to the U.S. Consulate and the Chinese Consulate."
                  )}
                </p>
                <p class="mt-4 leading-8 text-stone-700">
                  {gettext(
                    "They called for an international treaty prohibiting the development of artificial superintelligence until there is broad scientific consensus that it can be done safely and controllably, and strong public buy-in."
                  )}
                </p>
                <p class="mt-4 leading-8 text-stone-700">
                  {gettext(
                    "In its November 16 press release, PauseAI Canada called on Prime Minister Mark Carney to press the leaders of the United States and China for such a treaty at the APEC summit."
                  )}
                </p>
                <.link
                  id="november-press-release-link"
                  href={
                    if @locale == "fr",
                      do: ~p"/fr/manifestation-montreal-2026-11-14/communique",
                      else: ~p"/en/montreal-protest-2026-11-14/press-release"
                  }
                  class="pa-go mt-5"
                >{gettext("Read the press release")}</.link>
              </div>
            </div>
            <div class="mt-8 grid items-start gap-8 md:grid-cols-2">
              <figure>
                <img
                  src={~p"/images/protest-2026-11-14/clara-lacasse-8.jpg"}
                  srcset={"#{~p"/images/protest-2026-11-14/clara-lacasse-8-small.jpg"} 640w, #{~p"/images/protest-2026-11-14/clara-lacasse-8.jpg"} 1200w"}
                  sizes="(min-width:768px) 540px, calc(100vw - 24px)"
                  width="1200"
                  height="960"
                  loading="lazy"
                  decoding="async"
                  alt={
                    gettext(
                      "Marchers carrying PauseAI signs and a banner through Montréal on November 14."
                    )
                  }
                  class="h-auto w-full rounded"
                />
              </figure>
              <figure>
                <img
                  src={~p"/images/protest-2026-11-14/clara-lacasse-23.jpg"}
                  srcset={"#{~p"/images/protest-2026-11-14/clara-lacasse-23-small.jpg"} 640w, #{~p"/images/protest-2026-11-14/clara-lacasse-23.jpg"} 1200w"}
                  sizes="(min-width:768px) 540px, calc(100vw - 24px)"
                  width="1200"
                  height="960"
                  loading="lazy"
                  decoding="async"
                  alt={gettext("Marchers with a megaphone and signs calling for a treaty now.")}
                  class="h-auto w-full rounded"
                />
              </figure>
            </div>
          </section>
          <section id="toronto-2026-11-14" class="mt-12 scroll-mt-40 pt-10">
            <h2 class="font-heading text-3xl text-stone-950">
              Toronto ·
              <time datetime="2026-11-14" class="inline-block max-w-full">{gettext(
                "November 14, 2026"
              )}</time>
            </h2>
            <div class="mt-6 grid items-start gap-8 lg:grid-cols-2">
              <div>
                <p class="mt-4 leading-8 text-stone-700">
                  {gettext(
                    "Toronto’s AI Treaty March began with speeches at Queen’s Park. Participants marched to the U.S. Consulate and finished at Nathan Phillips Square."
                  )}
                </p>
                <p class="mt-4 leading-8 text-stone-700">
                  {gettext(
                    "The Montréal and Toronto marches were part of a day of action ahead of the APEC summit."
                  )}
                </p>
                <a
                  href="https://pauseaitoronto.info/plan#track-record"
                  class="pa-go mt-4"
                >{gettext("Toronto’s account of the march")}</a>
              </div>
              <figure>
                <img
                  id="toronto-march-photo"
                  src={~p"/images/protest-2026-11-14/toronto-banner-1600.webp"}
                  srcset={"#{~p"/images/protest-2026-11-14/toronto-banner-800.webp"} 800w, #{~p"/images/protest-2026-11-14/toronto-banner-1600.webp"} 1600w"}
                  sizes="(min-width:1024px) 540px, calc(100vw - 24px)"
                  width="1600"
                  height="907"
                  loading="lazy"
                  decoding="async"
                  alt={
                    gettext(
                      "Toronto marchers hold a black banner reading “Make a deal: pause AI, international treaty”."
                    )
                  }
                  class="h-auto w-full rounded"
                />
              </figure>
            </div>
            <div id="toronto-march-gallery" class="mt-6 grid items-start gap-6 md:grid-cols-[3fr_5fr]">
              <figure>
                <a href={~p"/images/protest-2026-11-14/toronto-sign-1200.webp"}>
                  <img
                    src={~p"/images/protest-2026-11-14/toronto-sign-1200.webp"}
                    srcset={"#{~p"/images/protest-2026-11-14/toronto-sign-600.webp"} 600w, #{~p"/images/protest-2026-11-14/toronto-sign-1200.webp"} 1200w"}
                    sizes="(min-width:768px) 410px, calc(100vw - 24px)"
                    width="1200"
                    height="1126"
                    loading="lazy"
                    alt={
                      gettext(
                        "A marcher carries a sign reading “Make a deal, pause AI” in downtown Toronto."
                      )
                    }
                    class="h-auto w-full rounded"
                  />
                </a>
              </figure>
              <figure>
                <a href={~p"/images/protest-2026-11-14/toronto-freeze-1600.webp"}>
                  <img
                    src={~p"/images/protest-2026-11-14/toronto-freeze-1600.webp"}
                    srcset={"#{~p"/images/protest-2026-11-14/toronto-freeze-800.webp"} 800w, #{~p"/images/protest-2026-11-14/toronto-freeze-1600.webp"} 1600w"}
                    sizes="(min-width:768px) 680px, calc(100vw - 24px)"
                    width="1600"
                    height="900"
                    loading="lazy"
                    alt={gettext("Marchers hold up their signs in downtown Toronto.")}
                    class="h-auto w-full rounded"
                  />
                </a>
              </figure>
            </div>
          </section>
          <section id="montreal-2026-09-26" class="mt-12 scroll-mt-40 pt-10">
            <h2 class="font-heading text-3xl text-stone-950">
              Montréal ·
              <time datetime="2026-09-26" class="inline-block max-w-full">{gettext(
                "September 26, 2026"
              )}</time>
            </h2>
            <div class="mt-6 grid items-start gap-8 lg:grid-cols-2">
              <figure>
                <img
                  src={~p"/images/protest-2026-09-26/clara-lacasse-3.webp"}
                  srcset={"#{~p"/images/protest-2026-09-26/clara-lacasse-3-small.webp"} 640w, #{~p"/images/protest-2026-09-26/clara-lacasse-3.webp"} 1200w"}
                  sizes="(min-width:1024px) 540px, calc(100vw - 24px)"
                  width="1200"
                  height="960"
                  loading="lazy"
                  decoding="async"
                  alt={gettext("Demonstrators holding a PauseAI banner and signs at Phillips Square")}
                  class="h-auto w-full rounded"
                />
              </figure>
              <div>
                <p class="mt-4 leading-8 text-stone-700">
                  {gettext(
                    "Around 40 people gathered at Phillips Square on September 26 for a global, coordinated pause in advanced AI development. The peaceful demonstration ran from 1 to 2 p.m., and organizers distributed around a hundred educational brochures."
                  )}
                </p>
                <p class="mt-4 leading-8 text-stone-700">
                  {gettext(
                    "PauseAI Canada called on the government to recognize artificial superintelligence as a national security threat, support an international treaty prohibiting its development and coordinate a global pause under democratic control."
                  )}
                </p>
                <blockquote class="mt-6 max-w-3xl font-heading text-2xl font-light leading-9">
                  <p>
                    “{gettext(
                      "We need to give ourselves more time to learn how to control AI systems before making them even more powerful. A pause is necessary."
                    )}”
                  </p>
                  <footer class="mt-3 text-sm font-semibold">
                    {gettext("Jeremy Eliosoff, National Leader, PauseAI Canada")}
                  </footer>
                </blockquote>
                <div class="mt-5 flex flex-wrap gap-x-7 gap-y-1">
                  <.link
                    id="september-recap-link"
                    href={
                      if @locale == "fr",
                        do: ~p"/fr/manifestation-montreal-2026-09-26",
                        else: ~p"/en/montreal-protest-2026-09-26"
                    }
                    class="pa-go"
                  >{gettext("Event details and photos")}</.link>
                  <.link
                    id="september-press-release-link"
                    href={
                      if @locale == "fr",
                        do: ~p"/fr/manifestation-montreal-2026-09-26/communique",
                        else: ~p"/en/montreal-protest-2026-09-26/press-release"
                    }
                    class="pa-go"
                  >{gettext("Read the press release")}</.link>
                  <a
                    href="https://www.ledevoir.com/actualites/societe/1012274/montrealais-demandent-deceleration-developpement-ia"
                    class="pa-go"
                  >{gettext("Read the report in Le Devoir (French)")}</a>
                </div>
              </div>
            </div>
            <div class="mt-8 grid items-start gap-8 md:grid-cols-[3fr_2fr]">
              <figure>
                <picture>
                  <source
                    type="image/webp"
                    srcset={"#{~p"/images/protest-2026-09-26/clara-lacasse-7-small.webp"} 640w, #{~p"/images/protest-2026-09-26/clara-lacasse-7.webp"} 1200w"}
                    sizes="(min-width: 768px) 650px, calc(100vw - 40px)"
                  />
                  <img
                    id="actions-september-photo-7"
                    src={~p"/images/protest-2026-09-26/clara-lacasse-7.jpg"}
                    width="1200"
                    height="960"
                    loading="lazy"
                    decoding="async"
                    alt={gettext("Demonstrators holding signs calling for a worldwide pause on AI")}
                    class="h-auto w-full rounded"
                  />
                </picture>
              </figure>
              <figure>
                <picture>
                  <source
                    type="image/webp"
                    srcset={"#{~p"/images/protest-2026-09-26/clara-lacasse-14-small.webp"} 512w, #{~p"/images/protest-2026-09-26/clara-lacasse-14.webp"} 960w"}
                    sizes="(min-width: 768px) 430px, calc(100vw - 40px)"
                  />
                  <img
                    id="actions-september-photo-14"
                    src={~p"/images/protest-2026-09-26/clara-lacasse-14.jpg"}
                    width="960"
                    height="1200"
                    loading="lazy"
                    decoding="async"
                    alt={
                      gettext(
                        "Jeremy Eliosoff wearing a yellow PauseAI shirt at the Montréal protest"
                      )
                    }
                    class="h-auto w-full rounded"
                  />
                </picture>
              </figure>
            </div>
          </section>
          <div class="mt-12 pt-8">
            <.link
              href={
                if @locale == "fr",
                  do: ~p"/fr/participer?intent=action",
                  else: ~p"/en/participate?intent=action"
              }
              class="pa-btn pa-btn-orange"
            >{gettext("Take action")}</.link>
          </div>
        </div>
      </article>
    </Layouts.app>
    """
  end
end
