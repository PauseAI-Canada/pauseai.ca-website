defmodule PauseAiCaWeb.GroupContacts do
  use PauseAiCaWeb, :html

  attr :contacts, :map, required: true
  attr :group_id, :string, required: true
  attr :actor_id, :string, required: true
  attr :locale, :string, required: true

  def panel(assigns) do
    ~H"""
    <section
      id="group-panel-contacts"
      aria-labelledby="group-tab-contacts"
      role="tabpanel"
      tabindex="0"
      class="space-y-4"
    >
      <h2 class="font-heading text-2xl">{gettext("Contacts")}</h2>
      <p>
        {gettext(
          "Active members and open requests. Notes are visible to this group’s managers and website superadmins."
        )}
      </p>
      <.form
        id="group-contact-search"
        for={to_form(%{})}
        phx-submit="contact-search"
        class="flex flex-wrap items-end gap-3"
      >
        <.input
          type="search"
          id="find-group-contact"
          name="contact_search"
          label={gettext("Search by name")}
          value={@contacts.term}
          maxlength="120"
        />
        <button class="btn btn-outline">{gettext("Search")}</button>
        <button :if={@contacts.term != ""} type="button" phx-click="contact-clear" class="underline">{gettext(
          "Clear filters"
        )}</button>
      </.form>
      <p role="status">
        {ngettext("%{count} contact", "%{count} contacts", @contacts.total, count: @contacts.total)}
      </p>
      <article
        :for={c <- @contacts.entries}
        id={"contact-#{c.id}"}
        class="rounded-xl border border-base-300 p-4 space-y-3 break-words"
      >
        <div class="flex flex-wrap gap-2 items-center">
          <h3 class="font-bold">{if c.name == "", do: gettext("Volunteer"), else: c.name}</h3>
          <span :if={c.locale}>{String.upcase(c.locale)}</span>
          <span :if={c.membership_id} class="badge">{gettext("Member")}</span>
          <span :if={c.request_id} class="badge">{gettext("Onboarding")}</span>
        </div>
        <p :if={c.owner_name}>
          {gettext("Follow-up by %{organizer}",
            organizer: if(c.owner_name == "", do: gettext("Group manager"), else: c.owner_name)
          )}
        </p>
        <button
          :if={c.request_id && !c.owner_name}
          type="button"
          class="btn btn-primary"
          id={"claim-#{c.id}"}
          phx-click="contact-claim"
          phx-value-id={c.id}
          phx-value-group={@group_id}
          phx-disable-with={gettext("Saving…")}
        >{gettext("Claim follow-up")}</button>
        <p :if={c.email}>
          <a
            class="underline break-all"
            href={"mailto:" <> URI.encode(c.email,&URI.char_unreserved?/1)}
          >{c.email}</a>
        </p>
        <p :if={!c.email && (is_nil(c.request_id) || c.owner == @actor_id)}>
          {gettext("Email is blocked for this contact.")}
        </p>
        <.link
          :if={c.request_id}
          class="block underline"
          patch={
            ~p"/manage/groups?#{%{locale: @locale, group: @group_id, tab: "local-participation", followup: "open"}}"
          }
        >{gettext("View open requests")}</.link>
        <div :for={note <- c.notes} id={"note-#{note.id}"} class="border-l-2 border-primary pl-3">
          <p class="text-sm">
            {note.author || gettext("Group manager")} ·
            <PauseAiCaWeb.VolunteerForms.timestamp
              id={"group-note-time-#{note.id}"}
              value={note.at}
              locale={@locale}
            />
          </p>
          <p class="whitespace-pre-wrap break-words">{note.body}</p>
        </div>
        <.form
          for={to_form(%{})}
          id={"contact-note-#{c.id}-#{length(c.notes)}"}
          phx-submit="contact-note"
          class="flex flex-wrap items-end gap-2"
        >
          <input type="hidden" name="group" value={@group_id} />
          <input type="hidden" name="subject" value={c.id} />
          <.input
            id={"note-text-#{c.id}"}
            name="group_note"
            label={gettext("Group note")}
            value=""
            maxlength="2000"
            required
          />
          <button class="btn btn-outline" id={"save-#{c.id}"} phx-disable-with={gettext("Saving…")}>{gettext(
            "Save note"
          )}</button>
        </.form>
      </article>
      <nav :if={@contacts.pages > 1} class="flex gap-3">
        <button
          :if={@contacts.page > 1}
          class="underline"
          phx-click="contact-page"
          phx-value-page={@contacts.page - 1}
        >{gettext("Previous")}</button>
        <span>{@contacts.page} / {@contacts.pages}</span>
        <button
          :if={@contacts.page < @contacts.pages}
          class="underline"
          phx-click="contact-page"
          phx-value-page={@contacts.page + 1}
        >{gettext("Next")}</button>
      </nav>
    </section>
    """
  end
end
