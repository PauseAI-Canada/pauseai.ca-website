defmodule PauseAiCaWeb.Navigation do
  @moduledoc "PauseAI's consumer-owned shell contributions and fresh policy adapter."
  @behaviour PhoenixAppShell.NavigationContributor
  @behaviour PhoenixAppShell.HostAdapter
  use Gettext, backend: PauseAiCaWeb.Gettext
  alias PauseAiCa.{Repo, Volunteers}
  alias PauseAiCa.Accounts.{Scope, User}

  @impl true
  def navigation_items do
    [
      item(
        "pauseai.local-interest",
        gettext_noop("Local participation"),
        :manage,
        :local_interest,
        :intake,
        65
      ),
      item("pauseai.assistant", gettext_noop("Assistant"), :admin, :assistant, :admin, 64),
      item("pauseai.contacts", gettext_noop("Contacts"), :manage, :contacts, :admin, 5),
      item(
        "pauseai.administrators",
        gettext_noop("Administrators"),
        :admin,
        :administrators,
        :admin,
        20
      ),
      item("pauseai.dashboard", gettext_noop("Dashboard"), :admin, :dashboard, :admin, 30),
      item(
        "pauseai.donation-pledges",
        gettext_noop("Donation pledges"),
        :admin,
        :donation_pledges,
        :admin,
        40
      ),
      item(
        "pauseai.interac-donations",
        gettext_noop("Interac donations"),
        :admin,
        :interac_donations,
        :admin,
        41
      ),
      item(
        "pauseai.versions",
        gettext_noop("Deployment versions"),
        :admin,
        :versions,
        :admin,
        50
      ),
      item(
        "pauseai.acceptance",
        gettext_noop("Acceptance evidence"),
        :admin,
        :acceptance,
        :admin,
        60
      ),
      item("pauseai.editorial", gettext_noop("National pages"), :manage, :editorial, :admin, 33),
      item("pauseai.blog", gettext_noop("Blog"), :manage, :blog, :admin, 34),
      item(
        "pauseai.mp-templates",
        gettext_noop("MP letter templates"),
        :manage,
        :mp_templates,
        :admin,
        36
      ),
      item("pauseai.donations", gettext_noop("Donation page"), :manage, :donations, :admin, 35),
      item("pauseai.groups", gettext_noop("Groups"), :manage, :groups, :groups, 14),
      item(
        "pauseai.volunteer-profile",
        gettext_noop("Volunteer profile"),
        :account,
        :volunteer_profile,
        :self,
        21
      ),
      item(
        "pauseai.group-websites",
        gettext_noop("Group websites"),
        :manage,
        :group_websites,
        :groups,
        15
      ),
      item("pauseai.tasks", gettext_noop("Tasks"), :manage, :tasks, :tasks, 15),
      item("pauseai.welcome", gettext_noop("Welcome calls"), :manage, :welcome, :welcome, 17),
      item("pauseai.accounts", gettext_noop("Accounts"), :manage, :accounts, :organizer, 6),
      item("pauseai.contact_lists", gettext_noop("Lists"), :manage, :contact_lists, :admin, 7),
      item("pauseai.mail", gettext_noop("Emails"), :manage, :mail, :mail, 8),
      item("pauseai.newsletters", gettext_noop("Newsletters"), :manage, :newsletters, :admin, 9),
      item(
        "pauseai.questions",
        gettext_noop("Knowledge content"),
        :manage,
        :questions,
        :organizer,
        30
      ),
      item(
        "pauseai.my-dashboard",
        gettext_noop("My dashboard"),
        :account,
        :my_dashboard,
        :self,
        10
      ),
      item("pauseai.my-profile", gettext_noop("My profile"), :account, :my_profile, :self, 20),
      item(
        "pauseai.my-welcome",
        gettext_noop("My welcome calls"),
        :account,
        :my_welcome,
        :welcome_self,
        25
      ),
      item("pauseai.conversations", gettext_noop("Conversations"), :account, :slack, :slack, 26),
      item("pauseai.settings", gettext_noop("Settings"), :account, :settings, :self, 30),
      item("pauseai.password", gettext_noop("Change password"), :account, :password, :self, 40)
    ]
  end

  defp item(id, label, area, route, capability, order),
    do: %{
      id: id,
      label: label,
      area: area,
      group: if(route in [:versions, :acceptance], do: :tools, else: :primary),
      order: order,
      route_key: route,
      required_capability: capability,
      context_requirements: []
    }

  def breadcrumb_context(_scope, _locale), do: %{roots: [], sections: []}

  def profile_breadcrumb_context(locale) do
    {:ok, href} = resolve_route(:my_dashboard, %{locale: locale})
    label = Gettext.with_locale(PauseAiCaWeb.Gettext, locale, fn -> area_labels().account end)

    %{roots: [%{href: href, label: label}], sections: []}
  end

  def assistant_breadcrumb_context(scope, locale) do
    roots =
      if Volunteers.superadmin?(scope) do
        label =
          Gettext.with_locale(PauseAiCaWeb.Gettext, locale, fn ->
            pgettext("compact navigation", "Admin")
          end)

        [%{href: "/admin/dashboard?locale=#{locale}", label: label}]
      else
        []
      end

    %{roots: roots, sections: []}
  end

  def mail_breadcrumb_context(_scope, _locale, _inbox? \\ false),
    do: %{roots: [], sections: []}

  def assemble(scope, locale) do
    # Reload once per assembly: a stale session role cannot keep a menu grant.
    user =
      case scope do
        %Scope{user: %{id: id}} -> Repo.get(User, id)
        _ -> nil
      end

    fresh = Scope.for_user(user)

    context = %{
      actor: fresh,
      locale: locale,
      admin: Volunteers.superadmin?(fresh),
      organizer: Volunteers.allowed?(fresh),
      intake: PauseAiCa.Accounts.AccessGrant.granted?(fresh, :volunteer_follow_up, :organization),
      mail: PauseAiCa.Mail.capabilities(fresh)
    }

    {:ok, items} = PhoenixAppShell.Navigation.assemble([__MODULE__], context, __MODULE__)
    items
  end

  @impl true
  def superadmin?(context), do: context.admin
  @impl true
  def authorize(%{required_capability: :admin}, context), do: context.admin

  def authorize(%{required_capability: :groups}, context),
    do: context.organizer and Application.get_env(:pauseai_ca, :incubators_enabled, false)

  def authorize(%{required_capability: :slack}, %{actor: %Scope{user: %User{confirmed_at: at}}}),
    do: at != nil and Application.get_env(:pauseai_ca, :slack_enabled, false)

  def authorize(%{required_capability: :tasks}, context),
    do: context.organizer and Application.get_env(:pauseai_ca, :tasks_enabled, false)

  def authorize(%{required_capability: :welcome}, context),
    do: context.organizer and Application.get_env(:pauseai_ca, :welcome_calls_enabled, false)

  def authorize(%{required_capability: :welcome_self}, %{
        actor: %Scope{user: %User{confirmed_at: at}}
      }),
      do: not is_nil(at) and Application.get_env(:pauseai_ca, :welcome_calls_enabled, false)

  def authorize(%{required_capability: :mail}, context), do: context.mail.any?

  def authorize(%{required_capability: :intake}, context),
    do: context.organizer || Map.get(context, :intake, false)

  def authorize(%{required_capability: :organizer}, context), do: context.organizer

  def authorize(%{required_capability: :self}, %{actor: %Scope{user: %User{confirmed_at: at}}}),
    do: at != nil

  def authorize(_, _), do: false

  @impl true
  def resolve_route(key, %{locale: locale}) do
    route =
      case key do
        :assistant ->
          "/admin/assistant"

        :contacts ->
          "/admin/contacts"

        :local_interest ->
          "/manage/local-interest"

        :administrators ->
          "/manage/administrators"

        :dashboard ->
          "/admin/dashboard"

        :editorial ->
          "/manage/editorial"

        :blog ->
          "/manage/blog"

        :mp_templates ->
          "/manage/mp-templates"

        :donations ->
          "/manage/donations"

        :donation_pledges ->
          "/admin/donation-pledges"

        :interac_donations ->
          "/admin/interac-donations"

        :versions ->
          "/admin/versions"

        :acceptance ->
          "/admin/acceptance"

        :groups ->
          "/manage/groups"

        :group_websites ->
          "/manage/group-websites"

        :volunteer_profile ->
          if(locale == "fr", do: "/fr/profil/benevolat", else: "/en/profile/volunteer")

        :slack ->
          "/community/slack"

        :tasks ->
          "/manage/tasks"

        :welcome ->
          "/manage/welcome-calls"

        :my_welcome ->
          if(locale == "fr", do: "/fr/appels-accueil", else: "/en/welcome-calls")

        :accounts ->
          "/manage/accounts"

        :contact_lists ->
          "/manage/lists"

        :mail ->
          "/manage/mail?workspace=emails"

        :newsletters ->
          "/manage/mail?workspace=newsletters"

        :questions ->
          "/manage/questions"

        :my_dashboard ->
          if(locale == "fr", do: "/fr/tableau-de-bord", else: "/en/dashboard")

        :my_profile ->
          if(locale == "fr", do: "/fr/profil", else: "/en/profile")

        :password ->
          "/users/settings#password_form"

        :settings ->
          "/users/settings"

        _ ->
          nil
      end

    if route do
      {:ok,
       if(
         key in [
           :my_dashboard,
           :my_profile,
           :volunteer_profile,
           :settings,
           :password,
           :versions,
           :acceptance
         ],
         do: route,
         else: with_locale(route, locale)
       )}
    else
      :error
    end
  end

  defp with_locale(route, locale) do
    uri = URI.parse(route)

    URI.to_string(%{
      uri
      | query: URI.encode_query(Map.put(URI.decode_query(uri.query || ""), "locale", locale))
    })
  end

  def manage_sections(items) do
    sections = [
      {"people", gettext("People"), ~w(contacts accounts contact_lists)},
      {"groups", gettext("Group work"), ~w(groups group-websites tasks welcome local-interest)},
      {"communications", gettext("Communications"), ~w(mail newsletters)},
      {"content", gettext("Website content"), ~w(questions editorial blog mp-templates donations)}
    ]

    for {key, label, ids} <- sections,
        links =
          Enum.filter(
            items,
            &(&1.area == :manage and String.replace_prefix(&1.id, "pauseai.", "") in ids)
          ),
        links != [],
        do: %{key: key, label: label, items: links}
  end

  def menu_items(scope, locale) do
    Enum.map(assemble(scope, locale), fn item ->
      if item.id == "pauseai.dashboard",
        do: %{item | label: gettext("Admin dashboard")},
        else: item
    end)
  end

  @impl true
  def label(%{label: label}, _context), do: Gettext.gettext(PauseAiCaWeb.Gettext, label)

  def area_labels,
    do: %{admin: gettext("Admin"), manage: gettext("Management"), account: gettext("My account")}
end
