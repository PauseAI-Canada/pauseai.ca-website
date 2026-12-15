defmodule PauseAiCa.Incubators do
  @moduledoc "Configured public groups and account-linked admission with fresh scoped authority."
  use Gettext, backend: PauseAiCaWeb.Gettext
  import Ecto.Query
  import Ecto.Changeset
  alias PauseAiCa.{Repo, Volunteers}
  alias PauseAiCa.Accounts.{Scope, User}
  alias PauseAiCa.Volunteers.{Group, Manager, ManagerNotifications}
  alias PauseAiCa.Volunteers.Profile, as: VolunteerProfile

  alias PauseAiCa.Incubators.{
    ChapterPage,
    ChapterPageEdit,
    Profile,
    Membership,
    Event,
    Responsibility
  }

  @chapter_content_limit 50_000
  @public ~w(group_id name_en name_fr summary_en summary_fr fsas stage events_url next_event_title_en next_event_title_fr next_event_starts_at next_event_timezone next_event_url whatsapp_enabled)a
  @profile_fields Enum.reject(@public, &(&1 == :group_id)) ++
                    [
                      :area_served,
                      :office_address,
                      :published,
                      :moderator_contact,
                      :whatsapp_invite_url,
                      :whatsapp_approval_confirmed
                    ]

  def public_groups(fsa \\ nil) do
    Repo.all(from p in Profile, where: p.published, order_by: p.name_en)
    |> Enum.map(fn p ->
      Map.put(Map.take(p, @public), :chapter_slug, p.chapter_content && p.chapter_slug)
    end)
    |> Enum.sort_by(fn p -> {fsa not in p.fsas, p.name_en} end)
  end

  def chapter_shortcuts(locale) do
    name = if locale == "fr", do: :name_fr, else: :name_en

    Repo.all(
      from p in Profile,
        where:
          p.published and p.area_served == "local" and not is_nil(p.chapter_slug) and
            not is_nil(p.chapter_content),
        order_by: field(p, ^name),
        select: {p.chapter_slug, field(p, ^name)},
        limit: 8
    )
  end

  def public_group(id) do
    if uuid?(id) do
      case Repo.get_by(Profile, group_id: id, published: true) do
        nil -> {:error, :not_found}
        p -> {:ok, Map.take(p, @public)}
      end
    else
      {:error, :not_found}
    end
  end

  def published_chapter!(slug) do
    published_chapter(slug) || raise Ecto.NoResultsError, queryable: Profile
  end

  def published_chapter(slug) when is_binary(slug) do
    profile =
      Repo.one(
        from p in Profile,
          where: p.published and p.chapter_slug == ^slug and not is_nil(p.chapter_content)
      )

    if profile,
      do: Map.merge(Map.take(profile, @public), %{slug: slug, content: profile.chapter_content})
  end

  def chapter_pages(scope, group_id) do
    with :ok <- manager(scope, group_id),
         %Profile{published: true, chapter_content: content} = profile <-
           Repo.get_by(Profile, group_id: group_id),
         true <- is_map(content) do
      pages =
        Repo.all(from p in ChapterPage, where: p.group_id == ^group_id, order_by: p.slug)

      {:ok, profile, pages}
    else
      _ -> {:error, :forbidden}
    end
  end

  def published_chapter_pages(group_id) do
    Repo.all(
      from p in ChapterPage,
        join: profile in Profile,
        on: profile.group_id == p.group_id,
        where:
          p.group_id == ^group_id and profile.published and
            not is_nil(profile.chapter_content) and not is_nil(p.published),
        select: {p.slug, p.published}
    )
  end

  def save_chapter_page(scope, group_id, slug, revision, attrs) when is_map(attrs),
    do: edit_chapter_page(scope, group_id, slug, revision, {:save, attrs})

  def publish_chapter_page(scope, group_id, slug, revision) when is_binary(slug),
    do: edit_chapter_page(scope, group_id, slug, revision, :publish)

  def publish_chapter_page(scope, group_id, slug, revision, attrs) when is_map(attrs),
    do: edit_chapter_page(scope, group_id, slug, revision, {:publish, attrs})

  def chapter_page_review(page) do
    PauseAiCa.PageReview.sync(page.review, "#{page.group_id}/#{page.slug}", page.draft["body"])
  end

  def review_chapter_page(scope, group_id, slug, revision, operation, params) do
    edit_chapter_page(scope, group_id, slug, revision, {:review, operation, params})
  end

  defp edit_chapter_page(scope, group_id, slug, revision, operation) do
    with :ok <- manager(scope, group_id) do
      Repo.transaction(fn ->
        lock_group!(scope, group_id)
        lock_chapter_grant!(scope, group_id)

        unless Repo.one(
                 from p in Profile,
                   where:
                     p.group_id == ^group_id and p.published and not is_nil(p.chapter_content),
                   select: p.id,
                   lock: "FOR SHARE"
               ),
               do: Repo.rollback(:not_found)

        page =
          if slug do
            Repo.get_by(ChapterPage, group_id: group_id, slug: slug) ||
              Repo.rollback(:not_found)
          else
            %ChapterPage{group_id: group_id, revision: 0}
          end

        if page.revision != revision, do: Repo.rollback(:stale)
        persist_chapter_page!(scope, page, operation)
      end)
    end
  end

  defp persist_chapter_page!(scope, page, {action, attrs}) when action in [:save, :publish] do
    slug = page.slug || attrs["slug"]
    title = attrs["title"]
    body = attrs["body"]
    order = attrs["navigation_order"]

    errors =
      %{}
      |> chapter_page_error(
        "slug",
        is_binary(slug) and slug != "home" and String.length(slug) <= 80 and
          Regex.match?(~r/\A[a-z0-9]+(?:-[a-z0-9]+)*\z/, slug),
        :bad_address
      )
      |> chapter_page_error(
        "title",
        is_binary(title) and String.trim(title) != "" and
          String.length(title) <= 150,
        :bad_title
      )
      |> chapter_page_error(
        "body",
        is_binary(body) and String.length(body) <= @chapter_content_limit,
        :bad_body
      )
      |> chapter_page_error(
        "navigation_order",
        is_nil(order) or
          (is_integer(order) and order in 0..9999),
        :bad_order
      )

    if errors != %{}, do: Repo.rollback({:invalid, errors})

    draft = %{"title" => String.trim(title), "body" => body, "navigation_order" => order}

    changeset =
      page
      |> change(
        slug: slug,
        draft: draft,
        review: PauseAiCa.PageReview.sync(page.review, "#{page.group_id}/#{slug}", body)
      )
      |> unique_constraint([:group_id, :slug], error_key: :slug)

    if action == :publish,
      do: publish_chapter_page!(scope, changeset),
      else: write_chapter_page!(scope, changeset, "saved")
  end

  defp persist_chapter_page!(scope, page, {:review, operation, params}) do
    case PauseAiCa.PageReview.apply_action(
           chapter_page_review(page),
           scope.user.id,
           operation,
           params
         ) do
      {:ok, doc} ->
        if String.length(doc["source"]) > @chapter_content_limit, do: Repo.rollback(:invalid)

        write_chapter_page!(
          scope,
          change(page, review: doc, draft: Map.put(page.draft, "body", doc["source"])),
          "reviewed"
        )

      {:error, reason} ->
        Repo.rollback(reason)
    end
  end

  defp persist_chapter_page!(scope, page, :publish),
    do: publish_chapter_page!(scope, change(page))

  defp publish_chapter_page!(scope, changeset) do
    draft = get_field(changeset, :draft)

    if String.trim(draft["body"]) == "",
      do: Repo.rollback({:invalid, %{"body" => :empty_publication}})

    write_chapter_page!(scope, put_change(changeset, :published, draft), "published")
  end

  defp chapter_page_error(errors, _key, true, _reason), do: errors
  defp chapter_page_error(errors, key, false, reason), do: Map.put(errors, key, reason)

  defp write_chapter_page!(scope, changeset, action) do
    revision = changeset.data.revision + 1

    case changeset |> put_change(:revision, revision) |> Repo.insert_or_update() do
      {:ok, saved} ->
        Repo.insert!(%ChapterPageEdit{
          page_id: saved.id,
          revision: revision,
          actor_id: scope.user.id,
          action: action,
          content: saved.draft
        })

        saved

      {:error, changeset} ->
        if changeset.errors[:slug],
          do: Repo.rollback({:invalid, %{"slug" => :address_taken}}),
          else: Repo.rollback(:save_failed)
    end
  end

  defp lock_chapter_grant!(scope, group_id) do
    unless Volunteers.superadmin?(scope) do
      grant =
        Repo.one(
          from m in Manager,
            where: m.user_id == ^scope.user.id and m.group_id == ^group_id,
            lock: "FOR SHARE"
        )

      unless grant, do: Repo.rollback(:forbidden)
    end
  end

  def save_chapter(scope, group_id, revision, attrs) when is_map(attrs),
    do: edit_chapter(scope, group_id, revision, :draft, attrs)

  def publish_chapter(scope, group_id, revision),
    do: edit_chapter(scope, group_id, revision, :publish, nil)

  def publish_chapter(scope, group_id, revision, attrs) when is_map(attrs),
    do: edit_chapter(scope, group_id, revision, :publish, attrs)

  defp edit_chapter(scope, group_id, revision, action, attrs) do
    with :ok <- manager(scope, group_id) do
      Repo.transaction(fn ->
        lock_group!(scope, group_id)

        lock_chapter_grant!(scope, group_id)

        profile = Repo.get_by(Profile, group_id: group_id, published: true)
        unless profile, do: Repo.rollback(:not_found)
        if profile.revision != revision, do: Repo.rollback(:stale)

        changeset = if attrs, do: chapter_draft_changeset(profile, attrs), else: change(profile)

        {changeset, label} =
          if action == :publish do
            content = get_field(changeset, :chapter_draft)

            unless get_field(changeset, :chapter_slug) &&
                     Enum.any?(~w(en fr), &(String.trim(content[&1] || "") != "")),
                   do: Repo.rollback(:incomplete)

            {put_change(changeset, :chapter_content, content), "published"}
          else
            {changeset, "saved"}
          end

        case PhoenixCMS.Revisions.update(
               Repo,
               put_change(changeset, :revision, revision + 1),
               PauseAiCa.Incubators.ChapterEdit,
               fn saved ->
                 %{
                   group_id: group_id,
                   actor_id: scope.user.id,
                   revision: saved.revision,
                   action: label,
                   inserted_at: DateTime.utc_now(:second),
                   content: saved.chapter_draft
                 }
               end
             ) do
          {:ok, saved} -> saved
          {:error, reason} -> Repo.rollback(reason)
        end
      end)
    end
  end

  defp chapter_draft_changeset(profile, attrs) do
    content = Map.take(attrs, ~w(en fr))

    unless Enum.all?(~w(en fr), fn key ->
             is_binary(content[key]) and String.length(content[key]) <= @chapter_content_limit
           end),
           do: Repo.rollback(:invalid)

    profile
    |> cast(%{"chapter_slug" => profile.chapter_slug || attrs["slug"]}, [:chapter_slug])
    |> put_change(:chapter_draft, content)
    |> validate_required(:chapter_slug)
    |> validate_format(:chapter_slug, ~r/^[a-z0-9]+(?:-[a-z0-9]+)*$/)
    |> validate_length(:chapter_slug, max: 80)
    |> unique_constraint(:chapter_slug)
  end

  def chapter_content_limit, do: @chapter_content_limit

  def upcoming_event?(profile, now \\ DateTime.utc_now()) do
    match?(%DateTime{}, profile.next_event_starts_at) &&
      DateTime.compare(profile.next_event_starts_at, now) == :gt
  end

  def manage_overview(scope, record_visit?) do
    ids = Enum.map(managed_groups(scope), & &1.id)

    {:ok, stats} =
      Repo.transaction(fn ->
        query = from u in User, where: u.id == ^scope.user.id, select: u.last_manage_visit_at

        previous =
          Repo.one!(if record_visit?, do: from(u in query, lock: "FOR UPDATE"), else: query)

        now = DateTime.utc_now()

        pending =
          Repo.aggregate(
            from(m in Membership, where: m.group_id in ^ids and m.status == "pending"),
            :count
          )

        changes =
          if previous do
            Repo.all(
              from e in Event,
                join: g in Group,
                on: g.id == e.group_id,
                where: e.group_id in ^ids and e.inserted_at > ^previous and e.inserted_at <= ^now,
                group_by: [g.id, g.name],
                order_by: g.name,
                select: %{id: g.id, name: g.name, count: count(e.id)}
            )
          end

        if record_visit?,
          do:
            Repo.update_all(from(u in User, where: u.id == ^scope.user.id),
              set: [last_manage_visit_at: now]
            )

        %{groups: length(ids), pending: pending, changes: changes}
      end)

    stats
  end

  def managed_groups(scope), do: Volunteers.groups(scope)

  def superadmin_nonmember?(scope, group_id) do
    Volunteers.superadmin?(scope) && uuid?(group_id) &&
      Repo.exists?(from g in Group, where: g.id == ^group_id) &&
      not Repo.exists?(
        from m in Membership,
          where:
            m.group_id == ^group_id and m.user_id == ^scope.user.id and
              m.status in ["approved", "admitted"]
      )
  end

  def configure(scope, group_id, attrs, revision \\ nil) do
    attrs = Map.new(attrs, fn {key, value} -> {to_string(key), value} end)

    with :ok <- manager(scope, group_id) do
      transaction(fn ->
        lock_group!(scope, group_id)
        current = Repo.get_by(Profile, group_id: group_id) || %Profile{group_id: group_id}
        if current.id && current.revision != revision, do: Repo.rollback(:stale)

        if Map.has_key?(attrs, "published") && truthy?(attrs["published"]) != current.published &&
             not Volunteers.superadmin?(scope),
           do: Repo.rollback(:forbidden)

        attrs =
          if Map.has_key?(attrs, "fsas"),
            do: Map.update!(attrs, "fsas", &parse_fsas/1),
            else: attrs

        {attrs, time_error} = event_time_attrs(attrs)

        changeset =
          current
          |> cast(attrs, @profile_fields)
          |> validate_required([:name_en, :name_fr, :stage, :area_served])
          |> validate_length(:name_en, max: 100)
          |> validate_length(:name_fr, max: 100)
          |> validate_length(:summary_en, max: 2000)
          |> validate_length(:summary_fr, max: 2000)
          |> validate_length(:moderator_contact, max: 200)
          |> validate_change(:fsas, fn :fsas, xs ->
            if Enum.all?(
                 xs,
                 &Regex.match?(~r/^[ABCEGHJKLMNPRSTVXY][0-9][ABCEGHJKLMNPRSTVWXYZ]$/, &1)
               ),
               do: [],
               else: [fsas: "use the first three postal-code characters, for example H2X"]
          end)
          |> validate_inclusion(:area_served, ["local", "internal"])
          |> validate_length(:office_address, max: 250)
          |> validate_directory(current)
          |> validate_inclusion(:stage, ["active", "incubator"])
          |> validate_length(:next_event_title_en, max: 200)
          |> validate_length(:next_event_title_fr, max: 200)
          |> validate_url(:next_event_url)
          |> validate_next_event()
          |> validate_url(:events_url)
          |> validate_url(:whatsapp_invite_url)

        changeset =
          if Map.has_key?(attrs, "stage") && blank?(attrs["stage"]),
            do:
              add_error(
                changeset,
                :stage,
                dgettext_noop("errors", "choose an active group or incubator")
              ),
            else: changeset

        changeset =
          if time_error,
            do:
              add_error(
                changeset,
                :next_event_starts_at,
                dgettext_noop("errors", "use a valid local date, time and time zone")
              ),
            else: changeset

        changeset =
          if get_field(changeset, :whatsapp_enabled) &&
               (!get_field(changeset, :whatsapp_approval_confirmed) ||
                  blank?(get_field(changeset, :moderator_contact))),
             do:
               add_error(
                 changeset,
                 :whatsapp_approval_confirmed,
                 "confirm manager-controlled admission and provide a moderator contact"
               ),
             else: changeset

        changeset = if current.id, do: optimistic_lock(changeset, :revision), else: changeset

        case Repo.insert_or_update(changeset) do
          {:ok, p} ->
            event(scope, group_id, nil, "configure", %{revision: p.revision})
            {:ok, p}

          {:error, cs} ->
            {:error, cs}
        end
      end)
    end
  end

  def configuration(scope, group_id) do
    with :ok <- manager(scope, group_id), do: {:ok, Repo.get_by(Profile, group_id: group_id)}
  end

  def mine(scope, group_id) do
    with :ok <- confirmed(scope), true <- uuid?(group_id) do
      membership = Repo.get_by(Membership, group_id: group_id, user_id: scope.user.id)
      {:ok, if(membership, do: applicant_view(membership), else: nil)}
    else
      _ -> {:error, :forbidden}
    end
  end

  def request(scope, group_id, attrs, revision \\ nil) do
    with :ok <- confirmed(scope), {:ok, profile} <- public_group(group_id) do
      transaction(fn ->
        if is_nil(Repo.one(from g in Group, where: g.id == ^group_id, lock: "FOR UPDATE")),
          do: Repo.rollback(:forbidden)

        if confirmed(scope) != :ok ||
             !Repo.exists?(from p in Profile, where: p.group_id == ^group_id and p.published),
           do: Repo.rollback(:forbidden)

        current = Repo.get_by(Membership, group_id: group_id, user_id: scope.user.id)
        if current && current.revision != revision, do: Repo.rollback(:stale)

        if current && current.status not in ~w(pending withdrawn rejected removed),
          do: Repo.rollback(:withdraw_first)

        if current && current.external_removal_pending, do: Repo.rollback(:removal_pending)
        current = current || %Membership{group_id: group_id, user_id: scope.user.id}

        cs =
          current
          |> cast(attrs, [:display_name, :identifier])
          |> update_change(:display_name, &String.trim/1)
          |> update_change(:identifier, &String.downcase(String.trim(&1)))
          |> validate_required([:display_name])
          |> validate_length(:display_name, max: 100)
          |> validate_length(:identifier, max: 100)

        cs = if profile.whatsapp_enabled, do: validate_required(cs, [:identifier]), else: cs

        cs =
          if truthy?(attrs["conduct"]),
            do: cs,
            else: add_error(cs, :conduct_at, "acknowledge the conduct rules")

        cs =
          cs
          |> put_change(:status, "pending")
          |> put_change(:conduct_at, now())
          |> put_change(:matched_at, nil)
          |> put_change(:matched_by_id, nil)
          |> put_change(:code_hash, nil)
          |> put_change(:code_expires_at, nil)
          |> put_change(:code_attempts, 0)

        cs = if current.id, do: optimistic_lock(cs, :revision), else: cs

        case Repo.insert_or_update(cs) do
          {:ok, m} ->
            event(scope, group_id, m.id, "request", %{revision: m.revision})
            {:ok, applicant_view(m)}

          {:error, cs} ->
            {:error, cs}
        end
      end)
    end
  end

  def membership_candidates(scope, group_id, query) when is_binary(query) do
    term = String.trim(query)

    cond do
      not Volunteers.superadmin?(scope) or not uuid?(group_id) ->
        {:error, :forbidden}

      byte_size(term) > 254 or String.length(term) < 2 ->
        {:ok, []}

      true ->
        users =
          Repo.all(
            from u in User,
              where: not is_nil(u.confirmed_at),
              where:
                fragment("strpos(lower(coalesce(?, '')), lower(?::text)) > 0", u.name, ^term) or
                  fragment("strpos(lower(?::text), lower(?::text)) > 0", u.email, ^term),
              order_by: [
                desc: fragment("lower(?::text) = lower(?::text)", u.email, ^term),
                asc: u.name,
                asc: u.email
              ],
              select: %{id: u.id, name: u.name, email: u.email},
              limit: 6
          )

        {:ok, users}
    end
  end

  def membership_candidates(_, _, _), do: {:error, :forbidden}

  def join_as_member(%Scope{user: %User{}} = scope, group_id),
    do: enroll_account(scope, group_id, :self, "member")

  @doc "Superadmin enrollment of an existing confirmed account, without recording a conduct acknowledgement."
  def add_existing_member(%Scope{user: %User{}} = scope, group_id, email, role)
      when is_binary(email) and role in ~w(member manager),
      do: enroll_account(scope, group_id, email, role)

  def add_existing_member(_, _, _, _), do: {:error, :forbidden}

  def enroll_selection(scope, group_id, id, email, role)
      when is_binary(id) and is_binary(email) and role in ~w(member manager) do
    enroll_account(scope, group_id, {id, email}, role)
  end

  defp enroll_account(%Scope{user: %{id: actor_id}} = scope, group_id, target, role) do
    with true <- Volunteers.superadmin?(scope), true <- uuid?(group_id) do
      transaction(fn ->
        lock_group!(scope, group_id)
        actor = Repo.one(from u in User, where: u.id == ^actor_id, lock: "FOR SHARE")
        unless actor && actor.superadmin && actor.confirmed_at, do: Repo.rollback(:forbidden)
        Repo.one(from p in Profile, where: p.group_id == ^group_id, lock: "FOR UPDATE")

        user =
          case target do
            :self ->
              actor

            {id, email} ->
              Repo.one(
                from u in User,
                  where: u.id == ^id and u.email == ^email and not is_nil(u.confirmed_at),
                  lock: "FOR SHARE"
              )

            address ->
              address = String.downcase(String.trim(address))

              Repo.one(
                from u in User,
                  where: u.email == ^address and not is_nil(u.confirmed_at),
                  lock: "FOR SHARE"
              )
          end

        unless user, do: Repo.rollback(:confirmed_account_required)
        current = Repo.get_by(Membership, group_id: group_id, user_id: user.id)

        if current &&
             (current.status in ~w(withdrawn rejected suspended removed) ||
                current.external_removal_pending),
           do: Repo.rollback(:reactivation_not_allowed)

        manager_registered =
          Repo.exists?(
            from m in Manager, where: m.group_id == ^group_id and m.user_id == ^user.id
          )

        # A stale click must never demote a manager or change an existing membership.
        if target == :self and
             (manager_registered or (current && current.status in ~w(approved admitted))) do
          Repo.rollback(:already_joined)
        end

        registry_matches =
          if role == "manager", do: manager_registered, else: not manager_registered

        if current && current.status in ~w(approved admitted) do
          if current.role == role and registry_matches do
            {:ok, applicant_view(current)}
          else
            case delegate(scope, group_id, current.id, role, current.revision) do
              {:ok, updated} -> {:ok, updated}
              {:error, reason} -> Repo.rollback(reason)
            end
          end
        else
          membership =
            current ||
              new_member!(group_id, user)

          approved =
            case decide(scope, group_id, membership.id, :approve, %{}, membership.revision) do
              {:ok, approved} -> approved
              {:error, reason} -> Repo.rollback(reason)
            end

          added =
            if role == "manager" or manager_registered do
              case delegate(scope, group_id, approved.id, role, approved.revision) do
                {:ok, delegated} -> delegated
                {:error, reason} -> Repo.rollback(reason)
              end
            else
              approved
            end

          event(scope, group_id, membership.id, "member_added", %{
            source: "admin_enrollment",
            role: role,
            revision: added.revision,
            conduct_acknowledged: not is_nil(membership.conduct_at)
          })

          {:ok, added}
        end
      end)
    else
      _ -> {:error, :forbidden}
    end
  end

  @doc false
  def enroll_local_participant(scope, group_id, %User{confirmed_at: confirmed_at} = user)
      when not is_nil(confirmed_at) do
    if uuid?(group_id) do
      transaction(fn ->
        lock_group!(scope, group_id)
        current = Repo.get_by(Membership, group_id: group_id, user_id: user.id)

        case current do
          %Membership{external_removal_pending: false, status: status}
          when status in ["approved", "admitted"] ->
            {:ok, applicant_view(current)}

          nil ->
            approve_local_participant(scope, group_id, new_member!(group_id, user))

          %Membership{status: "pending", external_removal_pending: false} ->
            approve_local_participant(scope, group_id, current)

          _ ->
            Repo.rollback(:reactivation_not_allowed)
        end
      end)
    else
      {:error, :forbidden}
    end
  end

  defp approve_local_participant(scope, group_id, membership) do
    case decide(scope, group_id, membership.id, :approve, %{}, membership.revision) do
      {:ok, approved} ->
        event(scope, group_id, membership.id, "member_added", %{
          source: "local_participation",
          role: approved.role,
          revision: approved.revision,
          conduct_acknowledged: not is_nil(membership.conduct_at)
        })

        {:ok, approved}

      {:error, reason} ->
        Repo.rollback(reason)
    end
  end

  defp new_member!(group_id, user) do
    Repo.insert!(%Membership{
      group_id: group_id,
      user_id: user.id,
      display_name:
        if(is_binary(user.name) and String.trim(user.name) != "",
          do: String.trim(user.name),
          else: user.email
        ),
      conduct_at: nil
    })
  end

  def issue_reference(scope, group_id, revision) do
    with :ok <- confirmed(scope), true <- uuid?(group_id) do
      transaction(fn ->
        m =
          Repo.one(
            from m in Membership,
              where: m.group_id == ^group_id and m.user_id == ^scope.user.id,
              lock: "FOR UPDATE"
          )

        if !m || m.status != "pending" || m.revision != revision || confirmed(scope) != :ok,
          do: Repo.rollback(:stale)

        if m.code_issued_at && DateTime.diff(now(), m.code_issued_at) < 60,
          do: Repo.rollback(:cooldown)

        code = Base.url_encode64(:crypto.strong_rand_bytes(18), padding: false)
        expires = DateTime.add(now(), 900, :second)

        m =
          Repo.update!(
            change(m,
              code_hash: hash(code),
              code_issued_at: now(),
              code_expires_at: expires,
              code_attempts: 0,
              revision: m.revision + 1
            )
          )

        event(scope, group_id, m.id, "reference_issued", %{expires_at: expires})
        {:ok, %{membership: applicant_view(m), reference: code, expires_at: expires}}
      end)
    else
      _ -> {:error, :forbidden}
    end
  end

  def roster(scope, group_id) do
    with :ok <- manager(scope, group_id) do
      {:ok,
       Repo.all(
         from m in Membership,
           left_join: p in VolunteerProfile,
           on:
             p.user_id == m.user_id and m.status in ["approved", "admitted"] and
               not m.external_removal_pending,
           where: m.group_id == ^group_id,
           order_by: [desc: m.updated_at],
           select: {m, p.details}
       )
       |> Enum.map(fn {member, details} ->
         member
         |> Map.from_struct()
         |> Map.drop([:code_hash])
         |> Map.put(:contribution, PhoenixCommunity.ContributionProfile.shared(details))
       end)}
    end
  end

  def responsibilities(scope, group_id) do
    with :ok <- manager(scope, group_id) do
      {:ok,
       Repo.all(
         from r in Responsibility,
           join: m in assoc(r, :membership),
           where: m.group_id == ^group_id,
           order_by: [asc_nulls_first: r.ends_on, asc: r.title, asc: r.id],
           preload: [membership: m]
       )}
    end
  end

  def add_responsibility(scope, group_id, membership_id, membership_revision, attrs) do
    manage(scope, group_id, membership_id, membership_revision, fn member ->
      save_responsibility(
        scope,
        member,
        %Responsibility{membership_id: member.id},
        :responsibility_added,
        PhoenixCommunity.Responsibility.add(member.status, attrs)
      )
    end)
  end

  def edit_responsibility(scope, group_id, id, revision, attrs) do
    manage_responsibility(scope, group_id, id, :responsibility_edited, fn member,
                                                                          responsibility ->
      PhoenixCommunity.Responsibility.edit(member.status, responsibility, revision, attrs)
    end)
  end

  def end_responsibility(scope, group_id, id, revision, %Date{} = date) do
    manage_responsibility(scope, group_id, id, :responsibility_ended, fn _member,
                                                                         responsibility ->
      PhoenixCommunity.Responsibility.finish(responsibility, revision, date)
    end)
  end

  defp manage_responsibility(scope, group_id, id, action, plan) do
    with :ok <- manager(scope, group_id), true <- uuid?(id) do
      transaction(fn ->
        lock_group!(scope, group_id)

        case Repo.one(
               from r in Responsibility,
                 join: m in assoc(r, :membership),
                 where: r.id == ^id and m.group_id == ^group_id,
                 select: {r, m}
             ) do
          {responsibility, member} ->
            save_responsibility(
              scope,
              member,
              responsibility,
              action,
              plan.(member, responsibility)
            )

          nil ->
            Repo.rollback(:not_found)
        end
      end)
    else
      _ -> {:error, :forbidden}
    end
  end

  defp save_responsibility(scope, member, responsibility, action, {:ok, changes}) do
    saved = responsibility |> change(changes) |> Repo.insert_or_update!()

    event(scope, member.group_id, member.id, Atom.to_string(action), %{
      "responsibility_id" => saved.id,
      "title" => saved.title,
      "starts_on" => Date.to_iso8601(saved.starts_on),
      "ends_on" => saved.ends_on && Date.to_iso8601(saved.ends_on),
      "revision" => saved.revision
    })

    {:ok, saved}
  end

  defp save_responsibility(_, _, _, _, {:error, reason}), do: Repo.rollback(reason)

  def activity(scope, group_id) do
    with :ok <- manager(scope, group_id),
         do:
           {:ok,
            Repo.all(
              from e in Event,
                where: e.group_id == ^group_id,
                order_by: [desc: e.inserted_at],
                limit: 100
            )}
  end

  def activity_page(scope, group_id, page) when is_integer(page) and page > 0 do
    with :ok <- manager(scope, group_id) do
      PauseAiCa.Incubators.Activity.page(group_id, page)
    end
  end

  def match_reference(scope, group_id, id, code, revision) do
    manage(scope, group_id, id, revision, fn m ->
      valid =
        m.status == "pending" && m.code_hash && m.code_attempts < 5 && m.code_expires_at &&
          DateTime.compare(m.code_expires_at, now()) == :gt && is_binary(code) &&
          byte_size(code) <= 100 &&
          Plug.Crypto.secure_compare(m.code_hash, hash(String.trim(code)))

      if valid do
        m =
          Repo.update!(
            change(m,
              matched_at: now(),
              matched_by_id: scope.user.id,
              code_hash: nil,
              code_expires_at: nil,
              revision: m.revision + 1
            )
          )

        event(scope, group_id, m.id, "identifier_matched", %{
          method: "private_single_use_reference",
          revision: m.revision
        })

        {:ok, applicant_view(m)}
      else
        Repo.update!(change(m, code_attempts: min(m.code_attempts + 1, 5)))
        {:error, :invalid_reference}
      end
    end)
  end

  def decide(scope, group_id, id, action, attrs, revision)
      when action in [:approve, :admit, :reject, :suspend, :remove] do
    manage(scope, group_id, id, revision, fn m ->
      profile = Repo.get_by(Profile, group_id: group_id)

      if action == :approve && m.identifier &&
           Repo.exists?(
             from x in Membership,
               where:
                 x.group_id == ^group_id and x.id != ^id and x.identifier == ^m.identifier and
                   x.status in ["approved", "admitted"]
           ),
         do: Repo.rollback(:identifier_collision)

      context = %{
        actor: :manager,
        reason: attrs["reason"] || "",
        external_required: not is_nil(profile) and profile.whatsapp_enabled,
        matched: not is_nil(m.matched_at),
        observed_admission: truthy?(attrs["observed_admission"])
      }

      case PhoenixCommunity.Admission.transition(m.status, action, context) do
        {:ok, status} ->
          if action in [:suspend, :remove], do: revoke_role!(m, scope.user.id)

          updated =
            Repo.update!(
              change(m,
                status: status,
                role: if(action in [:suspend, :remove], do: "member", else: m.role),
                external_removal_pending:
                  PhoenixCommunity.Admission.removal_pending?(
                    m.status,
                    status,
                    m.external_removal_pending
                  ),
                revision: m.revision + 1
              )
            )

          event(scope, group_id, id, to_string(action), %{
            from: m.status,
            to: status,
            reason: String.slice(attrs["reason"] || "", 0, 1000),
            revision: updated.revision
          })

          {:ok, applicant_view(updated)}

        error ->
          error
      end
    end)
  end

  def withdraw(scope, group_id, revision) do
    with :ok <- confirmed(scope), true <- uuid?(group_id) do
      transaction(fn ->
        if is_nil(Repo.one(from g in Group, where: g.id == ^group_id, lock: "FOR UPDATE")),
          do: Repo.rollback(:forbidden)

        m = Repo.get_by(Membership, group_id: group_id, user_id: scope.user.id)
        if !m || m.revision != revision || confirmed(scope) != :ok, do: Repo.rollback(:stale)

        case PhoenixCommunity.Admission.transition(m.status, :withdraw, %{actor: :applicant}) do
          {:ok, status} ->
            revoke_role!(m, scope.user.id)

            updated =
              Repo.update!(
                change(m,
                  status: status,
                  role: "member",
                  code_hash: nil,
                  code_expires_at: nil,
                  external_removal_pending:
                    PhoenixCommunity.Admission.removal_pending?(
                      m.status,
                      status,
                      m.external_removal_pending
                    ),
                  revision: m.revision + 1
                )
              )

            event(scope, group_id, m.id, "withdraw", %{from: m.status, to: status})
            {:ok, applicant_view(updated)}

          error ->
            error
        end
      end)
    else
      _ -> {:error, :forbidden}
    end
  end

  def confirm_removal(scope, group_id, id, revision) do
    manage(scope, group_id, id, revision, fn m ->
      if !m.external_removal_pending, do: Repo.rollback(:invalid_transition)
      updated = Repo.update!(change(m, external_removal_pending: false, revision: m.revision + 1))
      event(scope, group_id, id, "external_removal_confirmed", %{revision: updated.revision})
      {:ok, applicant_view(updated)}
    end)
  end

  def delegate(scope, group_id, id, role, revision) when role in ~w(member coordinator manager) do
    manage(scope, group_id, id, revision, fn m ->
      if m.status not in ~w(approved admitted), do: Repo.rollback(:approval_required)
      user = Repo.get(User, m.user_id)
      if !user || !user.confirmed_at, do: Repo.rollback(:forbidden)

      if role == "manager" do
        group = Repo.get!(Group, group_id)
        ManagerNotifications.grant!(group, m.user_id, scope.user.id)
      else
        revoke_role!(m, scope.user.id)
      end

      updated = Repo.update!(change(m, role: role, revision: m.revision + 1))

      event(scope, group_id, id, "delegate", %{from: m.role, to: role, revision: updated.revision})

      {:ok, applicant_view(updated)}
    end)
  end

  def invitation(scope, group_id) do
    with :ok <- confirmed(scope),
         true <- uuid?(group_id),
         %Membership{status: status, matched_at: matched_at, external_removal_pending: false} <-
           Repo.get_by(Membership, group_id: group_id, user_id: scope.user.id),
         true <- status in ~w(approved admitted) and not is_nil(matched_at),
         %Profile{whatsapp_enabled: true, whatsapp_approval_confirmed: true} = p <-
           Repo.get_by(Profile, group_id: group_id) do
      {:ok, p.whatsapp_invite_url}
    else
      _ -> {:error, :forbidden}
    end
  end

  defp manage(scope, group_id, id, revision, fun) do
    with :ok <- manager(scope, group_id), true <- uuid?(id) do
      transaction(fn ->
        lock_group!(scope, group_id)
        m = Repo.get_by(Membership, id: id, group_id: group_id)
        if !m || m.revision != revision, do: Repo.rollback(:stale)
        fun.(m)
      end)
    else
      _ -> {:error, :forbidden}
    end
  end

  defp revoke_role!(m, actor_id) do
    if Repo.exists?(
         from x in Manager, where: x.group_id == ^m.group_id and x.user_id == ^m.user_id
       ) do
      remaining =
        Repo.aggregate(
          from(x in Manager,
            join: u in User,
            on: u.id == x.user_id,
            where:
              x.group_id == ^m.group_id and x.user_id != ^m.user_id and not is_nil(u.confirmed_at)
          ),
          :count
        )

      if remaining == 0, do: Repo.rollback(:last_manager)

      group = Repo.get!(Group, m.group_id)
      query = from x in Manager, where: x.group_id == ^m.group_id and x.user_id == ^m.user_id
      ManagerNotifications.remove!(query, group, actor_id)
    end
  end

  defp manager(scope, group_id) do
    if uuid?(group_id) && confirmed(scope) == :ok &&
         Enum.any?(Volunteers.groups(scope), &(&1.id == group_id)),
       do: :ok,
       else: {:error, :forbidden}
  end

  defp confirmed(%Scope{user: %{id: id}}) do
    if Repo.exists?(from u in User, where: u.id == ^id and not is_nil(u.confirmed_at)),
      do: :ok,
      else: {:error, :forbidden}
  end

  defp confirmed(_), do: {:error, :forbidden}

  defp lock_group!(scope, id) do
    if is_nil(Repo.one(from g in Group, where: g.id == ^id, lock: "FOR UPDATE")),
      do: Repo.rollback(:forbidden)

    if manager(scope, id) != :ok, do: Repo.rollback(:forbidden)
  end

  defp event(scope, group, membership, action, details),
    do:
      Repo.insert!(%Event{
        group_id: group,
        membership_id: membership,
        actor_id: scope.user.id,
        action: action,
        details: details
      })

  defp transaction(fun) do
    case Repo.transaction(fun) do
      {:ok, result} -> result
      {:error, error} -> {:error, error}
    end
  end

  defp applicant_view(m),
    do:
      Map.take(
        m,
        ~w(id group_id display_name identifier status role matched_at external_removal_pending revision)a
      )

  defp now, do: DateTime.utc_now()
  defp hash(value), do: :crypto.hash(:sha256, value)
  defp uuid?(value), do: match?({:ok, _}, Ecto.UUID.cast(value))
  defp blank?(value), do: value in [nil, ""]
  defp truthy?(value), do: value in [true, "true", "on"]

  defp validate_directory(cs, current) do
    cond do
      !get_field(cs, :published) ->
        cs

      get_field(cs, :area_served) != "local" ->
        add_error(
          cs,
          :area_served,
          dgettext_noop("errors", "Only a local group can be published in the directory.")
        )

      get_field(cs, :fsas) == [] and (!current.published or current.fsas != []) ->
        add_error(
          cs,
          :fsas,
          dgettext_noop("errors", "Enter at least one service-area FSA before publishing.")
        )

      true ->
        cs
    end
  end

  defp parse_fsas(value) when is_binary(value),
    do:
      value
      |> String.upcase()
      |> String.replace(
        ~r/\b([ABCEGHJKLMNPRSTVXY]\d[ABCEGHJKLMNPRSTVWXYZ]) ?\d[ABCEGHJKLMNPRSTVWXYZ]\d\b/,
        "\\1"
      )
      |> String.split(~r/[\s,;]+/, trim: true)
      |> Enum.uniq()

  defp parse_fsas(value) when is_list(value),
    do: value |> Enum.join(",") |> parse_fsas()

  defp parse_fsas(_), do: []

  defp event_time_attrs(%{"next_event_local_start" => value} = attrs) do
    if blank?(value) do
      {Map.put(attrs, "next_event_starts_at", nil), false}
    else
      case PauseAiCa.Welcome.local_time(value, attrs["next_event_timezone"]) do
        {:ok, starts_at} -> {Map.put(attrs, "next_event_starts_at", starts_at), false}
        _ -> {attrs, true}
      end
    end
  end

  defp event_time_attrs(attrs), do: {attrs, false}

  defp validate_next_event(cs) do
    fields = [
      :next_event_title_en,
      :next_event_title_fr,
      :next_event_starts_at,
      :next_event_timezone,
      :next_event_url
    ]

    if Enum.any?(fields, &(get_field(cs, &1) not in [nil, ""])) do
      cs = validate_required(cs, fields)
      zone = get_field(cs, :next_event_timezone)

      if is_binary(zone) && byte_size(zone) <= 100 &&
           Repo.query!("SELECT EXISTS(SELECT 1 FROM pg_timezone_names WHERE name=$1)", [zone]).rows ==
             [[true]],
         do: cs,
         else:
           add_error(cs, :next_event_timezone, dgettext_noop("errors", "use a valid time zone"))
    else
      cs
    end
  end

  defp validate_url(cs, field),
    do:
      validate_change(cs, field, fn key, value ->
        case URI.parse(value) do
          %URI{scheme: "https", host: host, userinfo: nil} when is_binary(host) and host != "" ->
            []

          _ ->
            [{key, "use an HTTPS URL"}]
        end
      end)
end
