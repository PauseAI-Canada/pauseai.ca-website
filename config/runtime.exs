import Config

intake_token =
  case System.get_env("PAUSEAI_CRM_INTAKE_TOKEN_FILE") do
    nil -> System.get_env("PAUSEAI_CRM_INTAKE_TOKEN")
    path -> path |> File.read!() |> String.trim()
  end

config :pauseai_ca, :crm_intake_token, intake_token

# Public Stripe Payment Links for PauseAI Canada's own account. No secret key is used.
config :pauseai_ca, :stripe_donations,
  once: System.get_env("PAUSEAI_STRIPE_ONCE_URL"),
  monthly:
    Enum.map([5, 10, 25, 50, 100, 250], fn cad ->
      {cad, System.get_env("PAUSEAI_STRIPE_MONTHLY_#{cad}_URL")}
    end)

# Unknown release deployments fail closed. The canonical production hosts are
# an explicit compatibility boundary; staging never inherits production mode.
mail_environment =
  if config_env() in [:dev, :test] do
    config_env()
  else
    case System.get_env("PAUSEAI_CA_DISPLAY_ENV") do
      "staging" ->
        :staging

      "production" ->
        :production

      nil ->
        if System.get_env("PHX_HOST") in ["pauseai.ca", "pauseia.ca"],
          do: :production,
          else: :blocked

      _ ->
        :blocked
    end
  end

config :pauseai_ca, :mail_environment, mail_environment

# Keep production opt-in until the chapter rollout is approved.
chapter_pages_enabled =
  case System.get_env("PAUSEAI_GROUP_WEBSITES_ENABLED") do
    nil ->
      config_env() in [:dev, :test] or mail_environment == :staging

    value ->
      value in ["true", "1"] and
        (config_env() in [:dev, :test] or mail_environment in [:staging, :production])
  end

config :pauseai_ca, :chapter_pages_enabled, chapter_pages_enabled

# Local/staging rollout is enabled by default. A deployment can explicitly
# enable or disable Tasks without rebuilding the release artifact.
tasks_enabled =
  case System.get_env("PAUSEAI_TASKS_ENABLED") do
    nil -> mail_environment in [:dev, :test, :staging]
    "true" -> true
    "false" -> false
    _ -> false
  end

config :pauseai_ca, :tasks_enabled, tasks_enabled

# The supporter walkthrough performs no generation. Production rollout remains
# explicit while local and staging acceptance can exercise the same UI.
mp_guide_enabled =
  case System.get_env("PAUSEAI_MP_GUIDE_ENABLED") do
    nil -> mail_environment in [:dev, :test, :staging]
    "true" -> true
    _ -> false
  end

config :pauseai_ca, :mp_guide_enabled, mp_guide_enabled

# New pipeline features require an explicit rollout per environment. Keep the
# existing synthetic incubator test configuration without enabling a deployment.
for {feature, variable} <- [
      data_grid_enabled: "PAUSEAI_DATA_GRID_ENABLED",
      incubators_enabled: "PAUSEAI_INCUBATORS_ENABLED",
      welcome_calls_enabled: "PAUSEAI_WELCOME_CALLS_ENABLED",
      manifund_donations_enabled: "PAUSEAI_MANIFUND_DONATIONS_ENABLED"
    ] do
  enabled =
    case System.get_env(variable) do
      nil ->
        config_env() == :test and feature in [:incubators_enabled, :manifund_donations_enabled]

      "true" ->
        true

      _ ->
        false
    end

  config :pauseai_ca, feature, enabled
end

# Operator-controlled durable newsletter queue; isolated dev/test rehearsals keep it disabled.
config :pauseai_ca,
       :newsletter_dispatcher,
       System.get_env("PAUSEAI_NEWSLETTER_DISPATCHER_ENABLED") == "true"

# Read-only provider reconciliation is opt-in and cannot run on staging/dev/test.
config :pauseai_ca,
       :newsletter_provider_sync_enabled,
       mail_environment == :production and
         System.get_env("PAUSEAI_NEWSLETTER_PROVIDER_SYNC_ENABLED") == "true"

# config/runtime.exs is executed for all environments, including
# during releases. It is executed after compilation and before the
# system starts, so it is typically used to load production configuration
# and secrets from environment variables or elsewhere. Do not define
# any compile-time configuration in here, as it won't be applied.
# The block below contains prod specific runtime configuration.

# ## Using releases
#
# If you use `mix release`, you need to explicitly enable the server
# by passing the PHX_SERVER=true when you start it:
#
#     PHX_SERVER=true bin/pauseai_ca start
#
# Alternatively, you can use `mix phx.gen.release` to generate a `bin/server`
# script that automatically sets the env var above.
if System.get_env("PHX_SERVER") do
  config :pauseai_ca, PauseAiCaWeb.Endpoint, server: true
