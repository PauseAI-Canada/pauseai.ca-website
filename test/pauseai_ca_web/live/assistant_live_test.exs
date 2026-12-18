defmodule PauseAiCaWeb.AssistantLiveTest do
  use PauseAiCaWeb.ConnCase, async: false
  import Phoenix.LiveViewTest
  import PauseAiCa.AccountsFixtures
  alias PauseAiCa.{Accounts, Assistant, Repo}
  alias PhoenixAgentAssistant.Store

  setup do
    alert_worker = Process.whereis(PauseAiCa.Assistant.AlertWorker)
    if alert_worker, do: :sys.suspend(alert_worker)
    previous = Application.get_env(:pauseai_ca, :agent_assistant)
    previous_build = System.get_env("PAUSEAI_CA_RELEASE_ID")
    System.put_env("PAUSEAI_CA_RELEASE_ID", "assistant-synthetic-fixture")

    Application.put_env(
      :pauseai_ca,
      :agent_assistant,
      PauseAiCa.AssistantFixtures.configuration(self())
    )

    admin =
      user_fixture(%{email: "assistant-admin@example.org"})
      |> Ecto.Changeset.change(superadmin: true)
      |> Repo.update!()

    other_admin =
      user_fixture(%{email: "assistant-other-admin@example.org"})
      |> Ecto.Changeset.change(superadmin: true)
      |> Repo.update!()

    member = user_fixture(%{email: "assistant-member@example.org"})
    scope = Accounts.Scope.for_user(admin)

    on_exit(fn ->
      if previous,
        do: Application.put_env(:pauseai_ca, :agent_assistant, previous),
        else: Application.delete_env(:pauseai_ca, :agent_assistant)

      if previous_build,
        do: System.put_env("PAUSEAI_CA_RELEASE_ID", previous_build),
        else: System.delete_env("PAUSEAI_CA_RELEASE_ID")

      if alert_worker && Process.alive?(alert_worker), do: :sys.resume(alert_worker)
    end)

    %{admin: admin, scope: scope, member: member, other_admin: other_admin}
  end

  defp install_queue_provider(opts \\ [], args \\ "{}") do
    parent = self()

    plug = fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      payload = Jason.decode!(body)
      send(parent, {:lookup_payload, payload})

      Req.Test.json(conn, %{
        "object" => "response",
        "model" => payload["model"],
        "status" => "completed",
        "usage" => %{"input_tokens" => 80, "output_tokens" => 12, "total_tokens" => 92},
        "output" => [
          %{
            "type" => "function_call",
            "status" => "completed",
            "call_id" => "call_one",
            "name" => hd(payload["tools"])["name"],
            "arguments" => args
          }
        ]
      })
    end

    config = Application.fetch_env!(:pauseai_ca, :agent_assistant)

    Application.put_env(
      :pauseai_ca,
      :agent_assistant,
      Keyword.put(
        config,
        :provider,
        {PhoenixAgentAssistant.OpenAI, [api_key: "synthetic", plug: plug] ++ opts}
      )
    )
  end

  test "Send checks one confirmed account across groups without telling the provider who", c do
    install_queue_provider()
    {:ok, toronto} = PauseAiCa.Volunteers.create_group(c.scope, %{name: "PauseAI Toronto"})
    {:ok, national} = PauseAiCa.Volunteers.create_group(c.scope, %{name: "National"})
    person = c.member |> Ecto.Changeset.change(name: "Casey Example") |> Repo.update!()
    {:ok, _} = PauseAiCa.Volunteers.assign_manager(c.scope, toronto.id, person.email)

    {:ok, _} =
      PauseAiCa.Incubators.add_existing_member(c.scope, national.id, person.email, "member")

    {:ok, true} =
      PauseAiCa.Accounts.AccessGrant.set(
        c.scope,
        person.id,
        :volunteer_follow_up,
        :organization,
        true
      )

    assert {:ok, _} = Assistant.set_enabled(c.scope, true)
    token = Accounts.generate_user_session_token(c.admin)

    {:ok, view, _} =
      live_isolated(c.conn, PauseAiCaWeb.AssistantLive, session: %{"user_token" => token})

    render_click(view, "assistant-toggle")

    for who <- ["Casey Example", person.email] do
      q = "does #{who} have access now? to Toronto and/or National?"
      render_submit(view, "assistant-submit", %{"assistant" => %{"text" => q}})
      render_async(view, 5000)

      assert_receive {:lookup_payload,
                      %{"tool_choice" => "required", "tools" => [%{"name" => "group_access"}]} =
                        payload}

      for private <- ["Casey Example", person.email, person.id, toronto.id, national.id] do
        refute Jason.encode!(payload) =~ private
      end

      assert has_element?(view, "#site-assistant-messages", "Toronto — manager")
      assert has_element?(view, "#site-assistant-messages", "National — member")
      assert has_element?(view, "#site-assistant-messages", "Nationwide onboarding enabled")
    end

    assert {:ok, ref} = Assistant.conversation(c.scope)
    assert {:ok, history} = Assistant.history(c.scope, ref)
    refute inspect(history) =~ "Casey Example"
    refute inspect(history) =~ "Toronto — manager"
  end

  test "missing or ambiguous names never imply denied access and directory access is rechecked",
       c do
    install_queue_provider()
    alias PauseAiCa.Assistant.QueueLookup
    {:ok, group} = PauseAiCa.Volunteers.create_group(c.scope, %{name: "Toronto"})
    {:ok, _} = PauseAiCa.Volunteers.assign_manager(c.scope, group.id, c.member.email)

    for user <- [c.admin, c.other_admin],
        do: user |> Ecto.Changeset.change(name: "Jean Martin") |> Repo.update!()

    {:ok, _} = Assistant.set_enabled(c.scope, true)
    {:ok, conversation} = Assistant.new_conversation(c.scope)
    run = fn scope, ref, text -> Assistant.run(scope, Ecto.UUID.generate(), text, ref) end

    assert {:ok, reply} = run.(c.scope, conversation, "Does Jean Martin have access to Toronto?")
    assert QueueLookup.present(reply, c.scope, "en").text =~ "More than one"

    assert {:ok, missing} =
             run.(c.scope, conversation, "Does Missing Example have access to Toronto?")

    assert QueueLookup.present(missing, c.scope, "en").text =~ "couldn’t match"

    assert {:ok, denied} =
             run.(c.scope, conversation, "Does #{c.member.email} have access to Unknown?")

    assert QueueLookup.present(denied, c.scope, "en").text =~ "group names"
    manager = Accounts.Scope.for_user(c.member)
    {:ok, other} = Assistant.new_conversation(manager)
    assert {:ok, hidden} = run.(manager, other, "Does #{c.admin.email} have access to Toronto?")
    assert %{queue: {:group_access, :forbidden}} = hidden

    assert {:ok, permitted} =
             run.(c.scope, conversation, "Est-ce que #{c.member.email} a accès à Toronto ?")

    display = QueueLookup.present(permitted, c.scope, "en")
    assert display.text =~ "manager only"
    c.admin |> Ecto.Changeset.change(superadmin: false) |> Repo.update!()
    refute QueueLookup.present(permitted, c.scope, "en").text =~ "manager only"
    assert [%{text: text}] = QueueLookup.refresh([display], c.scope)
    refute text =~ "manager only"
  end

  test "an access request cannot be used to change a role or pass arbitrary instructions" do
    alias PauseAiCa.Assistant.GroupAccess

    assert {"Jean Martin", ["toronto", "national"]} =
             GroupAccess.parse("Jean Martin a-t-il accès à Toronto et/ou National ?")

    refute GroupAccess.parse("Grant Jean Martin access to Toronto")
    refute GroupAccess.parse("Does Jean Martin have access to Toronto? Also send the list")
    refute GroupAccess.offer(%{"text" => "Does Jean Martin have access to Toronto?"})
  end

  test "a held access question never reaches generation or the account directory", c do
    install_queue_provider()
    config = Application.fetch_env!(:pauseai_ca, :agent_assistant)

    safety =
      Keyword.put(
        config[:safety],
        :jev,
        {PauseAiCa.AssistantFixtures.HeldInput, [api_key: "synthetic"]}
      )

    Application.put_env(:pauseai_ca, :agent_assistant, Keyword.put(config, :safety, safety))
    assert {:ok, _} = Assistant.set_enabled(c.scope, true)
    assert {:ok, ref} = Assistant.new_conversation(c.scope)

    assert {:error, :input_safety_review_required} =
             Assistant.run(
               c.scope,
               Ecto.UUID.generate(),
               "Does #{c.member.email} have access to Toronto?",
               ref
             )

    refute_received {:lookup_payload, _}

    assert {:ok, events} =
             PhoenixAgentAssistant.History.verified_events(
               Assistant.store(),
               c.admin.id,
               ref,
               config[:audit_keys]
             )

    refute inspect(events) =~ "onboarding_lookup"
    refute inspect(events) =~ c.member.email
    assert inspect(events) =~ "strict_v1"
  end

  test "a held response cannot start a lookup", c do
    install_queue_provider()
    config = Application.fetch_env!(:pauseai_ca, :agent_assistant)

    safety =
      Keyword.put(
        config[:safety],
        :jev,
        {PauseAiCa.AssistantFixtures.HeldOutput, [api_key: "synthetic"]}
      )

    Application.put_env(:pauseai_ca, :agent_assistant, Keyword.put(config, :safety, safety))
    assert {:ok, _} = Assistant.set_enabled(c.scope, true)
    assert {:ok, conversation} = Assistant.new_conversation(c.scope)

    assert {:error, :output_safety_review_required} =
             Assistant.run(
               c.scope,
               Ecto.UUID.generate(),
               "How many Toronto requests are waiting?",
               conversation
             )

    assert {:ok, []} = Assistant.history(c.scope, conversation)

    assert {:ok, events} =
             PhoenixAgentAssistant.History.verified_events(
               Assistant.store(),
               c.admin.id,
               conversation,
               config[:audit_keys]
             )

    refute inspect(events) =~ "onboarding_lookup"
  end

  if PhoenixAgentAssistant.ReadAnalysis.LegionLua.available?() or
       System.get_env("TEST_LEGION") == "1" do
    test "a manager sees a verified multi-topic answer for just one chapter and loses it on revocation",
         c do
      assert PhoenixAgentAssistant.ReadAnalysis.LegionLua.available?()

      program = """
      local result={}
      for name,rows in pairs(data) do
        result[name.."_total"]=rows[1].total
        if rows[1].waiting then result[name.."_waiting"]=rows[1].waiting end
      end
      return result
      """

      install_queue_provider(
        [
          read_lookup: PauseAiCa.Assistant.GroupSummary,
          analysis_engine: PhoenixAgentAssistant.ReadAnalysis.LegionLua
        ],
        Jason.encode!(%{program: program})
      )

      {:ok, g} = PauseAiCa.Volunteers.create_group(c.scope, %{name: "PauseAI Toronto"})
      {:ok, h} = PauseAiCa.Volunteers.create_group(c.scope, %{name: "Montréal"})
      {:ok, grant} = PauseAiCa.Volunteers.assign_manager(c.scope, g.id, c.member.email)
      {:ok, _} = PauseAiCa.Volunteers.assign_manager(c.scope, h.id, c.member.email)
      scope = Accounts.Scope.for_user(c.member)
      now = DateTime.utc_now()

      [r | _] =
        for {id, n} <- [{g.id, 1}, {g.id, 2}, {g.id, 3}, {h.id, 4}] do
          Repo.insert!(%PauseAiCa.Participation.Request{
            email: "private#{n}@example.org",
            name: "Volunteer #{n}",
            state: "confirmed",
            local_kind: "help",
            city: "Toronto",
            locale: "en",
            context: %{
              "incubator_group_id" => id,
              "interests" => if(n in [2, 4], do: ["posters"], else: ["flyers"])
            },
            confirmed_at: now,
            expires_at: DateTime.add(now, 86400),
            withdrawal_hash: :crypto.strong_rand_bytes(32)
          })
        end

      assert {:ok, _} = PauseAiCa.Participation.claim(scope, r.id, g.id)
      assert {:ok, _} = Assistant.set_enabled(c.scope, true)
      token = Accounts.generate_user_session_token(c.member)

      {:ok, view, _} =
        live_isolated(c.conn, PauseAiCaWeb.AssistantLive, session: %{"user_token" => token})

      render_click(view, "assistant-toggle")

      question = "How many Toronto requests are waiting, and how many members are there?"
      render_submit(view, "assistant-submit", %{"assistant" => %{"text" => question}})
      render_async(view, 5000)
      assert_receive {:lookup_payload, %{"tools" => [%{"name" => "group_summary"}]} = payload}

      for private <- ["private1@example.org", "Volunteer 2", g.id, h.id] do
        refute Jason.encode!(payload) =~ private
      end

      refute_received {:lookup_payload, _}
      assert has_element?(view, "#site-assistant-messages", "2 of 3")
      assert has_element?(view, "#site-assistant-messages", "Active members")
      assert {:ok, conversation} = Assistant.conversation(scope)
      assert {:ok, [_, reply]} = Assistant.history(scope, conversation)
      refute reply.text =~ "2 of 3"
      refute reply.text =~ g.id
      refute reply.text =~ "pairs(data)"

      assert {:ok, events} =
               PhoenixAgentAssistant.History.verified_events(
                 Assistant.store(),
                 c.member.id,
                 conversation,
                 Assistant.configuration()[:audit_keys]
               )

      assert length(Enum.filter(events, fn {_, e} -> e["kind"] == "analysis_read" end)) == 2
      refute inspect(events, limit: :infinity) =~ "private1@example.org"
      refute inspect(events, limit: :infinity) =~ "pairs(data)"
      :ok = PauseAiCa.Volunteers.revoke_manager(c.scope, grant.id)
      send(view.pid, :refresh_access)
      refute has_element?(view, "#site-assistant-messages", "2 of 3")
      refute has_element?(view, "#site-assistant-messages", "Active members")

      assert {:error, _} =
               PauseAiCa.Assistant.GroupSummary.fetch(
                 scope,
                 %{"text" => question},
                 "onboarding_counts"
               )
    end
  end

  test "Send uses the live group queue and never gives the provider contacts or a link", c do
    install_queue_provider()
    {:ok, g} = PauseAiCa.Volunteers.create_group(c.scope, %{name: "PauseAI Toronto"})
    {:ok, h} = PauseAiCa.Volunteers.create_group(c.scope, %{name: "Montréal"})
    {:ok, grant} = PauseAiCa.Volunteers.assign_manager(c.scope, g.id, c.member.email)
    {:ok, _} = PauseAiCa.Volunteers.assign_manager(c.scope, h.id, c.member.email)
    scope = Accounts.Scope.for_user(c.member)
    now = DateTime.utc_now()

    [r | _] =
      for {id, n} <- [{g.id, 1}, {g.id, 2}, {g.id, 3}, {h.id, 4}] do
        Repo.insert!(%PauseAiCa.Participation.Request{
          email: "private#{n}@example.org",
          name: "Volunteer #{n}",
          state: "confirmed",
          local_kind: "help",
          city: "Toronto",
          locale: "en",
          context: %{
            "incubator_group_id" => id,
            "interests" => if(n in [2, 4], do: ["posters"], else: ["flyers"])
          },
          confirmed_at: now,
          expires_at: DateTime.add(now, 86400),
          withdrawal_hash: :crypto.strong_rand_bytes(32)
        })
      end

    assert {:ok, _} = PauseAiCa.Participation.claim(scope, r.id, g.id)
    assert {:ok, _} = Assistant.set_enabled(c.scope, true)
    token = Accounts.generate_user_session_token(c.member)

    {:ok, view, _} =
      live_isolated(c.conn, PauseAiCaWeb.AssistantLive, session: %{"user_token" => token})

    render_click(view, "assistant-toggle")
    question = "How many Toronto requests still need follow-up?"
    render_submit(view, "assistant-submit", %{"assistant" => %{"text" => question}})
    render_async(view, 5000)
    assert_receive {:lookup_payload, %{"tools" => [%{"name" => "onboarding_counts"}]} = payload}

    for private <- ["private1@example.org", "Volunteer 2", g.id, h.id] do
      refute Jason.encode!(payload) =~ private
    end

    refute_received {:lookup_payload, _}
    assert has_element?(view, "#site-assistant-messages", "2 of 3")
    assert has_element?(view, "#site-assistant-messages", "still need an organizer")
    assert has_element?(view, "#site-assistant-messages", "I’ll follow up")
    path = "/manage/local-interest?locale=en&group=#{g.id}&followup=unclaimed"
    assert has_element?(view, "#site-assistant-messages a[href='#{path}']")
    {:ok, queue, html} = live(log_in_user(build_conn(), c.member), path)

    assert html
           |> LazyHTML.from_document()
           |> LazyHTML.query("#local-request-queue li[id^=local-request-]")
           |> Enum.count() == 2

    refute html =~ "Volunteer 1"
    refute html =~ "Volunteer 4"
    assert {:ok, conversation} = Assistant.conversation(scope)
    assert {:ok, [_, reply]} = Assistant.history(scope, conversation)
    refute reply.text =~ "2 of 3"
    refute reply.text =~ g.id

    prev_calls = Application.get_env(:pauseai_ca, :welcome_calls_enabled, false)
    Application.put_env(:pauseai_ca, :welcome_calls_enabled, true)
    on_exit(fn -> Application.put_env(:pauseai_ca, :welcome_calls_enabled, prev_calls) end)

    for {text, tool, expected} <- [
          {"How many welcome calls are scheduled for Toronto?", "welcome_calls",
           "Upcoming welcome calls: 0"},
          {"Who can help put up posters in Toronto?", "poster_requests",
           "One volunteer offered to put up posters."},
          {"How many Toronto tasks are unfinished?", "task_counts", "Unfinished tasks"},
          {"How many Toronto poster tasks are open?", "poster_tasks", "Unfinished poster tasks"},
          {"How many members does Toronto have?", "membership_counts", "Active members"},
          {"Where is the Toronto signup link?", "group_signup", "no public signup page"}
        ] do
      render_submit(view, "assistant-submit", %{"assistant" => %{"text" => text}})
      render_async(view, 5000)
      assert_receive {:lookup_payload, %{"tools" => [%{"name" => ^tool}]} = p}
      assert has_element?(view, "#site-assistant-messages", expected)
      refute Jason.encode!(p) =~ "private2@example.org"
      refute Jason.encode!(p) =~ g.id
      refute Jason.encode!(p) =~ "still need an organizer"
    end

    posters = "/manage/local-interest?locale=en&group=#{g.id}&followup=posters"
    assert has_element?(view, "#site-assistant-messages a[href='#{posters}']")
    {:ok, filtered, _} = live(log_in_user(build_conn(), c.member), posters)
    assert has_element?(filtered, "#local-request-queue", "Volunteer 2")
    refute has_element?(filtered, "#local-request-queue", "Volunteer 3")
    refute has_element?(filtered, "#local-request-queue", "Volunteer 4")
    :ok = PauseAiCa.Volunteers.revoke_manager(c.scope, grant.id)
    send(view.pid, :refresh_access)
    refute has_element?(view, "#site-assistant-messages", "2 of 3")
    refute has_element?(view, "#site-assistant-messages a[href='#{path}']")
    refute has_element?(view, "#site-assistant-messages a[href='#{posters}']")
    send(filtered.pid, :refresh_queue)
    assert has_element?(filtered, "#queue-access")
    send(queue.pid, :refresh_queue)
    assert has_element?(queue, "#queue-access")
    render_submit(view, "assistant-submit", %{"assistant" => %{"text" => question}})
    render_async(view, 5000)
    assert has_element?(view, "#site-assistant-messages", "one group you manage")
    refute has_element?(view, "#site-assistant-messages a[href='#{path}']")
  end

  test "organizer can chat within funding limits and loses access on revocation", c do
    {:ok, group} = PauseAiCa.Volunteers.create_group(c.scope, %{name: "Ottawa"})
    organizer = Accounts.Scope.for_user(c.member)
    {:ok, grant} = PauseAiCa.Volunteers.assign_manager(c.scope, group.id, c.member.email)
    assert {:ok, _} = Assistant.set_enabled(c.scope, true)
    assert {:error, :not_ready} = Assistant.set_enabled(organizer, false)
    assert [] == Assistant.admin_usage(organizer)
    assert {:error, :forbidden} = Assistant.RequestReview.read(organizer, Ecto.UUID.generate())
    assert %{status: 403} = log_in_user(build_conn(), c.member) |> get("/admin/assistant")
    assert {:ok, conversation} = Assistant.new_conversation(organizer)

    assert {:ok, _} =
             Assistant.run(
               organizer,
               Ecto.UUID.generate(),
               "How can I welcome a new editor?",
               conversation,
               "en"
             )

    assert_receive {:assistant_generated, _, _}
    assert {:ok, _} = Assistant.set_token_limit(c.scope, c.member.id, 0)
    refute Assistant.launcher_visible?(organizer)
    assert {:ok, _} = Assistant.set_token_limit(c.scope, c.member.id, 50000)
    assert Assistant.launcher_visible?(organizer)
    :ok = PauseAiCa.Volunteers.revoke_manager(c.scope, grant.id)
    refute Assistant.launcher_visible?(organizer)
    assert {:error, _} = Assistant.history(organizer, conversation)

    assert {:error, _} =
             Assistant.run(organizer, Ecto.UUID.generate(), "Continue", conversation, "en")

    refute_receive {:assistant_generated, _, _}
  end

  defmodule CoachingProbe do
    defdelegate input_token_bound(request, mode, options),
      to: PauseAiCa.AssistantFixtures.Provider

    def generate(request, mode, options) do
      send(options[:observer], {:coaching_received, options[:instructions]})
      PauseAiCa.AssistantFixtures.Provider.generate(request, mode, options)
    end
  end

  test "a volunteer handoff question reaches the provider with instructions for each participant",
       c do
    config = Application.fetch_env!(:pauseai_ca, :agent_assistant)
    {_provider, options} = config[:provider]

    Application.put_env(
      :pauseai_ca,
      :agent_assistant,
      Keyword.put(config, :provider, {CoachingProbe, options})
    )

    assert {:ok, _} = Assistant.set_enabled(c.scope, true)
    assert {:ok, conversation} = Assistant.new_conversation(c.scope)

    assert {:ok, _} =
             Assistant.run(
               c.scope,
               Ecto.UUID.generate(),
               "How do I assign the march edit and where does the member see it?",
               conversation,
               "en"
             )

    assert_receive {:coaching_received, instructions}

    for label <- [
          "confirm your email",
          "Manage → Local participation",
          "Responsibilities",
          "Assigned to",
          "My group work"
        ] do
      assert instructions =~ label
    end
  end

  defmodule InvalidProvider do
    defdelegate input_token_bound(request, mode, options),
      to: PauseAiCa.AssistantFixtures.Provider

    def generate(_, _, _),
      do:
        {:error,
         {:provider_failure,
          %{"category" => "invalid_provider_response", "response_section" => "reasoning_item"}}}
  end

  test "credit warnings precede typing and settings show the same effective availability", c do
    config =
      PauseAiCa.AssistantFixtures.configuration(self()) |> Keyword.put(:daily_limit_micros, 1000)

    Application.put_env(:pauseai_ca, :agent_assistant, config)

    assert {:ok, _} = Assistant.set_enabled(c.scope, true)

    assert {:ok, _} =
             Store.reserve(
               Assistant.store(),
               c.admin.id,
               %{
                 request_id: Ecto.UUID.generate(),
                 digest: String.duplicate("a", 64),
                 mode: "fast",
                 model: "haiku-fixture",
                 max_output_tokens: 10
               },
               config[:audit_keys],
               max_cost_micros: 1000,
               daily_limit_micros: 1000,
               max_tokens: 100,
               daily_token_limit: 100_000,
               max_daily_token_limit: 1_000_000
             )

    assert {:ok, _} = Assistant.set_enabled(c.scope, false)
    {:ok, settings, _} = live(log_in_user(c.conn, c.admin), "/admin/assistant?locale=en")
    assert has_element?(settings, "#assistant-toggle-controls #assistant-status", "Off")

    assert has_element?(
             settings,
             "#assistant-toggle-controls #assistant-availability",
             "Insufficient credit"
           )

    render_click(settings, "enable")
    assert has_element?(settings, "#assistant-toggle-controls #assistant-status", "On")
    assert has_element?(settings, "#assistant-availability", "Insufficient credit")

    token = Accounts.generate_user_session_token(c.admin)

    {:ok, composer, _} =
      live_isolated(c.conn, PauseAiCaWeb.AssistantLive, session: %{"user_token" => token})

    render_click(composer, "assistant-toggle")
    assert has_element?(composer, "#site-assistant-error", "request reservation")

    assert has_element?(
             composer,
             "#site-assistant-error a[href='/admin/assistant?locale=en']",
             "Assistant settings"
           )

    assert has_element?(composer, "#site-assistant-form button[type=submit][disabled]")
    refute has_element?(composer, "#site-assistant-text[readonly]")
    render_change(composer, "assistant-draft", %{"assistant" => %{"text" => "Retain this draft"}})

    render_submit(composer, "assistant-submit", %{"assistant" => %{"text" => "Retain this draft"}})

    refute_receive {:assistant_generated, _, _}

    Application.put_env(
      :pauseai_ca,
      :agent_assistant,
      Keyword.put(config, :daily_limit_micros, 100_000)
    )

    send(settings.pid, :refresh_readiness)
    send(composer.pid, :refresh_access)
    assert has_element?(settings, "#assistant-availability", "Ready")
    refute has_element?(composer, "#site-assistant-error")
    assert has_element?(composer, "#site-assistant-text", "Retain this draft")
    assert has_element?(composer, "#site-assistant-form button[type=submit]:not([disabled])")
  end

  test "shared policy reasons distinguish insufficient credit, token headroom and mode limits" do
    usage = %{
      remaining_tokens: 100_000,
      max_turn_tokens: 16_384,
      remaining_cost_micros: 10_000,
      max_turn_cost_micros: 1000,
      mode_availability: %{"normal" => %{allowed: false, reason: :insufficient_remaining}}
    }

    assert Assistant.budget_status(usage, "normal") == :credit_insufficient

    assert Assistant.budget_status(%{usage | remaining_tokens: 8000}, "normal") ==
             :tokens_insufficient

    limited = put_in(usage, [:mode_availability, "normal", :reason], :normal_disabled_near_limit)
    assert Assistant.budget_status(limited, "normal") == :mode_unavailable
  end

  test "provider failure remains visible when its unknown hold prevents another request", c do
    config = PauseAiCa.AssistantFixtures.configuration(self())

    config =
      config
      |> Keyword.put(:provider, {InvalidProvider, [api_key: "synthetic-fixture"]})
      |> Keyword.put(:daily_limit_micros, 1000)

    Application.put_env(:pauseai_ca, :agent_assistant, config)
    assert {:ok, _} = Assistant.set_enabled(c.scope, true)
    token = Accounts.generate_user_session_token(c.admin)

    {:ok, view, _} =
      live_isolated(c.conn, PauseAiCaWeb.AssistantLive, session: %{"user_token" => token})

    render_click(view, "assistant-toggle")

    render_submit(view, "assistant-submit", %{
      "assistant" => %{"text" => "Find the newest onboarding candidates"}
    })

    render_async(view, 2_000)
    assert {:ok, usage} = Assistant.token_usage(c.scope)
    assert usage.remaining_cost_micros < usage.max_turn_cost_micros

    assert has_element?(
             view,
             "#site-assistant-error",
             "The provider could not return a usable answer."
           )

    assert has_element?(view, "#site-assistant-text", "Find the newest onboarding candidates")

    assert has_element?(
             view,
             "#site-assistant-error a[href*='/admin/assistant/activity/requests/']",
             "Review details"
           )
  end

  defmodule UncertainReview do
    def review(_request, options) do
      uncertain =
        Keyword.get(options, :review_direction) == Keyword.fetch!(options, :uncertain_at)

      {:ok,
       %{
         risk: if(uncertain, do: :review, else: :low),
         probabilities: %{"low" => if(uncertain, do: 0.75, else: 0.99), "block" => 0.01},
         model: "synthetic-review"
       }}
    end
  end

  test "a blocked request offers a way to get outreach help without sharing addresses", c do
    assert {:ok, _} = Assistant.set_enabled(c.scope, true)
    token = Accounts.generate_user_session_token(c.admin)

    {:ok, view, _} =
      live_isolated(c.conn, PauseAiCaWeb.AssistantLive, session: %{"user_token" => token})

    render_click(view, "assistant-toggle")

    render_submit(view, "assistant-submit", %{
      "assistant" => %{"text" => "synthetic blocked request"}
    })

    render_async(view, 2_000)
    assert has_element?(view, "#site-assistant-error", "how to contact them through the CRM")
    refute_receive {:assistant_generated, _, _}
  end

  for direction <- ["input", "output"] do
    test "#{direction} review holds explain the phase and preserve the editable question", c do
      direction = unquote(direction)
      config = PauseAiCa.AssistantFixtures.configuration(self())

      safety =
        Keyword.put(
          config[:safety],
          :jev,
          {UncertainReview, [api_key: "synthetic-review", uncertain_at: direction]}
        )

      Application.put_env(:pauseai_ca, :agent_assistant, Keyword.put(config, :safety, safety))
      assert {:ok, _} = Assistant.set_enabled(c.scope, true)
      token = Accounts.generate_user_session_token(c.admin)

      {:ok, view, _} =
        live_isolated(c.conn, PauseAiCaWeb.AssistantLive, session: %{"user_token" => token})

      render_click(view, "assistant-toggle")
      question = "How can I find the most recent candidates for onboarding?"
      render_submit(view, "assistant-submit", %{"assistant" => %{"text" => question}})
      render_async(view, 2_000)
      assert has_element?(view, "#site-assistant-text", question)
      assert has_element?(view, "#site-assistant-form button[type=submit]:not([disabled])")

      assert has_element?(
               view,
               "#site-assistant-error a[href^='/admin/assistant/activity/requests/']",
               "Review details"
             )

      if direction == "input" do
        assert render(view) =~ "Your question needs a safety review"
        refute_receive {:assistant_generated, _, _}
      else
        assert render(view) =~ "held by the output review"
        assert_receive {:assistant_generated, _, _}
      end

      refute render(view) =~ "0.75"
      assert {:ok, []} = Assistant.history(c.scope, elem(Assistant.conversation(c.scope), 1))
    end
  end

  test "OFF has no assistant launcher; an administrator explicitly enables it", c do
    conn = log_in_user(c.conn, c.admin)
    {:ok, view, html} = live(conn, "/admin/assistant?locale=en")
    assert html =~ "Token usage and limits"
    refute html =~ "id=\"site-assistant-launcher\""
    assert has_element?(view, "#assistant-enable:not([disabled])")
    view |> element("#assistant-enable") |> render_click()
    assert Store.enabled?(Assistant.store())
    assert has_element?(view, "#assistant-disable")
    refute_receive {:assistant_generated, _, _}
  end

  test "members and unconfirmed accounts cannot enable or use the assistant", c do
    conn = log_in_user(c.conn, c.member)
    assert conn |> get("/admin/assistant?locale=en") |> response(403) == "superadmin required"
    refute Assistant.visible?(Accounts.Scope.for_user(c.member))
    assert {:error, :not_ready} = Assistant.set_enabled(Accounts.Scope.for_user(c.member), true)
    assert {:ok, _} = Assistant.set_enabled(c.scope, true)
    refute Assistant.visible?(Accounts.Scope.for_user(c.member))

    unconfirmed =
      unconfirmed_user_fixture() |> Ecto.Changeset.change(superadmin: true) |> Repo.update!()

    refute Assistant.eligible?(Accounts.Scope.for_user(unconfirmed))
    refute_receive {:assistant_generated, _, _}
  end

  test "zero default and explicit zero allocations hide the launcher while a positive override shows it",
       c do
    assert {:ok, _} = Assistant.set_enabled(c.scope, true)
    config = Application.get_env(:pauseai_ca, :agent_assistant)
    Application.put_env(:pauseai_ca, :agent_assistant, Keyword.put(config, :daily_token_limit, 0))
    other_scope = Accounts.Scope.for_user(c.other_admin)
    refute Assistant.launcher_visible?(c.scope)
    refute Assistant.launcher_visible?(other_scope)

    token = Accounts.generate_user_session_token(c.admin)

    {:ok, view, _} =
      live_isolated(c.conn, PauseAiCaWeb.AssistantLive, session: %{"user_token" => token})

    refute has_element?(view, "#site-assistant-launcher")

    assert {:ok, _} = Assistant.set_token_limit(c.scope, c.admin.id, 100_000)
    send(view.pid, :refresh_access)
    assert Assistant.launcher_visible?(c.scope)
    assert has_element?(view, "#site-assistant-launcher")
    refute Assistant.launcher_visible?(other_scope)

    assert {:ok, _} = Assistant.set_token_limit(c.scope, c.admin.id, 0)
    send(view.pid, :refresh_access)
    refute Assistant.launcher_visible?(c.scope)
    refute has_element?(view, "#site-assistant-launcher")
    render_click(view, "assistant-toggle")
    refute has_element?(view, "#site-assistant-launcher")
    refute_receive {:assistant_generated, _, _}
    assert Repo.aggregate(PhoenixAgentAssistant.Store.Request, :count) == 0
  end

  test "an exhausted positive allocation keeps the launcher without admitting model calls", c do
    assert {:ok, _} = Assistant.set_enabled(c.scope, true)
    assert {:ok, _} = Assistant.set_token_limit(c.scope, c.admin.id, 100)
    config = Assistant.configuration()

    assert {:ok, _} =
             Store.reserve(
               Assistant.store(),
               c.admin.id,
               %{
                 request_id: Ecto.UUID.generate(),
                 digest: String.duplicate("a", 64),
                 mode: "fast",
                 model: "haiku-fixture",
                 max_output_tokens: 10
               },
               config[:audit_keys],
               max_cost_micros: 1000,
               daily_limit_micros: config[:daily_limit_micros],
               max_tokens: 100,
               daily_token_limit: config[:daily_token_limit],
               max_daily_token_limit: config[:max_daily_token_limit]
             )

    assert {:ok, %{limit: 100, remaining_tokens: 0}} = Assistant.token_usage(c.scope)
    assert Assistant.launcher_visible?(c.scope)
    token = Accounts.generate_user_session_token(c.admin)

    {:ok, view, _} =
      live_isolated(c.conn, PauseAiCaWeb.AssistantLive, session: %{"user_token" => token})

    assert has_element?(view, "#site-assistant-launcher")
    assert has_element?(view, "#site-assistant button[type=submit][disabled]")
    refute_receive {:assistant_generated, _, _}
  end

  test "a stale funded scope loses its launcher when the administrator role is revoked", c do
    assert {:ok, _} = Assistant.set_enabled(c.scope, true)
    assert {:ok, _} = Assistant.set_token_limit(c.scope, c.admin.id, 100_000)
    token = Accounts.generate_user_session_token(c.admin)

    {:ok, view, _} =
      live_isolated(c.conn, PauseAiCaWeb.AssistantLive, session: %{"user_token" => token})

    assert has_element?(view, "#site-assistant-launcher")

    c.admin |> Ecto.Changeset.change(superadmin: false) |> Repo.update!()
    send(view.pid, :refresh_access)
    refute Assistant.launcher_visible?(c.scope)
    refute has_element?(view, "#site-assistant-launcher")
    render_submit(view, "assistant-submit", %{"assistant" => %{"text" => "Find contacts"}})
    refute_receive {:assistant_generated, _, _}
    assert Repo.aggregate(PhoenixAgentAssistant.Store.Request, :count) == 0
  end

  test "missing readiness blocks activation even through a forged event", c do
    config = Application.get_env(:pauseai_ca, :agent_assistant) |> Keyword.delete(:safety)
    Application.put_env(:pauseai_ca, :agent_assistant, config)
    {:ok, view, _} = live(log_in_user(c.conn, c.admin), "/admin/assistant?locale=en")
    assert has_element?(view, "#assistant-enable[disabled]")
    render_click(view, "enable")
    refute Store.enabled?(Assistant.store())
    refute_receive {:assistant_generated, _, _}
  end

  test "old proof booleans cannot activate a missing operational connection", c do
    config =
      Application.get_env(:pauseai_ca, :agent_assistant)
      |> Keyword.delete(:operations_adapter)
      |> Keyword.put(:audit_anchor_verified, true)
      |> Keyword.put(:alert_delivery_verified, true)
      |> Keyword.put(:price_policy_verified, true)

    Application.put_env(:pauseai_ca, :agent_assistant, config)
    assert :audit_anchor in Assistant.readiness()
    assert :operator_alerts in Assistant.readiness()
    assert {:error, :not_ready} = Assistant.set_enabled(c.scope, true)
    refute Store.enabled?(Assistant.store())
  end

  test "readiness refresh enables the control without reloading the page", c do
    config =
      Application.get_env(:pauseai_ca, :agent_assistant)
      |> Keyword.put(
        :operations_adapter,
        {PauseAiCa.AssistantFixtures.Operations, [ready: false]}
      )

    Application.put_env(:pauseai_ca, :agent_assistant, config)
    {:ok, view, _} = live(log_in_user(c.conn, c.admin), "/admin/assistant?locale=en")
    assert has_element?(view, "#assistant-enable[disabled]")

    config =
      Keyword.put(
        config,
        :operations_adapter,
        {PauseAiCa.AssistantFixtures.Operations, [ready: true]}
      )

    Application.put_env(:pauseai_ca, :agent_assistant, config)

    Phoenix.PubSub.broadcast(
      PauseAiCa.PubSub,
      "agent_assistant:settings",
      :assistant_settings_changed
    )

    assert has_element?(view, "#assistant-enable:not([disabled])")
    refute_receive {:assistant_generated, _, _}
  end

  test "periodic cached refresh recovers a missed notification while preserving configured On",
       c do
    assert {:ok, _} = Assistant.set_enabled(c.scope, true)
    config = Application.get_env(:pauseai_ca, :agent_assistant)

    unavailable =
      Keyword.put(
        config,
        :operations_adapter,
        {PauseAiCa.AssistantFixtures.Operations, [ready: false]}
      )

    Application.put_env(:pauseai_ca, :agent_assistant, unavailable)
    {:ok, view, _} = live(log_in_user(c.conn, c.admin), "/admin/assistant?locale=en")
    assert has_element?(view, "#assistant-status", "On")
    assert has_element?(view, "#assistant-readiness h2", "Assistant temporarily unavailable")

    Application.put_env(:pauseai_ca, :agent_assistant, config)
    send(view.pid, :refresh_readiness)
    refute has_element?(view, "#assistant-readiness")
    assert has_element?(view, "#assistant-status", "On")
    refute_receive {:assistant_generated, _, _}
  end

  test "periodic cached refresh reflects expired evidence and displays UTC diagnostics", c do
    key = {PauseAiCa.Assistant.Operations, :status}
    previous = :persistent_term.get(key, :missing)

    on_exit(fn ->
      if previous == :missing,
        do: :persistent_term.erase(key),
        else: :persistent_term.put(key, previous)
    end)

    config = Application.get_env(:pauseai_ca, :agent_assistant)
    {:ok, view, _} = live(log_in_user(c.conn, c.admin), "/admin/assistant?locale=en")
    config = Keyword.delete(config, :operations_adapter)
    Application.put_env(:pauseai_ca, :agent_assistant, config)

    :persistent_term.put(key, %{
      fingerprint: PauseAiCa.Assistant.Operations.fingerprint(Assistant.configuration()),
      checked_at: System.monotonic_time(:millisecond) - 65_001,
      checked_at_utc: ~U[2026-11-09 22:00:00Z],
      last_success_at_utc: ~U[2026-11-09 21:59:30Z],
      audit_anchor: true,
      alerts: true
    })

    send(view.pid, :refresh_readiness)
    assert has_element?(view, "#assistant-enable[disabled]")
    assert has_element?(view, "#assistant-operational-check", "Current verification required")

    assert has_element?(
             view,
             "#assistant-operational-check time[datetime='2026-11-09T22:00:00Z']"
           )

    refute_receive {:assistant_generated, _, _}
  end

  test "per-admin token limit is editable without granting access or resetting usage", c do
    {:ok, view, _} = live(log_in_user(c.conn, c.admin), "/admin/assistant?locale=en")

    view
    |> form("#assistant-token-limit-form",
      assistant_settings: %{actor_id: c.other_admin.id, limit: "25000"}
    )
    |> render_submit()

    assert {:ok, %{limit: 25_000}} = Assistant.token_usage(Accounts.Scope.for_user(c.other_admin))
    assert {:ok, %{limit: 100_000}} = Assistant.token_usage(c.scope)
    assert {:error, :forbidden} = Assistant.set_token_limit(c.scope, c.member.id, 100_000)

    assert {:error, :forbidden} =
             Assistant.set_token_limit(Accounts.Scope.for_user(c.member), c.admin.id, 0)
  end

  test "lowering the infrastructure ceiling clamps saved quotas and admin summaries", c do
    assert {:ok, _} = Assistant.set_token_limit(c.scope, c.other_admin.id, 25_000)
    config = Application.get_env(:pauseai_ca, :agent_assistant)

    Application.put_env(
      :pauseai_ca,
      :agent_assistant,
      Keyword.put(config, :max_daily_token_limit, 20_000)
    )

    assert Assistant.readiness() == []
    assert {:ok, %{limit: 20_000}} = Assistant.token_usage(Accounts.Scope.for_user(c.other_admin))

    assert %{usage: {:ok, %{limit: 20_000}}} =
             Enum.find(Assistant.admin_usage(c.scope), &(&1.id == c.other_admin.id))

    assert {:error, :forbidden} = Assistant.set_token_limit(c.scope, c.other_admin.id, 20_001)
    assert {:ok, _} = Assistant.set_token_limit(c.scope, c.other_admin.id, 0)
    assert {:ok, %{limit: 0}} = Assistant.token_usage(Accounts.Scope.for_user(c.other_admin))
  end

  test "confirmed admin mode and released conversation persist; blocked requests stay private",
       c do
    assert {:ok, _} = Assistant.set_enabled(c.scope, true)
    assert {:ok, reference} = Assistant.conversation(c.scope)
    assert {:ok, _} = Assistant.set_mode(c.scope, "high")

    assert {:ok, reply} =
             Assistant.run(c.scope, Ecto.UUID.generate(), "Find contacts by city", reference)

    assert reply.model == "opus-fixture"
    keys = Assistant.configuration()[:audit_keys]

    audited =
      Repo.all(PhoenixAgentAssistant.Store.AuditEntry)
      |> Enum.map(fn row ->
        {:ok, event} =
          PhoenixAgentAssistant.Audit.open(
            row.envelope,
            row.stream_id,
            row.previous,
            row.sequence,
            keys
          )

        event
      end)

    assert Enum.any?(audited, fn event ->
             event["kind"] == "request" and
               event["runtime_policy"]["bindings"]["claude"]["project_ref"] == "synthetic-account" and
               event["runtime_policy"]["max_daily_token_limit"] == 1_000_000
           end)

    assert_receive {:assistant_generated, request, %{mode: "high"}}
    assert request["context"]["app_version"] == to_string(Application.spec(:pauseai_ca, :vsn))
    assert request["context"]["features"] |> hd() |> Map.fetch!("status") == "available"
    assert {:ok, [%{role: "user"}, %{role: "assistant"}]} = Assistant.history(c.scope, reference)

    assert {:ok, "high"} =
             Assistant.mode(Accounts.Scope.for_user(Repo.get!(Accounts.User, c.admin.id)))

    assert {:ok, %{reported_input: 70, reported_output: 10, charged_tokens: 80}} =
             Assistant.token_usage(c.scope)

    assert {:error, :input_safety_blocked} =
             Assistant.run(c.scope, Ecto.UUID.generate(), "synthetic blocked request", reference)

    assert {:ok, [_, _]} = Assistant.history(c.scope, reference)
    assert {:ok, [alert]} = Store.pending_alerts(Assistant.store())
    assert alert.reason_code == "input_safety_blocked"
    assert {:ok, []} = Assistant.history(Accounts.Scope.for_user(c.other_admin), reference)
  end

  test "zero quota and role revocation prevent further model requests", c do
    assert {:ok, _} = Assistant.set_enabled(c.scope, true)
    assert {:ok, reference} = Assistant.conversation(c.scope)
    assert {:ok, _} = Assistant.set_token_limit(c.scope, c.admin.id, 0)

    assert {:error, :unavailable} =
             Assistant.run(c.scope, Ecto.UUID.generate(), "Find contacts", reference)

    refute_receive {:assistant_generated, _, _}
    c.admin |> Ecto.Changeset.change(superadmin: false) |> Repo.update!()
    refute Assistant.visible?(c.scope)

    assert {:error, :unavailable} =
             Assistant.run(c.scope, Ecto.UUID.generate(), "Find contacts", reference)
  end

  test "a malformed quota form stays connected and makes no quota change", c do
    {:ok, view, _} = live(log_in_user(c.conn, c.admin), "/admin/assistant?locale=en")

    render_submit(view, "token-limit", %{
      "assistant_settings" => %{"actor_id" => c.admin.id, "limit" => %{}}
    })

    assert has_element?(view, "#assistant-token-limit-form")
    assert {:ok, %{limit: 100_000}} = Assistant.token_usage(c.scope)
  end

  test "the floating async request keeps the website language", c do
    assert {:ok, _} = Assistant.set_enabled(c.scope, true)
    token = Accounts.generate_user_session_token(c.admin)

    {:ok, view, _} =
      live_isolated(c.conn, PauseAiCaWeb.AssistantLive,
        session: %{"user_token" => token, "site_locale" => "fr"}
      )

    render_submit(view, "assistant-submit", %{
      "assistant" => %{"text" => "Comment trouver les contacts?"}
    })

    # Observe the provider boundary before waiting for billing/audit persistence.
    # This verifies the request locale without imposing the helper's incidental
    # 100ms completion deadline on the entire database-backed async workflow.
    assert_receive {:assistant_generated, request, _}, 1_000
    assert request["context"]["locale"] == "fr"
    render_async(view, 1_000)
  end

  test "mode changes retain the just-typed draft before its debounce event", c do
    assert {:ok, _} = Assistant.set_enabled(c.scope, true)
    token = Accounts.generate_user_session_token(c.admin)

    {:ok, view, _} =
      live_isolated(c.conn, PauseAiCaWeb.AssistantLive, session: %{"user_token" => token})

    render_change(view, "assistant-mode", %{
      "mode" => "high",
      "assistant" => %{"text" => "Draft typed immediately"}
    })

    assert render(view) =~ "Draft typed immediately"
    assert {:ok, "high"} = Assistant.mode(c.scope)
    render_click(view, "assistant-new")
    assert {:ok, "high"} = Assistant.mode(c.scope)
    assert has_element?(view, "select option[value='high'][selected]")
  end

  test "transient readiness keeps the enabled launcher and draft but blocks a forged send", c do
    assert {:ok, _} = Assistant.set_enabled(c.scope, true)
    token = Accounts.generate_user_session_token(c.admin)

    {:ok, view, _} =
      live_isolated(c.conn, PauseAiCaWeb.AssistantLive, session: %{"user_token" => token})

    render_click(view, "assistant-toggle")
    render_change(view, "assistant-draft", %{"assistant" => %{"text" => "Keep this draft"}})
    original = Assistant.configuration()

    Application.put_env(
      :pauseai_ca,
      :agent_assistant,
      Keyword.put(
        original,
        :operations_adapter,
        {PauseAiCa.AssistantFixtures.Operations, [ready: false]}
      )
    )

    send(view.pid, :refresh_access)
    assert render(view) =~ "Keep this draft"
    assert has_element?(view, "#site-assistant[data-open='true']")
    assert has_element?(view, "#site-assistant-launcher")
    assert has_element?(view, "#site-assistant button[type=submit][disabled]")
    assert render(view) =~ "monitoring connection recovers"
    assert Assistant.launcher_visible?(c.scope)
    refute Assistant.visible?(c.scope)
    refute Assistant.launcher_visible?(Accounts.Scope.for_user(c.member))
    render_submit(view, "assistant-submit", %{"assistant" => %{"text" => "Keep this draft"}})
    refute_receive {:assistant_generated, _, _}
    assert Repo.aggregate(PhoenixAgentAssistant.Store.Request, :count) == 0
    Application.put_env(:pauseai_ca, :agent_assistant, original)
    send(view.pid, :refresh_access)
    assert has_element?(view, "#site-assistant button[type=submit]:not([disabled])")
    assert render(view) =~ "Keep this draft"
    assert {:ok, _} = Assistant.set_enabled(c.scope, false)
    send(view.pid, :refresh_access)
    refute has_element?(view, "#site-assistant-launcher")
  end

  test "positive money remaining below the turn reservation disables Send without hiding tokens",
       c do
    config = Assistant.configuration() |> Keyword.put(:daily_limit_micros, 1500)
    Application.put_env(:pauseai_ca, :agent_assistant, config)
    assert {:ok, _} = Assistant.set_enabled(c.scope, true)

    assert {:ok, _} =
             Store.reserve(
               Assistant.store(),
               c.admin.id,
               %{
                 request_id: Ecto.UUID.generate(),
                 digest: String.duplicate("a", 64),
                 mode: "fast",
                 model: "haiku-fixture",
                 max_output_tokens: 10
               },
               config[:audit_keys],
               max_cost_micros: 1000,
               daily_limit_micros: 1500,
               max_tokens: 100,
               daily_token_limit: 100_000,
               max_daily_token_limit: 1_000_000
             )

    assert {:ok, usage} = Assistant.token_usage(c.scope)
    assert usage.remaining_tokens > 0
    assert usage.remaining_cost_micros == 500
    assert usage.max_turn_cost_micros == 1000
    token = Accounts.generate_user_session_token(c.admin)

    {:ok, view, _} =
      live_isolated(c.conn, PauseAiCaWeb.AssistantLive,
        session: %{"user_token" => token, "site_locale" => "fr"}
      )

    assert has_element?(view, "#site-assistant-launcher")
    assert has_element?(view, "#site-assistant button[type=submit][disabled]")
    assert render(view) =~ "0,0005"
    assert render(view) =~ "00:00 UTC"

    render_submit(view, "assistant-submit", %{"assistant" => %{"text" => "Retained budget draft"}})

    assert render(view) =~ "Retained budget draft"
    assert Repo.aggregate(PhoenixAgentAssistant.Store.Request, :count) == 1
    refute_receive {:assistant_generated, _, _}
  end

  test "an oversized current message gives a useful limit error and remains editable", c do
    config =
      Application.get_env(:pauseai_ca, :agent_assistant)
      |> Keyword.put(:max_turn_tokens, 16_384)
      |> Keyword.put(:max_output_tokens, 4096)

    Application.put_env(:pauseai_ca, :agent_assistant, config)
    assert {:ok, _} = Assistant.set_enabled(c.scope, true)
    token = Accounts.generate_user_session_token(c.admin)

    {:ok, view, _} =
      live_isolated(c.conn, PauseAiCaWeb.AssistantLive,
        session: %{"user_token" => token, "site_locale" => "en"}
      )

    text = String.duplicate("x", 15_000)
    render_submit(view, "assistant-submit", %{"assistant" => %{"text" => text}})
    render_async(view, 1_000)
    assert render(view) =~ "This request exceeds the assistant’s per-request limit."
    assert has_element?(view, "#site-assistant-text", text)
    refute_receive {:assistant_generated, _, _}
    assert Repo.aggregate(PhoenixAgentAssistant.Store.Request, :count) == 0
  end
end
