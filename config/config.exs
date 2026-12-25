# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

# The outbound observer records each attempt. Req default retry warnings can include raw exceptions.
config :req, default_options: [retry_log_level: false]

config :mime, :types, %{"message/rfc822" => ["eml"]}

# The campaign handoff is consumer-owned; no donor data or provider requests
# are needed to render the public summary. Enable the replacement after review.
config :pauseai_ca, :manifund_donations_enabled, true
# Background public API reads are active only while the campaign handoff is enabled.
config :pauseai_ca, :donation_funding_enabled, true

config :pauseai_ca, :manifund_campaign,
  project_id: "a7c581e9-fb40-e046-5996-1920a622fef7",
  # Manifund minimum verified on 2026-11-09, separate from CAD planning budgets.
  minimum_usd_minor: 990_000,
  goal_usd_minor: 10_000_000,
  # Match Manifund time-left-display.tsx fixed closing offset, not an inferred browser timezone.
  closes_at: "2026-11-27T23:59:59-07:00",
  urgent_window_days: 7,
  url: "https://manifund.org/projects/pauseai-canada-national-expansion--core-operations"

# Public Zeffy form for the national fundraiser. The form offers one-time and
# monthly gifts, presets and a custom amount; no donor data passes through us.
# Zeffy serves it in the donor's browser language where a translation exists.
config :pauseai_ca, :zeffy_campaign,
  url: "https://www.zeffy.com/en-CA/donation-form/donate-to-change-lives-32430",
  embed_url: "https://www.zeffy.com/embed/donation-form/donate-to-change-lives-32430"

config :pauseai_ca, :welcome_calls_enabled, false

config :pauseai_ca, :scopes,
  user: [
    default: true,
    module: PauseAiCa.Accounts.Scope,
    assign_key: :current_scope,
    access_path: [:user, :id],
    schema_key: :user_id,
    schema_type: :binary_id,
    schema_table: :users,
    test_data_fixture: PauseAiCa.AccountsFixtures,
    test_setup_helper: :register_and_log_in_user
  ]

config :pauseai_ca,
  namespace: PauseAiCa,
  ecto_repos: [PauseAiCa.Repo],
  generators: [timestamp_type: :utc_datetime]

# Configure the endpoint
config :pauseai_ca, PauseAiCaWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: PauseAiCaWeb.ErrorHTML, json: PauseAiCaWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: PauseAiCa.PubSub,
  live_view: [signing_salt: "8VcNkoov"]

# Configure LiveView
config :phoenix_live_view,
  # the attribute set on all root tags. Used for Phoenix.LiveView.ColocatedCSS.
  root_tag_attribute: "phx-r"

# Configure the mailer
#
# By default it uses the "Local" adapter which stores the emails
# locally. You can see the emails in your browser, at "/dev/mailbox".
#
# For production it's recommended to configure a different adapter
# at the `config/runtime.exs`.
config :pauseai_ca, PauseAiCa.Mailer, adapter: Swoosh.Adapters.Local

config :acceptance_harness, :harness,
  app_name: "PauseAI Canada",
  otp_app: :pauseai_ca,
  repo: PauseAiCa.Repo,
  site_title: "PauseAI Canada acceptance evidence",
  admin_acceptance_path: "/admin/acceptance",
  admin_versions_path: "/admin/versions"

config :acceptance_harness, :health,
  otp_app: :pauseai_ca,
  env_prefix: "PAUSEAI_CA"

config :acceptance_harness, :schema_diagram,
  repo: PauseAiCa.Repo,
  output: "docs/schema/pauseai_ca",
  schemas: ["public"],
  domains_file: "docs/schema/domains.exs",
  domains_output: "docs/schema/domains"

# Configure esbuild (the version is required)
editor_alias =
  case System.get_env("PHOENIX_MARKDOWN_EDITOR_PATH") do
    path when is_binary(path) and path != "" ->
      ["--alias:phoenix_markdown_editor=" <> Path.expand(path, Path.expand("..", __DIR__))]

    _ ->
      []
  end

config :esbuild,
  path: System.get_env("MIX_ESBUILD_PATH"),
  version: "0.25.4",
  pauseai_ca: [
    args:
      ~w(js/app.js --bundle --target=es2022 --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=.) ++
        editor_alias,
    cd: Path.expand("../assets", __DIR__),
    env: %{
      "NODE_PATH" => [
        Path.expand("../deps", __DIR__),
        Mix.Project.build_path(),
        Path.join(Mix.Project.build_path(), "lib")
      ]
    }
  ]

# Configure tailwind (the version is required)
config :tailwind,
  version: "4.3.0",
  pauseai_ca: [
    args: ~w(
      --input=assets/css/app.css
      --output=priv/static/assets/css/app.css
    ),
    cd: Path.expand("..", __DIR__),
    env: %{
      "NODE_PATH" => [
        Path.expand("../deps", __DIR__),
        Mix.Project.build_path(),
        Path.join(Mix.Project.build_path(), "lib")
      ]
    }
  ]

# Configure Elixir's Logger
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"

# Organizer sheets and personal drafts must not appear in parameter logs.
config :phoenix, :filter_parameters, [
  "group_note",
  "contact_search",
  "review",
  "withdrawal",
  "original_source",
  "assistant",
  "assistant_settings",
  "instructions",
  "campaign",
  "letter",
  "sender",
  "send",
  "source",
  "participation",
  "interac",
  "verification",
  "user",
  "password",
  "token",
  "signup",
  "rows",
  "profile",
  "account",
  "paste",
  "subscribe",
  "draft",
  "template",
  "chat_draft",
  "chat_search",
  "code",
  "state",
  "access_token",
  "refresh_token",
  "client_secret",
  "items",
  "RawHtmlBody",
  "RawTextBody",
  "DownloadToken",
  "AttachmentsDownloadToken"
]

# Slack remains disabled until an installation and channel audiences are configured.
config :pauseai_ca, :slack_enabled, false

config :pauseai_ca, :slack_inbox_worker_enabled, false

# Existing local waitlist suggestions; these do not publish incubator profiles.
config :pauseai_ca, :local_waitlist_cities, ["Toronto", "Montréal"]