end

# Applies to every environment and runs after config/dev.exs, so this is the
# single source of truth for the port. 4013 is this project's entry in the local
# port registry; deployed slots set PORT explicitly.
config :pauseai_ca, PauseAiCaWeb.Endpoint,
  http: [port: String.to_integer(System.get_env("PORT", "4013"))]

if config_env() == :dev do
  # Reload browser tabs when matching files change.
  config :pauseai_ca, PauseAiCaWeb.Endpoint,
    live_reload: [
      web_console_logger: true,
      patterns: [
        # Static assets, except user uploads
        ~r"priv/static/(?!uploads/).*\.(js|css|png|jpeg|jpg|gif|svg)$"E,
        # Gettext translations
        ~r"priv/gettext/.*\.po$"E,
        # Router, Controllers, LiveViews and LiveComponents
        ~r"lib/pauseai_ca_web/router\.ex$"E,
        ~r"lib/pauseai_ca_web/(controllers|live|components)/.*\.(ex|heex)$"E
      ]
    ]
end

# Which deployment this is. The blue/green deploy sets this; unset means
# production, which carries no badge. Only set when present, or this would
# clobber the value config/dev.exs establishes for local work.
if display_env = System.get_env("PAUSEAI_CA_DISPLAY_ENV") do
  config :pauseai_ca, :display_env, display_env
end

# Google Analytics. The environment variable remains authoritative. The
# canonical production hostname has a public fallback so a deployment cannot
# silently lose collection when provisioning and application releases happen
# in separate windows. Other hosts remain disabled unless configured.
ga_measurement_id =
  System.get_env("GA_MEASUREMENT_ID") ||
    if System.get_env("PHX_HOST") == "pauseai.ca", do: "G-M9JNKTHYDM"

config :pauseai_ca, :ga_measurement_id, ga_measurement_id

# Audit events are emitted at :info. LOG_LEVEL raises or lowers the floor;
# set it to debug when diagnosing something.
if level = System.get_env("LOG_LEVEL") do
  config :logger, level: String.to_existing_atom(level)
end

if config_env() == :dev do
  preview_port = System.get_env("PORT", "4013")

  config :pauseai_ca, :public_origins, %{
    "en" => "http://localhost:#{preview_port}",
    "fr" => "http://pauseia.localhost:#{preview_port}"
  }
end

