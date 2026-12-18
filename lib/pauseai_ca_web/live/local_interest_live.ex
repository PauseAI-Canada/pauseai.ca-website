defmodule PauseAiCaWeb.LocalInterestLive do
  use PauseAiCaWeb, :live_view

  alias PauseAiCa.Participation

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

    groups = Participation.intake_groups(scope)
    group = filters["group"]

    with true <- is_nil(group) or Enum.any?(groups, &(&1.id == group)),
         {:ok, result} <- Participation.local_requests(scope, page, filters) do
      {:noreply,
       assign(socket,
         filters: filters,
         groups: groups,
         requests: result.entries,
         pagination: result,
         access_required: false
       )}
    else
      _ ->
        {:noreply,
         assign(socket,
           filters: filters,
           groups: groups,
           requests: [],
           pagination: %{page: 1},
           access_required: true
         )}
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

  def handle_event(event, params, socket)
      when event in ["claim-local-interest", "advance-local-interest"] do
    socket =
      if socket.assigns.access_required,
        do: socket,
        else: update_request(socket, socket.assigns.filters["group"], event, params)

    reload(socket, socket.assigns.filters, socket.assigns.pagination.page)
  end

  @doc false
  def update_request(socket, group_id, event, %{"request_id" => id} = params),
    do:
      update_request(
        socket,
        group_id,
        event,
        params |> Map.delete("request_id") |> Map.put("id", id)
      )

  def update_request(socket, group_id, event, %{"id" => id} = params) do
    scope = socket.assigns.current_scope

    result =
      case {event, params["action"]} do
        {"claim-local-interest", nil} ->
          if group_id,
            do: Participation.claim(scope, id, group_id),
            else: Participation.claim(scope, id)

        {"advance-local-interest", "met"} ->
          Participation.transition(scope, id, group_id, :met)

        {"advance-local-interest", "close"} ->
          Participation.transition(scope, id, group_id, :close)

        {"advance-local-interest", "reopen"} ->
          Participation.transition(scope, id, group_id, :reopen)

        {"advance-local-interest", "onboard"} ->
          case params["completion"] do
            "only" ->
              Participation.transition(scope, id, group_id, :onboard)

            "membership" ->
              Participation.transition(scope, id, group_id, :onboard, membership: true)

            "invite" ->
              Participation.transition(scope, id, group_id, :onboard, invite: true)

            _ ->
              {:error, :invalid_action}
          end

        _ ->
          {:error, :invalid_action}
      end

    case result do
      {:ok, _request} ->
        put_flash(socket, :info, success_message(event, params))

      {:error, _reason} ->
        put_flash(
          socket,
          :error,
          gettext("The request could not be updated. Check its current status and try again.")
        )
    end
  end

  def update_request(socket, _group_id, _event, _params), do: socket

  defp success_message("claim-local-interest", _), do: gettext("Follow-up assigned to you.")
  defp success_message(_, %{"action" => "met"}), do: gettext("Meeting recorded.")
  defp success_message(_, %{"action" => "close"}), do: gettext("Request closed.")
  defp success_message(_, %{"action" => "reopen"}), do: gettext("Follow-up reopened.")

  defp success_message(_, %{"completion" => "membership"}),
    do: gettext("Onboarding completed and membership recorded.")

  defp success_message(_, %{"completion" => "invite"}),
    do: gettext("Onboarding completed and account invitation queued.")

  defp success_message(_, _), do: gettext("Onboarding completed.")

  def followup_filter(value) when value in ~w(open unclaimed mine claimed completed posters),
    do: value

  def followup_filter(_), do: ""

  def filters(params) do
    params
    |> Map.take(["group", "followup"])
    |> Map.update("followup", "", &followup_filter/1)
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
      <section :if={@access_required} id="queue-access" class="mt-4 max-w-prose space-y-3">
        <h2 class="text-xl font-semibold">{gettext("Group access required")}</h2>
        <p>
          {gettext(
            "Ask a group manager or website superadmin about access. Nationwide coordinators can also see open requests."
          )}
        </p>
        <p>
          {gettext(
            "Check which account you used to sign in. Ask a website superadmin to check your group role."
          )}
        </p>
        <.link :if={@groups != []} patch={queue_path(@locale, %{}, 1)} class="link">{gettext(
          "View my groups’ requests"
        )}</.link>
      </section>
      <.queue
        :if={!@access_required}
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
      followup_filter(assigns.filters["followup"]) != "" or
        (!assigns.group_locked and assigns.filters["group"] not in [nil, ""])

    assigns = assign(assigns, :filtered?, filtered?)

    ~H"""
    <details id="queue-help" class="mt-3 max-w-prose">
      <summary class="cursor-pointer font-semibold underline">
        {gettext("How to arrange a welcome call")}
      </summary>
      <p class="mt-2">
        {gettext(
          "Choose I’ll follow up, then Email the volunteer. Include a time and a meeting link. After the call, mark the request as met and complete onboarding."
        )}
      </p>
      <p class="mt-2">
        {gettext(
          "To plan the call, open Assistant, type “Plan a 15-minute welcome call” and choose Send. Leave out names and contact details."
        )}
      </p>
    </details>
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
          {gettext("Open requests"), "open"},
          {gettext("Waiting for follow-up"), "unclaimed"},
          {gettext("Open requests to put up posters"), "posters"},
          {gettext("Your follow-up"), "mine"},
          {gettext("Assigned requests"), "claimed"},
          {gettext("Completed and closed requests"), "completed"}
        ]}
      />
      <.link
        :if={@filtered?}
        patch={@path.(%{}, 1)}
        class="link"
      >{gettext("Clear filters")}</.link>
    </form>
    <p :if={@filters["followup"] == "unclaimed"} class="mt-4 text-sm">
      {gettext("Already took a request?")}
      <.link
        id="queue-mine"
        patch={@path.(Map.put(@filters, "followup", "mine"), 1)}
        class="link font-semibold"
      >{gettext("Your follow-up")}</.link>
    </p>
    <p :if={@requests == []} class="mt-6">
      {if !@filtered?,
        do: gettext("No confirmed local requests yet."),
        else: gettext("No requests match these filters.")}
    </p>
    <ul id="local-request-queue" class="mt-6 divide-y divide-stone-200">
      <li :for={request <- @requests} id={"local-request-#{request.id}"} class="py-5">
        <h2 class="font-heading text-2xl">{request.name || request.email || gettext("Volunteer")}</h2>
        <p>
          {Enum.reject([request.email, request.city, request.fsa], &is_nil/1) |> Enum.join(" · ")}
        </p>
        <p :if={request.intake_only}>
          {Enum.find_value(@groups, gettext("No group assigned"), fn group ->
            if group.id == request.context["incubator_group_id"], do: group.name
          end)}
        </p>
        <p :if={request.contact_blocked}>{gettext("Email is blocked for this contact.")}</p>
        <p class="mt-2 font-semibold">
          {if request.local_kind == "help",
            do: gettext("I can help"),
            else: gettext("Requested to join a local group")}
        </p>
        <dl class="mt-3 grid gap-3 text-sm sm:grid-cols-3">
          <div>
            <dt>{gettext("Onboarding")}</dt>
            <dd class="font-semibold" data-onboarding-status={request.onboarding_status}>
              {onboarding_status(request.onboarding_status)}
            </dd>
          </div>
          <div>
            <dt>{gettext("Follow-up owner")}</dt>
            <dd class="font-semibold">
              {followup_owner_label(request)}
            </dd>
          </div>
          <div :if={!request.intake_only && request.context["incubator_group_id"]}>
            <dt>{gettext("Group membership")}</dt>
            <dd class="font-semibold" data-onboarding-membership={membership_status(request)}>
              {membership_label(membership_status(request))}
            </dd>
            <dd
              :if={request.account_invited_at && !request.onboarding_membership}
              data-onboarding-invitation={request.onboarding_invitation_status}
            >
              {invitation_label(request.onboarding_invitation_status)}
            </dd>
          </div>
        </dl>
        <p :if={request.followup_owner_id == @current_scope.user.id} class="mt-2 text-sm">
          {gettext("Your follow-up")}
        </p>
        <.request_actions request={request} actor_id={@current_scope.user.id} />
        <div
          :if={request.followup_owner_id == @current_scope.user.id}
          class="mt-3 flex flex-wrap gap-4"
        >
          <a
            :if={!request.contact_blocked && request.email}
            href={"mailto:" <> URI.encode(request.email, &URI.char_unreserved?/1)}
            class="underline"
          >{gettext("Email the volunteer")}</a>
          <.link
            :if={
              !request.intake_only && request.context["incubator_group_id"] &&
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
            !request.intake_only && request.followup_owner_id == @current_scope.user.id &&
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

  attr :request, :map, required: true
  attr :actor_id, :string, required: true

  defp request_actions(assigns) do
    request = assigns.request
    open? = request.onboarding_status in ~w(new in_followup met)
    owner? = request.followup_owner_id == assigns.actor_id
    unassigned? = is_nil(request.followup_owner_id)

    assigns =
      assign(assigns,
        can_claim: open? && !request.onboarding_owner_active,
        can_close: open? && (owner? || (unassigned? && !request.intake_only)),
        can_reopen: !open? && (owner? || !request.onboarding_owner_active),
        can_meet: owner? && request.onboarding_status == "in_followup",
        can_complete: owner? && request.onboarding_status == "met",
        completion_options: completion_options(request)
      )

    ~H"""
    <form
      :if={@can_complete}
      id={"complete-onboarding-#{@request.id}"}
      phx-submit="advance-local-interest"
      class="mt-4 max-w-md space-y-3"
    >
      <input type="hidden" name="request_id" value={@request.id} />
      <input type="hidden" name="action" value="onboard" />
      <.input
        :if={length(@completion_options) > 1}
        type="select"
        name="completion"
        id={"onboarding-completion-#{@request.id}"}
        label={gettext("When completing onboarding")}
        value="only"
        options={@completion_options}
      />
      <input
        :if={length(@completion_options) == 1}
        type="hidden"
        name="completion"
        value="only"
      />
      <button type="submit" phx-disable-with={gettext("Saving…")} class="btn btn-primary">
        {gettext("Complete onboarding")}
      </button>
    </form>
    <div :if={@can_claim || @can_meet || @can_close || @can_reopen} class="mt-3 flex flex-wrap gap-2">
      <button
        :if={@can_claim}
        type="button"
        phx-click="claim-local-interest"
        phx-value-id={@request.id}
        phx-disable-with={gettext("Saving…")}
        class="btn btn-primary"
      >{gettext("I’ll follow up")}</button>
      <.request_action :if={@can_meet} id={@request.id} action="met" primary>
        {gettext("Mark as met")}
      </.request_action>
      <.request_action :if={@can_close} id={@request.id} action="close">
        {gettext("Close request")}
      </.request_action>
      <.request_action :if={@can_reopen} id={@request.id} action="reopen">
        {gettext("Reopen follow-up")}
      </.request_action>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :action, :string, required: true
  attr :primary, :boolean, default: false
  slot :inner_block, required: true

  defp request_action(assigns) do
    ~H"""
    <button
      type="button"
      phx-click="advance-local-interest"
      phx-value-id={@id}
      phx-value-action={@action}
      phx-disable-with={gettext("Saving…")}
      class={["btn", if(@primary, do: "btn-primary", else: "btn-outline")]}
    >{render_slot(@inner_block)}</button>
    """
  end

  defp completion_options(request) do
    optional =
      cond do
        request.intake_only || !is_binary(request.context["incubator_group_id"]) ||
            request.onboarding_membership ->
          []

        request.onboarding_account ->
          [{gettext("Add to the group with their agreement"), "membership"}]

        is_nil(request.account_invited_at) && is_nil(request.user_id) ->
          [{gettext("Invite to create an account"), "invite"}]

        true ->
          []
      end

    [{gettext("Complete onboarding only"), "only"} | optional]
  end

  defp onboarding_status("new"), do: gettext("New")
  defp onboarding_status("in_followup"), do: gettext("In follow-up")
  defp onboarding_status("met"), do: gettext("Met")
  defp onboarding_status("onboarded"), do: gettext("Onboarded")
  defp onboarding_status("closed"), do: gettext("Closed")

  defp membership_status(%{onboarding_membership: true}), do: "member"
  defp membership_status(_), do: "none"

  defp membership_label("member"), do: gettext("Member")
  defp membership_label("none"), do: gettext("No membership")

  defp invitation_label("accepted"), do: gettext("Account invitation accepted for delivery")
  defp invitation_label("failed"), do: gettext("Account invitation delivery failed")
  defp invitation_label("unknown"), do: gettext("Account invitation delivery unconfirmed")
  defp invitation_label("suppressed"), do: gettext("Account invitation was not sent")
  defp invitation_label(_), do: gettext("Invitation pending")

  defp followup_owner_label(%{followup_owner: nil}), do: gettext("Unassigned")

  defp followup_owner_label(%{onboarding_owner_active: false}),
    do: gettext("Previous owner no longer has access")

  defp followup_owner_label(%{followup_owner: owner}),
    do: gettext("Follow-up by %{organizer}", organizer: organizer_name(owner))

  defp organizer_name(user) do
    case user.name do
      name when is_binary(name) -> if String.trim(name) == "", do: user.email, else: name
      _ -> user.email
    end
  end
end
