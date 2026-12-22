defmodule PauseAiCa.Participation do
  @moduledoc "One explicit signup request, separate purpose choices and one email-ownership confirmation. Local requests are not group membership."
  import Ecto.Query
  alias PauseAiCa.{Accounts, Incubators, Newsletters, Repo}
  alias PauseAiCa.Accounts.{Onboarding, User}
  alias PauseAiCa.Incubators.Membership
  alias PauseAiCa.Volunteers.{Group, Invitation, Manager}
  alias PauseAiCa.Participation.{Request, Notifier}
  alias PauseAiCa.Accounts.AccessGrant
  @account_offer_salt "participation account offer v1"
  def change(attrs), do: Request.changeset(%Request{}, attrs)

  @open_statuses ~w(new in_followup met)
  @choices_salt "participation choices v1"

  def choices_token(%Request{} = request) do
    Phoenix.Token.encrypt(
      PauseAiCaWeb.Endpoint,
      @choices_salt,
      {request.id, request.updated_at, request.state}
    )
  end

  def choices_request(token) when is_binary(token) do
    with {:ok, {id, updated_at, state}} <-
           Phoenix.Token.decrypt(PauseAiCaWeb.Endpoint, @choices_salt, token, max_age: 900),
         %Request{updated_at: ^updated_at, state: ^state, withdrawn_at: nil} = request <-
           Repo.get(Request, id),
         true <- state in ["pending", "confirmed"],
         true <-
           state == "confirmed" || DateTime.compare(request.expires_at, DateTime.utc_now()) == :gt do
      {:ok, request}
    else
      _ -> {:error, :invalid_choices}
    end
  end

  def choices_request(_), do: {:error, :invalid_choices}

  def update_choices(token, attrs, url_fun) do
    with {:ok, request} <- choices_request(token) do
      # Identity and original journey are server-owned. Editing never changes the email address.
      context = Map.put(request.context, "edited_request_id", request.id)
      request(Map.put(attrs, "email", request.email), context, url_fun, token)
    end
  end

  def request(attrs, context, url_fun), do: request(attrs, context, url_fun, nil)

  defp request(attrs, context, url_fun, edit_token) do
    changeset = Request.changeset(%Request{}, attrs, not is_nil(edit_token))

    if changeset.valid? do
      email = Ecto.Changeset.get_field(changeset, :email)
      confirmation = token()
      withdrawal = token()

      result =
        Repo.transaction(fn ->
          lock(email)

          if edit_token && !match?({:ok, _}, choices_request(edit_token)),
            do: Repo.rollback(:invalid_choices)

          now = DateTime.utc_now()
          group_key = local_group_key(context)

          recent =
            Repo.one(
              from r in Request,
                where: r.email == ^email,
                order_by: [desc: r.inserted_at],
                limit: 1
            )

          if !edit_token && recent && DateTime.diff(now, recent.inserted_at) < 60 do
            if recent.delivery_state == "failed", do: Repo.rollback(:confirmation_unavailable)
            values = Ecto.Changeset.apply_changes(changeset)

            fields =
              ~w(name phone fsa city help_text newsletter account local_kind locale)a

            if Map.take(recent, fields) == Map.take(values, fields) and
                 local_group_key(recent.context) == group_key and
                 Map.get(recent.context, "interests", []) == Map.get(context, "interests", []) and
                 Map.get(recent.context, "experience", %{}) == Map.get(context, "experience", %{}),
               do: Repo.rollback(:cooldown),
               else: Repo.rollback(:changed_choices_cooldown)
          end

          Repo.query!("SELECT pg_advisory_xact_lock(hashtextextended($1, 0))", [
            "participation-confirmation-quota"
          ])

          hour = DateTime.add(now, -3600)

          if Repo.aggregate(from(r in Request, where: r.inserted_at > ^hour), :count) >= 100,
            do: Repo.rollback(:confirmation_unavailable)

          Repo.update_all(
            from(r in Request,
              where:
                r.email == ^email and r.state == "pending" and
                  fragment("coalesce(?->>'incubator_group_id', '')", r.context) == ^group_key
            ),
            set: [state: "superseded", confirmation_hash: nil]
          )

          changeset
          |> Ecto.Changeset.change(
            confirmation_hash: digest(confirmation),
            withdrawal_hash: digest(withdrawal),
            expires_at: DateTime.add(now, 86400),
            context: context
          )
          |> Repo.insert!()
        end)

      case result do
        {:ok, request} -> deliver(request, confirmation, withdrawal, url_fun)
        {:error, :cooldown} -> {:ok, :pending}
        error -> error
      end
    else
      {:error, changeset}
    end
  end

  defp deliver(%{account: true} = request, _confirmation, withdrawal, url_fun) do
    context = Map.put(request.context, "participation_id", request.id)

    builder = fn user, url ->
      Notifier.build(request, url, url_fun.(:withdraw, withdrawal), user.email)
    end

    result =
      Onboarding.request(
        request.email,
        context,
        fn token, flow -> url_fun.(:account, {token, flow}) end,
        email_builder: if(request.newsletter || request.local_kind, do: builder)
      )

    case result do
      {:ok, user, _created, _flow} -> delivered(request, user.id, :accepted)
      {:error, :delivery, user, _created, _flow} -> delivered(request, user.id, :failed)
      _ -> delivered(request, nil, :failed)
    end
  end

  defp deliver(request, confirmation, withdrawal, url_fun) do
    email =
      Notifier.build(
        request,
        url_fun.(:confirm, confirmation),
        url_fun.(:withdraw, withdrawal),
        request.email
      )

    case PauseAiCa.Mailer.deliver(email) do
      {:ok, _} ->
        delivered(request, nil, :accepted)

      {:error, reason} ->
        PauseAiCa.Incidents.confirmation(reason, request.id)
        delivered(request, nil, :failed)
    end
  end

  defp delivered(request, user_id, state) do
    request
    |> Ecto.Changeset.change(delivery_state: to_string(state), user_id: user_id)
    |> Repo.update!()

    if state == :accepted, do: {:ok, :pending}, else: {:error, :confirmation_unavailable}
  end

  def capability(token, kind) when kind in [:confirm, :withdraw] do
    capability(token, kind, false)
  end

  defp capability(token, kind, lock?) do
    hash = digest(token)
    field = if kind == :confirm, do: :confirmation_hash, else: :withdrawal_hash
    query = from r in Request, where: field(r, ^field) == ^hash
    request = Repo.one(if lock?, do: lock(query, "FOR UPDATE"), else: query)

    cond do
      is_nil(request) ->
        {:error, :invalid_token}

      kind == :confirm &&
          (request.account || request.state != "pending" ||
             DateTime.compare(request.expires_at, DateTime.utc_now()) != :gt) ->
        {:error, :invalid_token}

      true ->
        {:ok, request}
    end
  end

  def confirm(token) do
    Repo.transaction(fn ->
      case capability(token, :confirm, true) do
        {:ok, request} -> apply_choices(request, nil)
        _ -> Repo.rollback(:invalid_token)
      end
    end)
  end

  # This short-lived continuation is issued only after the email confirmation POST.
  # It grants account creation, never access to an account that already existed.
  def account_offer(%Request{state: "confirmed", account: false, user_id: nil} = request) do
    Phoenix.Token.encrypt(PauseAiCaWeb.Endpoint, @account_offer_salt, request.id)
  end

  def account_offer(_), do: nil

  def account_offer_request(token) when is_binary(token) do
    with {:ok, id} <-
           Phoenix.Token.decrypt(PauseAiCaWeb.Endpoint, @account_offer_salt, token, max_age: 900),
         %Request{state: "confirmed", account: false, user_id: nil, withdrawn_at: nil} = request <-
           Repo.get(Request, id) do
      {:ok, request}
    else
      _ -> {:error, :invalid_offer}
    end
  end

  def account_offer_request(_), do: {:error, :invalid_offer}

  def create_account(token, attrs \\ %{})

  def create_account(token, attrs) when is_binary(token) do
    with {:ok, original} <- account_offer_request(token) do
      Repo.transaction(fn ->
        id = original.id
        request = Repo.get(Request, id) || Repo.rollback(:invalid_offer)
        lock(request.email)
        request = Repo.one!(from r in Request, where: r.id == ^id, lock: "FOR UPDATE")

        if request.state != "confirmed" || request.account || request.withdrawn_at ||
             request.user_id || is_nil(request.confirmed_at),
           do: Repo.rollback(:invalid_offer)

        if PauseAiCa.Accounts.get_user_by_email(request.email),
          do: Repo.rollback(:account_exists)

        source = request.context["source"]
        source = if source in Onboarding.sources(), do: source, else: "unknown"

        user =
          case PauseAiCa.Accounts.register_user(%{"email" => request.email},
                 signup_entry_point: source
               ) do
            {:ok, user} -> user
            {:error, _} -> Repo.rollback(:account_exists)
          end

        phone_changeset =
          PauseAiCa.Accounts.User.phone_changeset(user, Map.take(attrs, ["phone"]))

        if !phone_changeset.valid?, do: Repo.rollback(phone_changeset)

        user =
          phone_changeset
          |> Ecto.Changeset.change(
            name: request.name,
            fsa: request.fsa,
            confirmed_at: DateTime.utc_now(:second)
          )
          |> Repo.update!()

        request
        |> Ecto.Changeset.change(
          user_id: user.id,
          context:
            Map.put(
              request.context,
              "account_created_after_confirmation_at",
              DateTime.to_iso8601(DateTime.utc_now())
            )
        )
        |> Repo.update!()

        :ok =
          Onboarding.apply_context(
            user,
            Map.drop(request.context, ["participation_id", "fsa"]),
            nil
          )

        PauseAiCa.Accounts.get_user!(user.id)
      end)
    else
      _ -> {:error, :invalid_offer}
    end
  end

  def create_account(_, _), do: {:error, :invalid_offer}

  def confirm_for_user(user, id) do
    Repo.transaction(fn ->
      request = Repo.get(Request, id)

      cond do
        !request || !request.account || request.user_id != user.id ||
            request.email != String.downcase(user.email) ->
          Repo.rollback(:invalid_request)

        request.state == "confirmed" ->
          request

        request.state != "pending" ||
            DateTime.compare(request.expires_at, DateTime.utc_now()) != :gt ->
          Repo.rollback(:invalid_request)

        true ->
          apply_choices(request, user)
      end
    end)
  end

  defp apply_choices(request, user) do
    lock(request.email)
    request = Repo.one!(from r in Request, where: r.id == ^request.id, lock: "FOR UPDATE")
    if request.state != "pending", do: Repo.rollback(:invalid_request)

    if parent_id = request.context["edited_request_id"] do
      parent = Repo.get(Request, parent_id)

      if parent && parent.email == request.email do
        if parent.newsletter && !request.newsletter,
          do: Newsletters.withdraw_participation(request.email, request.id)

        parent
        |> Ecto.Changeset.change(
          local_kind: nil,
          followup_owner_id: nil,
          context: Map.put(parent.context, "replaced_by_request_id", request.id)
        )
        |> Repo.update!()
      end
    end

    if request.newsletter do
      case Newsletters.request_signup(request.email, %{
             consent: true,
             locale: request.locale,
             name: request.name,
             fsa: request.fsa
           }) do
        {:ok, %{subscription: subscription, confirmation_token: nil}} ->
          profile =
            %{
              name: request.name,
              fsa: request.fsa,
              locale: request.locale
            }
            |> Map.reject(fn {_k, v} -> v in [nil, ""] end)

          subscription |> Ecto.Changeset.change(profile) |> Repo.update!()

          Repo.insert!(%Newsletters.ConsentEvent{
            subscription_id: subscription.id,
            kind: "profile_updated",
            actor_id: request.user_id,
            consent_version: subscription.consent_version,
            evidence: %{"participation_request_id" => request.id},
            inserted_at: DateTime.utc_now()
          })

        {:ok, %{confirmation_token: token}} ->
          case Newsletters.confirm(token) do
            {:ok, _} -> :ok
            {:error, reason} -> Repo.rollback(reason)
          end

        {:error, reason} ->
          Repo.rollback(reason)
      end
    end

    if request.local_kind do
      group_key = local_group_key(request.context)

      Repo.update_all(
        from(r in Request,
          where:
            r.email == ^request.email and r.id != ^request.id and r.state == "confirmed" and
              not is_nil(r.local_kind) and
              fragment("coalesce(?->>'incubator_group_id', '')", r.context) == ^group_key and
              (^group_key != "" or
                 fragment("lower(coalesce(nullif(btrim(?), ''), ?))", r.city, r.fsa) ==
                   ^String.downcase(request.city || request.fsa || ""))
        ),
        set: [state: "superseded_local"]
      )
    end

    if user do
      profile =
        %{
          name: request.name,
          phone: request.phone,
          fsa: request.fsa
        }
        |> Map.reject(fn {_k, v} -> v in [nil, ""] end)

      user |> Ecto.Changeset.change(profile) |> Repo.update!()
    end

    request
    |> Ecto.Changeset.change(
      state: "confirmed",
      confirmed_at: DateTime.utc_now(),
      confirmation_hash: nil
    )
    |> Repo.update!()
  end

  def withdraw(token) do
    Repo.transaction(fn ->
      case capability(token, :withdraw) do
        {:ok, request} ->
          lock(request.email)

          changes = [
            local_kind: nil,
            context: Map.drop(request.context, ["interests", "experience", "incubator_group_id"]),
            help_text: nil,
            city: nil,
            followup_owner_id: nil,
            withdrawn_at: DateTime.utc_now()
          ]

          changes =
            if !request.account && !request.newsletter,
              do:
                changes ++
                  [
                    state: "withdrawn",
                    confirmation_hash: nil,
                    email: "withdrawn:" <> request.id,
                    name: nil,
                    fsa: nil,
                    context: %{}
                  ],
              else: changes

          request |> Ecto.Changeset.change(changes) |> Repo.update!()

        _ ->
          Repo.rollback(:invalid_token)
      end
    end)
  end

  def local_requests(scope, requested_page \\ 1, filters \\ %{}) do
    with {:ok, authorized} <- followup_queue(scope) do
      query = filter_requests(authorized, filters, scope.user.id)
      total = Repo.aggregate(query, :count)
      pages = max(1, Integer.ceil_div(total, 25))

      parsed =
        case Integer.parse(to_string(requested_page)) do
          {value, ""} -> value
          _ -> 1
        end

      page = min(max(parsed, 1), pages)

      owner = active_owner_query()

      entries =
        Repo.all(
          from r in query,
            order_by: [desc: r.confirmed_at, desc: r.id],
            limit: 25,
            offset: ^((page - 1) * 25),
            preload: [:followup_owner],
            select_merge: %{onboarding_owner_active: exists(subquery(owner))}
        )

      entries = onboarding_details(entries)
      blocked = PauseAiCa.Mail.suppressed_emails(Enum.map(entries, & &1.email))
      managed = Enum.map(PauseAiCa.Volunteers.groups(scope), & &1.id)
      admin = PauseAiCa.Volunteers.superadmin?(scope)

      entries =
        Enum.map(entries, fn r ->
          limited = !admin && local_group_key(r.context) not in managed
          denied = MapSet.member?(blocked, r.email)
          r = %{r | intake_only: limited, contact_blocked: denied}

          if limited do
            %{
              r
              | phone: nil,
                fsa: nil,
                user_id: nil,
                onboarding_account: false,
                onboarding_membership: false,
                onboarding_invitation_status: nil,
                account_invited_at: nil,
                email: if(!denied && r.followup_owner_id == scope.user.id, do: r.email)
            }
          else
            r
          end
        end)

      {:ok, %{entries: entries, page: page, pages: pages, total: total}}
    end
  end

  defp filter_requests(query, filters, user_id) do
    scoped = for_group(query, filters["group"])

    case filters["followup"] do
      "posters" ->
        poster_requests(scoped)

      "unclaimed" ->
        owner = active_owner_query()
        where(open_requests(scoped), not exists(subquery(owner)))

      "open" ->
        open_requests(scoped)

      "completed" ->
        where(scoped, [r], r.onboarding_status not in ^@open_statuses)

      "mine" ->
        where(scoped, [r], r.followup_owner_id == ^user_id)

      "claimed" ->
        where(scoped, [r], not is_nil(r.followup_owner_id))

      _ ->
        scoped
    end
  end

  defp for_group(query, group) when is_binary(group) and group != "",
    do: where(query, [r], fragment("?->>'incubator_group_id'", r.context) == ^group)

  defp for_group(query, _), do: query

  defp open_requests(query), do: where(query, [r], r.onboarding_status in ^@open_statuses)

  defp onboarding_details([]), do: []

  defp onboarding_details(entries) do
    emails = Enum.map(entries, & &1.email)

    users =
      from(u in User, where: u.email in ^emails and not is_nil(u.confirmed_at))
      |> Repo.all()
      |> Map.new(&{String.downcase(&1.email), &1})

    group_ids =
      entries
      |> Enum.flat_map(fn entry ->
        case Ecto.UUID.cast(local_group_key(entry.context)) do
          {:ok, id} -> [id]
          :error -> []
        end
      end)

    user_ids = Enum.map(users, fn {_email, user} -> user.id end)

    memberships =
      Repo.all(
        from m in Membership,
          where: m.group_id in ^group_ids and m.user_id in ^user_ids,
          where: m.status in ["approved", "admitted"] and not m.external_removal_pending,
          select: {m.group_id, m.user_id}
      )
      |> MapSet.new()

    invitation_request_ids = for entry <- entries, entry.account_invited_at, do: entry.id

    invitation_statuses =
      Repo.all(
        from i in Invitation,
          where: i.participation_request_id in ^invitation_request_ids,
          select: {i.participation_request_id, i.status}
      )
      |> Map.new()

    Enum.map(entries, fn entry ->
      user = Map.get(users, entry.email)
      available = user != nil and entry.user_id in [nil, user.id]

      %{
        entry
        | onboarding_account: available,
          onboarding_invitation_status: Map.get(invitation_statuses, entry.id),
          onboarding_membership:
            available and MapSet.member?(memberships, {local_group_key(entry.context), user.id})
      }
    end)
  end

  defp active_owner_query do
    from u in User,
      left_join: m in Manager,
      on:
        m.user_id == u.id and
          fragment("?::text", m.group_id) ==
            fragment("?->>'incubator_group_id'", parent_as(:local_request).context),
      left_join: c in subquery(AccessGrant.active(:volunteer_follow_up, :organization)),
      on: c.user_id == u.id,
      where:
        u.id == parent_as(:local_request).followup_owner_id and
          not is_nil(u.confirmed_at) and
          (u.superadmin or not is_nil(m.id) or
             (not is_nil(c.id) and parent_as(:local_request).onboarding_status in ^@open_statuses)),
      select: 1
  end

  defp current_owner_authorized?(%Request{followup_owner_id: nil}), do: false

  defp current_owner_authorized?(%Request{id: id}) do
    owner = active_owner_query()

    Repo.exists?(
      from r in Request,
        as: :local_request,
        where: r.id == ^id and exists(subquery(owner))
    )
  end

  defp poster_requests(query) do
    where(
      open_requests(query),
      [r],
      fragment("? @> ?::jsonb", r.context, ^%{"interests" => ["posters"]})
    )
  end

  def poster_counts(scope, group_id) do
    with {:ok, group} <- Ecto.UUID.cast(group_id),
         {:ok, query} <- followup_queue(scope) do
      owner = active_owner_query()

      query
      |> for_group(group)
      |> poster_requests()
      |> select(%{waiting: filter(count(), not exists(subquery(owner))), total: count()})
      |> Repo.one!()
    else
      _ -> :unavailable
    end
  end

  def queue_counts(scope, group_id) do
    with {:ok, group} <- Ecto.UUID.cast(group_id),
         {:ok, query} <- followup_queue(scope) do
      owner = active_owner_query()

      query
      |> for_group(group)
      |> open_requests()
      |> select(%{waiting: filter(count(), not exists(subquery(owner))), total: count()})
      |> Repo.one!()
    else
      _ -> %{waiting: 0, total: 0}
    end
  end

  def intake_groups(scope) do
    if AccessGrant.granted?(scope, :volunteer_follow_up, :organization),
      do: Repo.all(from g in Group, order_by: g.name),
      else: PauseAiCa.Volunteers.groups(scope)
  end

  @doc false
  def open_group_requests(scope, group) do
    if is_binary(group) && Enum.any?(PauseAiCa.Volunteers.groups(scope), &(&1.id == group)) do
      {:ok, query} = followup_queue(scope)
      query |> for_group(group) |> open_requests()
    else
      from r in Request, as: :local_request, where: false
    end
  end

  def group_owners(scope, group, ids) do
    owner = active_owner_query()

    Repo.all(
      from r in open_group_requests(scope, group),
        join: u in User,
        on: u.id == r.followup_owner_id,
        where: r.id in ^ids and exists(subquery(owner)),
        select: {r.id, u.name}
    )
    |> Map.new(fn {id, name} -> {id, name || ""} end)
  end

  defp followup_queue(scope) do
    confirmed =
      from r in Request,
        as: :local_request,
        where: r.state == "confirmed" and not is_nil(r.local_kind) and is_nil(r.withdrawn_at)

    cond do
      PauseAiCa.Volunteers.superadmin?(scope) ->
        {:ok, confirmed}

      true ->
        ids = Enum.map(PauseAiCa.Volunteers.groups(scope), & &1.id)

        cond do
          AccessGrant.granted?(scope, :volunteer_follow_up, :organization) ->
            {:ok,
             from(r in confirmed,
               where:
                 r.onboarding_status in ^@open_statuses or
                   fragment("?->>'incubator_group_id'", r.context) in ^ids
             )}

          ids == [] ->
            {:error, :unauthorized}

          true ->
            {:ok,
             from(r in confirmed, where: fragment("?->>'incubator_group_id'", r.context) in ^ids)}
        end
    end
  end

  def claim(scope, id), do: claim_request(scope, id, nil)

  def claim(scope, id, group_id) do
    case Ecto.UUID.cast(group_id) do
      {:ok, group} -> claim_request(scope, id, group)
      _ -> {:error, :unauthorized}
    end
  end

  defp claim_request(scope, id, group) do
    update_onboarding(scope, id, group, fn request ->
      cond do
        request.onboarding_status not in @open_statuses ->
          Repo.rollback(:invalid_transition)

        request.followup_owner_id == scope.user.id ->
          request

        current_owner_authorized?(request) ->
          Repo.rollback(:already_claimed)

        true ->
          status =
            if request.onboarding_status == "new",
              do: "in_followup",
              else: request.onboarding_status

          save_onboarding(request, followup_owner_id: scope.user.id, onboarding_status: status)
      end
    end)
  end

  def transition(scope, id, group_id, action, opts \\ []) do
    with {:ok, group} <- optional_group(group_id) do
      update_onboarding(scope, id, group, fn request ->
        managed? =
          PauseAiCa.Volunteers.superadmin?(scope) ||
            Enum.any?(
              PauseAiCa.Volunteers.groups(scope),
              &(&1.id == local_group_key(request.context))
            )

        if !managed? &&
             (opts != [] || action == :reopen || request.followup_owner_id != scope.user.id),
           do: Repo.rollback(:unauthorized)

        owner? = request.followup_owner_id == scope.user.id
        unassigned? = is_nil(request.followup_owner_id)
        status = request.onboarding_status

        cond do
          action == :met and status == "in_followup" and owner? ->
            save_onboarding(request, onboarding_status: "met")

          action == :onboard and status == "met" and owner? ->
            complete_onboarding(scope, request, opts)

          action == :close and status in @open_statuses and (owner? or unassigned?) ->
            save_onboarding(request, onboarding_status: "closed")

          action == :reopen and status in ["onboarded", "closed"] and
              (owner? or not current_owner_authorized?(request)) ->
            save_onboarding(request,
              onboarding_status: "in_followup",
              followup_owner_id: scope.user.id
            )

          true ->
            Repo.rollback(:invalid_transition)
        end
      end)
    end
  end

  defp optional_group(nil), do: {:ok, nil}

  defp optional_group(id) do
    case Ecto.UUID.cast(id) do
      {:ok, group} -> {:ok, group}
      :error -> {:error, :unauthorized}
    end
  end

  defp update_onboarding(scope, id, group, fun) do
    with {:ok, id} <- Ecto.UUID.cast(id),
         {:ok, queue} <- followup_queue(scope),
         %Request{} = original <- Repo.one(from r in for_group(queue, group), where: r.id == ^id) do
      Repo.transaction(fn ->
        case Ecto.UUID.cast(local_group_key(original.context)) do
          {:ok, group_id} ->
            Repo.one(from g in Group, where: g.id == ^group_id, lock: "FOR UPDATE") ||
              Repo.rollback(:unauthorized)

          :error ->
            :ok
        end

        lock(original.email)
        # Serialize nationwide actions with withdrawal of their grant. Local
        # manager changes already serialize on the group locked above.
        Repo.one(
          from c in AccessGrant.active(:volunteer_follow_up, :organization),
            where: c.user_id == ^scope.user.id,
            lock: "FOR SHARE"
        )

        authorized = authorized_queue!(scope)

        request =
          Repo.one(from r in for_group(authorized, group), where: r.id == ^id, lock: "FOR UPDATE") ||
            Repo.rollback(:unauthorized)

        fun.(request)
      end)
    else
      _ -> {:error, :unauthorized}
    end
  end

  defp authorized_queue!(scope) do
    case followup_queue(scope) do
      {:ok, queue} -> queue
      {:error, reason} -> Repo.rollback(reason)
    end
  end

  defp save_onboarding(request, changes) do
    # Organizer work does not invalidate the volunteer's private choices link.
    {1, [updated]} =
      Repo.update_all(from(r in Request, where: r.id == ^request.id, select: r), set: changes)

    updated
  end

  defp complete_onboarding(_scope, request, []) do
    save_onboarding(request, onboarding_status: "onboarded")
  end

  defp complete_onboarding(scope, request, membership: true) do
    with {:ok, group_id} <- Ecto.UUID.cast(local_group_key(request.context)),
         %User{confirmed_at: confirmed_at} = user when not is_nil(confirmed_at) <-
           Repo.one(from u in User, where: u.email == ^request.email, lock: "FOR SHARE"),
         true <- request.user_id in [nil, user.id] do
      case Incubators.enroll_local_participant(scope, group_id, user) do
        {:ok, membership} ->
          # Only transfer notes as part of this explicit admission. Never infer
          # continuity from an email match or a different group's membership.
          Repo.update_all(
            from(n in PauseAiCa.CRM.GroupNote,
              where: n.group_id == ^group_id and n.request_id == ^request.id
            ),
            set: [request_id: nil, membership_id: membership.id]
          )

          save_onboarding(request, onboarding_status: "onboarded", user_id: user.id)

        {:error, reason} ->
          Repo.rollback(reason)
      end
    else
      _ -> Repo.rollback(:confirmed_account_required)
    end
  end

  defp complete_onboarding(scope, request, invite: true) do
    if request.user_id || request.account_invited_at,
      do: Repo.rollback(:account_already_linked)

    user =
      case Accounts.get_user_by_email(request.email) do
        %User{confirmed_at: nil, hashed_password: nil} = user ->
          user

        nil ->
          case Accounts.register_user(%{"email" => request.email},
                 signup_entry_point: "volunteer_signup"
               ) do
            {:ok, user} -> user
            {:error, reason} -> Repo.rollback(reason)
          end

        _ ->
          Repo.rollback(:account_already_linked)
      end

    Repo.insert!(%Invitation{participation_request_id: request.id, actor_id: scope.user.id})

    save_onboarding(request,
      onboarding_status: "onboarded",
      user_id: user.id,
      account_invited_at: DateTime.utc_now()
    )
  end

  defp complete_onboarding(_scope, _request, _opts), do: Repo.rollback(:invalid_transition)

  defp local_group_key(%{"incubator_group_id" => id}) when is_binary(id), do: id
  defp local_group_key(_), do: ""

  defp token, do: :crypto.strong_rand_bytes(32) |> Base.url_encode64(padding: false)

  defp digest(token) when is_binary(token) and byte_size(token) in 20..200,
    do: :crypto.hash(:sha256, token)

  defp digest(_), do: <<>>

  defp lock(email),
    do:
      Repo.query!("SELECT pg_advisory_xact_lock(hashtextextended($1, 0))", [
        "participation:" <> email
      ])
end
