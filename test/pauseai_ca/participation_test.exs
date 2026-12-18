defmodule PauseAiCa.ParticipationTest do
  use PauseAiCa.DataCase
  alias PauseAiCa.{Participation, Accounts, Repo, Newsletters}
  alias PauseAiCa.Participation.Request

  defp attrs(extra \\ %{}),
    do:
      Map.merge(
        %{
          "email" => "choices@example.org",
          "name" => "Morgan Example",
          "fsa" => "M5V",
          "city" => "Toronto",
          "locale" => "en",
          "newsletter" => "true",
          "account" => "false"
        },
        extra
      )

  defp context, do: %{"locale" => "en", "source" => "home_footer", "return_to" => "/en/dashboard"}

  defp urls do
    fn
      :account, {token, flow} ->
        "http://localhost/users/log-in/#{token}?" <>
          URI.encode_query(%{"flow" => flow, "locale" => "en"})

      kind, token ->
        "http://localhost/participation/#{kind}?token=#{token}"
    end
  end

  defp token(mail, kind) do
    [_, token] = Regex.run(~r{/participation/#{kind}\?token=([^\s]+)}, mail.text_body)
    token
  end

  test "newsletter and waitlist share one confirmation without creating an account" do
    assert {:ok, :pending} =
             Participation.request(attrs(%{"local_kind" => "waitlist"}), context(), urls())

    assert_receive {:email, mail}
    refute_receive {:email, _}
    refute Accounts.get_user_by_email("choices@example.org")
    refute Repo.exists?(Newsletters.Subscription)
    token = token(mail, "confirm")
    assert {:ok, _} = Participation.capability(token, :confirm)
    assert Repo.one!(Request).state == "pending"
    assert {:ok, confirmed} = Participation.confirm(token)
    assert confirmed.local_kind == "waitlist"
    assert Repo.one!(Newsletters.Subscription).state == "confirmed"
    refute Accounts.get_user_by_email("choices@example.org")
    assert {:error, _} = Participation.confirm(token)
  end

  test "newsletter requires a home area, distinct from the group someone wants to join" do
    assert {:error, c} =
             Participation.request(
               attrs(%{"fsa" => "", "local_kind" => "waitlist"}),
               context(),
               urls()
             )

    assert c.errors[:location]
    refute_receive {:email, _}
    refute Repo.exists?(Request)

    assert {:ok, _} =
             Participation.request(
               attrs(%{"fsa" => "", "location" => "H2X", "local_kind" => "waitlist"}),
               context(),
               urls()
             )

    assert_receive {:email, mail}
    assert {:ok, request} = Participation.confirm(token(mail, "confirm"))
    assert request.fsa == "H2X"
    assert request.city == "Toronto"
    assert Repo.one!(Newsletters.Subscription).fsa == "H2X"
  end

  test "verified edits preserve identity and withdraw deselected purposes only after confirmation" do
    assert {:ok, _} =
             Participation.request(attrs(%{"local_kind" => "waitlist"}), context(), urls())

    assert_receive {:email, mail}
    assert {:ok, original} = Participation.confirm(token(mail, "confirm"))
    edit = Participation.choices_token(original)
    assert {:error, :invalid_choices} = Participation.update_choices("invented", attrs(), urls())

    assert {:ok, _} =
             Participation.update_choices(
               edit,
               attrs(%{
                 "email" => "other@example.org",
                 "newsletter" => "false",
                 "local_kind" => nil
               }),
               urls()
             )

    assert_receive {:email, updated_mail}
    assert updated_mail.to == [{"", original.email}]
    assert Repo.one!(Newsletters.Subscription).state == "confirmed"
    assert Repo.get!(Request, original.id).local_kind == "waitlist"
    assert {:ok, updated} = Participation.confirm(token(updated_mail, "confirm"))
    assert updated.email == original.email
    refute updated.newsletter
    assert is_nil(updated.local_kind)
    assert Repo.one!(Newsletters.Subscription).state == "withdrawn"
    assert is_nil(Repo.get!(Request, original.id).local_kind)
    assert {:error, :invalid_choices} = Participation.choices_request(edit)
  end

  test "expired edit proof cannot issue a new request or email" do
    assert {:ok, _} = Participation.request(attrs(), context(), urls())
    assert_receive {:email, _}
    original = Repo.one!(Request)

    expired =
      Phoenix.Token.encrypt(
        PauseAiCaWeb.Endpoint,
        "participation choices v1",
        {original.id, original.updated_at, original.state},
        signed_at: System.system_time(:second) - 901
      )

    assert {:error, :invalid_choices} = Participation.update_choices(expired, attrs(), urls())
    assert Repo.aggregate(Request, :count) == 1
    refute_receive {:email, _}
  end

  test "editing a pending request invalidates its old confirmation and preserves selected details" do
    assert {:ok, _} = Participation.request(attrs(), context(), urls())
    assert_receive {:email, original_mail}
    original = Repo.one!(Request)
    edit = Participation.choices_token(original)
    assert {:ok, loaded} = Participation.choices_request(edit)
    assert loaded.name == original.name

    assert {:ok, _} =
             Participation.update_choices(edit, attrs(%{"name" => "Updated name"}), urls())

    assert_receive {:email, updated_mail}
    assert {:error, _} = Participation.confirm(token(original_mail, "confirm"))
    assert {:error, _} = Participation.choices_request(edit)
    assert {:ok, changed} = Participation.confirm(token(updated_mail, "confirm"))
    assert changed.name == "Updated name"
  end

  test "a confirmed newsletter signup can explicitly add an account without another email" do
    assert {:ok, _} =
             Participation.request(attrs(), Map.put(context(), "basket", ["risk"]), urls())

    assert_receive {:email, mail}
    pending = Repo.one!(Request)
    assert is_nil(Participation.account_offer(pending))
    assert {:ok, request} = Participation.confirm(token(mail, "confirm"))
    offer = Participation.account_offer(request)
    refute Accounts.get_user_by_email(request.email)

    assert {:ok, user} = Participation.create_account(offer)
    assert user.email == request.email
    assert user.name == request.name
    assert user.fsa == request.fsa
    assert user.confirmed_at
    assert "risk" in user.saved_resources
    refute user.superadmin
    refute_receive {:email, _}
    assert Repo.one!(Newsletters.Subscription).state == "confirmed"
    stored = Repo.get!(Request, request.id)
    refute stored.account
    assert stored.user_id == user.id
    assert stored.context["account_created_after_confirmation_at"]
    assert {:error, :invalid_offer} = Participation.create_account(offer)
    assert Repo.aggregate(Accounts.User, :count) == 1
  end

  test "account offers reject tampering, expiry, changed state and existing accounts" do
    assert {:ok, _} = Participation.request(attrs(), context(), urls())
    assert_receive {:email, mail}
    assert {:ok, request} = Participation.confirm(token(mail, "confirm"))
    offer = Participation.account_offer(request)

    expired =
      Phoenix.Token.encrypt(PauseAiCaWeb.Endpoint, "participation account offer v1", request.id,
        signed_at: System.system_time(:second) - 901
      )

    assert {:error, :invalid_offer} = Participation.create_account(expired)
    assert {:error, :invalid_offer} = Participation.create_account(offer <> "tampered")

    request |> Ecto.Changeset.change(state: "withdrawn") |> Repo.update!()
    assert {:error, :invalid_offer} = Participation.create_account(offer)
    Repo.get!(Request, request.id) |> Ecto.Changeset.change(state: "confirmed") |> Repo.update!()
    {:ok, existing} = Accounts.register_user(%{"email" => request.email})
    assert {:error, :account_exists} = Participation.create_account(offer)
    assert Accounts.get_user!(existing.id) == existing
    assert is_nil(Repo.get!(Request, request.id).user_id)
  end

  test "account plus both purposes uses existing ownership login and applies choices only after POST" do
    assert {:ok, :pending} =
             Participation.request(
               attrs(%{
                 "account" => "true",
                 "phone" => "+1 613 555 0100",
                 "local_kind" => "help",
                 "help_text" => "I can find a venue"
               }),
               context(),
               urls()
             )

    assert_receive {:email, mail}
    refute_receive {:email, _}
    user = Accounts.get_user_by_email("choices@example.org")
    refute user.confirmed_at
    refute user.superadmin
    refute Repo.exists?(Newsletters.Subscription)
    [_, token] = Regex.run(~r{/users/log-in/([^?\s]+)}, mail.text_body)
    [_, flow] = Regex.run(~r{flow=([^&\s]+)}, mail.text_body)
    assert {:ok, {user, _}} = Accounts.login_user_by_magic_link(token)
    context = Accounts.Onboarding.restore(URI.decode_www_form(flow), user)
    assert :ok = Accounts.Onboarding.apply_context(user, context, nil)
    assert Repo.one!(Request).state == "confirmed"
    assert Repo.one!(Newsletters.Subscription).state == "confirmed"
    assert Accounts.get_user!(user.id).name == "Morgan Example"
    assert Accounts.get_user!(user.id).fsa == "M5V"
    assert Accounts.get_user!(user.id).phone == "+1 613 555 0100"
  end

  test "waitlist without other choices sends one link and grants neither subscription nor account" do
    assert {:ok, _} =
             Participation.request(
               attrs(%{"newsletter" => "false", "local_kind" => "waitlist"}),
               context(),
               urls()
             )

    assert_receive {:email, mail}
    assert {:ok, _} = Participation.confirm(token(mail, "confirm"))
    refute Accounts.get_user_by_email("choices@example.org")
    refute Repo.exists?(Newsletters.Subscription)
    assert {:ok, _} = Participation.withdraw(token(mail, "withdraw"))
    assert Repo.one!(Request).withdrawn_at
  end

  test "no selected option and invalid FSA never send or persist" do
    assert {:error, c} =
             Participation.request(attrs(%{"newsletter" => "false"}), context(), urls())

    assert c.errors[:newsletter]
    assert {:error, c} = Participation.request(attrs(%{"fsa" => "123"}), context(), urls())
    assert c.errors[:fsa]
    refute Repo.exists?(Request)
    refute_receive {:email, _}
  end

  test "identical retry is quiet and changed choices within cooldown remain unapplied" do
    assert {:ok, _} = Participation.request(attrs(), context(), urls())
    assert_receive {:email, _}
    assert {:ok, _} = Participation.request(attrs(), context(), urls())
    refute_receive {:email, _}

    assert {:error, :changed_choices_cooldown} =
             Participation.request(attrs(%{"account" => "true"}), context(), urls())

    refute Accounts.get_user_by_email("choices@example.org")
  end

  test "confirming interest in another group preserves the first group at the same home location" do
    local = attrs(%{"newsletter" => "false", "local_kind" => "waitlist"})
    first_context = Map.put(context(), "incubator_group_id", Ecto.UUID.generate())
    second_context = Map.put(context(), "incubator_group_id", Ecto.UUID.generate())

    assert {:ok, :pending} = Participation.request(local, first_context, urls())
    assert_receive {:email, first_mail}
    assert {:ok, first} = Participation.confirm(token(first_mail, "confirm"))
    age_request(first)

    assert {:ok, :pending} = Participation.request(local, second_context, urls())
    assert_receive {:email, second_mail}
    assert {:ok, second} = Participation.confirm(token(second_mail, "confirm"))
    assert Repo.reload!(first).state == "confirmed"
    assert Repo.reload!(second).state == "confirmed"
    age_request(second)

    assert {:ok, :pending} =
             Participation.request(
               Map.merge(local, %{"local_kind" => "help", "city" => "Montréal", "fsa" => "H2X"}),
               second_context,
               urls()
             )

    assert_receive {:email, updated_mail}
    assert {:ok, updated} = Participation.confirm(token(updated_mail, "confirm"))
    assert updated.local_kind == "help"
    assert Repo.reload!(first).state == "confirmed"
    assert Repo.reload!(second).state == "superseded_local"
    refute Repo.exists?(Newsletters.Subscription)
  end

  test "pending confirmations stay group-scoped and changed groups respect the email cooldown" do
    local = attrs(%{"newsletter" => "false", "local_kind" => "waitlist"})
    first_context = Map.put(context(), "incubator_group_id", Ecto.UUID.generate())
    second_context = Map.put(context(), "incubator_group_id", Ecto.UUID.generate())

    assert {:ok, :pending} = Participation.request(local, first_context, urls())
    assert_receive {:email, first_mail}
    assert {:ok, first} = Participation.capability(token(first_mail, "confirm"), :confirm)
    age_request(first)

    assert {:ok, :pending} = Participation.request(local, second_context, urls())
    assert_receive {:email, second_mail}
    assert Repo.reload!(first).state == "pending"
    assert {:ok, :pending} = Participation.request(local, second_context, urls())

    assert {:error, :changed_choices_cooldown} =
             Participation.request(local, first_context, urls())

    refute_receive {:email, _}

    assert {:ok, _} = Participation.confirm(token(first_mail, "confirm"))
    assert {:ok, _} = Participation.confirm(token(second_mail, "confirm"))
    assert Repo.aggregate(from(r in Request, where: r.state == "confirmed"), :count) == 2
    refute Repo.exists?(Accounts.User)
  end

  test "confirmation email names the chosen group instead of the person's home city" do
    group = Repo.insert!(%PauseAiCa.Volunteers.Group{name: "Synthetic target"})

    Repo.insert!(%PauseAiCa.Incubators.Profile{
      group_id: group.id,
      name_en: "Target incubator",
      name_fr: "Incubateur cible",
      area_served: "local",
      fsas: ["H2X"],
      published: true
    })

    request = %Request{
      email: "person@example.org",
      city: "Toronto",
      fsa: "M5V",
      local_kind: "waitlist",
      context: %{"incubator_group_id" => group.id}
    }

    for {locale, name} <- [{"en", "Target incubator"}, {"fr", "Incubateur cible"}] do
      mail =
        Participation.Notifier.build(
          %{request | locale: locale},
          "https://example.org/confirm",
          "https://example.org/withdraw",
          request.email
        )

      assert mail.text_body =~ name
      refute mail.text_body =~ "Toronto"
    end
  end

  defp age_request(request) do
    request
    |> Ecto.Changeset.change(inserted_at: DateTime.add(DateTime.utc_now(), -61))
    |> Repo.update!()
  end

  test "local requests are confirmed-only, paginated and freshly restricted when ownership changes" do
    admin =
      PauseAiCa.AccountsFixtures.user_fixture()
      |> Ecto.Changeset.change(superadmin: true)
      |> Repo.update!()

    scope = Accounts.Scope.for_user(admin)
    now = DateTime.utc_now()

    for n <- 1..26 do
      Repo.insert!(%Request{
        email: "local-#{n}@example.org",
        locale: "en",
        state: "confirmed",
        local_kind: "waitlist",
        city: "Toronto",
        confirmed_at: now,
        expires_at: DateTime.add(now, 86400),
        withdrawal_hash: :crypto.hash(:sha256, to_string(n))
      })
    end

    assert {:ok, %{total: 26, pages: 2, entries: first}} = Participation.local_requests(scope)
    assert length(first) == 25
    assert {:ok, %{entries: last}} = Participation.local_requests(scope, 2)
    assert length(last) == 1
    assert {:ok, claimed} = Participation.claim(scope, hd(first).id)
    assert claimed.followup_owner_id == admin.id
    assert {:ok, %{entries: reloaded}} = Participation.local_requests(scope)
    owned = Enum.find(reloaded, &(&1.id == claimed.id))
    assert Ecto.assoc_loaded?(owned.followup_owner)
    assert owned.followup_owner.id == admin.id
    assert owned.followup_owner.email == admin.email
    assert Enum.all?(reloaded, &Ecto.assoc_loaded?(&1.followup_owner))
    admin |> Ecto.Changeset.change(superadmin: false) |> Repo.update!()
    assert {:error, :unauthorized} = Participation.local_requests(scope)
    assert {:error, :unauthorized} = Participation.claim(scope, hd(last).id)
  end

  test "group and follow-up filters page the matching queue within the organizer's current grants" do
    admin =
      PauseAiCa.AccountsFixtures.user_fixture()
      |> Ecto.Changeset.change(superadmin: true)
      |> Repo.update!()
      |> Accounts.Scope.for_user()

    manager = PauseAiCa.AccountsFixtures.user_fixture()
    scope = Accounts.Scope.for_user(manager)
    {:ok, toronto} = PauseAiCa.Volunteers.create_group(admin, %{name: "Toronto"})
    {:ok, ottawa} = PauseAiCa.Volunteers.create_group(admin, %{name: "Ottawa"})
    {:ok, grant} = PauseAiCa.Volunteers.assign_manager(admin, toronto.id, manager.email)
    now = DateTime.utc_now()

    entries =
      for n <- 1..29 do
        group = if n == 29, do: ottawa, else: toronto

        owner =
          case n do
            1 -> manager.id
            2 -> admin.user.id
            29 -> manager.id
            _ -> nil
          end

        Repo.insert!(%Request{
          email: "filtered-#{n}@example.org",
          state: "confirmed",
          local_kind: "help",
          context: %{"incubator_group_id" => group.id},
          followup_owner_id: owner,
          confirmed_at: DateTime.add(now, n),
          expires_at: DateTime.add(now, 86400),
          withdrawal_hash: :crypto.hash(:sha256, "filtered-#{n}")
        })
      end

    [mine, theirs, oldest_unclaimed | _] = entries
    filters = %{"group" => toronto.id, "followup" => "mine"}

    assert {:ok, %{total: 1, pages: 1, page: 1, entries: [owned]}} =
             Participation.local_requests(scope, 2, filters)

    assert owned.id == mine.id

    assert {:ok, %{entries: claimed, total: 2}} =
             Participation.local_requests(scope, 1, %{"followup" => "claimed"})

    assert Enum.map(claimed, & &1.id) == [theirs.id, mine.id]

    assert {:ok, %{entries: [last], total: 26, pages: 2}} =
             Participation.local_requests(scope, 2, %{"followup" => "unclaimed"})

    assert last.id == oldest_unclaimed.id

    assert {:ok, %{entries: [], total: 0}} =
             Participation.local_requests(scope, 1, %{"group" => ottawa.id})

    assert {:ok, %{entries: [_], total: 1}} =
             Participation.local_requests(admin, 1, %{
               "group" => ottawa.id,
               "followup" => "claimed"
             })

    assert %{waiting: 26, total: 28} = Participation.queue_counts(scope, toronto.id)
    assert %{waiting: 0, total: 0} = Participation.queue_counts(scope, ottawa.id)

    {:ok, second_grant} = PauseAiCa.Volunteers.assign_manager(admin, ottawa.id, manager.email)
    assert %{waiting: 0, total: 1} = Participation.queue_counts(scope, ottawa.id)
    assert {:error, :unauthorized} = Participation.claim(scope, last.id, ottawa.id)
    assert {:error, :unauthorized} = Participation.claim(scope, last.id, nil)
    assert is_nil(Repo.reload!(last).followup_owner_id)
    assert {:ok, assigned} = Participation.claim(scope, last.id, toronto.id)
    assert assigned.followup_owner_id == manager.id
    assert %{waiting: 25, total: 28} = Participation.queue_counts(scope, toronto.id)

    :ok = PauseAiCa.Volunteers.revoke_manager(admin, grant.id)
    assert %{waiting: 0, total: 0} = Participation.queue_counts(scope, toronto.id)
    assert {:error, :unauthorized} = Participation.claim(scope, last.id, toronto.id)
    :ok = PauseAiCa.Volunteers.revoke_manager(admin, second_grant.id)
    assert {:error, :unauthorized} = Participation.local_requests(scope, 1, filters)
  end

  test "local organizers complete onboarding and choose membership separately" do
    %{admin: admin, scope: scope, group: group, other_group: other_group} = onboarding_group()
    volunteer = PauseAiCa.AccountsFixtures.user_fixture()
    request = onboarding_request(group, volunteer.email)

    assert %{waiting: 1, total: 1} = Participation.queue_counts(scope, group.id)
    assert {:error, :unauthorized} = Participation.claim(scope, request.id, other_group.id)

    assert {:ok, %{onboarding_status: "in_followup"}} =
             Participation.claim(scope, request.id, group.id)

    assert {:error, :already_claimed} = Participation.claim(admin, request.id, group.id)

    assert {:error, :invalid_transition} =
             Participation.transition(admin, request.id, group.id, :met)

    assert %{waiting: 0, total: 1} = Participation.queue_counts(scope, group.id)

    assert {:ok, %{onboarding_status: "met"}} =
             Participation.transition(scope, request.id, group.id, :met)

    assert {:ok, %{onboarding_status: "onboarded"}} =
             Participation.transition(scope, request.id, group.id, :onboard)

    assert is_nil(Repo.get_by(PauseAiCa.Incubators.Membership, user_id: volunteer.id))
    assert %{waiting: 0, total: 0} = Participation.queue_counts(scope, group.id)

    assert {:ok, %{entries: [%{onboarding_account: true, onboarding_membership: false}]}} =
             Participation.local_requests(scope, 1, %{"followup" => "completed"})

    assert {:ok, %{onboarding_status: "in_followup"}} =
             Participation.transition(scope, request.id, group.id, :reopen)

    assert {:ok, _} = Participation.transition(scope, request.id, group.id, :met)

    assert {:ok, %{onboarding_status: "onboarded"}} =
             Participation.transition(scope, request.id, group.id, :onboard, membership: true)

    membership = Repo.get_by!(PauseAiCa.Incubators.Membership, user_id: volunteer.id)
    assert membership.group_id == group.id
    assert membership.status == "approved"
    assert is_nil(membership.conduct_at)

    assert {:ok, %{onboarding_status: "in_followup"}} =
             Participation.transition(scope, request.id, group.id, :reopen)

    assert Repo.reload!(membership) == membership

    assert {:ok, %{entries: [%{onboarding_account: true, onboarding_membership: true}]}} =
             Participation.local_requests(scope, 1, %{"followup" => "open"})
  end

  test "closed requests stay available for reopening and revoked organizers lose access" do
    %{admin: admin, scope: scope, group: group, grant: grant} = onboarding_group()
    request = onboarding_request(group, "new-request@example.org")

    assert {:ok, %{onboarding_status: "closed"}} =
             Participation.transition(scope, request.id, group.id, :close)

    assert %{waiting: 0, total: 0} = Participation.queue_counts(scope, group.id)

    assert {:ok, %{entries: []}} =
             Participation.local_requests(scope, 1, %{"followup" => "unclaimed"})

    owner_id = scope.user.id

    assert {:ok, %{onboarding_status: "in_followup", followup_owner_id: ^owner_id}} =
             Participation.transition(scope, request.id, group.id, :reopen)

    assert %{waiting: 0, total: 1} = Participation.queue_counts(scope, group.id)
    assert :ok = PauseAiCa.Volunteers.revoke_manager(admin, grant.id)

    assert {:error, :unauthorized} =
             Participation.transition(scope, request.id, group.id, :met)

    assert %{waiting: 0, total: 0} = Participation.queue_counts(scope, group.id)
    previous_owner_id = scope.user.id
    assert %{waiting: 1, total: 1} = Participation.queue_counts(admin, group.id)

    assert {:ok,
            %{entries: [%{onboarding_owner_active: false, followup_owner_id: ^previous_owner_id}]}} =
             Participation.local_requests(admin, 1, %{"followup" => "unclaimed"})

    owner_id = admin.user.id

    assert {:ok, %{onboarding_status: "in_followup", followup_owner_id: ^owner_id}} =
             Participation.claim(admin, request.id, group.id)

    assert %{waiting: 0, total: 1} = Participation.queue_counts(admin, group.id)
  end

  test "an account invitation is queued once and delivered through the volunteer mail route" do
    %{scope: scope, group: group} = onboarding_group()
    request = onboarding_request(group, "account-invitation@example.org")
    assert {:ok, _} = Participation.claim(scope, request.id, group.id)
    assert {:ok, _} = Participation.transition(scope, request.id, group.id, :met)

    assert {:error, :confirmed_account_required} =
             Participation.transition(scope, request.id, group.id, :onboard, membership: true)

    assert {:ok, %{user_id: id, account_invited_at: queued_at, onboarding_status: "onboarded"}} =
             Participation.transition(scope, request.id, group.id, :onboard, invite: true)

    assert queued_at

    assert {:ok, %{entries: [%{onboarding_invitation_status: "queued"}]}} =
             Participation.local_requests(scope)

    assert is_nil(Accounts.get_user!(id).confirmed_at)
    assert is_nil(Repo.get_by(PauseAiCa.Incubators.Membership, user_id: id))

    assert {:error, :invalid_transition} =
             Participation.transition(scope, request.id, group.id, :onboard, invite: true)

    assert {:ok, _} = Participation.transition(scope, request.id, group.id, :reopen)
    assert {:ok, _} = Participation.transition(scope, request.id, group.id, :met)

    assert {:error, :account_already_linked} =
             Participation.transition(scope, request.id, group.id, :onboard, invite: true)

    PauseAiCa.Volunteers.dispatch_pending()

    assert %{id: invitation_id, status: "accepted"} =
             Repo.get_by!(PauseAiCa.Volunteers.Invitation, participation_request_id: request.id)

    assert {:error, :unauthorized} = PauseAiCa.Volunteers.resend(scope, invitation_id)

    assert {:ok, %{entries: [%{onboarding_invitation_status: "accepted"}]}} =
             Participation.local_requests(scope)

    recipient = request.email
    assert_receive {:email, %{to: [{"", ^recipient}]} = email}
    assert email.text_body =~ "after meeting with you"

    assert [_, token] = Regex.run(~r{/users/log-in/([A-Za-z0-9_-]+)}, email.text_body)

    assert {:ok, {%{id: ^id, confirmed_at: confirmed_at}, _}} =
             Accounts.login_user_by_magic_link(token)

    assert confirmed_at
    assert is_nil(Repo.get_by(PauseAiCa.Incubators.Membership, user_id: id))
  end

  test "the invitation worker respects do-not-contact and reports suppression" do
    %{scope: scope, group: group} = onboarding_group()
    request = onboarding_request(group, "do-not-contact-invitation@example.org")
    assert {:ok, _} = Participation.claim(scope, request.id, group.id)
    assert {:ok, _} = Participation.transition(scope, request.id, group.id, :met)

    assert {:ok, _} =
             Participation.transition(scope, request.id, group.id, :onboard, invite: true)

    Repo.insert!(%PauseAiCa.ContactMigration.Contact{
      email: request.email,
      source: "test",
      classification: "do_not_contact"
    })

    PauseAiCa.Volunteers.dispatch_pending()

    assert {:ok, %{entries: [%{onboarding_invitation_status: "suppressed"}]}} =
             Participation.local_requests(scope)

    recipient = request.email
    refute_receive {:email, %{to: [{"", ^recipient}]}}
  end

  test "nationwide access complements local grants and is limited to open intake" do
    alias PauseAiCa.Accounts.AccessGrant

    %{admin: admin, scope: manager, group: group, other_group: other_group} = onboarding_group()
    pending = PauseAiCa.AccountsFixtures.unconfirmed_user_fixture()

    assert {:error, :unauthorized} =
             AccessGrant.set(admin, pending.id, :volunteer_follow_up, :organization, true)

    assert {:error, :unauthorized} =
             AccessGrant.set(manager, manager.user.id, :volunteer_follow_up, :organization, true)

    local = onboarding_request(group, "local@example.org")
    remote = onboarding_request(other_group, "remote@example.org")
    assert {:ok, %{entries: [%{id: id}]}} = Participation.local_requests(manager)
    assert id == local.id
    assert {:error, :unauthorized} = Participation.claim(manager, remote.id)

    assert {:ok, true} =
             AccessGrant.set(admin, manager.user.id, :volunteer_follow_up, :organization, true)

    assert {:ok, true} =
             AccessGrant.set(admin, manager.user.id, :volunteer_follow_up, :organization, true)

    assert Repo.aggregate(AccessGrant, :count) == 1
    assert {:ok, %{entries: both}} = Participation.local_requests(manager)
    assert Enum.find(both, &(&1.id == local.id)).email == local.email
    assert %{email: nil, intake_only: true} = Enum.find(both, &(&1.id == remote.id))

    assert {:ok, _} = Participation.claim(manager, remote.id)
    assert {:ok, _} = Participation.transition(manager, remote.id, other_group.id, :met)

    assert {:error, :unauthorized} =
             Participation.transition(manager, remote.id, other_group.id, :onboard, invite: true)

    assert {:ok, _} = Participation.transition(manager, remote.id, other_group.id, :onboard)
    assert {:ok, %{entries: [%{id: ^id}]}} = Participation.local_requests(manager)
    assert {:ok, _} = Participation.transition(admin, remote.id, other_group.id, :reopen)

    assert {:ok, false} =
             AccessGrant.set(admin, manager.user.id, :volunteer_follow_up, :organization, false)

    assert {:ok, %{entries: [%{id: ^id}]}} = Participation.local_requests(manager)
    assert {:error, :unauthorized} = Participation.claim(manager, remote.id)

    assert {:ok, true} =
             AccessGrant.set(admin, manager.user.id, :volunteer_follow_up, :organization, true)

    assert Repo.aggregate(AccessGrant, :count) == 2
  end

  test "an explicit grant is limited to its permission and resource and requires current authority" do
    alias PauseAiCa.Accounts.AccessGrant
    %{admin: admin, scope: manager, group: group} = onboarding_group()
    admin_id = admin.user.id
    id = manager.user.id

    refute AccessGrant.granted?(manager, :volunteer_follow_up, :organization)
    assert {:error, :unauthorized} = AccessGrant.set(admin, id, :manage, :organization, true)

    assert {:error, :unauthorized} =
             AccessGrant.set(admin, id, :volunteer_follow_up, group.id, true)

    assert {:error, :unauthorized} =
             AccessGrant.set(admin, admin_id, :volunteer_follow_up, :organization, true)

    assert {:ok, true} = AccessGrant.set(admin, id, :volunteer_follow_up, :organization, true)
    assert AccessGrant.granted?(manager, :volunteer_follow_up, :organization)
    refute AccessGrant.granted?(manager, :manage, :organization)
    refute AccessGrant.granted?(manager, :volunteer_follow_up, group.id)
    refute AccessGrant.granted?(manager, "volunteer_follow_up", "organization")
    assert Repo.get_by!(AccessGrant, user_id: id).granted_by_id == admin_id

    admin.user |> Ecto.Changeset.change(superadmin: false) |> Repo.update!()

    assert {:error, :unauthorized} =
             AccessGrant.set(admin, id, :volunteer_follow_up, :organization, false)

    assert AccessGrant.granted?(manager, :volunteer_follow_up, :organization)
    manager.user |> Ecto.Changeset.change(confirmed_at: nil) |> Repo.update!()
    refute AccessGrant.granted?(manager, :volunteer_follow_up, :organization)
  end

  defp onboarding_group do
    admin =
      PauseAiCa.AccountsFixtures.user_fixture()
      |> Ecto.Changeset.change(superadmin: true)
      |> Repo.update!()
      |> Accounts.Scope.for_user()

    organizer = PauseAiCa.AccountsFixtures.user_fixture()
    {:ok, group} = PauseAiCa.Volunteers.create_group(admin, %{name: "Ottawa"})
    {:ok, other_group} = PauseAiCa.Volunteers.create_group(admin, %{name: "Toronto"})
    {:ok, grant} = PauseAiCa.Volunteers.assign_manager(admin, group.id, organizer.email)

    %{
      admin: admin,
      scope: Accounts.Scope.for_user(organizer),
      group: group,
      other_group: other_group,
      grant: grant
    }
  end

  defp onboarding_request(group, email) do
    Repo.insert!(%Request{
      email: email,
      state: "confirmed",
      local_kind: "help",
      context: %{"incubator_group_id" => group.id},
      confirmed_at: DateTime.utc_now(),
      expires_at: DateTime.add(DateTime.utc_now(), 86400),
      withdrawal_hash: :crypto.hash(:sha256, email)
    })
  end

  test "staging volunteer confirmation blocked before dispatch records the failed operation" do
    previous = Application.fetch_env!(:pauseai_ca, :mail_environment)
    Application.put_env(:pauseai_ca, :mail_environment, :staging)
    on_exit(fn -> Application.put_env(:pauseai_ca, :mail_environment, previous) end)

    assert {:error, :confirmation_unavailable} =
             Participation.request(attrs(%{"local_kind" => "help"}), context(), urls())

    request = Repo.one!(Request)
    assert request.delivery_state == "failed"
    PauseAiCa.Incidents.flush()

    assert %{rows: [[ref]]} =
             Repo.query!(
               "select request_ref::text from operational_incidents where environment='staging' and category='staging_actor_required'"
             )

    assert ref == request.id
  end
end