if config_env() == :prod do
  deployment_history_path = System.fetch_env!("PAUSEAI_CA_DEPLOYMENT_HISTORY_PATH")

  config :acceptance_harness, :deployment,
    history_path: deployment_history_path,
    peer_versions_url: System.get_env("PAUSEAI_CA_PEER_VERSIONS_URL"),
    peer_acceptance_url: System.get_env("PAUSEAI_CA_PEER_ACCEPTANCE_URL"),
    page_size: 10

  database_url =
    System.get_env("DATABASE_URL") ||
      raise """
      environment variable DATABASE_URL is missing.
      For example: ecto://USER:PASS@HOST/DATABASE
      """

  maybe_ipv6 = if System.get_env("ECTO_IPV6") in ~w(true 1), do: [:inet6], else: []

  config :pauseai_ca, PauseAiCa.Repo,
    # ssl: true,
    url: database_url,
    pool_size: String.to_integer(System.get_env("POOL_SIZE") || "10"),
    # For machines with several cores, consider starting multiple pools of `pool_size`
    # pool_count: 4,
    socket_options: maybe_ipv6

  # The secret key base is used to sign/encrypt cookies and other secrets.
  # A default value is used in config/dev.exs and config/test.exs but you
  # want to use a different value for prod and you most likely don't want
  # to check this value into version control, so we use an environment
  # variable instead.
  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      raise """
      environment variable SECRET_KEY_BASE is missing.
      You can generate one by calling: mix phx.gen.secret
      """

  host = System.get_env("PHX_HOST") || "example.com"

  french_host =
    System.get_env("PHX_FRENCH_HOST") ||
      case host do
        "pauseai.ca" -> "pauseia.ca"
        "staging.pauseai.ca" -> "staging.pauseia.ca"
        _ -> host
      end

  config :pauseai_ca, :public_origins, %{
    "en" => "https://#{host}",
    "fr" => "https://#{french_host}"
  }

  config :pauseai_ca, :dns_cluster_query, System.get_env("DNS_CLUSTER_QUERY")

  config :pauseai_ca, PauseAiCaWeb.Endpoint,
    url: [host: host, port: 443, scheme: "https"],
    check_origin: Enum.uniq(["https://#{host}", "https://#{french_host}"]),
    http: [
      # Enable IPv6 and bind on all interfaces.
      # Set it to  {0, 0, 0, 0, 0, 0, 0, 1} for local network only access.
      # See the documentation on https://bandit.hexdocs.pm/Bandit.html#t:options/0
      # for details about using IPv6 vs IPv4 and loopback vs public addresses.
      ip: {0, 0, 0, 0, 0, 0, 0, 0}
    ],
    secret_key_base: secret_key_base

  auth_relay = System.get_env("PAUSEAI_AUTH_SMTP_HOST")

  auth_mode = System.get_env("PAUSEAI_AUTH_SMTP_MODE")
  auth_port = System.get_env("PAUSEAI_AUTH_SMTP_PORT")

  case {auth_mode, auth_relay, auth_port} do
    {"local_postfix", "127.0.0.1", port} ->
      # Both deployments share a network namespace. Each Postfix listener
      # enforces its own sender and recipient policy on a distinct port.
      expected_port =
        case {mail_environment, host} do
          {:staging, "staging.pauseai.ca"} -> "25251"
          {:production, host} when host in ["pauseai.ca", "pauseia.ca"] -> "25252"
          _ -> raise "Local account SMTP requires a recognized deployment and public hostname"
        end

      if port != expected_port do
        raise "Local account SMTP requires this deployment's dedicated loopback port"
      end

      config :pauseai_ca, :account_mail_transport,
        adapter: Swoosh.Adapters.SMTP,
        relay: "127.0.0.1",
        port: String.to_integer(port),
        auth: :never,
        tls: :never,
        no_mx_lookups: true,
        retries: 0

    {nil, nil, nil} ->
      :ok

    {nil, relay, nil} when is_binary(relay) and relay != "" ->
      address = System.fetch_env!("PAUSEAI_AUTH_POSTAL_ADDRESS") |> String.trim()
      phone = System.fetch_env!("PAUSEAI_AUTH_PHONE") |> String.trim()
      representative = System.fetch_env!("PAUSEAI_AUTH_COMPLAINTS_NAME") |> String.trim()

      if Enum.any?([address, phone, representative], &(&1 == "")) do
        raise "Account mail requires complete sender contact details"
      end

      config :pauseai_ca,
             :account_mail_identity,
             "PauseAI Canada · #{address} · #{phone} · #{representative} · canada@pauseai.ca"

      config :pauseai_ca, :account_mail_transport,
        adapter: Swoosh.Adapters.SMTP,
        relay: auth_relay,
        port: 587,
        tls: :always,
        tls_options: [
          verify: :verify_peer,
          cacerts: :public_key.cacerts_get(),
          server_name_indication: String.to_charlist(auth_relay),
          customize_hostname_check: [
            match_fun: :public_key.pkix_verify_hostname_match_fun(:https)
          ]
        ],
        auth: :always,
        username: System.fetch_env!("PAUSEAI_AUTH_SMTP_USERNAME"),
        password:
          System.fetch_env!("PAUSEAI_AUTH_SMTP_PASSWORD_FILE")
          |> File.read!()
          |> String.trim_trailing(),
        no_mx_lookups: true,
        retries: 0

    _ ->
      raise "Invalid account SMTP mode, host or port"
  end

  if brevo_api_key = System.get_env("BREVO_API_KEY") do
    config :pauseai_ca, PauseAiCa.Mailer,
      adapter: Swoosh.Adapters.Brevo,
      api_key: brevo_api_key

    # The same key also drives mailing-list subscriptions through the Brevo
    # contacts API. BREVO_LIST_IDS is a comma-separated list of numeric ids.
    config :pauseai_ca, :brevo_api_key, brevo_api_key

    config :pauseai_ca,
           :brevo_history_sender_domains,
           System.get_env("BREVO_HISTORY_SENDER_DOMAINS", "pauseai.ca")
           |> String.downcase()
           |> String.split(",", trim: true)
           |> Enum.map(&String.trim/1)

    config :pauseai_ca,
           :brevo_list_ids,
           "BREVO_LIST_IDS"
           |> System.get_env("")
           |> String.split(",", trim: true)
           |> Enum.map(&String.to_integer(String.trim(&1)))
  else
    cond do
      auth_relay ->
        config :pauseai_ca, PauseAiCa.Mailer, adapter: PauseAiCa.Mail.UnconfiguredAdapter

      System.get_env("PHX_SERVER") ->
        raise "Configure account SMTP or BREVO_API_KEY before starting the server"

      true ->
        :ok
    end
  end

  # Divert campaign letters to the sender instead of a member of parliament.
  # Any environment that is not production must set this.
  config :pauseai_ca,
         :campaign_rehearsal,
         System.get_env("CAMPAIGN_REHEARSAL") in ~w(true 1)

  # Close the site to anyone not signed in. Set on staging; left off in
  # production, where the site is meant to be public.
  config :pauseai_ca,
         :require_invited,
         System.get_env("REQUIRE_INVITED") in ~w(true 1)

  # Address campaign letters are sent from when a supporter asks us to send on
  # their behalf. Their own address is used as reply-to.
  config :pauseai_ca,
         :campaign_sender,
         {System.get_env("CAMPAIGN_SENDER_NAME", "PauseAI Canada"),
          System.get_env("CAMPAIGN_SENDER_EMAIL", "info@pauseai.ca")}

  # ## SSL Support
  #
  # To get SSL working, you will need to add the `https` key
  # to your endpoint configuration:
  #
  #     config :pauseai_ca, PauseAiCaWeb.Endpoint,
  #       https: [
  #         ...,
  #         port: 443,
  #         cipher_suite: :strong,
  #         keyfile: System.get_env("SOME_APP_SSL_KEY_PATH"),
  #         certfile: System.get_env("SOME_APP_SSL_CERT_PATH")
  #       ]
  #
  # The `cipher_suite` is set to `:strong` to support only the
  # latest and more secure SSL ciphers. This means old browsers
  # and clients may not be supported. You can set it to
  # `:compatible` for wider support.
  #
  # `:keyfile` and `:certfile` expect an absolute path to the key
  # and cert in disk or a relative path inside priv, for example
  # "priv/ssl/server.key". For all supported SSL configuration
  # options, see https://plug.hexdocs.pm/Plug.SSL.html#configure/1
  #
  # We also recommend setting `force_ssl` in your config/prod.exs,
  # ensuring no data is ever sent via http, always redirecting to https:
  #
  #     config :pauseai_ca, PauseAiCaWeb.Endpoint,
  #       force_ssl: [hsts: true]
  #
  # Check `Plug.SSL` for all available options in `force_ssl`.

  # ## Configuring the mailer
  #
  # In production you need to configure the mailer to use a different adapter.
  # Here is an example configuration for Mailgun:
  #
  #     config :pauseai_ca, PauseAiCa.Mailer,
  #       adapter: Swoosh.Adapters.Mailgun,
  #       api_key: System.get_env("MAILGUN_API_KEY"),
  #       domain: System.get_env("MAILGUN_DOMAIN")
  #
  # Most non-SMTP adapters require an API client. Swoosh supports Req, Hackney,
  # and Finch out-of-the-box. This configuration is typically done at
  # compile-time in your config/prod.exs:
  #
  #     config :swoosh, :api_client, Swoosh.ApiClient.Req
  #
  # See https://swoosh.hexdocs.pm/Swoosh.html#module-installation for details.
