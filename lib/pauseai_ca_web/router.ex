defmodule PauseAiCaWeb.Router do
  use PauseAiCaWeb, :router

  import AcceptanceHarnessWeb.Router
  import PauseAiCaWeb.UserAuth

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug PauseAiCaWeb.Site
    plug PauseAiCaWeb.Plugs.VisitPreferences
    plug :fetch_live_flash
    plug :put_root_layout, html: {PauseAiCaWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug :fetch_current_scope_for_user
    plug PauseAiCaWeb.Plugs.LearningIdentity
    plug PauseAiCaWeb.Plugs.RecordLearningVisit
    # Staging only: closes the site to anyone not signed in. See the plug.
    plug PauseAiCaWeb.Plugs.RequireInvited
  end

  scope "/" do
    get "/sitemap.xml", PauseAiCaWeb.SitemapController, :index
  end

  pipeline :browser_reports do
    plug :accepts, ["json"]
    plug :fetch_session
    plug :protect_from_forgery
  end

  scope "/", PauseAiCaWeb do
    pipe_through :browser_reports
    post "/client-errors", ClientErrorController, :create
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  scope "/" do
    pipe_through :api

    get "/health", PauseAiCaWeb.HealthController, :check
  end

  scope "/api/crm", PauseAiCaWeb do
    pipe_through :api
    post "/observations", SourceIntakeController, :create
  end

  scope "/", PauseAiCaWeb do
    pipe_through :browser

    # Reached from a link in an email, so it must work for a signed-out visitor
    # even while the staging gate is on.
    get "/letters/confirm/:token", LetterController, :confirm

    # Mail scanners may open GET links: consent changes require an explicit CSRF-protected POST.
    get "/participation/edit", ParticipationController, :edit
    post "/participation/edit", ParticipationController, :save_choices
    get "/participation/confirm", ParticipationController, :show_confirm
    post "/participation/confirm", ParticipationController, :confirm
    post "/participation/account", ParticipationController, :create_account
    get "/participation/withdraw", ParticipationController, :show_withdraw
    post "/participation/withdraw", ParticipationController, :withdraw
    get "/newsletters/confirm", NewsletterController, :show_confirm
    post "/newsletters/confirm", NewsletterController, :confirm
    get "/newsletters/withdraw", NewsletterController, :show_withdraw
    post "/newsletters/withdraw", NewsletterController, :withdraw

    # Leaving for PauseAI Global. Goes through us so a signed-in visitor's
    # departure can be recorded; see ActController.
    get "/act/:destination", ActController, :go

    get "/", PageController, :index
    get "/canada.html", PageController, :legacy_canada
    get "/fr/learn", PageController, :legacy_french_learn
    get "/en", PageController, :en
    get "/fr", PageController, :fr
    get "/en/strategy", PageController, :strategy_en
    get "/fr/strategie", PageController, :strategy_fr
    get "/en/about", PageController, :about_en
    get "/fr/a-propos", PageController, :about_fr
    get "/en/events", PageController, :events_en
    get "/fr/evenements", PageController, :events_fr
    get "/en/outlook-2027", PageController, :outlook_en
    get "/fr/perspectives-2027", PageController, :outlook_fr
    get "/en/team", PageController, :team_en
    get "/fr/equipe", PageController, :team_fr
    get "/en/help", PageController, :help_en
    get "/fr/aide", PageController, :help_fr
    get "/en/privacy", PageController, :privacy_en
    get "/fr/confidentialite", PageController, :privacy_fr
    get "/en/montreal.html", PageController, :legacy_montreal
    get "/fr/tir-de-semonce", PageController, :legacy_warning_shot
    get "/en/rogue-agent", RogueGameController, :en
    get "/fr/agent-rebelle", RogueGameController, :fr
    get "/rogue-agent/ally", RogueGameController, :ally
    post "/learning/game-progress", RogueProgressController, :update
    post "/learning/basket", LearningBasketController, :update
    post "/learning/questions/:question", LearningSignalController, :question
    post "/engagement/event-links/:event", LearningSignalController, :event_link
    post "/engagement/donation-links/:destination", LearningSignalController, :donation_link
    post "/engagement/visits", LearningSignalController, :visit
    get "/learning/resources/:resource", LearningResourceController, :open
  end

  # Other scopes may use custom stacks.
  # scope "/api", PauseAiCaWeb do
  #   pipe_through :api
  # end

  # Enable LiveDashboard and Swoosh mailbox preview in development
  if Application.compile_env(:pauseai_ca, :dev_routes) do
    # If you want to use the LiveDashboard in production, you should put
    # it behind authentication and allow only admins to access it.
    # If your application does not have an admins-only section yet,
    # you can use Plug.BasicAuth to set up some basic authentication
    # as long as you are also using SSL (which you should anyway).
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser

      live_dashboard "/dashboard", metrics: PauseAiCaWeb.Telemetry
      forward "/mailbox", Plug.Swoosh.MailboxPreview
    end
  end

  ## Authentication routes

  scope "/admin" do
    pipe_through [:browser, :require_authenticated_user, :require_superadmin_user]

    acceptance_harness("/acceptance")
    acceptance_harness_versions("/versions")
  end

  pipeline :assistant_instruction_access do
    plug PauseAiCaWeb.AssistantInstructionAccess
  end

  scope "/admin", PauseAiCaWeb do
    pipe_through [:browser, :require_authenticated_user, :assistant_instruction_access]

    live_session :assistant_instruction_editor,
      on_mount: [{PauseAiCaWeb.UserAuth, :require_authenticated}] do
      live "/assistant/instructions", AssistantInstructionsLive, :index
    end
  end

  scope "/admin", PauseAiCaWeb do
    pipe_through [:browser, :require_authenticated_user, :require_superadmin_user]

    post "/visit-preferences", VisitPreferencesController, :update

    live_session :require_superadmin_user,
      on_mount: [{PauseAiCaWeb.UserAuth, :require_authenticated}] do
      live "/", AdminMetricsLive, :redirect
      live "/assistant/activity", AssistantAuditLive, :index
      live "/assistant/activity/requests/:request_ref", AssistantAuditLive, :request
      live "/dashboard", AdminMetricsLive, :index
      live "/metrics", AdminMetricsLive, :redirect
      live "/accounts", AdminAccountsLive, :index
      live "/donation-pledges", AdminDonationPledgesLive, :index
      live "/interac-donations", AdminInteracDonationsLive, :index
      live "/interac-donations/:id", AdminInteracDonationsLive, :show
      live "/local-interest", LocalInterestLive, :index
      live "/contact-imports", AdminContactImportLive, :index
    end
  end

  scope "/manage/mail", PauseAiCaWeb do
    pipe_through [:browser, :require_authenticated_user, :require_superadmin_user]

    get "/batches/:id/recipients.csv", NewsletterRecipientExportController, :show

    live_session :mailbox_access,
      on_mount: [{PauseAiCaWeb.UserAuth, :require_authenticated}] do
      live "/access", MailboxAccessLive, :index
    end
  end

  scope "/", PauseAiCaWeb do
    pipe_through [:browser, :require_authenticated_user]

    post "/community/slack/connect", SlackOAuthController, :connect
    get "/community/slack/callback", SlackOAuthController, :callback

    get "/volunteer-profile", VolunteerProfileRedirectController, :index

    get "/manage/mail/originals/:conversation_id/:message_id", HistoricalEmailController, :show

    get "/manage/mail/attachments/:receipt_id/:item_index/:attachment_index",
        OutreachAttachmentController,
        :show

    live_session :require_authenticated_user,
      on_mount: [{PauseAiCaWeb.UserAuth, :require_authenticated}] do
      scope "/admin" do
        pipe_through :require_superadmin_user
        live "/assistant", AssistantSettingsLive, :index
        live "/contacts", AdminContactsLive, :index
        live "/contacts/legacy/:legacy_id", AdminContactsLive, :legacy
        live "/contacts/:id", AdminContactsLive, :show
      end

      live "/groups/:id/join", IncubatorsLive, :join
      live "/manage/group-websites", ChapterLive, :index
      live "/manage", ManageLive, :index
      live "/manage/editorial", EditorialLive, :index
      live "/manage/editorial/:page/:locale", EditorialLive, :edit
      live "/manage/editorial/:page/:locale/review/:field", EditorialLive, :review
      live "/manage/editorial/:page/:locale/history", EditorialLive, :history
      live "/manage/blog", BlogEditorLive, :index
      live "/manage/blog/:id", BlogEditorLive, :show
      live "/manage/mp-templates", MPTemplatesLive, :index
      live "/manage/mp-templates/:id", MPTemplatesLive, :edit
      live "/manage/donations", DonationPageLive, :index
      live "/manage/groups/:id/homepage", ChapterLive, :edit
      live "/manage/groups/:id/homepage/history", ChapterHistoryLive, :homepage

      if Code.ensure_loaded?(PhoenixCMSWeb) do
        live "/manage/groups/:id/pages", ChapterPagesLive, :index
        live "/manage/groups/:id/new-page", ChapterPagesLive, :new
        live "/manage/groups/:id/pages/:page", ChapterPagesLive, :edit
        live "/manage/groups/:id/pages/:page/history", ChapterHistoryLive, :page
        live "/manage/groups/:id/pages/:page/review", ChapterPagesLive, :review
        live "/manage/groups/:id/pages/:page/preview", ChapterPagesLive, :preview
      end

      live "/manage/groups", IncubatorManagementLive, :index
      live "/community/slack", SlackCommunityLive, :index
      live "/manage/tasks", TasksLive, :index
      live "/manage/tasks/new", TasksLive, :new
      live "/manage/tasks/:id", TasksLive, :show
      live "/manage/accounts", ManagedAccountsLive, :index
      live "/manage/local-interest", LocalInterestLive, :index
      live "/manage/welcome-calls", WelcomeManagementLive, :index
      live "/manage/welcome-calls/new", WelcomeManagementLive, :new
      live "/manage/welcome-calls/:id", WelcomeManagementLive, :show
      live "/en/welcome-calls", WelcomeCallsLive, :en
      live "/fr/appels-accueil", WelcomeCallsLive, :fr
      live "/manage/administrators", AdministratorsLive, :index
      live "/manage/accounts/new", VolunteerSignupsLive, :new
      live "/manage/accounts/import", VolunteerSignupsLive, :index
      live "/manage/accounts/:account_id/compose", MailDraftsLive, :new
      live "/manage/questions", QuestionDraftsLive, :index
      live "/manage/questions/:id", QuestionDraftsLive, :show
      live "/manage/lists", ContactListsLive, :index
      live "/manage/mail", MailDraftsLive, :index
      live "/manage/mail/import", HistoricalEmailImportLive, :index
      live "/manage/mail/inbox", OutreachInboxLive, :index
      live "/manage/mail/conversations/:id", OutreachInboxLive, :show
      live "/manage/mail/results", NewsletterResultsLive, :index
      live "/manage/mail/results/:id", NewsletterResultsLive, :show
      live "/manage/mail/new", MailDraftsLive, :new
      live "/manage/mail/preferences", EmailPreferencesLive, :index
      live "/manage/mail/newsletters", NewslettersLive, :index
      live "/manage/mail/drafts/:id", NewsletterDraftLive, :show
      # Preserve previously saved draft bookmarks.
      live "/manage/mail/newsletters/:id", NewsletterDraftLive, :show
      live "/manage/mail/:id", MailDraftsLive, :show
      live "/manage/accounts/:id", ManagedAccountsLive, :show
      live "/volunteer-signups", VolunteerSignupsLive, :index
      live "/dashboard", DashboardLive, :index
      live "/en/actions", DashboardLive, :en
      live "/fr/actions", DashboardLive, :fr
      live "/en/dashboard", DashboardLive, :en
      live "/fr/tableau-de-bord", DashboardLive, :fr
      live "/en/profile", ProfileLive, :en
      live "/fr/profil", ProfileLive, :fr
      live "/en/profile/volunteer", VolunteerProfileLive, :en
      live "/fr/profil/benevolat", VolunteerProfileLive, :fr
      live "/users/settings", UserLive.Settings, :edit
      live "/users/settings/confirm-email/:token", UserLive.Settings, :confirm_email
    end

    get "/manage/editorial/:page/:locale/preview", PageController, :editorial_preview
    post "/users/update-password", UserSessionController, :update_password
    post "/bookmarks/:resource", BookmarkController, :create
  end

  scope "/", PauseAiCaWeb do
    pipe_through [:browser]

    # Public campaign pages. They work signed in or signed out, so they are not
    # in :require_authenticated_user — but they do carry :require_invited, which
    # closes them on staging only. The sign-in routes below must not carry it.
    get "/groups", PageController, :groups_en
    get "/groupes", PageController, :groups_fr
    get "/toronto", PageController, :toronto

    live_session :public_content,
      on_mount: [{PauseAiCaWeb.UserAuth, :require_invited}] do
      live "/en/blog", BlogLive, :index_en
      live "/en/blog/:slug", BlogLive, :show_en
      live "/fr/blogue", BlogLive, :index_fr
      live "/fr/blogue/:slug", BlogLive, :show_fr
      live "/en/mp-templates/:slug", MPTemplateLive, :en
      live "/fr/modeles-de-lettre/:slug", MPTemplateLive, :fr
      live "/groups/:slug", ChapterLive, :show

      if Code.ensure_loaded?(PhoenixCMSWeb) do
        live "/groups/:slug/pages/:page", ChapterPagesLive, :show
      end

      live "/en/groups", IncubatorsLive, :en
      live "/fr/groupes", IncubatorsLive, :fr
      live "/en/donate", DonateLive, :en
      live "/fr/faire-un-don", DonateLive, :fr
      live "/en/our-actions", ActionsLive, :en
      live "/fr/nos-actions", ActionsLive, :fr
      live "/en/montreal-protest-2026-11-14/press-release", NovemberPressReleaseLive, :en
      live "/fr/manifestation-montreal-2026-11-14/communique", NovemberPressReleaseLive, :fr
      live "/en/montreal-protest-2026-09-26", ProtestRecapLive, :en
      live "/fr/manifestation-montreal-2026-09-26", ProtestRecapLive, :fr
      live "/en/montreal-protest-2026-09-26/press-release", ProtestPressReleaseLive, :en
      live "/fr/manifestation-montreal-2026-09-26/communique", ProtestPressReleaseLive, :fr
      live "/en/contact-your-mp", WarningShotLive, :contact_en
      live "/fr/contacter-votre-depute", WarningShotLive, :contact_fr
      live "/en/warning-shot", WarningShotLive, :en
      live "/fr/signal-d-alarme", WarningShotLive, :fr
      live "/en/participate", ParticipationLive, :en
      live "/fr/participer", ParticipationLive, :fr
      live "/en/learn", LibraryLive, :en
      live "/fr/comprendre", LibraryLive, :fr
    end

    live_session :current_user,
      on_mount: [{PauseAiCaWeb.UserAuth, :mount_current_scope}] do
      live "/users/register", UserLive.Registration, :new
      live "/users/log-in", UserLive.Login, :new
      live "/users/log-in/:token", UserLive.Confirmation, :new
    end

    post "/users/log-in", UserSessionController, :create
    delete "/users/log-out", UserSessionController, :delete
  end

  scope "/", PauseAiCaWeb do
    pipe_through :browser

    get "/*path", PageController, :not_found
  end
end
