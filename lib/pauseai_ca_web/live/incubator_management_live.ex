defmodule PauseAiCaWeb.IncubatorManagementLive do
  use PauseAiCaWeb, :live_view
  alias PauseAiCa.{Incubators, Participation, Volunteers}
  alias PauseAiCaWeb.IncubatorsLive, as: UI
  alias PauseAiCaWeb.LocalInterestLive
  alias PauseAiCa.CRM.GroupContacts

  @impl true
  def mount(params, _, socket) do
    locale = PauseAiCaWeb.Site.locale(params, socket)
    Gettext.put_locale(PauseAiCaWeb.Gettext, locale)

    socket =
      assign(socket,
        locale: locale,
        page_title: gettext("Groups"),
        groups: [],
        group_id: nil,
        requested_group: false,
        tab: "members",
        activity_page: 1,
        followup_filter: "",
        queue_counts: %{waiting: 0, total: 0},
        participation_queue: nil,
        contacts: nil,
        more_activity: false,
        next_event_open: false,
        profile: nil,
        roster: [],
        events: [],
        error: nil,
        selected_account: nil,
        account_matches: nil,
        add_member_error: nil,
        add_member_form: to_form(%{"email" => "", "role" => "member"}, as: "member"),
        form: to_form(%{}, as: "profile"),
        superadmin: false,
        superadmin_nonmember: false
      )

    if enabled?() do
      if connected?(socket), do: Process.send_after(self(), :refresh_access, 30_000)
      {:ok, socket}
    else
      {:ok, redirect(socket, to: "/dashboard")}
    end
  end

  @impl true
  def handle_params(params, _, socket) do
    groups = Incubators.managed_groups(socket.assigns.current_scope)
    group_id = params["group"] || (List.first(groups) && List.first(groups).id)

    same_group? = not is_nil(group_id) && group_id == socket.assigns.group_id

    socket =
      if same_group? && active_tab(params) == "members",
        do: socket,
        else: clear_enrollment(socket)

    {:noreply,
     reload(
       assign(socket,
         groups: groups,
         group_id: group_id,
         tab: active_tab(params),
         contacts: nil,
         followup_filter: LocalInterestLive.followup_filter(params["followup"]),
         activity_page: activity_page(params["page"]),
         requested_group: params["group"] != nil,
         next_event_open: params["section"] == "next-event"
       ),
       not same_group?
     )}
  end

  defp active_tab(%{"section" => "next-event"}), do: "settings"

  defp active_tab(%{"tab" => tab})
       when tab in ~w(settings responsibilities activity local-participation contacts), do: tab

  defp active_tab(_), do: "members"

  defp activity_page(value) when is_binary(value) and byte_size(value) <= 6 do
    case Integer.parse(value) do
      {page, ""} when page > 0 -> page
      _ -> 1
    end
  end

  defp activity_page(_), do: 1

  defp load_activity(%{tab: "activity"} = assigns),
    do: Incubators.activity_page(assigns.current_scope, assigns.group_id, assigns.activity_page)

  defp load_activity(_), do: {:ok, [], false}

  @impl true
  def handle_event(event, params, socket) do
    if enabled?(),
      do: action(event, params, socket),
      else: {:noreply, redirect(socket, to: "/dashboard")}
  end

  defp action("group", %{"group" => group}, %{assigns: %{tab: "contacts"}} = socket),
    do:
      {:noreply,
       push_patch(socket, to: management_path(group, socket.assigns.locale) <> "&tab=contacts")}

  defp action(
         "contact-search",
         %{"contact_search" => term},
         %{assigns: %{tab: "contacts"}} = socket
       )
       when is_binary(term),
       do: {:noreply, load_contacts(socket, term, 1)}

  defp action("contact-clear", _, %{assigns: %{tab: "contacts"}} = socket),
    do: {:noreply, load_contacts(socket, "", 1)}

  defp action(
         "contact-page",
         %{"page" => page},
         %{assigns: %{tab: "contacts", contacts: %{term: term}}} = socket
       ),
       do: {:noreply, load_contacts(socket, term, activity_page(page))}

  defp action(
         "contact-claim",
         %{"id" => id, "group" => group},
         %{assigns: %{tab: "contacts", group_id: group}} = socket
       ) do
    {:noreply,
     LocalInterestLive.update_request(socket, group, "claim-local-interest", %{"id" => id})
     |> load_participation()}
  end

  defp action(
         "contact-note",
         %{"group" => group, "subject" => id, "group_note" => note},
         %{assigns: %{tab: "contacts", group_id: group}} = socket
       ) do
    case GroupContacts.add_note(socket.assigns.current_scope, group, id, note) do
      {:ok, _} ->
        {:noreply, load_participation(socket) |> put_flash(:info, gettext("Note saved."))}

      {:error, :invalid_note} ->
        {:noreply, put_flash(socket, :error, gettext("Enter a note of up to 2,000 characters."))}

      _ ->
        {:noreply,
         load_participation(socket) |> put_flash(:error, gettext("Contact unavailable."))}
    end
  end

  defp action("contact-" <> _, _, socket), do: {:noreply, reload(socket, false)}

  defp action("group", %{"group" => group}, %{assigns: %{tab: "local-participation"}} = socket),
    do:
      {:noreply, push_patch(socket, to: participation_path(group, socket.assigns.locale, %{}, 1))}

  defp action("group", %{"group" => group}, socket),
    do: {:noreply, push_patch(socket, to: management_path(group, socket.assigns.locale))}

  defp action(
         "filter-local-interest",
         params,
         %{assigns: %{tab: "local-participation"} = a} = socket
       ) do
    path = participation_path(a.group_id, a.locale, params, 1)
    {:noreply, push_patch(socket, to: path)}
  end

  defp action(
         event,
         params,
         %{assigns: %{tab: "local-participation", group_id: group_id}} = socket
       )
       when is_binary(group_id) and event in ["claim-local-interest", "advance-local-interest"] do
    socket = LocalInterestLive.update_request(socket, group_id, event, params)
    {:noreply, reload(socket, false)}
  end

  defp action("toggle-next-event", _, socket) do
    with {:ok, _} <-
           Incubators.configuration(socket.assigns.current_scope, socket.assigns.group_id) do
      path = management_path(socket.assigns.group_id, socket.assigns.locale)

      path =
        if socket.assigns.next_event_open,
          do: path <> "&tab=settings",
          else: path <> "&section=next-event"

      {:noreply, push_patch(socket, to: path, replace: true)}
    else
      _ -> {:noreply, denied(socket)}
    end
  end

  defp action("configure_validate", %{"profile" => attrs, "_group_ref" => ref}, socket) do
    with true <- ref == socket.assigns.group_id,
         {:ok, _} <- Incubators.configuration(socket.assigns.current_scope, ref) do
      {:noreply, assign(socket, form: to_form(attrs, as: "profile"))}
    else
      _ -> {:noreply, denied(socket)}
    end
  end

  defp action("configure", %{"profile" => attrs} = params, socket) do
    revision = socket.assigns.profile && socket.assigns.profile.revision

    result =
      if params["_group_ref"] == socket.assigns.group_id and
           params["_profile_revision"] == to_string(revision || "") do
        Incubators.configure(
          socket.assigns.current_scope,
          socket.assigns.group_id,
          attrs,
          revision
        )
      else
        {:error, :stale}
      end

    case result do
      {:ok, _} ->
        {:noreply, socket |> reload() |> put_flash(:info, gettext("Group configuration saved."))}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply,
         assign(socket,
           form: to_form(attrs, as: "profile", errors: changeset.errors),
           error: UI.error_text(changeset)
         )}

      {:error, reason} ->
        {:noreply,
         assign(socket, form: to_form(attrs, as: "profile"), error: UI.error_text(reason))}
    end
  end

  defp action("add-myself", %{"group" => ref}, socket) do
    if ref == socket.assigns.group_id and socket.assigns.tab == "members" do
      case Incubators.join_as_member(socket.assigns.current_scope, ref) do
        {:ok, _} ->
          {:noreply,
           socket |> reload(false) |> put_flash(:info, gettext("You joined the group."))}

        {:error, :already_joined} ->
          {:noreply, reload(socket, false)}

        {:error, reason} ->
          {:noreply, assign(socket, error: add_member_error(reason))}
      end
    else
      {:noreply, denied(socket)}
    end
  end

  defp action(
         "change-existing-member",
         %{"member" => %{"email" => term} = attrs, "_group_ref" => ref},
         socket
       ) do
    with true <- ref == socket.assigns.group_id and socket.assigns.tab == "members",
         {:ok, matches} <-
           Incubators.membership_candidates(socket.assigns.current_scope, ref, term) do
      selection =
        case socket.assigns.selected_account do
          {id, ^term} -> {id, term}
          _ -> nil
        end

      results = if is_nil(selection) and String.length(String.trim(term)) >= 2, do: matches

      {:noreply,
       assign(socket,
         selected_account: selection,
         account_matches: results,
         add_member_form: to_form(attrs, as: "member"),
         add_member_error: nil
       )}
    else
      _ -> {:noreply, denied(socket)}
    end
  end

  defp action("pick-account", %{"group" => ref, "id" => id}, %{assigns: a} = socket) do
    with true <- ref == a.group_id and a.tab == "members",
         %{email: email} <- Enum.find(a.account_matches || [], &(&1.id == id)),
         {:ok, matches} <- Incubators.membership_candidates(a.current_scope, ref, email),
         true <- Enum.any?(matches, &(&1.id == id and &1.email == email)) do
      attrs = Map.put(a.add_member_form.params, "email", email)

      {:noreply,
       assign(socket,
         selected_account: {id, email},
         account_matches: nil,
         add_member_form: to_form(attrs, as: "member"),
         add_member_error: nil
       )}
    else
      _ -> {:noreply, clear_enrollment(socket)}
    end
  end

  defp action("add-existing-member", %{"member" => attrs, "_group_ref" => ref}, socket) do
    result =
      if ref == socket.assigns.group_id and socket.assigns.tab == "members" and
           is_binary(attrs["email"]) and attrs["role"] in ["member", "manager"] and
           Volunteers.superadmin?(socket.assigns.current_scope),
         do: submit_member(socket.assigns, ref, attrs),
         else: {:error, :forbidden}

    case result do
      {:ok, _} ->
        {:noreply, socket |> reload(false) |> clear_enrollment()}

      {:error, :forbidden} ->
        {:noreply, denied(socket)}

      {:error, reason} ->
        {:noreply,
         assign(socket,
           add_member_error: add_member_error(reason),
           add_member_form: to_form(attrs, as: "member")
         )}
    end
  end

  defp action("match", %{"member" => attrs}, socket) do
    command(socket, attrs, fn scope, group, id, revision ->
      Incubators.match_reference(scope, group, id, attrs["reference"], revision)
    end)
  end

  defp action("decide", %{"member" => attrs} = params, socket) do
    action =
      Map.get(
        %{
          "approve" => :approve,
          "admit" => :admit,
          "reject" => :reject,
          "suspend" => :suspend,
          "remove" => :remove
        },
        params["decision"]
      )

    if action,
      do:
        command(socket, attrs, fn scope, group, id, revision ->
          Incubators.decide(scope, group, id, action, attrs, revision)
        end),
      else: {:noreply, socket}
  end

  defp action("delegate", %{"member" => %{"role" => role} = attrs}, socket)
       when role in ~w(member coordinator manager) do
    command(socket, attrs, fn scope, group, id, revision ->
      Incubators.delegate(scope, group, id, role, revision)
    end)
  end

  defp action("confirm_removal", %{"id" => id, "revision" => revision}, socket) do
    command(socket, %{"id" => id, "revision" => revision}, &Incubators.confirm_removal/4)
  end

  defp action(_, _, socket), do: {:noreply, socket}

  defp command(socket, attrs, fun) do
    with {revision, ""} <- Integer.parse(attrs["revision"] || ""),
         {:ok, _} <-
           fun.(socket.assigns.current_scope, socket.assigns.group_id, attrs["id"], revision) do
      {:noreply,
       socket |> reload(false) |> put_flash(:info, gettext("Group membership updated."))}
    else
      {:error, reason} -> {:noreply, assign(socket, error: UI.error_text(reason))}
      _ -> {:noreply, assign(socket, error: UI.error_text(:stale))}
    end
  end

  @impl true
  def handle_info(:refresh_access, socket) do
    Process.send_after(self(), :refresh_access, 30_000)

    if enabled?() do
      scope = socket.assigns.current_scope
      groups = Incubators.managed_groups(scope)
      socket = if Volunteers.superadmin?(scope), do: socket, else: clear_enrollment(socket)
      socket = assign(socket, groups: groups)

      new_selection? =
        is_nil(socket.assigns.group_id) and not socket.assigns.requested_group and groups != []

      socket = if new_selection?, do: assign(socket, group_id: hd(groups).id), else: socket

      if empty_index?(socket) or new_selection? do
        {:noreply, reload(socket)}
      else
        # Keep an in-progress configuration form; only refresh authorization and roster.
        with {:ok, _} <- Incubators.configuration(scope, socket.assigns.group_id),
             {:ok, roster} <- Incubators.roster(scope, socket.assigns.group_id) do
          {:noreply,
           assign(socket,
             roster: roster,
             superadmin: Volunteers.superadmin?(scope),
             superadmin_nonmember:
               Incubators.superadmin_nonmember?(scope, socket.assigns.group_id)
           )
           |> load_participation()}
        else
          _ -> {:noreply, denied(assign(socket, groups: groups))}
        end
      end
    else
      {:noreply, redirect(socket, to: "/dashboard")}
    end
  end

  defp reload(socket, reset_form \\ true) do
    if empty_index?(socket) do
      assign(socket,
        profile: nil,
        roster: [],
        events: [],
        error: nil,
        superadmin: true,
        superadmin_nonmember: false
      )
    else
      reload_group(socket, reset_form)
    end
  end

  defp empty_index?(socket) do
    enabled?() and not socket.assigns.requested_group and is_nil(socket.assigns.group_id) and
      socket.assigns.groups == [] and Volunteers.superadmin?(socket.assigns.current_scope)
  end

  defp event_local_value(%{
         next_event_starts_at: %DateTime{} = starts_at,
         next_event_timezone: zone
       }) do
    starts_at
    |> PauseAiCa.Welcome.display_time(zone)
    |> String.slice(0, 16)
    |> String.replace(" ", "T")
  end

  defp event_local_value(_), do: ""

  defp reload_group(socket, reset_form) do
    scope = socket.assigns.current_scope
    id = socket.assigns.group_id

    with true <- enabled?(),
         {:ok, profile} <- Incubators.configuration(scope, id),
         {:ok, roster} <- Incubators.roster(scope, id),
         {:ok, events, more_activity} <- load_activity(socket.assigns) do
      attrs =
        if profile do
          Map.from_struct(profile)
          |> Map.put(:next_event_local_start, event_local_value(profile))
          |> Map.update!(:fsas, &Enum.join(&1, ", "))
          |> Map.new(fn {key, value} -> {to_string(key), value} end)
        else
          %{
            "stage" => "active",
            "name_en" => "",
            "name_fr" => "",
            "area_served" => "internal",
            "fsas" => "",
            "published" => false,
            "whatsapp_enabled" => false,
            "whatsapp_approval_confirmed" => false
          }
        end

      assign(socket,
        profile: if(reset_form, do: profile, else: socket.assigns.profile),
        roster: roster,
        events: events,
        more_activity: more_activity,
        form: if(reset_form, do: to_form(attrs, as: "profile"), else: socket.assigns.form),
        error: nil,
        superadmin: Volunteers.superadmin?(scope),
        superadmin_nonmember: Incubators.superadmin_nonmember?(scope, id)
      )
      |> load_participation()
    else
      _ -> denied(socket)
    end
  end

  defp load_participation(socket) do
    %{current_scope: scope, group_id: id} = a = socket.assigns
    socket = assign(socket, :queue_counts, Participation.queue_counts(scope, id))

    socket =
      if a.tab == "contacts" do
        current = a.contacts || %{term: "", page: 1}
        load_contacts(socket, current.term, current.page)
      else
        assign(socket, :contacts, nil)
      end

    if a.tab == "local-participation" do
      filters = %{"group" => id, "followup" => a.followup_filter}

      case Participation.local_requests(scope, a.activity_page, filters) do
        {:ok, page} -> assign(socket, :participation_queue, page)
        _ -> denied(socket)
      end
    else
      assign(socket, :participation_queue, nil)
    end
  end

  defp load_contacts(socket, term, page) do
    case GroupContacts.page(socket.assigns.current_scope, socket.assigns.group_id, term, page) do
      {:ok, contacts} -> assign(socket, :contacts, contacts)
      _ -> denied(socket)
    end
  end

  defp participation_path(group_id, locale, filters, page) do
    params = %{"group" => group_id, "locale" => locale, "tab" => "local-participation"}
    filter = LocalInterestLive.followup_filter(filters["followup"])
    params = if filter == "", do: params, else: Map.put(params, "followup", filter)
    params = if page == 1, do: params, else: Map.put(params, "page", page)
    ~p"/manage/groups?#{params}"
  end

  defp submit_member(%{selected_account: {id, email}, current_scope: scope}, ref, %{
         "email" => email,
         "role" => role
       }) do
    Incubators.enroll_selection(scope, ref, id, email, role)
  end

  defp submit_member(%{current_scope: scope}, ref, attrs) do
    Incubators.add_existing_member(scope, ref, attrs["email"], attrs["role"])
  end

  defp clear_enrollment(socket),
    do:
      assign(socket,
        selected_account: nil,
        account_matches: nil,
        add_member_error: nil,
        add_member_form: to_form(%{"email" => "", "role" => "member"}, as: "member")
      )

  defp denied(socket),
    do:
      assign(clear_enrollment(socket),
        superadmin: false,
        profile: nil,
        roster: [],
        events: [],
        queue_counts: %{waiting: 0, total: 0},
        participation_queue: nil,
        contacts: nil,
        group_id: nil,
        superadmin_nonmember: false,
        error: gettext("This group is unavailable or your access has changed.")
      )

  defp enabled?, do: Application.get_env(:pauseai_ca, :incubators_enabled, false)

  defp management_path(nil, locale),
    do: "/manage/groups?" <> URI.encode_query(%{locale: locale})

  defp management_path(id, locale),
    do: "/manage/groups?" <> URI.encode_query(%{group: id, locale: locale})

  defp add_member_error(:confirmed_account_required),
    do: gettext("Choose an existing confirmed account.")

  defp add_member_error(:reactivation_not_allowed),
    do: gettext("This membership cannot be reactivated through account enrollment.")

  defp add_member_error(:matching_required),
    do: gettext("Complete the existing WhatsApp identity matching process before approval.")

  defp add_member_error(reason), do: UI.error_text(reason)
  defp event_label("member_added"), do: gettext("Member added by organizer")
  defp event_label("configure"), do: gettext("Configuration updated")
  defp event_label("request"), do: gettext("Join request saved")
  defp event_label("reference_issued"), do: gettext("Private reference created")
  defp event_label("identifier_matched"), do: gettext("Identifier matched")
  defp event_label("approve"), do: gettext("Request approved")
  defp event_label("admit"), do: gettext("Admission confirmed")
  defp event_label("reject"), do: gettext("Request declined")
  defp event_label("suspend"), do: gettext("Membership suspended")
  defp event_label("remove"), do: gettext("Membership removed")
  defp event_label("withdraw"), do: gettext("Request withdrawn")
  defp event_label("external_removal_confirmed"), do: gettext("External removal confirmed")
  defp event_label("delegate"), do: gettext("Group role updated")
  defp event_label("manager_granted"), do: gettext("Manager access granted")
  defp event_label("manager_removed"), do: gettext("Manager access removed")
  defp event_label("responsibility_added"), do: gettext("Responsibility assigned")
  defp event_label("responsibility_edited"), do: gettext("Responsibility updated")
  defp event_label("responsibility_ended"), do: gettext("Responsibility ended")
  defp event_label("homepage_saved"), do: gettext("Chapter homepage draft saved")
  defp event_label("homepage_published"), do: gettext("Chapter homepage published")
  defp event_label("page_saved"), do: gettext("Chapter page draft saved")
  defp event_label("page_published"), do: gettext("Chapter page published")
  defp event_label("page_reviewed"), do: gettext("Chapter page reviewed")
  defp event_label(_), do: gettext("Group updated")

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.management
      flash={@flash}
      current_scope={@current_scope}
      locale={@locale}
      active_tab="groups"
      translated_path={management_path(@group_id, if(@locale == "fr", do: "en", else: "fr"))}
    >
      <section
        id="incubator-management"
        class="mx-auto max-w-6xl px-5 py-6 space-y-6 [&_.label]:whitespace-normal [&_.label]:items-start [&_.label]:max-w-full [&_.checkbox]:shrink-0"
      >
        <header class="rounded-xl border border-base-300 bg-base-200 p-4 space-y-3">
          <div class="flex flex-wrap justify-between gap-3 items-center">
            <h1 class="text-2xl font-bold">{gettext("Groups")}</h1><.link
              href={UI.directory(@locale)}
              class="underline"
            >{gettext("Public directory")}</.link>
          </div>
          <form :if={@groups != []} phx-change="group" phx-submit="group" id="incubator-group-form">
            <.input
              type="select"
              name="group"
              label={gettext("Group")}
              value={@group_id}
              prompt={gettext("Choose a group")}
              options={Enum.map(@groups, &{&1.name, &1.id})}
            />
          </form>
          <div :if={@groups == [] and @superadmin and !@error} id="incubator-empty" class="space-y-2">
            <p>{gettext("No groups have been created yet.")}</p>
            <.link
              href={"/volunteer-signups?" <> URI.encode_query(%{locale: @locale}) <> "#group-management"}
              class="underline"
            >
              {gettext("Create a group")}
            </.link>
          </div>
          <p :if={@groups == [] and !@superadmin}>{gettext("You do not manage any groups.")}</p>
          <p :if={@superadmin_nonmember} id="incubator-superadmin-nonmember" class="text-sm">
            {gettext("You have full access as a superadmin. You are not a member of this group.")}
            <button
              :if={@tab == "members"}
              type="button"
              id="add-myself"
              class="ml-1 underline font-semibold"
              phx-click="add-myself"
              phx-value-group={@group_id}
              data-confirm={
                gettext("Add %{email} to %{group} as a member?",
                  email: @current_scope.user.email,
                  group: Enum.find(@groups, &(&1.id == @group_id)).name
                )
              }
            >{gettext("Add myself")}</button>
          </p>
        </header>
        <p :if={@error} role="alert" class="rounded border border-warning p-4">{@error}</p>
        <div :if={@group_id} class="space-y-8">
          <nav
            aria-label={gettext("Groups")}
            id="group-management-tabs"
            role="tablist"
            class="flex flex-wrap gap-1 border-b border-base-300"
          >
            <.link
              :for={
                {key, label} <- [
                  {"members", gettext("Requests and members")},
                  {"local-participation",
                   gettext("Local participation") <>
                     " (#{@queue_counts.waiting}/#{@queue_counts.total})"},
                  {"contacts", gettext("Contacts")},
                  {"responsibilities", gettext("Responsibilities")},
                  {"settings", gettext("Group configuration")},
                  {"activity", gettext("Activity")}
                ]
              }
              patch={management_path(@group_id, @locale) <> "&tab=" <> key}
              role="tab"
              id={"group-tab-#{key}"}
              aria-controls={"group-panel-#{key}"}
              title={
                if key == "local-participation",
                  do: gettext("Unclaimed requests / open requests")
              }
              aria-selected={to_string(key == @tab)}
              tabindex={if key == @tab, do: "0", else: "-1"}
              aria-current={if key == @tab, do: "page"}
              class={[
                "rounded-t-lg border px-4 py-2 font-semibold",
                if(key == @tab,
                  do: "bg-base-content text-base-100",
                  else: "bg-base-200 text-base-content"
                )
              ]}
            >{label}</.link>
          </nav>
          <PauseAiCaWeb.GroupContacts.panel
            :if={@tab == "contacts" && @contacts}
            contacts={@contacts}
            group_id={@group_id}
            actor_id={@current_scope.user.id}
            locale={@locale}
          />
          <section
            :if={@tab == "local-participation" && @participation_queue}
            role="tabpanel"
            tabindex="0"
            id="group-panel-local-participation"
            aria-labelledby="group-tab-local-participation"
          >
            <p class="mb-3 text-sm">{gettext("Unclaimed requests / open requests")}</p>
            <PauseAiCaWeb.LocalInterestLive.queue
              locale={@locale}
              current_scope={@current_scope}
              requests={@participation_queue.entries}
              pagination={@participation_queue}
              groups={@groups}
              filters={%{"group" => @group_id, "followup" => @followup_filter}}
              group_locked={true}
              path={fn filters, page -> participation_path(@group_id, @locale, filters, page) end}
            />
          </section>
          <.link
            :if={@profile && @profile.published}
            href={"/manage/groups/#{@group_id}/homepage?locale=#{@locale}"}
            class="px-3 py-2 underline"
          >{gettext("Edit chapter homepage")}</.link>
          <div
            role="tabpanel"
            tabindex="0"
            id="group-panel-settings"
            aria-labelledby="group-tab-settings"
            hidden={@tab != "settings"}
          >
            <.form
              for={@form}
              phx-submit="configure"
              phx-change="configure_validate"
              id="incubator-config"
              class="rounded-xl border border-base-300 p-5 space-y-4"
            >
              <input type="hidden" name="_group_ref" value={@group_id} />
              <input type="hidden" name="_profile_revision" value={@profile && @profile.revision} />
              <h2 class="text-xl font-semibold">{gettext("Group configuration")}</h2>
              <div class="grid gap-4 md:grid-cols-2">
                <.input
                  field={@form[:name_en]}
                  label={gettext("English name")}
                  required
                  maxlength="100"
                /><.input
                  field={@form[:name_fr]}
                  label={gettext("French name")}
                  required
                  maxlength="100"
                />
              </div>
              <div class="grid gap-4 md:grid-cols-2">
                <.input
                  field={@form[:summary_en]}
                  type="textarea"
                  label={gettext("English description")}
                  maxlength="2000"
                /><.input
                  field={@form[:summary_fr]}
                  type="textarea"
                  label={gettext("French description")}
                  maxlength="2000"
                />
              </div>
              <.input
                field={@form[:area_served]}
                type="select"
                label={gettext("Area served")}
                options={[
                  {gettext("Canada-wide or non-geographic"), "internal"},
                  {gettext("Local area"), "local"}
                ]}
              />
              <.input
                field={@form[:office_address]}
                label={gettext("Office address (optional, for managers)")}
                maxlength="250"
              />
              <.input
                field={@form[:fsas]}
                label={gettext("Postal areas")}
                aria-describedby="incubator-fsa-help"
              /><p id="incubator-fsa-help" class="text-sm">
                {gettext("Enter a postal code or its first three characters (FSA), for example H2X.")} {gettext(
                  "Separate multiple areas with commas. These areas describe the group; they do not grant membership."
                )}
              </p>
              <.input
                field={@form[:stage]}
                type="select"
                label={gettext("Group stage")}
                options={[{gettext("Active group"), "active"}, {gettext("Incubator"), "incubator"}]}
              />
              <.input field={@form[:events_url]} type="url" label={gettext("Public events link")} />
              <details
                id="incubator-next-event"
                open={@next_event_open}
                class="rounded-lg border border-base-300 p-4"
              >
                <summary phx-click="toggle-next-event" class="cursor-pointer font-semibold">
                  {gettext("Next group event")}
                </summary>
                <div class="space-y-4 pt-4">
                  <.input
                    field={@form[:next_event_title_en]}
                    label={gettext("English event title")}
                    maxlength="200"
                  />
                  <.input
                    field={@form[:next_event_title_fr]}
                    label={gettext("French event title")}
                    maxlength="200"
                  />
                  <.input
                    field={@form[:next_event_local_start]}
                    type="datetime-local"
                    label={gettext("Event date and local time")}
                  />
                  <.input
                    field={@form[:next_event_timezone]}
                    label={gettext("Event time zone")}
                    placeholder="America/Toronto"
                  />
                  <.input field={@form[:next_event_url]} type="url" label={gettext("Event link")} />
                  <p class="text-sm">
                    {gettext(
                      "Complete every event field, or clear them all. Past events are hidden automatically."
                    )}
                  </p>
                </div>
              </details>
              <details
                id={"incubator-whatsapp-#{@group_id}"}
                class="rounded-lg border border-base-300 p-4"
                open={@form[:whatsapp_enabled].value in [true, "true"]}
              >
                <summary class="cursor-pointer font-semibold">
                  {gettext("WhatsApp (optional)")}
                </summary>
                <div class="space-y-4 pt-4">
                  <.input
                    field={@form[:whatsapp_enabled]}
                    type="checkbox"
                    label={gettext("Offer a manager-approved WhatsApp group")}
                  />
                  <div :if={@form[:whatsapp_enabled].value in [true, "true"]} class="space-y-4">
                    <.input
                      field={@form[:moderator_contact]}
                      label={gettext("Private WhatsApp verification contact")}
                      maxlength="200"
                    />
                    <.input
                      field={@form[:whatsapp_invite_url]}
                      type="url"
                      label={gettext("Private WhatsApp invitation link")}
                    />
                    <.input
                      field={@form[:whatsapp_approval_confirmed]}
                      type="checkbox"
                      label={gettext("I confirmed that managers approve new members in WhatsApp.")}
                    />
                    <p class="text-sm">
                      {gettext(
                        "Website approval and WhatsApp admission are separate. Confirm admission manually after checking the external group."
                      )}
                    </p>
                  </div>
                </div>
              </details>
              <.input
                :if={@superadmin}
                field={@form[:published]}
                type="checkbox"
                label={gettext("Publish in the public directory")}
              />
              <p :if={!@superadmin} class="text-sm">
                {gettext("A superadmin publishes this group in the public directory.")}
              </p>
              <button type="submit" class="btn btn-primary">{gettext("Save configuration")}</button>
            </.form>
          </div>
          <div
            role="tabpanel"
            tabindex="0"
            id="group-panel-members"
            aria-labelledby="group-tab-members"
            hidden={@tab != "members"}
          >
            <.form
              :if={@superadmin and @group_id}
              for={@add_member_form}
              id="incubator-add-member"
              phx-change="change-existing-member"
              phx-submit="add-existing-member"
              class="rounded-xl border border-base-300 p-4 space-y-3"
            >
              <h2 class="text-xl font-semibold">{gettext("Add existing account")}</h2>
              <fieldset
                disabled={!connected?(@socket)}
                class="grid gap-3 md:grid-cols-[minmax(0,1fr)_12rem_auto] md:items-end"
              >
                <input type="hidden" name="_group_ref" value={@group_id} />
                <.input
                  id="enrollment-email"
                  field={@add_member_form[:email]}
                  type="text"
                  autocomplete="off"
                  maxlength="254"
                  phx-debounce="250"
                  aria-controls="account-matches"
                  label={gettext("Name or email")}
                  required
                />
                <.input
                  id="enrollment-role"
                  aria-label={gettext("Role")}
                  field={@add_member_form[:role]}
                  type="select"
                  label={gettext("Role")}
                  options={[{gettext("Member"), "member"}, {gettext("Manager"), "manager"}]}
                />
                <button type="submit" class="btn btn-primary">{gettext("Add member")}</button>
              </fieldset>
              <div id="account-matches" aria-live="polite">
                <p :if={@account_matches == []} class="text-sm">
                  {gettext("No confirmed account found.")}
                </p>
                <button
                  :for={account <- @account_matches || []}
                  type="button"
                  class="block w-full text-left border-t border-base-300 p-3 hover:bg-base-200 focus-visible:outline-2 [overflow-wrap:anywhere]"
                  phx-click="pick-account"
                  phx-value-id={account.id}
                  phx-value-group={@group_id}
                >
                  <strong :if={account.name}>{account.name} · </strong>{account.email}
                </button>
              </div>
              <p :if={@add_member_error} id="add-existing-member-error" role="alert">
                {@add_member_error}
              </p>
            </.form>
            <section class="space-y-4" id="incubator-roster">
              <h2 class="text-xl font-semibold">{gettext("Requests and members")}</h2><p :if={
                @roster == []
              }>
                {gettext("No requests yet.")}
              </p>
              <article
                :for={member <- @roster}
                id={"membership-#{member.id}"}
                class="rounded-xl border border-base-300 p-5 space-y-4"
                data-status={member.status}
                data-revision={member.revision}
              >
                <div>
                  <h3 class="text-lg font-semibold">{member.display_name}</h3><p>
                    {UI.status(member.status)}
                  </p><p :if={is_nil(member.conduct_at)} class="text-sm">
                    {gettext("Conduct acknowledgement has not been recorded for this account.")}
                  </p><p :if={member.identifier} class="break-words">
                    {gettext("WhatsApp identifier")}: {member.identifier}
                  </p><p :if={member.matched_at}>{gettext("Identifier matched")}</p>
                </div>
                <dl
                  :if={member.contribution != %{}}
                  class="text-sm"
                  id={"member-contribution-#{member.id}"}
                >
                  <div :if={member.contribution["selected_skills"] not in [nil, []]}>
                    <dt class="font-semibold">{gettext("Skills you can offer")}</dt>
                    <dd>
                      {PauseAiCaWeb.VolunteerForms.skill_summary(
                        member.contribution["selected_skills"],
                        member.contribution["experience"] || %{}
                      )}
                    </dd>
                  </div>
                  <div :if={is_integer(member.contribution["availability_hours_per_week"])}>
                    <dt class="font-semibold">{gettext("Hours available per week")}</dt>
                    <dd>{member.contribution["availability_hours_per_week"]}</dd>
                  </div>
                </dl>
                <form
                  :if={
                    (member.status == "pending" and !member.matched_at and @profile) &&
                      @profile.whatsapp_enabled
                  }
                  phx-submit="match"
                  class="space-y-2"
                  id={"match-#{member.id}"}
                >
                  <input type="hidden" name="member[id]" value={member.id} /><input
                    type="hidden"
                    name="member[revision]"
                    value={member.revision}
                  />
                  <.input
                    name="member[reference]"
                    label={gettext("Reference received privately from this applicant")}
                    value=""
                    required
                    autocomplete="off"
                    maxlength="100"
                  />
                  <button class="btn btn-outline" type="submit">{gettext("Match identifier")}</button>
                </form>
                <form phx-submit="decide" class="space-y-3" id={"decision-#{member.id}"}>
                  <input type="hidden" name="member[id]" value={member.id} /><input
                    type="hidden"
                    name="member[revision]"
                    value={member.revision}
                  />
                  <.input
                    name="member[reason]"
                    value=""
                    label={gettext("Private moderation reason")}
                    maxlength="1000"
                  />
                  <.input
                    :if={member.status == "approved"}
                    name="member[observed_admission]"
                    value={false}
                    type="checkbox"
                    label={gettext("I verified this member's admission in the external group.")}
                  />
                  <div class="flex flex-wrap gap-2">
                    <button
                      :if={member.status == "pending"}
                      name="decision"
                      value="approve"
                      class="btn btn-primary"
                      type="submit"
                    >{gettext("Approve request")}</button>
                    <button
                      :if={member.status == "pending"}
                      name="decision"
                      value="reject"
                      class="btn btn-outline"
                      type="submit"
                    >{gettext("Decline request")}</button>
                    <button
                      :if={member.status == "approved"}
                      name="decision"
                      value="admit"
                      class="btn btn-primary"
                      type="submit"
                    >{gettext("Confirm admission")}</button>
                    <button
                      :if={member.status in ["approved", "admitted"]}
                      name="decision"
                      value="suspend"
                      class="btn btn-outline"
                      type="submit"
                    >{gettext("Suspend membership")}</button>
                    <button
                      :if={member.status in ["pending", "approved", "admitted", "suspended"]}
                      name="decision"
                      value="remove"
                      class="btn btn-outline"
                      type="submit"
                    >{gettext("Remove membership")}</button>
                  </div>
                </form>
                <div
                  :if={member.external_removal_pending}
                  class="rounded border border-warning p-3 space-y-2"
                >
                  <p>
                    {gettext(
                      "Remove this person from the external group, then confirm completion here."
                    )}
                  </p><button
                    type="button"
                    phx-click="confirm_removal"
                    phx-value-id={member.id}
                    phx-value-revision={member.revision}
                    class="btn btn-outline"
                  >{gettext("Confirm external removal")}</button>
                </div>
                <form
                  :if={member.status in ["approved", "admitted"]}
                  phx-submit="delegate"
                  class="flex flex-wrap items-end gap-3"
                  id={"delegate-#{member.id}"}
                >
                  <input type="hidden" name="member[id]" value={member.id} /><input
                    type="hidden"
                    name="member[revision]"
                    value={member.revision}
                  />
                  <.input
                    type="select"
                    name="member[role]"
                    label={gettext("Group role")}
                    value={member.role}
                    options={[
                      {gettext("Member"), "member"},
                      {gettext("Coordinator"), "coordinator"},
                      {gettext("Manager"), "manager"}
                    ]}
                  />
                  <button type="submit" class="btn btn-outline">{gettext("Save group role")}</button>
                </form>
              </article>
            </section>
          </div>
          <div
            role="tabpanel"
            tabindex="0"
            id="group-panel-responsibilities"
            aria-labelledby="group-tab-responsibilities"
            hidden={@tab != "responsibilities"}
          >
            <.live_component
              module={PauseAiCaWeb.GroupResponsibilitiesComponent}
              id={"responsibilities-#{@group_id}"}
              group_id={@group_id}
              scope={@current_scope}
              roster={@roster}
            />
          </div>
          <div
            id="group-panel-activity"
            role="tabpanel"
            aria-labelledby="group-tab-activity"
            tabindex="0"
            hidden={@tab != "activity"}
          >
            <section :if={@tab == "activity"} class="space-y-3" id="incubator-activity">
              <h2 class="text-xl font-semibold">{gettext("Activity")}</h2><p :if={@events == []}>
                {gettext("No activity yet.")}
              </p><ul class="divide-y divide-base-300">
                <li :for={event <- @events} id={"group-event-#{event.id}"} class="py-3">
                  <p class="font-semibold">{event_label(event.action)}</p>
                  <p :if={membership_event?(event)}>
                    {gettext("Member: %{name}", name: event.member_name || gettext("Unknown member"))}
                  </p>
                  <p>
                    {gettext("Recorded by %{name}",
                      name: event.actor_name || gettext("Unknown account")
                    )}
                  </p>
                  <p :if={event.title}>{event.title}</p>
                  <p :if={event.new_role && event.old_role}>
                    {role_name(event.old_role)} → {role_name(event.new_role)}
                  </p>
                  <p :if={event.new_role && !event.old_role}>{role_name(event.new_role)}</p>
                  <p :if={event.revision}>{gettext("Revision %{number}", number: event.revision)}</p>
                  <p :if={!event.inserted_at}>{gettext("Date not recorded")}</p>
                  <PauseAiCaWeb.VolunteerForms.timestamp
                    id={"group-event-time-#{event.id}"}
                    value={event.inserted_at}
                    locale={@locale}
                  />
                </li>
              </ul>
              <nav class="flex gap-4" aria-label={gettext("Activity")}>
                <.link
                  :if={@activity_page > 1}
                  patch={management_path(@group_id, @locale) <> "&tab=activity&page=#{@activity_page - 1}"}
                  class="link"
                >{gettext("Previous")}</.link>
                <.link
                  :if={@more_activity}
                  patch={management_path(@group_id, @locale) <> "&tab=activity&page=#{@activity_page + 1}"}
                  class="link"
                >{gettext("Next")}</.link>
              </nav>
            </section>
          </div>
        </div>
      </section>
    </Layouts.management>
    """
  end

  defp role_name("manager"), do: gettext("Manager")
  defp role_name("member"), do: gettext("Member")
  defp role_name("coordinator"), do: gettext("Coordinator")
  defp role_name(_), do: gettext("Unknown")

  defp membership_event?(event) do
    event.member_name != nil or event.membership_id != nil or
      event.action in ~w(member_added request reference_issued identifier_matched approve admit reject suspend remove withdraw external_removal_confirmed delegate)
  end
end
