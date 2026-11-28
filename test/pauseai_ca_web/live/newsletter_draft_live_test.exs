defmodule PauseAiCaWeb.NewsletterDraftLiveTest do
  use PauseAiCaWeb.ConnCase, async: true
  import Phoenix.LiveViewTest
  import PauseAiCa.AccountsFixtures
  alias PauseAiCa.{Accounts, Newsletters, Repo}

  test "newsletter draft is editable, durable on reload, reversible and private without delivery effects",
       %{conn: conn} do
    admin = user_fixture() |> Ecto.Changeset.change(superadmin: true) |> Repo.update!()
    conn = log_in_user(conn, admin)
    scope = Accounts.Scope.for_user(admin)
    {:ok, audience, _} = live(conn, "/manage/mail?locale=en")
    audience |> element("#mail-new-draft", "Compose") |> render_click()
    assert {:ok, [draft]} = Newsletters.Drafts.list(scope)
    assert_redirect(audience, "/manage/mail/drafts/#{draft.id}?locale=en")
    path = "/manage/mail/drafts/#{draft.id}?locale=en"
    {:ok, editor, _} = live(conn, path)

    editor
    |> form("#newsletter-draft-form",
      draft: %{subject: "Montréal recap", region: "Montréal", source: "## Next steps"}
    )
    |> render_submit()

    assert has_element?(editor, "#newsletter-save-status", "Saved")
    saved_revision = Repo.get!(Newsletters.Draft, draft.id).revision
    send(editor.pid, {:markdown_editor_changed, "newsletter-content", "## Next steps"})
    assert has_element?(editor, "#newsletter-save-status", "Saved")
    assert Repo.get!(Newsletters.Draft, draft.id).revision == saved_revision

    send(editor.pid, {:markdown_editor_changed, "newsletter-content", "## Changed steps"})
    assert has_element?(editor, "#newsletter-save-status", "Unsaved changes")
    send(editor.pid, {:markdown_editor_changed, "newsletter-content", "## Next steps"})
    assert has_element?(editor, "#newsletter-save-status", "Saved")
    {:ok, reloaded, _} = live(conn, path)
    assert has_element?(reloaded, "input[value='Montréal recap']")
    {:ok, legacy, _} = live(conn, "/manage/mail/newsletters/#{draft.id}?locale=en")
    assert has_element?(legacy, "input[value='Montréal recap']")
    reloaded |> element("button", "Archive") |> render_click()
    refute has_element?(reloaded, "#newsletter-draft-form")
    reloaded |> element("button", "Restore") |> render_click()
    assert has_element?(reloaded, "input[value='Montréal recap']")
    assert Repo.aggregate(Newsletters.Subscription, :count) == 0
    admin |> Ecto.Changeset.change(superadmin: false) |> Repo.update!()

    reloaded
    |> form("#newsletter-draft-form", draft: %{subject: "revoked edit"})
    |> render_submit()

    assert_redirect(reloaded, "/dashboard")
    assert Repo.get!(Newsletters.Draft, draft.id).subject == "Montréal recap"
  end

  test "a whole-list draft shows its eligible audience and keeps message entry reachable", %{
    conn: conn
  } do
    admin = user_fixture() |> Ecto.Changeset.change(superadmin: true) |> Repo.update!()
    scope = Accounts.Scope.for_user(admin)
    {:ok, list} = Newsletters.Lists.save(scope, nil, %{"name" => "Ottawa", "city" => "Ottawa"})

    for number <- 1..2 do
      Repo.insert!(%Newsletters.Subscription{
        email: "ottawa-#{number}@example.org",
        city: "Ottawa",
        state: "confirmed",
        confirmed_at: DateTime.utc_now(),
        consent_version: "synthetic-list-consent"
      })
    end

    {:ok, draft} = Newsletters.Drafts.create_for_list(scope, list.id)
    path = "/manage/mail/drafts/#{draft.id}?locale=en"
    conn = log_in_user(conn, admin)
    {:ok, view, _} = live(conn, path)

    assert has_element?(view, "#email-audience-summary", "Ottawa · 2 eligible · Bilingual")
    assert has_element?(view, "#email-recipient-settings:not([open])")
    assert has_element?(view, "#email-choose-recipients[phx-click]", "Choose recipients")
    assert has_element?(view, "#email-write-message[href='#email-message']", "Write message")
    assert has_element?(view, "#email-message input[name='draft[subject]']")
    refute has_element?(view, "#newsletter-selected-count")

    view |> form("#newsletter-draft-form", draft: %{edition: "en"}) |> render_change()
    assert has_element?(view, "#email-audience-summary", "Ottawa · 0 eligible · English")
    {:ok, reloaded, _} = live(conn, path)
    assert has_element?(reloaded, "#email-audience-summary", "Ottawa · 2 eligible · Bilingual")
    assert Repo.get!(Newsletters.Draft, draft.id).recipient_keys == []
    assert Repo.get!(Newsletters.Draft, draft.id).revision == 1
    assert Repo.aggregate(Newsletters.Batch, :count) == 0
    assert Repo.aggregate(Newsletters.Delivery, :count) == 0
  end

  test "connect and reconnect load the audience once without rescanning on content edits",
       %{conn: conn} do
    admin = user_fixture() |> Ecto.Changeset.change(superadmin: true) |> Repo.update!()
    scope = Accounts.Scope.for_user(admin)
    {:ok, draft} = Newsletters.Drafts.create(scope, "emails")

    for i <- 1..30 do
      person = Repo.insert!(%PhoenixCRM.Person{name: "Reconnect fixture #{i}"})
      Repo.insert!(%PhoenixCRM.Address{person_id: person.id, email: "reconnect-#{i}@example.org"})
    end

    conn = log_in_user(conn, admin)
    path = "/manage/mail/drafts/#{draft.id}?locale=en"
    observer = self()
    handler = {__MODULE__, make_ref()}

    :ok =
      :telemetry.attach(
        handler,
        Keyword.fetch!(Repo.config(), :telemetry_prefix) ++ [:query],
        fn _, _, metadata, observer ->
          case metadata.source do
            "newsletter_language_preferences" -> send(observer, {:audience_loaded, self()})
            "newsletter_provider_events" -> send(observer, {:provider_query, self()})
            _ -> :ok
          end
        end,
        observer
      )

    on_exit(fn -> :telemetry.detach(handler) end)

    assert html_response(get(conn, path), 200) =~ "newsletter-draft-form"
    refute_receive {:audience_loaded, ^observer}

    for _ <- 1..2 do
      {:ok, editor, _} = live(conn, path)
      pid = editor.pid
      assert_receive {:audience_loaded, ^pid}, 1_000
      assert has_element?(editor, "#newsletter-recipient-picker")
      assert has_element?(editor, "#newsletter-recipient-picker", "30 contacts")
      assert_receive {:provider_query, ^pid}
      refute_receive {:provider_query, ^pid}

      send(editor.pid, {:markdown_editor_changed, "newsletter-content", "A local edit"})
      assert has_element?(editor, "#newsletter-save-status", "Unsaved changes")
      refute_receive {:audience_loaded, ^pid}
    end
  end

  test "manual fourteen-contact selection survives save/reload and requires review then approval before sending",
       %{conn: conn} do
    Ecto.Adapters.SQL.Sandbox.mode(Repo, {:shared, self()})
    admin = user_fixture() |> Ecto.Changeset.change(superadmin: true) |> Repo.update!()
    scope = Accounts.Scope.for_user(admin)
    {:ok, draft} = Newsletters.Drafts.create(scope)

    {:ok, draft} =
      Newsletters.Drafts.save(scope, draft, %{
        "subject" => "Synthetic press release",
        "source" => "# Montréal"
      })

    keys =
      for i <- 1..14 do
        person = Repo.insert!(%PhoenixCRM.Person{name: "Synthetic press contact #{i}"})
        Repo.insert!(%PhoenixCRM.Address{person_id: person.id, email: "human-#{i}@example.org"})
        person.id
      end

    conn = log_in_user(conn, admin)
    path = "/manage/mail/drafts/#{draft.id}?locale=en"
    {:ok, view, _} = live(conn, path)

    view
    |> form("#newsletter-draft-form", draft: %{recipient_mode: "contacts"})
    |> render_change()

    for key <- keys, do: assert(has_element?(view, "input[type=checkbox][value='#{key}']"))

    view
    |> form("#newsletter-draft-form", draft: %{recipient_mode: "contacts", recipient_keys: keys})
    |> render_submit()

    assert has_element?(view, "#newsletter-selected-count", "14 selected")
    {:ok, reloaded, _} = live(conn, path)

    for key <- keys,
        do: assert(has_element?(reloaded, "input[type=checkbox][value='#{key}'][checked]"))

    reloaded |> form("#newsletter-prepare-form", review: %{eligible: "false"}) |> render_submit()
    assert has_element?(reloaded, "#newsletter-draft-error", "reviewed outreach eligibility")
    assert Repo.aggregate(Newsletters.Batch, :count) == 0
    reloaded |> form("#newsletter-prepare-form", review: %{eligible: "true"}) |> render_submit()
    assert has_element?(reloaded, "#newsletter-batch-review", "Message and recipients to send")
    send(reloaded.pid, {:markdown_editor_changed, "newsletter-content", "# Montréal"})
    assert has_element?(reloaded, "#newsletter-save-status", "Saved")
    assert has_element?(reloaded, "#newsletter-batch-review", "Message and recipients to send")
    refute has_element?(reloaded, "button[phx-click=send-batch]")
    reloaded |> element("button", "Approve batch") |> render_click()
    assert has_element?(reloaded, "button[phx-click=send-batch]", "Send")
    [batch] = Repo.all(Newsletters.Batch)
    assert batch.state == "approved"
    assert Repo.aggregate(Newsletters.Delivery, :count) == 14
    assert Enum.all?(Repo.all(Newsletters.Delivery), &(&1.state == "pending"))
    assert {:ok, saved} = Newsletters.Drafts.get(scope, draft.id)
    assert Enum.sort(saved.recipient_keys) == Enum.sort(keys)
    assert saved.recipient_mode == "contacts"
  end

  test "admin edits hourly limits independently of a draft and values survive reload", %{
    conn: conn
  } do
    admin = user_fixture() |> Ecto.Changeset.change(superadmin: true) |> Repo.update!()
    scope = Accounts.Scope.for_user(admin)
    {:ok, draft} = Newsletters.Drafts.create(scope)
    conn = log_in_user(conn, admin)
    path = "/manage/mail/drafts/#{draft.id}?locale=en"
    {:ok, view, _} = live(conn, path)
    assert has_element?(view, "#newsletter-delivery-limits", "already approved queues")

    view
    |> form("#newsletter-delivery-limits-form", limits: %{personal: "1000", global: "2000"})
    |> render_submit()

    assert has_element?(view, "#newsletter-limits-status", "Hourly limits saved")
    assert has_element?(view, "#newsletter-delivery-limits[open]")
    {:ok, reload, _} = live(conn, path)
    assert has_element?(reload, "input[name='limits[personal]'][value='1000']")
    assert has_element?(reload, "input[name='limits[global]'][value='2000']")

    reload
    |> form("#newsletter-delivery-limits-form", limits: %{personal: "0", global: "2000"})
    |> render_submit()

    refute has_element?(reload, "#newsletter-limits-status", "Hourly limits saved")

    reload
    |> form("#newsletter-delivery-limits-form", limits: %{personal: "1000", global: "2000"})
    |> render_submit()

    assert has_element?(reload, "#newsletter-limits-status", "Hourly limits saved")
    assert Repo.get!(Newsletters.Draft, draft.id).revision == draft.revision
    assert Repo.aggregate(Newsletters.Delivery, :count) == 0
    admin |> Ecto.Changeset.change(superadmin: false) |> Repo.update!()

    view
    |> form("#newsletter-delivery-limits-form", limits: %{personal: "5000", global: "5000"})
    |> render_submit()

    assert_redirect(view, "/dashboard")
    assert Newsletters.DeliveryLimits.current().personal == 1000
  end
end
