defmodule PauseAiCaWeb.LocalInterestLive do
  use PauseAiCaWeb, :live_view

  @impl true
  def mount(params, _, socket) do
    locale = PauseAiCaWeb.Site.locale(params, socket)
    Gettext.put_locale(PauseAiCaWeb.Gettext, locale)

    if connected?(socket), do: Process.send_after(self(), :refresh_queue, 30_000)

    {:ok, assign(socket, locale: locale, page_title: gettext("Local participation"))}
  end

  @impl true
  def handle_params(params, _, socket) do
    filters = filters(params)
    reload(socket, filters, params["page"] || 1)
  end

  defp reload(socket, filters, page) do
    scope = socket.assigns.current_scope

    case PauseAiCa.Participation.local_requests(scope, page, filters) do
      {:ok, result} ->
        {:noreply,
         assign(socket,
           filters: filters,
           groups: PauseAiCa.Volunteers.groups(scope),
           requests: result.entries,
           pagination: result
         )}

      _ ->
        {:noreply, push_navigate(socket, to: ~p"/dashboard")}
    end
  end

  @impl true
  def handle_info(:refresh_queue, socket) do
    Process.send_after(self(), :refresh_queue, 30_000)
    reload(socket, socket.assigns.filters, socket.assigns.pagination.page)
  end

  @impl true
  def handle_event("filter-local-interest", params, socket) do
    {:noreply, push_patch(socket, to: queue_path(socket.assigns.locale, filters(params), 1))}
  end

  def handle_event("claim-local-interest", %{"id" => id}, socket) do
    case PauseAiCa.Participation.claim(socket.assigns.current_scope, id) do
      {:ok, _} -> reload(socket, socket.assigns.filters, socket.assigns.pagination.page)
      _ -> {:noreply, push_navigate(socket, to: ~p"/dashboard")}
    end
  end

  def filters(params) do
    params
    |> Map.take(["group", "followup"])
    |> Map.reject(fn {_k, v} -> not is_binary(v) or v == "" end)
  end

  defp queue_path(locale, filters, page),
    do: ~p"/manage/local-interest?#{Map.merge(filters, %{"locale" => locale, "page" => page})}"

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.management
      flash={@flash}
      current_scope={@current_scope}
      locale={@locale}
      active_tab="local-interest"
    >
      <h1 class="font-heading text-3xl">{gettext("Local participation")}</h1>
      <p class="mt-3 text-stone-600">
        {gettext("Requests to join a local group and offers of help. Choose a request to follow up.")}
      </p>
      <.queue
        locale={@locale}
        current_scope={@current_scope}
        requests={@requests}
        pagination={@pagination}
        groups={@groups}
        filters={@filters}
        group_locked={false}
        path={&queue_path(@locale, &1, &2)}
      />
    </Layouts.management>
    """
  end

  attr :locale, :string, required: true
  attr :current_scope, :any, required: true
  attr :requests, :list, required: true
  attr :pagination, :map, required: true
  attr :groups, :list, required: true
  attr :filters, :map, required: true
  attr :group_locked, :boolean, required: true
  attr :path, :any, required: true

  def queue(assigns) do
    filtered? =
      assigns.filters["followup"] in ~w(unclaimed mine claimed) or
        (!assigns.group_locked and assigns.filters["group"] not in [nil, ""])

    assigns = assign(assigns, :filtered?, filtered?)

    ~H"""
    <form
      id="local-interest-filters"
      phx-change="filter-local-interest"
      phx-submit="filter-local-interest"
      class="mt-5 flex flex-wrap items-end gap-4"
    >
      <.input
        :if={!@group_locked}
        type="select"
        name="group"
        id="interest-group"
        label={gettext("Group")}
        value={@filters["group"] || ""}
        options={[{gettext("All groups"), ""} | Enum.map(@groups, &{&1.name, &1.id})]}
      />
      <.input
        type="select"
        name="followup"
        id="interest-followup"
        label={gettext("Follow-up")}
        value={@filters["followup"] || ""}
        options={[
          {gettext("All requests"), ""},
          {gettext("Waiting for follow-up"), "unclaimed"},
          {gettext("Your follow-up"), "mine"},
          {gettext("Assigned requests"), "claimed"}
        ]}
      />
      <.link
        :if={@filtered?}
        patch={@path.(%{}, 1)}
        class="link"
      >{gettext("Clear filters")}</.link>
    </form>
    <p :if={@requests == []} class="mt-6">
      {if !@filtered?,
        do: gettext("No confirmed local requests yet."),
        else: gettext("No requests match these filters.")}
    </p>
    <ul id="local-request-queue" class="mt-6 divide-y divide-stone-200">
      <li :for={request <- @requests} id={"local-request-#{request.id}"} class="py-5">
        <h2 class="font-heading text-2xl">{request.name || request.email}</h2>
        <p>{request.email} · {request.city} {request.fsa}</p>
        <p class="mt-2 font-semibold">
          {if request.local_kind == "help",
            do: gettext("I can help"),
            else: gettext("Requested to join a local group")}
        </p>
        <p :if={request.followup_owner} class="mt-2 text-sm">
          {gettext("Follow-up by %{organizer}", organizer: organizer_name(request.followup_owner))}
        </p>
        <p :if={request.followup_owner_id == @current_scope.user.id} class="mt-2 text-sm">
          {gettext("Your follow-up")}
        </p>
        <button
          :if={request.followup_owner_id != @current_scope.user.id}
          type="button"
          phx-click="claim-local-interest"
          phx-value-id={request.id}
          class="mt-2 rounded border border-stone-300 px-3 py-1"
        >{gettext("I’ll follow up")}</button>
        <div
          :if={request.followup_owner_id == @current_scope.user.id}
          class="mt-3 flex flex-wrap gap-4"
        >
          <a
            href={"mailto:" <> URI.encode(request.email, &URI.char_unreserved?/1)}
            class="underline"
          >{gettext("Email the volunteer")}</a>
          <.link
            :if={
              request.context["incubator_group_id"] &&
                Application.get_env(:pauseai_ca, :welcome_calls_enabled, false)
            }
            href={
              ~p"/manage/welcome-calls?#{%{group: request.context["incubator_group_id"], locale: @locale}}"
            }
            class="underline"
          >{gettext("Check onboarding calls")}</.link>
        </div>
        <p :if={request.context["interests"] not in [nil, []]} class="mt-2">
          {PauseAiCaWeb.VolunteerForms.skill_summary(
            request.context["interests"],
            request.context["experience"] || %{}
          )}
        </p>
        <p
          :if={
            request.followup_owner_id == @current_scope.user.id &&
              request.context["incubator_group_id"]
          }
          class="mt-2 text-sm"
        >
          <.link
            href={
              ~p"/groups/#{request.context["incubator_group_id"]}/join?#{%{locale: request.locale}}"
            }
            class="underline"
          >{gettext("Membership link to share after follow-up")}</.link>
        </p>
        <p :if={request.help_text} class="mt-2 whitespace-pre-wrap">{request.help_text}</p>
        <p class="mt-2 text-sm text-stone-600">
          {String.upcase(request.locale)} · {Calendar.strftime(request.confirmed_at, "%Y-%m-%d")}
        </p>
      </li>
    </ul>
    <nav class="mt-5 flex flex-wrap items-center gap-4" aria-label={gettext("Contact pages")}>
      <span>{ngettext(
        "Page %{page} of %{pages} · %{count} request",
        "Page %{page} of %{pages} · %{count} requests",
        @pagination.total,
        page: @pagination.page,
        pages: @pagination.pages
      )}</span>
      <.link
        :if={@pagination.page > 1}
        patch={@path.(@filters, @pagination.page - 1)}
        class="underline"
      >{gettext("Previous")}</.link>
      <.link
        :if={@pagination.page < @pagination.pages}
        patch={@path.(@filters, @pagination.page + 1)}
        class="underline"
      >{gettext("Next")}</.link>
    </nav>
    """
  end

  defp organizer_name(user) do
    case user.name do
      name when is_binary(name) -> if String.trim(name) == "", do: user.email, else: name
      _ -> user.email
    end
  end
end
