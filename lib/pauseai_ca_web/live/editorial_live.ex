defmodule PauseAiCaWeb.EditorialLive do
  use PauseAiCaWeb, :live_view
  use PhoenixCMSWeb

  alias PauseAiCa.Editorial
  alias PauseAiCaWeb.{EditorialCopy, Site}

  @impl true
  def mount(params, _, socket) do
    locale = Site.locale(params, socket)
    Gettext.put_locale(PauseAiCaWeb.Gettext, locale)

    if Editorial.permitted?(socket.assigns.current_scope) do
      {:ok, assign(socket, locale: locale, page_title: gettext("National pages"))}
    else
      {:ok, redirect(socket, to: ~p"/dashboard")}
    end
  end

  @impl true
  def handle_params(
        %{"page" => key, "locale" => locale, "field" => field},
        _,
        %{assigns: %{live_action: :review}} = socket
      )
      when locale in ["en", "fr"] do
    with slug when not is_nil(slug) <- EditorialCopy.page(key),
         {:ok, %{revision: revision} = page} when revision > 0 <-
           Editorial.load(socket.assigns.current_scope, slug, locale),
         type = EditorialCopy.content_type(slug, locale),
         property when not is_nil(property) <-
           Enum.find(type.properties, &(&1.name == field and &1.type == :text)),
         true <- Map.has_key?(page.draft, field) do
      {:noreply,
       socket
       |> assign(type: type, field: property, filter: :open, composer: %{}, review_error: nil)
       |> assign_review(page, field)}
    else
      _ -> {:noreply, redirect(socket, to: ~p"/manage/editorial")}
    end
  end

  def handle_params(
        %{"page" => key, "locale" => locale},
        _,
        %{assigns: %{live_action: :edit}} = socket
      )
      when locale in ["en", "fr"] do
    with slug when not is_nil(slug) <- EditorialCopy.page(key),
         {:ok, page} <- Editorial.load(socket.assigns.current_scope, slug, locale) do
      type = EditorialCopy.content_type(slug, locale)

      {:noreply,
       socket
       |> assign(type: type, document: page)
       |> assign_document(page)}
    else
      _ -> {:noreply, redirect(socket, to: ~p"/manage/editorial")}
    end
  end

  def handle_params(_, _, %{assigns: %{live_action: :index}} = socket) do
    {:noreply, assign(socket, pages: EditorialCopy.pages())}
  end

  def handle_params(_, _, socket), do: {:noreply, redirect(socket, to: ~p"/manage/editorial")}

  @impl true
  def handle_event("edit", %{"content" => values}, %{assigns: %{live_action: :edit}} = socket)
      when is_map(values) do
    {:noreply, assign(socket, values: values, dirty: true, status: nil)}
  end

  def handle_event(
        "save",
        %{"content" => values, "revision" => revision},
        %{assigns: %{live_action: :edit, document: page, current_scope: scope, type: type}} =
          socket
      )
      when is_map(values) and is_binary(revision) do
    result =
      case Integer.parse(revision) do
        {number, ""} -> Editorial.save(scope, page.slug, page.locale, number, type, values)
        _ -> {:error, :stale}
      end

    case result do
      {:ok, saved} ->
        {:noreply,
         socket
         |> assign_document(saved)
         |> assign(:status, gettext("Draft saved"))
         |> push_event("pcms:saved", %{id: "national-page-form"})}

      {:error, reason} ->
        {:noreply, fail(assign(socket, values: values, dirty: true), reason)}
    end
  end

  def handle_event(
        "publish",
        _,
        %{assigns: %{live_action: :edit, document: page, dirty: false}} = socket
      ) do
    case Editorial.publish(socket.assigns.current_scope, page.slug, page.locale, page.revision) do
      {:ok, saved} ->
        {:noreply, socket |> assign_document(saved) |> assign(:status, gettext("Published"))}

      {:error, reason} ->
        {:noreply, fail(socket, reason)}
    end
  end

  def handle_event("review-composer", params, %{assigns: %{live_action: :review}} = socket) do
    {:noreply,
     assign(socket, composer: Map.take(params, ~w(kind quote start end body replacement)))}
  end

  def handle_event(
        "review-filter",
        %{"filter" => filter},
        %{assigns: %{live_action: :review}} = socket
      )
      when filter in ~w(open resolved all) do
    {:noreply, assign(socket, filter: String.to_existing_atom(filter))}
  end

  def handle_event("review-" <> operation, params, %{assigns: %{live_action: :review}} = socket) do
    %{document: page, field: field, type: type, current_scope: scope} = socket.assigns

    case Editorial.review(scope, page, field.name, type, operation, params) do
      {:ok, updated} ->
        {:noreply,
         socket
         |> assign(composer: %{}, review_error: nil)
         |> assign_review(updated, field.name)}

      {:error, :forbidden} ->
        {:noreply, redirect(socket, to: ~p"/dashboard")}

      {:error, _} ->
        case Editorial.load(scope, page.slug, page.locale) do
          {:ok, fresh} ->
            {:noreply,
             socket
             |> assign(review_error: gettext("Review the current passage and try again."))
             |> assign_review(fresh, field.name)}

          {:error, :forbidden} ->
            {:noreply, redirect(socket, to: ~p"/dashboard")}
        end
    end
  end

  def handle_event(_, _, socket), do: {:noreply, socket}

  defp assign_review(socket, page, field) do
    doc = Editorial.review_document(page, field)
    assign(socket, document: page, doc: doc, review_people: Editorial.review_people(doc))
  end

  defp assign_document(socket, page) do
    assign(socket,
      document: page,
      values: PhoenixCMS.ContentType.values(socket.assigns.type, page.draft || %{}),
      errors: %{},
      dirty: false,
      conflict: false,
      status: nil
    )
  end

  defp fail(socket, :forbidden), do: redirect(socket, to: ~p"/dashboard")

  defp fail(socket, {:invalid, errors}) do
    errors =
      Map.new(errors, fn
        {key, :required} -> {key, gettext("Enter a value.")}
        {key, :too_long} -> {key, gettext("Shorten this text.")}
        {key, _} -> {key, gettext("Enter valid text.")}
      end)

    assign(socket, errors: errors, status: gettext("Check the highlighted fields."))
  end

  defp fail(socket, :stale) do
    assign(socket,
      conflict: true,
      status: gettext("Someone saved a newer draft. Copy your edits before loading that draft.")
    )
  end

  defp fail(socket, _), do: assign(socket, status: gettext("The change could not be saved."))

  defp review_actions do
    %{
      compose: %{event: "review-comment", change: "review-composer"},
      reply: %{event: "review-reply"},
      resolve: %{event: "review-resolve"},
      accept: %{event: "review-accept"},
      reject: %{event: "review-reject"}
    }
  end

  defp filter_actions do
    for filter <- [:open, :resolved, :all], into: %{} do
      {filter, %{event: "review-filter", params: %{filter: Atom.to_string(filter)}}}
    end
  end

  @impl true
  def render(%{live_action: :review} = assigns) do
    ~H"""
    <Layouts.management current_scope={@current_scope} flash={@flash} locale={@locale}>
      <section class="mx-auto max-w-5xl space-y-5 px-5 py-8">
        <.link
          class="underline"
          navigate={~p"/manage/editorial/#{@document.slug}/#{@document.locale}"}
        >
          {gettext("Back to the editor")}
        </.link>
        <h1 class="text-3xl font-bold">
          {EditorialCopy.page_title(@document.slug, @document.locale)}
        </h1>
        <.review
          id="national-passage-review"
          doc={@doc}
          people={@review_people}
          title={@field.label}
          capabilities={["comment", "edit", "decide"]}
          actions={review_actions()}
          filter={@filter}
          filter_actions={filter_actions()}
          composer={@composer}
          composer_error={@review_error}
          locale={@locale}
        />
      </section>
    </Layouts.management>
    """
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.management current_scope={@current_scope} flash={@flash} locale={@locale}>
      <section class="mx-auto max-w-5xl space-y-5 px-5 py-8">
        <%= if @live_action == :index do %>
          <h1 class="text-3xl font-bold">{gettext("National pages")}</h1>
          <ul class="space-y-4">
            <li :for={slug <- @pages}>
              <h2 class="text-xl font-semibold">{EditorialCopy.page_title(slug, @locale)}</h2>
              <ul class="flex gap-4">
                <li :for={{locale, label} <- [{"en", "English"}, {"fr", "Français"}]}>
                  <.link
                    class="underline"
                    navigate={~p"/manage/editorial/#{slug}/#{locale}"}
                    lang={locale}
                  >
                    {label}
                  </.link>
                </li>
              </ul>
            </li>
          </ul>
        <% else %>
          <.link class="underline" navigate={~p"/manage/editorial?#{[locale: @locale]}"}>
            {gettext("National pages")}
          </.link>
          <h1 class="text-3xl font-bold">
            {EditorialCopy.page_title(@document.slug, @document.locale)}
          </h1>
          <details :if={@document.revision > 0 and not @dirty}>
            <summary class="cursor-pointer font-semibold">{gettext("Review a passage")}</summary>
            <ul class="mt-2 list-disc space-y-1 pl-5">
              <li
                :for={property <- @type.properties}
                :if={property.type == :text and Map.has_key?(@document.draft, property.name)}
              >
                <.link
                  class="underline"
                  navigate={
                    ~p"/manage/editorial/#{@document.slug}/#{@document.locale}/review/#{property.name}"
                  }
                >
                  {property.label}
                </.link>
              </li>
            </ul>
          </details>
          <.content_form
            id="national-page"
            type={@type}
            values={@values}
            errors={@errors}
            revision={@document.revision}
            labels={%{save: gettext("Save draft")}}
            submit={%{event: "save"}}
            change="edit"
            locale={@locale}
            recovery_key={"national-page:#{@current_scope.user.id}:#{@document.slug}:#{@document.locale}"}
            phx-hook="PhoenixCMSWeb"
          />
          <div :if={@document.revision > 0} class="flex flex-wrap items-center gap-4">
            <.link
              href={~p"/manage/editorial/#{@document.slug}/#{@document.locale}/preview"}
              class="underline"
              target="_blank"
              rel="noopener"
            >
              {gettext("Preview saved draft")}
            </.link>
            <button
              class="btn btn-primary"
              type="button"
              phx-click="publish"
              disabled={@dirty or @conflict or @document.published == @document.draft}
            >
              {gettext("Publish saved draft")}
            </button>
          </div>
          <p role="status">{@status}</p>
          <.link
            :if={@conflict}
            class="underline"
            href={~p"/manage/editorial/#{@document.slug}/#{@document.locale}"}
          >
            {gettext("Load the latest draft")}
          </.link>
        <% end %>
      </section>
    </Layouts.management>
    """
  end
end
