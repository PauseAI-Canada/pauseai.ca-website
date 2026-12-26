defmodule PauseAiCaWeb.InteracDeclarationForm do
  @moduledoc "Compact private matching declaration, shared with the inert donation CMS preview."
  use PauseAiCaWeb, :html
  attr :form, :any, default: nil
  attr :submission_token, :string, default: nil
  attr :saved, :boolean, default: false
  attr :linked_account, :boolean, default: false
  attr :preview_mode, :boolean, default: false

  def declaration(assigns) do
    assigns =
      assign(assigns,
        form:
          assigns.form ||
            to_form(%{"name" => "", "email" => "", "amount" => "", "anonymous" => "true"},
              as: "interac"
            ),
        prefix: if(assigns.preview_mode, do: "interac-preview", else: "interac-declaration")
      )

    ~H"""
    <div id={@prefix} class="pa-match">
      <p :if={@saved} id="interac-declaration-status" role="status" class="font-semibold">
        {gettext("Declaration recorded. Awaiting bank verification.")}
      </p>
      <details :if={!@saved} id={"#{@prefix}-details"} phx-mounted={JS.ignore_attributes(["open"])}>
        <summary>{gettext("Sent a transfer? Let us know (optional)")}</summary>
        <p class="mt-3 text-sm leading-6 text-stone-700">
          {gettext(
            "This helps us match your gift to its bank deposit. Filling this in does not send any money."
          )}
        </p>
        <.form
          for={@form}
          id={"#{@prefix}-form"}
          phx-change={if !@preview_mode, do: "validate_interac"}
          phx-submit={if !@preview_mode, do: "declare_interac"}
          class="mt-4 space-y-4"
        >
          <input
            type="hidden"
            name="interac[submission_token]"
            value={@submission_token}
            disabled={@preview_mode}
          />
          <p :if={@linked_account} class="text-sm text-stone-700">
            {gettext(
              "This declaration is linked to your signed-in account. Your account email is read-only here."
            )}
          </p>
          <div class="grid gap-4">
            <.input
              field={@form[:name]}
              id={"#{@prefix}-name"}
              label={gettext("Name shown on transfer")}
              autocomplete="name"
              maxlength="160"
              required={!@linked_account}
              disabled={@preview_mode}
            />
            <.input
              field={@form[:email]}
              id={"#{@prefix}-email"}
              type="email"
              label={if @linked_account, do: gettext("Account email"), else: gettext("Contact email")}
              autocomplete="email"
              maxlength="160"
              required
              readonly={@linked_account}
              disabled={@preview_mode}
            />
          </div>
          <div class="grid grid-cols-2 gap-4">
            <div>
              <.input
                field={@form[:amount]}
                id={"#{@prefix}-amount"}
                label={gettext("Amount (CAD)")}
                inputmode="decimal"
                placeholder="25.00"
                required
                disabled={@preview_mode}
              />
            </div>
            <.input
              field={@form[:anonymous]}
              id={"#{@prefix}-anonymous"}
              type="select"
              label={gettext("Anonymous donation")}
              aria-label={gettext("Anonymous donation")}
              options={[{gettext("Yes"), "true"}, {gettext("No"), "false"}]}
              disabled={@preview_mode}
            />
          </div>
          <p id={"#{@prefix}-privacy"} class="text-sm leading-6 text-stone-700">
            {gettext(
              "Anonymous means no public acknowledgement. Authorized organizers still see your private matching details."
            )}
          </p>
          <div class="hidden" aria-hidden="true">
            <input name="interac[website]" tabindex="-1" autocomplete="off" disabled={@preview_mode} />
          </div>
          <button
            type="submit"
            disabled={@preview_mode}
            phx-disable-with={gettext("Recording…")}
            class="pa-btn pa-btn-ink disabled:opacity-60"
          >
            {gettext("Record donation")}
          </button>
        </.form>
      </details>
    </div>
    """
  end
end