end

# An installation is configured only through consumer-owned deployment settings.
# This code neither creates an app nor joins channels. Missing audiences deny access.
config :pauseai_ca, :slack_enabled, System.get_env("PAUSEAI_SLACK_ENABLED") == "true"

slack_channels =
  case Jason.decode(System.get_env("PAUSEAI_SLACK_CHANNELS", "{}")) do
    {:ok, channels} when is_map(channels) -> channels
    _ -> %{}
  end

config :pauseai_ca, :slack, %{
  client_id: System.get_env("PAUSEAI_SLACK_CLIENT_ID"),
  client_secret: System.get_env("PAUSEAI_SLACK_CLIENT_SECRET"),
  team_id: System.get_env("PAUSEAI_SLACK_TEAM_ID"),
  app_id: System.get_env("PAUSEAI_SLACK_APP_ID"),
  signing_secret: System.get_env("PAUSEAI_SLACK_SIGNING_SECRET"),
  redirect_uri: System.get_env("PAUSEAI_SLACK_REDIRECT_URI"),
  channel_ids: Map.keys(slack_channels),
  channel_names:
    Map.new(slack_channels, fn {id, attrs} ->
      {id, if(is_map(attrs), do: attrs["name"] || id, else: id)}
    end),
  channel_audiences:
    Map.new(slack_channels, fn {id, attrs} -> {id, if(is_map(attrs), do: attrs["audience"])} end),
  authorize: &PauseAiCa.Chat.SlackPolicy.allowed?/3
}

