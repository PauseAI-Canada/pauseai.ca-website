[
  %{
    id: "agent_assistant",
    title: "Assistant settings, quotas and protected audit",
    tables:
      ~w(assistant_instructions assistant_instruction_revisions agent_assistant_anchor_checkpoints agent_assistant_alerts agent_assistant_audit_entries agent_assistant_preferences agent_assistant_requests agent_assistant_settings agent_assistant_spend_entries agent_assistant_streams)
  },
  %{
    id: "blog",
    title: "Blog articles, national pages and CMS history",
    tables: ~w(blog_articles blog_article_revisions editorial_pages editorial_page_edits)
  },
  %{
    id: "slack_conversations",
    title: "Slack conversations and private account links",
    tables:
      ~w(chat_slack_oauth_states chat_slack_links chat_slack_inbox chat_slack_messages chat_slack_outbox)
  },
  %{
    id: "organizer_tasks",
    title: "Organizer tasks and Activity",
    tables: ~w(organizer_tasks organizer_task_dependencies organizer_task_events)
  },
  %{
    id: "incubator_admission",
    title: "Local groups and admission",
    tables:
      ~w(incubator_profiles incubator_memberships incubator_membership_events group_contact_notes group_responsibilities chapter_edits chapter_pages chapter_page_edits)
  },
  %{id: "identity", title: "Identity", tables: ["users", "users_tokens"]},
  %{
    id: "engagement",
    title: "Engagement and learning",
    tables: [
      "actions",
      "learning_signals",
      "learning_game_attempts",
      "quiz_question_drafts",
      "quiz_question_revisions"
    ]
  },
  %{
    id: "crm",
    title: "Contact identity and conversations",
    tables:
      ~w(crm_people crm_addresses crm_sources crm_activities crm_merges crm_contact_links crm_mailing_lists crm_mailing_list_events crm_conversations crm_messages)
  },
  %{
    id: "mail_drafts",
    title: "Email drafts",
    tables:
      ~w(mail_batches mail_drafts mail_delivery_receipts outreach_inbound_receipts outreach_reply_notifications outreach_mailbox_grants outreach_mailbox_grant_events)
  },
  %{
    id: "newsletter",
    title: "Newsletter consent and delivery",
    tables:
      ~w(newsletter_provider_events newsletter_provider_sync_states newsletter_result_snapshots newsletter_delivery_limits newsletter_language_preferences newsletter_subscriptions newsletter_consent_events newsletter_withdrawal_tokens newsletter_drafts newsletter_batches newsletter_deliveries)
  },
  %{
    id: "participation",
    title: "Signup choices and local interest",
    tables: ["participation_requests", "access_grants"]
  },
  %{
    id: "outreach",
    title: "Outreach",
    tables: ~w(pending_letters campaign_send_intents mp_templates mp_template_revisions)
  },
  %{
    id: "contact_migration",
    title: "Contact migration",
    tables: [
      "contact_activities",
      "contact_imports",
      "contacts",
      "crm_intake_receipts",
      "crm_intake_suppressions",
      "crm_pending_sources"
    ]
  },
  %{
    id: "volunteers",
    title: "Volunteer signup and profiles",
    tables: [
      "volunteer_groups",
      "volunteer_group_managers",
      "manager_notifications",
      "volunteer_batches",
      "volunteer_profiles",
      "volunteer_signups",
      "volunteer_invitations",
      "volunteer_events"
    ]
  },
  %{
    id: "donations",
    title: "Donations and authored page content",
    tables: [
      "donation_pledges",
      "donation_pages",
      "donation_page_revisions",
      "interac_declarations"
    ]
  },
  %{
    id: "welcome",
    title: "Welcome cohorts",
    tables: ~w(welcome_sessions welcome_participants welcome_events)
  },
  %{id: "analytics", title: "First-party analytics", tables: ["daily_visits"]},
  %{
    id: "acceptance_evidence",
    title: "Acceptance evidence",
    tables: [
      "acceptance_harness_runs",
      "acceptance_harness_scenarios",
      "acceptance_harness_steps"
    ]
  },
  %{
    id: "platform",
    title: "Database platform",
    tables: ~w(schema_migrations operational_incidents operational_alert_attempts)
  }
]