config :pauseai_ca,
       :slack_inbox_worker_enabled,
       System.get_env("PAUSEAI_SLACK_INBOX_ENABLED") == "true"

# Optional operational kill switch. Campaign enablement is also required; tests
# keep their explicit no-network default unless this switch is supplied.
if value = System.get_env("PAUSEAI_DONATION_FUNDING_ENABLED") do
  config :pauseai_ca, :donation_funding_enabled, value == "true"
end

# Authored outreach is explicitly activated independently in each deployment.
# Root-domain incoming routing is preserved; these are dedicated Brevo recipients.
outreach_enabled = System.get_env("PAUSEAI_OUTREACH_ENABLED") == "true"
outreach_verified = System.get_env("PAUSEAI_OUTREACH_SENDERS_VERIFIED") == "true"
outreach_owner = System.get_env("PAUSEAI_OUTREACH_OWNER_ID")

outreach_mailboxes =
  case System.get_env("PAUSEAI_OUTREACH_MAILBOXES") do
    nil ->
      [
        %{
          id: "outreach_en",
          name: "PauseAI Canada",
          email: "hello@pauseai.ca",
          locale: "en",
          owner_id: outreach_owner,
          enabled?: outreach_enabled,
          verified?: outreach_verified,
          receiving_addresses: [
            System.get_env("PAUSEAI_OUTREACH_RECEIVE_EN", "hello@reply.pauseai.ca")
          ]
        },
        %{
          id: "outreach_fr",
          name: "PauseIA Canada",
          email: "bonjour@pauseia.ca",
          locale: "fr",
          owner_id: outreach_owner,
          enabled?: outreach_enabled,
          verified?: outreach_verified,
          receiving_addresses: [
            System.get_env("PAUSEAI_OUTREACH_RECEIVE_FR", "bonjour@reponse.pauseia.ca")
          ]
        }
      ]

    catalog ->
      catalog |> Jason.decode!() |> PauseAiCa.Outreach.Mailboxes.catalog!(outreach_owner)
  end

config :pauseai_ca, :outreach_mailboxes, outreach_mailboxes

outreach_token =
  case System.get_env("PAUSEAI_OUTREACH_WEBHOOK_TOKEN_FILE") do
    nil -> System.get_env("PAUSEAI_OUTREACH_WEBHOOK_TOKEN")
    path -> path |> File.read!() |> String.trim()
  end

config :pauseai_ca, :outreach_webhook_token, outreach_token

config :pauseai_ca,
       :outreach_inbound_enabled,
       System.get_env("PAUSEAI_OUTREACH_INBOUND_ENABLED") == "true"

config :pauseai_ca,
       :outreach_worker_enabled,
       outreach_enabled and System.get_env("PAUSEAI_OUTREACH_WORKER_ENABLED", "true") == "true"

config :pauseai_ca,
       :outreach_attachment_dir,
       System.get_env("PAUSEAI_OUTREACH_ATTACHMENT_DIR") ||
         Path.join([
           System.user_home!(),
           ".local",
           "share",
           "pauseai_ca",
           to_string(mail_environment),
           "outreach-attachments"
         ])

# Private -infra owns provider bindings, secret-file references, exact models and
# hard budgets. Missing or invalid files leave the assistant unconfigured/OFF.
# This does not assert live alert delivery, audit anchoring or release evidence.
config :pauseai_ca,
       :assistant_instruction_editors,
       PauseAiCa.Assistant.Instructions.load_editors(
         System.get_env("PAUSEAI_ASSISTANT_INSTRUCTION_EDITORS_FILE")
       )

if path = System.get_env("PAUSEAI_ASSISTANT_CONFIG_FILE") do
  case PhoenixAgentAssistant.RuntimeConfiguration.load(path) do
    {:ok, configuration} -> config :pauseai_ca, :agent_assistant, configuration
    {:error, _} -> config :pauseai_ca, :agent_assistant, []
  end
end

# An absent route leaves local incident recording enabled. A configured but
# unreadable or mismatched destination must be visible during release startup.
if mail_environment in [:staging, :production] && System.get_env("PAUSEAI_OPS_TELEGRAM_FILE") do
  with {:ok, json} <- File.read(System.fetch_env!("PAUSEAI_OPS_TELEGRAM_FILE")),
       {:ok, %{"environment" => env, "bot_token" => token, "chat_id" => chat}} <-
         Jason.decode(json),
       true <-
         env == to_string(mail_environment) and is_binary(token) and is_binary(chat) and
           token != "" and chat != "" do
    config :pauseai_ca, :ops_telegram, {token, chat}
  else
    _ -> raise "Invalid PauseAI operational Telegram route for this environment"
  end
end
